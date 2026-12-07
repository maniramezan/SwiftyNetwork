import Foundation
internal import SwiftCommons

/// A `Codable`, replayable description of a single network mutation.
///
/// Unlike an ad-hoc `NetworkEndpoint` conformance (which can capture
/// non-serializable context in its properties), `MutationRequest` is a plain
/// value type holding only wire-representable fields. That's what makes it
/// possible for a durable ``MutationStore`` to persist "which endpoint plus
/// what body" to disk and replay it after a process relaunch, instead of
/// trying to serialize a Swift closure.
///
/// Conforms to ``NetworkEndpoint`` directly, so it can be executed by any
/// ``APIClient`` without an adapter.
///
/// A mutation request never carries credentials. Its ``authorization`` is
/// always ``AuthorizationType/none``, so the client behind the
/// ``MutationQueue`` authorizes every attempt through its
/// ``AuthorizationProvider``, including a replay after relaunch, and a `401`
/// refreshes the token instead of replaying a stale one. Configure that
/// provider on the client you pass to the queue. A request captured from an
/// endpoint whose ``NetworkEndpoint/usesAuthorizationProvider`` is `false` keeps
/// that choice in ``usesAuthorizationProvider``.
///
/// - Important: Headers and bodies are persisted as given. Don't put
///   secrets in them; a durable ``MutationStore`` should still store
///   requests securely, because bodies can contain user data.
///
/// The encoded form carries a schema ``version``; decoding rejects a newer
/// version than this library understands rather than misreading it.
///
/// Example:
/// ```swift
/// let request = MutationRequest(endpoint: LikeVideoEndpoint(videoID: "42"))
/// await queue.enqueue(request, key: "like:video:42")
/// ```
public struct MutationRequest: NetworkEndpoint, Codable, Equatable, Sendable {
    /// The schema version this library writes and the newest it can read.
    ///
    /// Version 2 added ``usesAuthorizationProvider``; version 1 payloads decode with it `true`.
    /// Version 3 added ``operationName``, ``timeout`` and ``isIdempotent``; older payloads decode
    /// with no name, no timeout, and the method's idempotency.
    /// Version 4 added ``pathEncoding``; older payloads decode with ``PathEncoding/decoded``.
    public static let version = 4

    /// The base URL for the API.
    public var baseURL: String
    /// The endpoint path, encoded as ``pathEncoding`` says.
    public var path: String
    /// How ``path`` is encoded, as ``NetworkEndpoint/pathEncoding``.
    public var pathEncoding: PathEncoding
    /// The HTTP method to use.
    public var method: HTTPMethod
    /// Query parameters to append to the URL.
    public var queryItems: [URLQueryItem]?
    /// Additional HTTP headers.
    public var headers: [String: String]?
    /// The request body, pre-encoded.
    public var body: Data?

    /// Whether the queue's client authorizes this request with its ``AuthorizationProvider``.
    ///
    /// `true` unless the request was created with `false` or captured from an endpoint
    /// that opted out.
    public var usesAuthorizationProvider: Bool

    /// A stable name for instrumentation events, as ``NetworkEndpoint/operationName``.
    public var operationName: String?

    /// The request's own timeout, as ``NetworkEndpoint/timeout``.
    public var timeout: Duration?

    /// Whether the request is safe to send more than once, as ``NetworkEndpoint/isIdempotent``.
    ///
    /// ``MutationQueue`` retries a mutation either way; this only matters to a
    /// ``NetworkRetryPolicy`` on the queue's client.
    public var isIdempotent: Bool

    /// Always ``AuthorizationType/none``: the queue's client authorizes mutations
    /// through its ``AuthorizationProvider``.
    public var authorization: AuthorizationType { .none }

