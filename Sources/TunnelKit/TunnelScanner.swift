import Foundation

/// Finds every running cloudflared tunnel and works out its public URLs and health.
public struct TunnelScanner: Sendable {
    /// cloudflared picks the first free port in this range when `--metrics` is not given.
    public static let defaultMetricsPorts = 20241...20245

    private let metrics: MetricsClient

    public init(metrics: MetricsClient = MetricsClient()) {
        self.metrics = metrics
    }

    public func scan() async -> [Tunnel] {
        let processes = SystemProbe.cloudflaredProcesses()
            .map { ($0, Invocation.parse(Array($0.arguments.dropFirst()))) }
            .filter { $0.1.runsTunnel }
        guard !processes.isEmpty else { return [] }

        let ports = SystemProbe.listeningPorts(pids: processes.map(\.0.pid))
        let launchedByLaunchd = processes.contains { $0.0.ppid == 1 }
        let userJobs = launchedByLaunchd ? SystemProbe.userLaunchdJobs() : [:]
        let daemonLabel = processes.contains { $0.0.ppid == 1 && $0.0.user == "root" }
            ? SystemProbe.systemDaemonLabel() : nil

        struct Pending {
            var process: CloudflaredProcess
            var invocation: Invocation
            var configPath: String?
            var config: TunnelConfig?
            var candidates: [MetricsAddress]
            var service: LaunchdService?
        }

        let pending: [Pending] = processes.map { process, invocation in
            let (configPath, config) = Self.loadConfig(invocation: invocation, user: process.user)
            var candidates: [MetricsAddress] = []
            if let explicit = (invocation.metrics ?? config?.metrics).flatMap(MetricsAddress.init) {
                candidates.append(explicit)
            }
            for port in ports[process.pid] ?? [] where !candidates.contains(where: { $0.port == port }) {
                candidates.append(MetricsAddress(host: "127.0.0.1", port: port))
            }
            // A parent of launchd alone doesn't mean a service: `cloudflared … &` from a
            // shell that exited is reparented to launchd too. Require a launchd job.
            var service: LaunchdService?
            if let label = userJobs[process.pid] {
                service = LaunchdService(label: label, domain: .user(uid: getuid()))
            } else if process.ppid == 1, process.user == "root", let daemonLabel {
                service = LaunchdService(label: daemonLabel, domain: .system)
            }
            return Pending(process: process, invocation: invocation, configPath: configPath,
                           config: config, candidates: candidates, service: service)
        }

        // Processes we cannot inspect (another user's, such as a root daemon) try the
        // default metrics ports nobody else has claimed.
        let claimed = Set(pending.flatMap { $0.candidates.map(\.port) })
        var unclaimed = Self.defaultMetricsPorts.filter { !claimed.contains($0) }

        var tunnels: [Tunnel] = []
        for item in pending {
            let guessing = item.candidates.isEmpty
            let candidates = guessing
                ? unclaimed.map { MetricsAddress(host: "127.0.0.1", port: $0) }
                : item.candidates
            var found: (MetricsAddress, ReadyStatus)?
            for candidate in candidates {
                if let ready = await metrics.ready(candidate) {
                    found = (candidate, ready)
                    break
                }
            }
            if guessing, let (address, _) = found {
                unclaimed.removeAll { $0 == address.port }
            }
            let quickHostname: String? = if let (address, _) = found {
                await metrics.quickTunnelHostname(address)
            } else {
                nil
            }
            let resolved = Self.resolve(invocation: item.invocation, config: item.config, quickHostname: quickHostname)
            let health: Tunnel.Health = switch found?.1.readyConnections {
            case .some(let n) where n > 0: .healthy(connections: n)
            case .some: .connecting
            case nil: .unknown
            }
            tunnels.append(Tunnel(
                pid: item.process.pid, user: item.process.user, kind: resolved.kind,
                origin: resolved.origin, routes: resolved.routes, configPath: item.configPath,
                metrics: found?.0, health: health, service: item.service
            ))
        }
        return tunnels.sorted { $0.pid < $1.pid }
    }

    /// The config file cloudflared would read for this process.
    static func loadConfig(invocation: Invocation, user: String) -> (String?, TunnelConfig?) {
        let home = SystemProbe.homeDirectory(user: user) ?? NSHomeDirectory()
        if let path = invocation.configPath {
            let expanded = path.hasPrefix("~/") ? home + path.dropFirst(1) : path
            return (expanded, TunnelConfig.load(path: expanded))
        }
        for path in TunnelConfig.defaultSearchPaths(home: home) {
            if let config = TunnelConfig.load(path: path) { return (path, config) }
        }
        return (nil, nil)
    }

    /// Decides what kind of tunnel a process runs and which public URLs it has.
    /// A hostname from `/quicktunnel` is authoritative; otherwise the arguments and
    /// config decide, the same way cloudflared does.
    public static func resolve(invocation: Invocation, config: TunnelConfig?, quickHostname: String?)
        -> (kind: Tunnel.Kind, origin: String?, routes: [Route]) {
        let origin = invocation.url ?? (invocation.helloWorld ? "Hello World test server" : config?.url)
        if let quickHostname {
            return (.quick, origin, [Route(hostname: quickHostname, service: origin)])
        }
        if invocation.hasToken {
            return (.remoteManaged, origin, [])
        }
        let name = invocation.tunnelRef ?? invocation.name ?? config?.tunnel
        if name != nil || invocation.command == nil {
            let routes = (config?.ingress ?? []).compactMap { rule in
                rule.hostname.map { Route(hostname: $0, path: rule.path, service: rule.service) }
            }
            return (.named(name), origin, routes)
        }
        if invocation.url != nil || invocation.helloWorld {
            return (.quick, origin, [])
        }
        return (.unknown, origin, [])
    }
}
