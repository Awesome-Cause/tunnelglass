import Testing
@testable import TunnelKit

@Suite struct InvocationTests {
    @Test func quickTunnel() {
        let inv = Invocation.parse(["tunnel", "--url", "http://localhost:8080"])
        #expect(inv.runsTunnel)
        #expect(inv.url == "http://localhost:8080")
        #expect(inv.tunnelRef == nil)
    }

    @Test func equalsFormAndGlobalFlagsBeforeCommand() {
        let inv = Invocation.parse(["--config", "/etc/cf.yml", "tunnel", "--metrics=127.0.0.1:5555", "run", "web"])
        #expect(inv.configPath == "/etc/cf.yml")
        #expect(inv.metrics == "127.0.0.1:5555")
        #expect(inv.subcommand == "run")
        #expect(inv.tunnelRef == "web")
    }

    @Test func booleanFlagDoesNotSwallowSubcommandOrName() {
        let inv = Invocation.parse(["tunnel", "--no-autoupdate", "run", "api"])
        #expect(inv.tunnelRef == "api")
        // An unknown flag with a value, then `run`.
        let other = Invocation.parse(["tunnel", "--loglevel", "debug", "run", "api"])
        #expect(other.subcommand == "run")
        #expect(other.tunnelRef == "api")
        // An unknown boolean flag right before `run` must not take `run` as its value.
        let unknownBool = Invocation.parse(["tunnel", "--some-new-switch", "run", "api"])
        #expect(unknownBool.tunnelRef == "api")
    }

    @Test func tokenRunHasNoName() {
        let inv = Invocation.parse(["tunnel", "run", "--token", "eyJhIjoi"])
        #expect(inv.hasToken)
        #expect(inv.tunnelRef == nil)
        #expect(inv.runsTunnel)
    }

    @Test func nonTunnelCommandsAreIgnored() {
        #expect(!Invocation.parse(["access", "tcp", "--hostname", "x.example.com"]).runsTunnel)
        #expect(!Invocation.parse(["tunnel", "list"]).runsTunnel)
        #expect(!Invocation.parse(["update"]).runsTunnel)
        // launchd services run plain `cloudflared` with the default config.
        #expect(Invocation.parse([]).runsTunnel)
    }
}

@Suite struct ConfigTests {
    let sample = """
    # Named tunnel config
    tunnel: 6ff42ae2-765d-4adf-8112-31c55c1551ef
    credentials-file: /Users/me/.cloudflared/6ff42ae2.json
    metrics: "localhost:2000"   # inline comment

    ingress:
      - hostname: app.example.com
        service: http://localhost:3000
        originRequest:
          noTLSVerify: true
          access:
            audTag:
              - deadbeef
      - hostname: "api.example.com"
        path: /v1
        service: http://localhost:8080
      - hostname: '*.preview.example.com'
        service: http://localhost:5173 # wildcard
      - service: http_status:404
    warp-routing:
      enabled: false
    """

    @Test func readsTopLevelKeysAndIngress() {
        let config = TunnelConfig.parse(sample)
        #expect(config.tunnel == "6ff42ae2-765d-4adf-8112-31c55c1551ef")
        #expect(config.metrics == "localhost:2000")
        #expect(config.ingress == [
            IngressRule(hostname: "app.example.com", service: "http://localhost:3000"),
            IngressRule(hostname: "api.example.com", path: "/v1", service: "http://localhost:8080"),
            IngressRule(hostname: "*.preview.example.com", service: "http://localhost:5173"),
            IngressRule(service: "http_status:404"),
        ])
    }

    @Test func ingressItemsAtColumnZero() {
        let config = TunnelConfig.parse("""
        tunnel: web
        ingress:
        - hostname: a.example.com
          service: http://localhost:1
        - service: http_status:404
        url: http://localhost:9
        """)
        #expect(config.ingress.map(\.hostname) == ["a.example.com", nil])
        #expect(config.url == "http://localhost:9")
    }

    @Test func hashInsideQuotesIsNotAComment() {
        let config = TunnelConfig.parse("tunnel: \"name#1\"\n")
        #expect(config.tunnel == "name#1")
    }
}

@Suite struct ResolveTests {
    @Test func quickHostnameFromMetricsWins() {
        // A default config with a named tunnel exists, but /quicktunnel says it's a quick tunnel.
        let inv = Invocation.parse(["tunnel", "--url", "localhost:3000"])
        let config = TunnelConfig(tunnel: "home", ingress: [IngressRule(hostname: "home.example.com", service: "x")])
        let result = TunnelScanner.resolve(invocation: inv, config: config, quickHostname: "a-b-c.trycloudflare.com")
        #expect(result.kind == .quick)
        #expect(result.routes.map(\.hostname) == ["a-b-c.trycloudflare.com"])
        #expect(result.origin == "localhost:3000")
    }