    /// Creates a mutation request from explicit field values, with a plain-text path.
    ///
    /// The path is percent-encoded once when the request is sent; see ``PathEncoding/decoded``.
    ///
    /// - Parameters:
    ///   - baseURL: The base URL for the API.
    ///   - path: The endpoint path, as plain text.
    ///   - method: The HTTP method to use.
    ///   - queryItems: Query parameters to append to the URL. Defaults to `nil`.
    ///   - headers: Additional HTTP headers. Defaults to `nil`.
    ///   - body: The request body, pre-encoded. Defaults to `nil`.
    ///   - usesAuthorizationProvider: Whether the client's ``AuthorizationProvider`` authorizes
    ///     the request. Defaults to `true`.
    ///   - operationName: A stable name for instrumentation events. Defaults to `nil`.
    ///   - timeout: The request's own timeout. Defaults to `nil`, which uses the client's.
    ///   - isIdempotent: Whether the request is safe to send more than once. Defaults to `nil`,
    ///     which uses ``HTTPMethod/isIdempotent`` of `method`.
    public init(
        baseURL: String,
        path: String,
        method: HTTPMethod,
        queryItems: [URLQueryItem]? = nil,
        headers: [String: String]? = nil,
        body: Data? = nil,
        usesAuthorizationProvider: Bool = true,
        operationName: String? = nil,
        timeout: Duration? = nil,
        isIdempotent: Bool? = nil
    ) {
        self.init(
            baseURL: baseURL,
            path: path,
            pathEncoding: .decoded,
            method: method,
            queryItems: queryItems,
            headers: headers,
            body: body,
            usesAuthorizationProvider: usesAuthorizationProvider,
            operationName: operationName,
            timeout: timeout,
            isIdempotent: isIdempotent
        )
    }

    /// Creates a mutation request from explicit field values, with the path's encoding.
    ///
    /// Example:
    /// ```swift
    /// let request = MutationRequest(
    ///     baseURL: "https://api.example.com",
    ///     path: "/v1/items/\(PathEncoding.percentEncodedSegment(itemID))",
    ///     pathEncoding: .percentEncoded,
    ///     method: .delete
    /// )
    /// ```
    ///
    /// - Parameters:
    ///   - baseURL: The base URL for the API.
    ///   - path: The endpoint path, encoded as `pathEncoding` says.
    ///   - pathEncoding: How `path` is encoded.
    ///   - method: The HTTP method to use.
    ///   - queryItems: Query parameters to append to the URL. Defaults to `nil`.
    ///   - headers: Additional HTTP headers. Defaults to `nil`.
    ///   - body: The request body, pre-encoded. Defaults to `nil`.
    ///   - usesAuthorizationProvider: Whether the client's ``AuthorizationProvider`` authorizes
    ///     the request. Defaults to `true`.
    ///   - operationName: A stable name for instrumentation events. Defaults to `nil`.
    ///   - timeout: The request's own timeout. Defaults to `nil`, which uses the client's.
    ///   - isIdempotent: Whether the request is safe to send more than once. Defaults to `nil`,
    ///     which uses ``HTTPMethod/isIdempotent`` of `method`.
    public init(
        baseURL: String,
        path: String,
        pathEncoding: PathEncoding,
        method: HTTPMethod,
        queryItems: [URLQueryItem]? = nil,
        headers: [String: String]? = nil,
        body: Data? = nil,
        usesAuthorizationProvider: Bool = true,
        operationName: String? = nil,
        timeout: Duration? = nil,
        isIdempotent: Bool? = nil
    ) {
        self.baseURL = baseURL
        self.path = path
        self.pathEncoding = pathEncoding
        self.method = method
        self.queryItems = queryItems
        self.headers = headers
        self.body = body
        self.usesAuthorizationProvider = usesAuthorizationProvider
        self.operationName = operationName
        self.timeout = timeout
        self.isIdempotent = isIdempotent ?? method.isIdempotent
    }

