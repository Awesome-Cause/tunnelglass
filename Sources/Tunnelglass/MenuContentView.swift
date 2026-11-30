import SwiftUI
import TunnelKit

struct MenuBarLabel: View {
    let store: TunnelStore

    var body: some View {
        let count = store.tunnels.count
        HStack(spacing: 3) {
            Image(nsImage: TunnelglassMark.menuBarImage(state))
            if count > 0 { Text(String(count)) }
        }
        .accessibilityLabel("Tunnelglass, \(count) tunnels")
    }

    private var state: TunnelglassMark.State {
        if case .starting = store.launch { return .starting }
        if store.tunnels.isEmpty { return .empty }
        let allHealthy = store.tunnels.allSatisfy { if case .healthy = $0.health { true } else { false } }
        return allHealthy ? .connected : .broken
    }
}

struct MenuContentView: View {
    let store: TunnelStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HeaderView(store: store)
            Divider()
            if store.cloudflaredPath == nil {
                NotInstalledView(store: store)
            } else {
                QuickTunnelForm(store: store)
            }
            Divider()
            TunnelList(store: store)
            Divider()
            FooterView(store: store)
        }
        .frame(width: 420)
        .onAppear { store.refresh() }
    }
}

// MARK: - Header

private struct HeaderView: View {
    let store: TunnelStore

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.98, green: 0.62, blue: 0.20), Color(red: 0.95, green: 0.42, blue: 0.13)],
                                         startPoint: .top, endPoint: .bottom))
                TunnelglassShape()
                    .fill(.white, style: FillStyle(eoFill: true))
                    .frame(width: 18, height: 11)
            }
            .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text("Tunnelglass").font(.system(size: 13, weight: .semibold))
                Text(summary).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                store.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(IconButtonStyle())
            .focusEffectDisabled()
            .help("Refresh")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var summary: String {
        guard store.hasScanned else { return "Looking for cloudflared…" }
        let count = store.tunnels.count
        if count == 0 { return "No tunnels running" }
        let waiting = store.tunnels.filter { if case .healthy = $0.health { false } else { true } }.count
        let noun = count == 1 ? "1 tunnel" : "\(count) tunnels"
        if waiting == 0 { return "\(noun) · all connected" }
        return "\(noun) · \(waiting) not connected"
    }
}

// MARK: - Quick tunnel

private struct QuickTunnelForm: View {
    let store: TunnelStore
    @State private var portText = ""
    @State private var showsPortField = false
    @FocusState private var focused: Bool

    private var port: Int? {
        Int(portText.trimmingCharacters(in: .whitespaces)).flatMap { (1...65535).contains($0) ? $0 : nil }
    }

    private var isStarting: Bool {
        if case .starting = store.launch { true } else { false }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                SectionTitle("Share with a public link")
                Text("Pick something running on this Mac to get a temporary trycloudflare.com link anyone can open.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if store.localServers.isEmpty {
                Text(store.hasScanned
                     ? "No local servers found. Start your app (for example `npm run dev`) and it shows up here."
                     : "Looking for local servers…")
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 2)
            } else {
                VStack(spacing: 2) {
                    ForEach(store.localServers) { server in
                        ServerRow(store: store, server: server)
                    }
                }
            }