    @Test func namedTunnelRoutesComeFromIngressWithHostnames() {
        let inv = Invocation.parse(["tunnel", "--config", "/x.yml", "run"])
        let config = TunnelConfig(tunnel: "web", ingress: [
            IngressRule(hostname: "a.example.com", service: "http://localhost:1"),
            IngressRule(service: "http_status:404"),
        ])
        let result = TunnelScanner.resolve(invocation: inv, config: config, quickHostname: nil)
        #expect(result.kind == .named("web"))
        #expect(result.routes == [Route(hostname: "a.example.com", service: "http://localhost:1")])
    }

    @Test func tokenTunnelIsRemoteManaged() {
        let inv = Invocation.parse(["tunnel", "run", "--token", "abc"])
        #expect(TunnelScanner.resolve(invocation: inv, config: nil, quickHostname: nil).kind == .remoteManaged)
    }

    @Test func quickTunnelWithoutMetricsHasNoRoutes() {
        let inv = Invocation.parse(["tunnel", "--url", "http://localhost:3000"])
        let result = TunnelScanner.resolve(invocation: inv, config: nil, quickHostname: nil)
        #expect(result.kind == .quick)
        #expect(result.routes.isEmpty)
    }
}

@Suite struct ProbeParsingTests {
    @Test func psKeepsOnlyCloudflared() {
        let output = """
          501   1 daniel /opt/homebrew/bin/cloudflared tunnel --url http://localhost:3000
          502 400 daniel /usr/bin/grep cloudflared
          503   1 root   /usr/local/bin/cloudflared tunnel run --token xyz
        """
        let processes = SystemProbe.parsePS(output)
        #expect(processes.map(\.pid) == [501, 503])
        #expect(processes[0].arguments == ["/opt/homebrew/bin/cloudflared", "tunnel", "--url", "http://localhost:3000"])
        #expect(processes[1].user == "root")
        #expect(processes[1].ppid == 1)
    }

    @Test func lsofGroupsPortsByProcess() {
        let output = "p10\nf7\nn127.0.0.1:20241\np11\nf8\nn*:5555\nf9\nn[::1]:5556\n"
        #expect(SystemProbe.parseLsof(output) == [10: [20241], 11: [5555, 5556]])
    }

    @Test func launchctlListMapsRunningPids() {
        let output = "PID\tStatus\tLabel\n812\t0\thomebrew.mxcl.cloudflared\n-\t0\tcom.apple.something\n"
        #expect(SystemProbe.parseLaunchctlList(output) == [812: "homebrew.mxcl.cloudflared"])
    }

    @Test(arguments: [
        ("127.0.0.1:20241", "127.0.0.1:20241"),
        (":2000", "127.0.0.1:2000"),
        ("0.0.0.0:2000", "127.0.0.1:2000"),
        ("localhost:2000", "127.0.0.1:2000"),
        ("[::1]:2001", "[::1]:2001"),
    ])
    func metricsAddressForms(input: String, expected: String) {
        #expect(MetricsAddress(input)?.description == expected)
    }

    @Test func metricsAddressRejectsGarbage() {
        #expect(MetricsAddress("localhost") == nil)
        #expect(MetricsAddress("host:99999") == nil)
    }

    @Test func routeURLs() {
        #expect(Route(hostname: "a.example.com", path: "/v1").url?.absoluteString == "https://a.example.com/v1")
        #expect(Route(hostname: "a.example.com", path: "^/api/.*$").url?.absoluteString == "https://a.example.com")
        #expect(Route(hostname: "*.example.com").url == nil)
    }
}

@Suite struct LocalServerTests {
    @Test func keepsDevServersAndDropsSystemAppsDatabasesAndEphemeralPorts() {
        let servers = [
            LocalServer(port: 5173, pid: 1, name: "node", project: "web"),
            LocalServer(port: 3000, pid: 2, name: "ruby", project: "api"),
            LocalServer(port: 5000, pid: 3, name: "ControlCenter"),
            LocalServer(port: 5432, pid: 4, name: "postgres"),
            LocalServer(port: 51234, pid: 5, name: "node"),
            LocalServer(port: 20241, pid: 6, name: "cloudflared"),
            LocalServer(port: 3000, pid: 7, name: "ruby", project: "api"), // IPv6 twin of :3000
        ]
        #expect(LocalServers.shareable(servers).map(\.port) == [3000, 5173])
    }

    @Test func cwdParsing() {
        #expect(LocalServers.parseCwds("p10\nfcwd\nn/Users/me/code/web\np11\nfcwd\nn/\n") == [10: "/Users/me/code/web", 11: "/"])
    }
}