    /// Captures an existing endpoint's fields into a replayable, `Codable` value.
    ///
    /// The endpoint's ``NetworkEndpoint/authorization`` is not captured; see the
    /// type-level documentation. Its ``NetworkEndpoint/cachePolicy`` is not captured
    /// either, because it does not apply to a mutation.
    ///
    /// - Parameter endpoint: The endpoint to capture.
    public init(endpoint: any NetworkEndpoint) {
        Self.warnIfDroppingAuthorization(of: endpoint)
        self.init(
            baseURL: endpoint.baseURL,
            path: endpoint.path,
            pathEncoding: endpoint.pathEncoding,
            method: endpoint.method,
            queryItems: endpoint.queryItems,
            headers: endpoint.headers,
            body: endpoint.body,
            usesAuthorizationProvider: endpoint.usesAuthorizationProvider,
            operationName: endpoint.operationName,
            timeout: endpoint.timeout,
            isIdempotent: endpoint.isIdempotent
        )
    }

    /// Captures an existing endpoint along with an `Encodable` body, mirroring
    /// ``NetworkClient/request(_:body:responseType:)``'s content-type behavior.
    ///
    /// A `Content-Type: application/json` header is added automatically unless
    /// the endpoint already declares one. The endpoint's
    /// ``NetworkEndpoint/authorization`` is not captured.
    ///
    /// - Parameters:
    ///   - endpoint: The endpoint to capture.
    ///   - encodableBody: The value to encode as the request body.
    ///   - encoder: The encoder to use. Defaults to a plain `JSONEncoder`.
    /// - Throws: An error if `encodableBody` cannot be encoded.
    public init<Body: Encodable>(
        endpoint: any NetworkEndpoint,
        encodableBody: Body,
        encoder: JSONEncoder = JSONEncoder()
    ) throws {
        let encodedBody = try encoder.encode(encodableBody)
        let headers = HTTPHeaders.addingJSONContentTypeIfMissing(to: endpoint.headers)
        Self.warnIfDroppingAuthorization(of: endpoint)
        self.init(
            baseURL: endpoint.baseURL,
            path: endpoint.path,
            pathEncoding: endpoint.pathEncoding,
            method: endpoint.method,
            queryItems: endpoint.queryItems,
            headers: headers,
            body: encodedBody,
            usesAuthorizationProvider: endpoint.usesAuthorizationProvider,
            operationName: endpoint.operationName,
            timeout: endpoint.timeout,
            isIdempotent: endpoint.isIdempotent
        )
    }

    private static func warnIfDroppingAuthorization(of endpoint: any NetworkEndpoint) {
        guard endpoint.authorization != .none else { return }
        Logger.warning(
            "MutationRequest does not persist endpoint authorization; "
                + "configure an AuthorizationProvider on the queue's client instead",
            category: .mutation
        )
    }
}

// MARK: - Idempotency

extension MutationRequest {
    /// The header ``addingIdempotencyKey(_:header:)`` sets by default.
    public static let idempotencyKeyHeader = "Idempotency-Key"

    /// Returns a copy that sends an idempotency key, so a server that supports them applies the
    /// mutation at most once.
    ///
    /// ``MutationQueue`` replays a request after a timeout or a `5xx`, when the server may already
    /// have applied it. The key is stored in ``headers``, so every replay sends the same key, including
    /// one after the app relaunches with a durable ``MutationStore``. Enqueuing a new request for the same
    /// ``MutationKey`` replaces the stored one, so a new desired state gets its own key.
    ///
    /// If `headers` already has `header`, compared case-insensitively, the copy keeps that value.
    ///
    /// Example:
    /// ```swift
    /// let request = try MutationRequest(endpoint: CreatePostEndpoint(), encodableBody: draft)
    ///     .addingIdempotencyKey()
    /// await queue.enqueue(request, key: "create-post:\(draft.localID)")
    /// ```
    ///
    /// - Parameters:
    ///   - key: The idempotency key. Defaults to a new random UUID.
    ///   - header: The header to send it in. Defaults to ``idempotencyKeyHeader``.
    /// - Returns: A copy of this request with the idempotency key header.
    public func addingIdempotencyKey(
        _ key: String = UUID().uuidString,
        header: String = MutationRequest.idempotencyKeyHeader
    ) -> MutationRequest {
        var copy = self
        var headers = copy.headers ?? [:]
        let hasHeader = headers.keys.contains { $0.caseInsensitiveCompare(header) == .orderedSame }
        if !hasHeader {
            headers[header] = key
        }
        copy.headers = headers
        return copy
    }
}

