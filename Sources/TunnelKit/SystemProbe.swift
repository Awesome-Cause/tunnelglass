import Darwin
import Foundation

/// A process whose executable is named `cloudflared`.
public struct CloudflaredProcess: Sendable, Hashable {
    public var pid: Int32
    public var ppid: Int32
    public var user: String
    /// argv, including argv[0].
    public var arguments: [String]

    public init(pid: Int32, ppid: Int32, user: String, arguments: [String]) {
        self.pid = pid
        self.ppid = ppid
        self.user = user
        self.arguments = arguments
    }
}

/// Reads processes, listening sockets, and launchd jobs from the system tools.
/// The parsers are separate from the commands so they can be tested.
public enum SystemProbe {
    public static func cloudflaredProcesses() -> [CloudflaredProcess] {
        guard let output = run("/bin/ps", ["-axww", "-o", "pid=,ppid=,user=,args="]) else { return [] }
        return parsePS(output).map { process in
            // ps joins argv with spaces; read the exact argv when the kernel allows it.
            var process = process
            if let exact = arguments(pid: process.pid), !exact.isEmpty { process.arguments = exact }
            return process
        }
    }

    public static func parsePS(_ output: String) -> [CloudflaredProcess] {
        output.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard fields.count == 4, let pid = Int32(fields[0]), let ppid = Int32(fields[1]) else { return nil }
            let args = fields[3].split(separator: " ").map(String.init)
            guard let first = args.first, isCloudflared(first) else { return nil }
            return CloudflaredProcess(pid: pid, ppid: ppid, user: String(fields[2]), arguments: args)
        }
    }

    static func isCloudflared(_ argv0: String) -> Bool {
        (argv0 as NSString).lastPathComponent == "cloudflared"
    }

    /// Exact argv from `KERN_PROCARGS2`.
    static func arguments(pid: Int32) -> [String]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return nil }
        let argc = buffer.withUnsafeBytes { $0.load(as: Int32.self) }
        var index = MemoryLayout<Int32>.size
        while index < size, buffer[index] != 0 { index += 1 } // executable path
        while index < size, buffer[index] == 0 { index += 1 } // padding
        var args: [String] = []
        while args.count < argc, index < size {
            let start = index
            while index < size, buffer[index] != 0 { index += 1 }
            args.append(String(decoding: buffer[start..<index], as: UTF8.self))
            index += 1
        }
        return args.count == argc ? args : nil
    }

    /// TCP ports each process listens on. Only covers processes this user may inspect.
    public static func listeningPorts(pids: [Int32]) -> [Int32: [Int]] {
        guard !pids.isEmpty else { return [:] }
        let list = pids.map(String.init).joined(separator: ",")
        guard let output = run("/usr/sbin/lsof", ["-nP", "-a", "-p", list, "-iTCP", "-sTCP:LISTEN", "-Fpn"])
        else { return [:] }
        return parseLsof(output)
    }

    public static func parseLsof(_ output: String) -> [Int32: [Int]] {
        var result: [Int32: [Int]] = [:]
        var pid: Int32?
        for line in output.split(separator: "\n") {
            if line.hasPrefix("p") {
                pid = Int32(line.dropFirst())
            } else if line.hasPrefix("n"), let pid,
                      let colon = line.lastIndex(of: ":"), let port = Int(line[line.index(after: colon)...]) {
                if !(result[pid]?.contains(port) ?? false) { result[pid, default: []].append(port) }
            }
        }
        return result
    }

    /// PID to label for jobs in this user's launchd domain.
    public static func userLaunchdJobs() -> [Int32: String] {
        guard let output = run("/bin/launchctl", ["list"]) else { return [:] }
        return parseLaunchctlList(output)
    }

    public static func parseLaunchctlList(_ output: String) -> [Int32: String] {
        var result: [Int32: String] = [:]
        for line in output.split(separator: "\n") {
            let fields = line.split(separator: "\t")
            guard fields.count == 3, let pid = Int32(fields[0]) else { continue }
            result[pid] = String(fields[2])
        }
        return result
    }

    /// Label of a system launch daemon that runs cloudflared, such as the one
    /// `sudo cloudflared service install` writes.
    public static func systemDaemonLabel() -> String? {
        let dir = "/Library/LaunchDaemons"
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return nil }
        for file in files.sorted() where file.hasSuffix(".plist") {
            guard let plist = NSDictionary(contentsOfFile: "\(dir)/\(file)") else { continue }
            let program = (plist["Program"] as? String) ?? (plist["ProgramArguments"] as? [String])?.first
            if let program, isCloudflared(program) { return plist["Label"] as? String }
        }
        return nil
    }

    public static func homeDirectory(user: String) -> String? {
        guard let entry = getpwnam(user), let dir = entry.pointee.pw_dir else { return nil }
        return String(cString: dir)
    }

    static func run(_ path: String, _ args: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
