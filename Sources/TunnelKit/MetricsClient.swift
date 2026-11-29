import Foundation

/// The JSON body of cloudflared's `/ready` endpoint.
public struct ReadyStatus: Sendable, Decodable, Equatable {
    public var status: Int
    public var readyConnections: Int
    public var connectorId: String?
}

/// Talks to a cloudflared metrics server on loopback.
public struct MetricsClient: Sendable {
    private let session: URLSession

    public init(timeout: TimeInterval = 1.5) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.connectionProxyDictionary = [:]
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }

    /// `/ready` answers 200 with connections and 503 without; both carry the same JSON.
    public func ready(_ address: MetricsAddress) async -> ReadyStatus? {
        guard let (data, _) = try? await session.data(from: address.url("/ready")) else { return nil }
        return try? JSONDecoder().decode(ReadyStatus.self, from: data)
    }

    /// The `*.trycloudflare.com` hostname of a quick tunnel; nil for other tunnels.
    public func quickTunnelHostname(_ address: MetricsAddress) async -> String? {
        struct Body: Decodable { var hostname: String }
        guard let (data, _) = try? await session.data(from: address.url("/quicktunnel")),
              let body = try? JSONDecoder().decode(Body.self, from: data), !body.hostname.isEmpty
        else { return nil }
        return body.hostname
    }
}
