import AppKit
import Observation
import ServiceManagement
import TunnelKit

/// App state: the tunnels on this Mac, and quick tunnels started from the menu.
@MainActor
@Observable
final class TunnelStore {
    static let shared = TunnelStore()

    enum LaunchState: Equatable {
        case idle
        case starting(port: Int)
        case ready(port: Int, url: String)
        case failed(port: Int, message: String)
    }

    private(set) var tunnels: [Tunnel] = []
    private(set) var hasScanned = false
    private(set) var cloudflaredPath: String? = CloudflaredLocator.find()
    private(set) var launch: LaunchState = .idle
    /// Servers on this Mac worth sharing, such as dev servers.
    private(set) var localServers: [LocalServer] = []
    /// Every port this user's processes listen on, to warn when a typed port has nothing behind it.
    private(set) var listeningPorts: Set<Int> = []
    /// Ports that answered HTTP, keyed "pid:port", so a web server is probed once.
    private var httpServers: Set<String> = []
    /// When a port last failed the probe; it is tried again after 30 seconds in case it was still starting.
    private var notHTTPSince: [String: Date] = [:]
    private(set) var copiedURL: String?
    private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled

    /// Quick tunnels this app started, which stop when it quits.
    private var owned: [Int32: Process] = [:]
    private let scanner = TunnelScanner()
    private var timer: Timer?
    private var scanning = false

    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard !scanning else { return }
        scanning = true
        if cloudflaredPath == nil { cloudflaredPath = CloudflaredLocator.find() }
        let scanner = scanner
        Task {
            let (result, local) = await Task.detached { (await scanner.scan(), LocalServers.scan()) }.value
            tunnels = result
            listeningPorts = local.all
            let key = { (server: LocalServer) in "\(server.pid):\(server.port)" }
            let unprobed = local.shareable.filter {
                !httpServers.contains(key($0)) && (notHTTPSince[key($0)].map { Date().timeIntervalSince($0) > 30 } ?? true)
            }
            let web = await LocalServers.webServers(among: unprobed)
            for server in unprobed {
                if web.contains(server) { httpServers.insert(key(server)); notHTTPSince[key(server)] = nil }
                else { notHTTPSince[key(server)] = Date() }
            }
            localServers = local.shareable.filter { httpServers.contains(key($0)) }
            hasScanned = true
            scanning = false
        }
    }

    func isOwned(_ tunnel: Tunnel) -> Bool { owned[tunnel.pid] != nil }
    var ownedCount: Int { owned.count }

    // MARK: Actions

    func copy(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        copiedURL = string
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if copiedURL == string { copiedURL = nil }
        }
    }

    func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    func revealConfig(_ tunnel: Tunnel) {
        guard let path = tunnel.configPath else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func stop(_ tunnel: Tunnel) {
        if let process = owned[tunnel.pid] {
            process.terminate()
        } else if let service = tunnel.service, let label = tunnel.service?.label, Self.isSafeLabel(label) {
            // Stopping the process alone would make launchd restart it.
            switch service.domain {
            case .user(let uid):
                _ = Self.run("/bin/launchctl", ["bootout", "gui/\(uid)/\(label)"])
            case .system:
                Self.runAsAdmin("/bin/launchctl bootout system/\(label)")
            }
        } else if tunnel.user == NSUserName() {
            kill(tunnel.pid, SIGTERM)
        } else {
            Self.runAsAdmin("/bin/kill \(tunnel.pid)")
        }
        Task {
            try? await Task.sleep(for: .milliseconds(800))
            refresh()
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Tunnelglass: launch at login failed: \(error)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func recheckCloudflared() {
        cloudflaredPath = CloudflaredLocator.find()
        refresh()
    }

    // MARK: Quick tunnels

    func startQuickTunnel(port: Int) {
        guard let binary = cloudflaredPath else { return }
        if case .starting = launch { return }
        launch = .starting(port: port)

        let process: Process
        let metrics: MetricsAddress
        do {
            metrics = MetricsAddress(host: "127.0.0.1", port: try FreePort.find())
            process = try QuickTunnelLauncher.launch(binary: binary, port: port, metrics: metrics)
        } catch {
            launch = .failed(port: port, message: error.localizedDescription)
            return
        }
        let pid = process.processIdentifier
        owned[pid] = process
        process.terminationHandler = { _ in
            Task { @MainActor in
                TunnelStore.shared.owned[pid] = nil
                TunnelStore.shared.refresh()
            }
        }

        Task {
            let client = MetricsClient(timeout: 1)
            let deadline = Date().addingTimeInterval(45)
            while Date() < deadline {
                guard process.isRunning else {
                    launch = .failed(port: port, message: "cloudflared exited. See \(QuickTunnelLauncher.logPath(port: port)).")
                    return
                }
                // Wait for an edge connection, not just the hostname, so the copied link works.
                if let host = await client.quickTunnelHostname(metrics),
                   let ready = await client.ready(metrics), ready.readyConnections > 0 {
                    let url = "https://\(host)"
                    copy(url)
                    launch = .ready(port: port, url: url)
                    refresh()
                    return
                }
                try? await Task.sleep(for: .milliseconds(400))
            }
            process.terminate()
            launch = .failed(port: port, message: "Timed out waiting for Cloudflare. Check your network.")
        }
    }

    func dismissLaunchStatus() {
        if case .starting = launch { return }
        launch = .idle
    }

    func stopOwnedTunnels() {
        for process in owned.values where process.isRunning { process.terminate() }
        for process in owned.values { process.waitUntilExit() }
    }

    /// The public URL of a running tunnel that serves this local port, if any.
    func publicURL(forPort port: Int) -> URL? {
        func matches(_ service: String?) -> Bool {
            guard let service, let colon = service.lastIndex(of: ":") else { return false }
            let digits = service[service.index(after: colon)...].prefix(while: \.isNumber)
            return Int(digits) == port
        }
        for tunnel in tunnels {
            if let route = tunnel.routes.first(where: { matches($0.service) }), let url = route.url { return url }
        }
        return nil
    }

    // MARK: Helpers

    private static func isSafeLabel(_ label: String) -> Bool {
        label.allSatisfy { $0.isLetter || $0.isNumber || ".-_".contains($0) }
    }

    private static func run(_ path: String, _ args: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        guard (try? process.run()) != nil else { return -1 }
        process.waitUntilExit()
        return process.terminationStatus
    }

    /// Asks for an administrator password with the standard macOS prompt.
    private static func runAsAdmin(_ command: String) {
        let script = "do shell script \"\(command)\" with administrator privileges"
        var error: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&error)
        if let error { NSLog("Tunnelglass: admin command failed: \(error)") }
    }
}
