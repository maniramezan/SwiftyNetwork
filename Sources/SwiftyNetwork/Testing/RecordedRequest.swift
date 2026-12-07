import Foundation

/// A snapshot of an endpoint received by ``MockAPIClient``.
///
/// Captures the wire-level fields so tests can assert on what would have been
/// sent without depending on the endpoint's concrete type. Conforms to
/// `NetworkEndpoint` so recorded requests can be replayed or passed into
/// any API that accepts an endpoint.
@_spi(Testing) public struct RecordedRequest: NetworkEndpoint, Sendable, Equatable {
    /// The endpoint's base URL.
    public let baseURL: String
    /// The endpoint path, as the endpoint wrote it.
    public let path: String
    /// How ``path`` is encoded.
    public let pathEncoding: PathEncoding
    /// The HTTP method.
    public let method: HTTPMethod
    /// Query parameters, if any.
    public let queryItems: [URLQueryItem]?
    /// Endpoint-declared headers, if any.
    public let headers: [String: String]?
    /// Endpoint-declared authorization.
    public let authorization: AuthorizationType
    /// The pre-encoded request body, if any.
    public let body: Data?
    /// Whether the endpoint lets the client's authorization provider authorize it.
    public let usesAuthorizationProvider: Bool
    /// The endpoint's operation name, if any.
    public let operationName: String?
    /// The endpoint's own timeout, if any.
    public let timeout: Duration?
    /// The endpoint's own cache policy, if any.
    public let cachePolicy: URLRequest.CachePolicy?
    /// Whether the endpoint is safe to send more than once.
    public let isIdempotent: Bool

    /// Captures `endpoint`'s fields.
    ///
    /// - Parameter endpoint: The endpoint to snapshot.
    public init(_ endpoint: any NetworkEndpoint) {
        self.baseURL = endpoint.baseURL
        self.path = endpoint.path
        self.pathEncoding = endpoint.pathEncoding
        self.method = endpoint.method
        self.queryItems = endpoint.queryItems
        self.headers = endpoint.headers
        self.authorization = endpoint.authorization
        self.body = endpoint.body
        self.usesAuthorizationProvider = endpoint.usesAuthorizationProvider
        self.operationName = endpoint.operationName
        self.timeout = endpoint.timeout
        self.cachePolicy = endpoint.cachePolicy
        self.isIdempotent = endpoint.isIdempotent
    }

    /// Decodes ``body`` as JSON.
    ///
    /// - Parameters:
    ///   - type: The type to decode.
    ///   - decoder: The decoder to use.
    /// - Returns: The decoded body, or `nil` when there is no body.
    /// - Throws: Any decoding error.
    public func decodedBody<Value: Decodable>(
        as type: Value.Type,
        decoder: JSONDecoder = JSONDecoder()
    ) throws -> Value? {
        guard let body else { return nil }
        return try decoder.decode(type, from: body)
    }
}