            if showsPortField || (store.hasScanned && store.localServers.isEmpty) {
                portField
            } else {
                Button("Not listed? Enter a port") {
                    showsPortField = true
                    focused = true
                }
                .buttonStyle(.link)
                .font(.system(size: 11))
            }
            LaunchStatusView(store: store)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var portField: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                HStack(spacing: 0) {
                    Text("localhost:")
                        .foregroundStyle(.secondary)
                    TextField("port", text: $portText)
                        .textFieldStyle(.plain)
                        .focused($focused)
                        .onSubmit(start)
                }
                .font(.system(size: 12, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.quaternary.opacity(0.6)))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(focused ? Color.accentColor.opacity(0.6) : .clear, lineWidth: 1))

                Button("Share", action: start)
                    .controlSize(.small)
                    .disabled(port == nil || isStarting)
            }
            if let port, !store.listeningPorts.contains(port) {
                Text("Nothing is running on port " + String(port) + " right now, so the link will show an error until it is.")
                    .font(.system(size: 10.5)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func start() {
        guard let port else { return }
        store.startQuickTunnel(port: port)
    }
}

private struct ServerRow: View {
    let store: TunnelStore
    let server: LocalServer
    @State private var hovering = false

    private var isStartingThis: Bool {
        if case .starting(let port) = store.launch { port == server.port } else { false }
    }

    private var isStartingAny: Bool {
        if case .starting = store.launch { true } else { false }
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(":" + String(server.port))
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .frame(minWidth: 44, alignment: .leading)
            Text([server.name, server.project].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            if let url = store.publicURL(forPort: server.port) {
                Button(store.copiedURL == url.absoluteString ? "Copied" : "Copy Link") { store.copy(url.absoluteString) }
                    .controlSize(.small)
                    .help(url.absoluteString)
            } else if isStartingThis {
                ProgressView().controlSize(.small)
            } else {
                Button("Share") { store.startQuickTunnel(port: server.port) }
                    .controlSize(.small)
                    .disabled(isStartingAny)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Color.primary.opacity(hovering ? 0.07 : 0.035)))
        .onHover { hovering = $0 }
    }
}

private struct LaunchStatusView: View {
    let store: TunnelStore

    var body: some View {
        switch store.launch {
        case .idle:
            EmptyView()
        case .starting(let port):
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Opening a public link to localhost:" + String(port) + "…")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
        case .ready(_, let url):
            StatusBanner(symbol: "checkmark.circle.fill", tint: .green) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Link copied to clipboard").font(.system(size: 12, weight: .medium))
                    Text(url.replacingOccurrences(of: "https://", with: ""))
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            } onClose: { store.dismissLaunchStatus() }
        case .failed(let port, let message):
            StatusBanner(symbol: "exclamationmark.triangle.fill", tint: .orange) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Couldn't share localhost:" + String(port)).font(.system(size: 12, weight: .medium))
                    Text(message).font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } onClose: { store.dismissLaunchStatus() }
        }
    }
}

private struct StatusBanner<Content: View>: View {
    let symbol: String
    let tint: Color
    @ViewBuilder let content: Content
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(tint).font(.system(size: 14))
            content
            Spacer(minLength: 0)
            Button(action: onClose) { Image(systemName: "xmark") }
                .buttonStyle(IconButtonStyle(size: 10))
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.opacity(0.10)))
    }
}

// MARK: - cloudflared missing

private struct NotInstalledView: View {
    let store: TunnelStore
    private let command = "brew install cloudflared"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "shippingbox").foregroundStyle(.orange)
                Text("cloudflared isn't installed").font(.system(size: 13, weight: .semibold))
            }
            Text("Tunnelglass runs tunnels with Cloudflare's free cloudflared tool. Install it, then come back here.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Text(command)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.quaternary.opacity(0.6)))
                Button(store.copiedURL == command ? "Copied" : "Copy") { store.copy(command) }
                    .controlSize(.small)
            }
            HStack {
                Link("Other ways to install",
                     destination: URL(string: "https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/downloads/")!)
                    .font(.system(size: 12))
                Spacer()
                Button("Check Again") { store.recheckCloudflared() }.controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

// MARK: - Tunnel list

private struct TunnelList: View {
    let store: TunnelStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle("Running tunnels")
                .padding(.horizontal, 14)
            if store.tunnels.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.hasScanned ? "No cloudflared tunnels are running." : "Scanning…")
                        .font(.system(size: 12))
                    Text("Tunnels started anywhere show up here, including `cloudflared tunnel --url` in a terminal and launchd services.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 4)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(store.tunnels) { tunnel in
                            TunnelCard(store: store, tunnel: tunnel)
                        }
                    }
                    .padding(.horizontal, 8)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 500)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10)
    }
}

private struct TunnelCard: View {
    let store: TunnelStore
    let tunnel: Tunnel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                HealthDot(health: tunnel.health)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                ForEach(badges, id: \.self) { Badge(text: $0) }
                Spacer(minLength: 4)
                Menu {
                    Button(stopTitle, role: .destructive) { store.stop(tunnel) }
                    if let first = tunnel.routes.first?.url {
                        Button("Copy URL") { store.copy(first.absoluteString) }
                    }
                    if tunnel.configPath != nil {
                        Button("Show Config in Finder") { store.revealConfig(tunnel) }
                    }
                    if let metrics = tunnel.metrics {
                        Button("Open Metrics (" + metrics.description + ")") { store.open(metrics.url("/metrics")) }
                    }
                    Button("Copy PID " + String(tunnel.pid)) { store.copy(String(tunnel.pid)) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Tunnel actions")
            }
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.leading, 16)

