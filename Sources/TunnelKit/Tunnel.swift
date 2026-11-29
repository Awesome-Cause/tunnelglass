import Foundation

/// One running cloudflared process that serves a tunnel.
public struct Tunnel: Identifiable, Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// A `*.trycloudflare.com` tunnel with no account.
        case quick
        /// A locally configured named tunnel, by name or UUID when known.
        case named(String?)
        /// Started with `--token`; routes live in the Cloudflare dashboard.
        case remoteManaged
        case unknown
    }

    public enum Health: Sendable, Equatable {
        /// `/ready` reports this many edge connections.
        case healthy(connections: Int)
        /// The metrics server answers but no edge connection is up yet.
        case connecting
        /// No metrics server answered, so health is unknown.
        case unknown
    }

    public var id: Int32 { pid }
    public var pid: Int32
    public var user: String
    public var kind: Kind
    /// The local service, such as `http://localhost:3000`, when there is a single one.
    public var origin: String?
    public var routes: [Route]
    public var configPath: String?
    public var metrics: MetricsAddress?
    public var health: Health
    /// Set when launchd started the process (its parent is launchd).
    public var service: LaunchdService?

    public init(pid: Int32, user: String, kind: Kind, origin: String?, routes: [Route],
                configPath: String?, metrics: MetricsAddress?, health: Health, service: LaunchdService?) {
        self.pid = pid
        self.user = user
        self.kind = kind
        self.origin = origin
        self.routes = routes
        self.configPath = configPath
        self.metrics = metrics
        self.health = health
        self.service = service
    }
}

/// A public hostname and the local service it points to.
public struct Route: Identifiable, Sendable, Hashable {
    public var hostname: String
    public var path: String?
    public var service: String?

    public init(hostname: String, path: String? = nil, service: String? = nil) {
        self.hostname = hostname
        self.path = path
        self.service = service
    }

    public var id: String { hostname + (path ?? "") }
    public var isWildcard: Bool { hostname.contains("*") }

    /// The address to open or share. Nil for wildcard hostnames.
    public var url: URL? {
        guard !isWildcard else { return nil }
        // Ingress paths are regular expressions; only use one that is a plain path.
        let plainPath = path.flatMap { $0.hasPrefix("/") && $0.allSatisfy { !"^$*+?()[]{}|\\".contains($0) } ? $0 : nil }
        return URL(string: "https://\(hostname)\(plainPath ?? "")")
    }
}

public struct LaunchdService: Sendable, Equatable {
    public enum Domain: Sendable, Equatable {
        case user(uid: uid_t)
        case system
    }

    public var label: String?
    public var domain: Domain

    public init(label: String?, domain: Domain) {
        self.label = label
        self.domain = domain
    }
}

/// The `host:port` of a cloudflared metrics server.
public struct MetricsAddress: Sendable, Hashable, CustomStringConvertible {
    public var host: String
    public var port: Int

    public init(host: String, port: Int) {
        self.host = host
        self.port = port
    }

    /// Accepts cloudflared's `--metrics` forms: `127.0.0.1:2000`, `localhost:2000`,
    /// `:2000`, `0.0.0.0:2000`, `[::1]:2000`. Wildcard hosts are reached on loopback.
    public init?(_ string: String) {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        guard let colon = trimmed.lastIndex(of: ":"),
              let port = Int(trimmed[trimmed.index(after: colon)...]), (1...65535).contains(port)
        else { return nil }
        var host = String(trimmed[..<colon])
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if host.isEmpty || host == "0.0.0.0" || host == "*" || host == "localhost" { host = "127.0.0.1" }
        if host == "::" { host = "::1" }
        self.host = host
        self.port = port
    }

    public var description: String { host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)" }

    public func url(_ path: String) -> URL { URL(string: "http://\(description)\(path)")! }
}