// MARK: - Codable

extension MutationRequest {
    private enum CodingKeys: String, CodingKey {
        case version, baseURL, path, method, queryItems, headers, body, usesAuthorizationProvider
        case operationName, timeoutSeconds, isIdempotent, pathEncoding
    }

    /// `URLQueryItem` does not conform to `Codable` on all supported
    /// platforms, so query items are persisted as this plain name/value pair.
    private struct CodableQueryItem: Codable {
        let name: String
        let value: String?

        init(_ item: URLQueryItem) {
            self.name = item.name
            self.value = item.value
        }

        var queryItem: URLQueryItem { URLQueryItem(name: name, value: value) }
    }

    /// Decodes a persisted request.
    ///
    /// A payload without a `version` (written by SwiftyNetwork 1.x) is read as
    /// version 1, and any persisted `authorization` in it is ignored.
    ///
    /// - Throws: `DecodingError.dataCorrupted` when the payload's `version` is
    ///   newer than ``version``, or any error from decoding the fields.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        guard version <= Self.version else {
            throw DecodingError.dataCorruptedError(
                forKey: .version,
                in: container,
                debugDescription: "MutationRequest version \(version) is newer than supported version \(Self.version)"
            )
        }
        self.baseURL = try container.decode(String.self, forKey: .baseURL)
        self.path = try container.decode(String.self, forKey: .path)
        self.pathEncoding = try Self.decodePathEncoding(from: container)
        self.method = try container.decode(HTTPMethod.self, forKey: .method)
        self.queryItems = try container.decodeIfPresent([CodableQueryItem].self, forKey: .queryItems)?
            .map(\.queryItem)
        self.headers = try container.decodeIfPresent([String: String].self, forKey: .headers)
        self.body = try container.decodeIfPresent(Data.self, forKey: .body)
        self.usesAuthorizationProvider =
            try container.decodeIfPresent(Bool.self, forKey: .usesAuthorizationProvider) ?? true
        self.operationName = try container.decodeIfPresent(String.self, forKey: .operationName)
        self.timeout = try container.decodeIfPresent(Double.self, forKey: .timeoutSeconds).map { .seconds($0) }
        self.isIdempotent = try container.decodeIfPresent(Bool.self, forKey: .isIdempotent) ?? method.isIdempotent
    }

    /// Encodes the request with the current schema ``version``.
    ///
    /// - Throws: Any error from encoding the fields.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.version, forKey: .version)
        try container.encode(baseURL, forKey: .baseURL)
        try container.encode(path, forKey: .path)
        try container.encode(pathEncoding.kind.rawValue, forKey: .pathEncoding)
        try container.encode(method, forKey: .method)
        try container.encodeIfPresent(queryItems?.map(CodableQueryItem.init), forKey: .queryItems)
        try container.encodeIfPresent(headers, forKey: .headers)
        try container.encodeIfPresent(body, forKey: .body)
        try container.encode(usesAuthorizationProvider, forKey: .usesAuthorizationProvider)
        try container.encodeIfPresent(operationName, forKey: .operationName)
        try container.encodeIfPresent(timeout?.timeInterval, forKey: .timeoutSeconds)
        try container.encode(isIdempotent, forKey: .isIdempotent)
    }

    /// Reads the persisted ``pathEncoding``, `.decoded` when absent (versions 1 to 3).
    private static func decodePathEncoding(
        from container: KeyedDecodingContainer<CodingKeys>
    ) throws -> PathEncoding {
        guard let name = try container.decodeIfPresent(String.self, forKey: .pathEncoding) else {
            return .decoded
        }
        guard let kind = PathEncoding.Kind(rawValue: name) else {
            throw DecodingError.dataCorruptedError(
                forKey: .pathEncoding,
                in: container,
                debugDescription: "Unknown MutationRequest path encoding \"\(name)\""
            )
        }
        return PathEncoding(kind)
    }
}