            if tunnel.routes.isEmpty {
                Text(emptyRoutesMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 16)
            } else {
                VStack(spacing: 2) {
                    ForEach(tunnel.routes) { route in
                        RouteRow(store: store, route: route, showsService: route.service != tunnel.origin)
                    }
                }
                .padding(.leading, 10)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.35)))
    }

    private var title: String {
        switch tunnel.kind {
        case .quick: "Quick tunnel"
        case .named(let name?): Self.shortName(name)
        case .named(nil): "Named tunnel"
        case .remoteManaged: "Dashboard-managed tunnel"
        case .unknown: "cloudflared"
        }
    }

    private var badges: [String] {
        var result: [String] = []
        if tunnel.service != nil { result.append("launchd") }
        if store.isOwned(tunnel) { result.append("started here") }
        return result
    }

    private var subtitle: String {
        var parts: [String] = []
        if let origin = tunnel.origin { parts.append("→ " + origin.replacingOccurrences(of: "http://", with: "")) }
        if tunnel.routes.count > 1 { parts.append("\(tunnel.routes.count) hostnames") }
        switch tunnel.health {
        case .healthy(let n): parts.append(n == 1 ? "1 connection" : "\(n) connections")
        case .connecting: parts.append("connecting")
        case .unknown: parts.append("health unknown")
        }
        parts.append("PID \(tunnel.pid)")
        return parts.joined(separator: " · ")
    }

    private var stopTitle: String {
        if store.isOwned(tunnel) || tunnel.service == nil { return "Stop Tunnel" }
        return tunnel.service?.domain == .system ? "Stop System Service…" : "Stop Service"
    }

    private var emptyRoutesMessage: String {
        switch tunnel.kind {
        case .quick:
            tunnel.metrics == nil ? "URL unavailable: the metrics server isn't reachable." : "Waiting for a trycloudflare.com hostname…"
        case .remoteManaged:
            "Public hostnames are configured in the Cloudflare dashboard."
        case .named:
            tunnel.configPath == nil ? "No config file found to read hostnames from." : "No hostnames in the config's ingress rules."
        case .unknown:
            "No public URL found."
        }
    }

    /// Shortens a tunnel UUID; keeps human names.
    private static func shortName(_ name: String) -> String {
        UUID(uuidString: name) != nil ? "Tunnel \(name.prefix(8))…" : name
    }
}

private struct RouteRow: View {
    let store: TunnelStore
    let route: Route
    let showsService: Bool
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "globe")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 0) {
                Text(route.hostname + (route.path ?? ""))
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .truncationMode(.middle)
                if showsService, let service = route.service {
                    Text("→ " + service.replacingOccurrences(of: "http://", with: ""))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if let url = route.url {
                if store.copiedURL == url.absoluteString {
                    Text("Copied").font(.system(size: 11, weight: .medium)).foregroundStyle(.green)
                } else {
                    Button { store.copy(url.absoluteString) } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(IconButtonStyle())
                        .help("Copy URL")
                    Button { store.open(url) } label: { Image(systemName: "arrow.up.right.square") }
                        .buttonStyle(IconButtonStyle())
                        .help("Open in browser")
                }
            } else {
                Text("wildcard").font(.system(size: 10)).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(hovering ? Color.primary.opacity(0.06) : .clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if let url = route.url { store.copy(url.absoluteString) } }
    }
}

// MARK: - Footer

private struct FooterView: View {
    let store: TunnelStore

    var body: some View {
        HStack {
            Toggle("Launch at login", isOn: Binding(
                get: { store.launchAtLogin },
                set: { store.setLaunchAtLogin($0) }
            ))
            .toggleStyle(.checkbox)
            .font(.system(size: 12))
            Spacer()
            Button {
                AboutPanel.show()
            } label: {
                Text("About").font(.system(size: 12))
            }
            Button {
                NSApp.terminate(nil)
            } label: {
                Text("Quit").font(.system(size: 12))
            }
            .keyboardShortcut("q")
            .help(store.ownedCount > 0
                  ? "Quitting stops the \(store.ownedCount) quick tunnel(s) started from Tunnelglass."
                  : "Quit Tunnelglass. Tunnels started elsewhere keep running.")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

// MARK: - Small pieces

private struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(.secondary)
    }
}

private struct HealthDot: View {
    let health: Tunnel.Health

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .overlay(Circle().strokeBorder(color.opacity(0.35), lineWidth: 3).scaleEffect(1.8))
            .help(help)
    }

    private var color: Color {
        switch health {
        case .healthy: .green
        case .connecting: .orange
        case .unknown: .gray
        }
    }

    private var help: String {
        switch health {
        case .healthy(let n): "Connected to Cloudflare (\(n) connection\(n == 1 ? "" : "s"))"
        case .connecting: "Running, but not connected to Cloudflare yet"
        case .unknown: "Health unknown: no metrics server found"
        }
    }
}

private struct Badge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .medium))
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(.quaternary))
            .foregroundStyle(.secondary)
    }
}

private struct IconButtonStyle: ButtonStyle {
    var size: CGFloat = 12
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 22, height: 22)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.primary.opacity(configuration.isPressed ? 0.15 : hovering ? 0.08 : 0)))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}
