import Foundation

public struct IngressRule: Sendable, Equatable {
    public var hostname: String?
    public var path: String?
    public var service: String?

    public init(hostname: String? = nil, path: String? = nil, service: String? = nil) {
        self.hostname = hostname
        self.path = path
        self.service = service
    }
}

/// The parts of a cloudflared `config.yml` this app reads.
///
/// This is a deliberately small reader for the shape cloudflared documents
/// (top-level keys and an `ingress` list of maps), not a general YAML parser.
/// Nested maps such as `originRequest` are skipped.
public struct TunnelConfig: Sendable, Equatable {
    public var tunnel: String?
    public var url: String?
    public var metrics: String?
    public var ingress: [IngressRule] = []

    public init(tunnel: String? = nil, url: String? = nil, metrics: String? = nil, ingress: [IngressRule] = []) {
        self.tunnel = tunnel
        self.url = url
        self.metrics = metrics
        self.ingress = ingress
    }

    /// The paths cloudflared searches when no `--config` is given, in its order.
    public static func defaultSearchPaths(home: String) -> [String] {
        let dirs = [
            "\(home)/.cloudflared", "\(home)/.cloudflare-warp", "\(home)/cloudflare-warp",
            "/etc/cloudflared", "/usr/local/etc/cloudflared",
        ]
        return dirs.flatMap { ["\($0)/config.yml", "\($0)/config.yaml"] }
    }

    public static func load(path: String) -> TunnelConfig? {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        return parse(text)
    }

    public static func parse(_ text: String) -> TunnelConfig {
        var config = TunnelConfig()
        var inIngress = false
        var itemIndent: Int?
        var keyIndent: Int?
        var current: IngressRule?

        func flush() {
            if let rule = current { config.ingress.append(rule) }
            current = nil
        }

        func assign(_ key: String, _ value: String?) {
            switch key {
            case "hostname": current?.hostname = value
            case "path": current?.path = value
            case "service": current?.service = value
            default: break
            }
        }

        for rawLine in text.components(separatedBy: .newlines) {
            let line = stripComment(rawLine)
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            let indent = line.prefix(while: { $0 == " " }).count
            let body = String(line.dropFirst(indent))

            if inIngress {
                let isItem = body == "-" || body.hasPrefix("- ")
                if isItem, itemIndent == nil || indent == itemIndent {
                    flush()
                    itemIndent = indent
                    current = IngressRule()
                    let rest = body.dropFirst(1)
                    let restIndent = rest.prefix(while: { $0 == " " }).count
                    keyIndent = indent + 1 + restIndent
                    if let (key, value) = keyValue(String(rest.dropFirst(restIndent))) {
                        assign(key, value)
                    }
                    continue
                }
                // `ingress` is a top-level key, so anything indented still belongs to it.
                if indent > 0 {
                    if indent == keyIndent, let (key, value) = keyValue(body) {
                        assign(key, value)
                    }
                    continue
                }
                flush()
                inIngress = false
            }

            guard indent == 0, let (key, value) = keyValue(body) else { continue }
            switch key {
            case "tunnel": config.tunnel = value
            case "url": config.url = value
            case "metrics": config.metrics = value
            case "ingress":
                inIngress = true
                itemIndent = nil
                keyIndent = nil
            default: break
            }
        }
        flush()
        return config
    }

    /// Splits `key: value`, unquoting the value. Returns nil when the line is not a mapping.
    static func keyValue(_ line: String) -> (String, String?)? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let after = line.index(after: colon)
        if after < line.endIndex, line[after] != " " { return nil }
        let key = line[..<colon].trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty, !key.contains(" ") else { return nil }
        var value = line[after...].trimmingCharacters(in: .whitespaces)
        if value.count >= 2, let first = value.first, first == "\"" || first == "'", value.last == first {
            value = String(value.dropFirst().dropLast())
        }
        return (key, value.isEmpty ? nil : value)
    }

    /// Removes a `#` comment that is not inside quotes.
    static func stripComment(_ line: String) -> String {
        var quote: Character?
        var previous: Character = " "
        for (offset, char) in line.enumerated() {
            if let open = quote {
                if char == open { quote = nil }
            } else if char == "\"" || char == "'" {
                quote = char
            } else if char == "#", previous == " " || previous == "\t" {
                return String(line.prefix(offset))
            }
            previous = char
        }
        return line
    }
}
