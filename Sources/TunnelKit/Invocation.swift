import Foundation

/// What a cloudflared command line asks for, as far as tunnels are concerned.
///
/// cloudflared accepts global flags before the command, flags in `--flag value`
/// and `--flag=value` form, and an optional tunnel name after `tunnel run`.
public struct Invocation: Sendable, Equatable {
    public var command: String?
    public var subcommand: String?
    /// Name or UUID after `tunnel run`.
    public var tunnelRef: String?
    public var url: String?
    public var configPath: String?
    public var metrics: String?
    /// `--name`: cloudflared creates (or reuses) a named tunnel and routes it.
    public var name: String?
    public var hasToken = false
    public var helloWorld = false

    public init() {}

    /// True when this process serves a tunnel, as opposed to `tunnel list`,
    /// `access tcp`, `login`, and so on. A bare `cloudflared` runs the tunnel
    /// from its default config; that is how launchd services start it.
    public var runsTunnel: Bool {
        switch command {
        case nil: return true
        case "tunnel": return subcommand == nil || subcommand == "run"
        default: return false
        }
    }

    static let commands: Set<String> = [
        "tunnel", "access", "service", "update", "login", "version",
        "proxy-dns", "tail", "help", "management",
    ]

    static let tunnelSubcommands: Set<String> = [
        "run", "create", "route", "list", "delete", "cleanup", "info",
        "ingress", "login", "token", "vnet", "virtual-network", "diag", "ready",
    ]

    /// Flags that never take a value, so the token after them is positional.
    static let booleanFlags: Set<String> = [
        "no-autoupdate", "hello-world", "no-tls-verify", "no-chunked-encoding",
        "http2-origin", "post-quantum", "pq", "bastion", "socks5",
        "proxy-no-happy-eyeballs", "overwrite-dns", "f", "force", "help", "h",
        "version", "v", "is-autoupdated", "disable-chunked-encoding", "ui",
        "no-prom", "management-diagnostics",
    ]

    /// Parses arguments after argv[0].
    public static func parse(_ args: [String]) -> Invocation {
        var result = Invocation()
        var index = 0
        while index < args.count {
            let arg = args[index]
            if arg == "--" { break }
            if arg.hasPrefix("-"), arg.count > 1 {
                var name = String(arg.drop(while: { $0 == "-" }))
                var value: String?
                if let eq = name.firstIndex(of: "=") {
                    value = String(name[name.index(after: eq)...])
                    name = String(name[..<eq])
                } else if !booleanFlags.contains(name), index + 1 < args.count {
                    let next = args[index + 1]
                    let nextIsPositional = !next.hasPrefix("-")
                        && !commands.contains(next) && !tunnelSubcommands.contains(next)
                    if nextIsPositional {
                        value = next
                        index += 1
                    }
                }
                result.apply(flag: name, value: value)
            } else {
                result.apply(positional: arg)
            }
            index += 1
        }
        return result
    }

    private mutating func apply(flag: String, value: String?) {
        switch flag {
        case "url": url = value
        case "config": configPath = value
        case "metrics": metrics = value
        case "name", "n": name = value
        case "token", "token-file": hasToken = true
        case "hello-world": helloWorld = true
        default: break
        }
    }

    private mutating func apply(positional: String) {
        if command == nil {
            command = positional
        } else if command == "tunnel", subcommand == nil,
                  Self.tunnelSubcommands.contains(positional) {
            subcommand = positional
        } else if command == "tunnel", subcommand == "run", tunnelRef == nil {
            tunnelRef = positional
        }
    }
}
