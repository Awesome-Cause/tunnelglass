import Darwin
import Foundation

/// Something of this user's listening on a local TCP port, such as a dev server.
public struct LocalServer: Identifiable, Sendable, Hashable {
    public var port: Int
    public var pid: Int32
    /// Executable name, such as `node` or `Python`.
    public var name: String
    /// Name of the process's working directory, usually the project folder.
    public var project: String?

    public init(port: Int, pid: Int32, name: String, project: String? = nil) {
        self.port = port
        self.pid = pid
        self.name = name
        self.project = project
    }

    public var id: Int { port }
}

public enum LocalServers {
    /// Ports this user's processes listen on, and the ones worth offering to share.
    public static func scan() -> (all: Set<Int>, shareable: [LocalServer]) {
        guard let output = SystemProbe.run("/usr/sbin/lsof",
                                           ["-nP", "-a", "-u", String(getuid()), "-iTCP", "-sTCP:LISTEN", "-Fpn"])
        else { return ([], []) }
        let ports = SystemProbe.parseLsof(output)
        let all = Set(ports.values.joined())
        let pids = Array(ports.keys)
        var cwds: [Int32: String] = [:]
        if !pids.isEmpty, let cwdOutput = SystemProbe.run(
            "/usr/sbin/lsof", ["-a", "-p", pids.map(String.init).joined(separator: ","), "-d", "cwd", "-Fpn"]) {
            cwds = parseCwds(cwdOutput)
        }
        let home = NSHomeDirectory()
        var servers: [LocalServer] = []
        for (pid, pidPorts) in ports {
            let name = executableName(pid: pid) ?? "process \(pid)"
            let project = cwds[pid].flatMap { $0 == "/" || $0 == home ? nil : ($0 as NSString).lastPathComponent }
            servers += pidPorts.map { LocalServer(port: $0, pid: pid, name: name, project: project) }
        }
        return (all, shareable(servers))
    }

    /// Ephemeral ports, plus apps and databases that listen locally but aren't web servers.
    static let ignoredNames = [
        "controlcenter", "rapportd", "sharingd", "airplay", "identityservicesd", "cloudflared", "tunnelglass",
        "spotify", "dropbox", "onedrive", "zoom", "raycast", "1password", "adobe", "creative cloud", "figma_agent",
        "steam", "logi", "postgres", "redis", "mysqld", "mariadb", "mongod", "memcached",
    ]

    public static func shareable(_ servers: [LocalServer]) -> [LocalServer] {
        var seen = Set<Int>()
        return servers
            .filter { server in
                let name = server.name.lowercased()
                return server.port < 49152 && !ignoredNames.contains { name.contains($0) }
            }
            .sorted { $0.port < $1.port }
            .filter { seen.insert($0.port).inserted }
    }

    /// True when `/` on the port serves something a person would open: a page, a redirect, or a
    /// login wall. Background APIs that answer 404 or 400 for `/` and non-HTTP services fail.
    /// Callers should cache the answer per process.
    public static func servesWebPage(port: Int) async -> Bool {
        var request = URLRequest(url: URL(string: "http://localhost:\(port)/")!, timeoutInterval: 1)
        request.httpMethod = "HEAD"
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        guard let (_, response) = try? await session.data(for: request, delegate: NoRedirects()),
              let status = (response as? HTTPURLResponse)?.statusCode else { return false }
        // 405: some servers reject HEAD but serve GET.
        return status < 400 || [401, 403, 405].contains(status)
    }

    /// Probes the servers in parallel and returns the ones that serve a web page.
    public static func webServers(among servers: [LocalServer]) async -> Set<LocalServer> {
        await withTaskGroup(of: LocalServer?.self) { group in
            for server in servers {
                group.addTask { await servesWebPage(port: server.port) ? server : nil }
            }
            var result = Set<LocalServer>()
            for await server in group { if let server { result.insert(server) } }
            return result
        }
    }

    static func parseCwds(_ output: String) -> [Int32: String] {
        var result: [Int32: String] = [:]
        var pid: Int32?
        for line in output.split(separator: "\n") {
            if line.hasPrefix("p") { pid = Int32(line.dropFirst()) }
            else if line.hasPrefix("n"), let pid { result[pid] = String(line.dropFirst()) }
        }
        return result
    }

    static func executableName(pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        let path = String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return (path as NSString).lastPathComponent
    }
}

/// A redirect already shows a web server is there; following it could fail (HTTPS, `.test` hosts).
private final class NoRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}
