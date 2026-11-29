import Darwin
import Foundation
import TunnelKit

enum QuickTunnelLauncher {
    static var supportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tunnelglass", isDirectory: true)
    }

    static func logPath(port: Int) -> String {
        "~/Library/Logs/Tunnelglass/quick-tunnel-\(port).log"
    }

    /// Starts `cloudflared tunnel --url http://localhost:<port>` with a known metrics port.
    static func launch(binary: String, port: Int, metrics: MetricsAddress) throws -> Process {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        // An empty config keeps a named tunnel in ~/.cloudflared/config.yml from
        // taking over the quick tunnel.
        let emptyConfig = supportDirectory.appendingPathComponent("quick-tunnel.yml")
        if !fileManager.fileExists(atPath: emptyConfig.path) {
            try "# Intentionally empty: quick tunnels started by Tunnelglass ignore ~/.cloudflared/config.yml.\n"
                .write(to: emptyConfig, atomically: true, encoding: .utf8)
        }

        let logs = fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Tunnelglass")
        try fileManager.createDirectory(at: logs, withIntermediateDirectories: true)
        let logURL = logs.appendingPathComponent("quick-tunnel-\(port).log")
        fileManager.createFile(atPath: logURL.path, contents: nil)
        let log = try FileHandle(forWritingTo: logURL)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = [
            "tunnel", "--no-autoupdate",
            "--config", emptyConfig.path,
            "--metrics", metrics.description,
            "--url", "http://localhost:\(port)",
        ]
        // Inherited TUNNEL_* variables (such as TUNNEL_TOKEN) would change what cloudflared runs.
        process.environment = ProcessInfo.processInfo.environment.filter {
            !$0.key.hasPrefix("TUNNEL_") && !$0.key.hasPrefix("CLOUDFLARED_")
        }
        process.standardOutput = log
        process.standardError = log
        try process.run()
        return process
    }
}

enum FreePort {
    struct Failure: LocalizedError {
        var errorDescription: String? { "Could not find a free local port for the metrics server." }
    }

    /// Asks the kernel for a free loopback port.
    static func find() throws -> Int {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Failure() }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = 0
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, length) }
        }
        guard bound == 0 else { throw Failure() }
        let named = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        guard named == 0 else { throw Failure() }
        return Int(UInt16(bigEndian: address.sin_port))
    }
}

enum CloudflaredLocator {
    /// GUI apps get a minimal PATH, so check the usual install locations too.
    static func find() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var candidates = [
            "/opt/homebrew/bin/cloudflared", "/usr/local/bin/cloudflared",
            "/opt/local/bin/cloudflared", "\(home)/.local/bin/cloudflared", "\(home)/bin/cloudflared",
        ]
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        candidates += path.split(separator: ":").map { "\($0)/cloudflared" }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}
