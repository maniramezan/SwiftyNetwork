import Foundation

/// A server's rejection of authorization that an ``AuthorizationProvider`` supplied, passed to
/// ``AuthorizationProvider/authorizationRejected(_:)``.
///
/// It pairs the exact credential the request carried with the `401` or `403` response that
/// rejected it, so a provider can act on the server's verdict about that credential. For example,
/// a provider can end its session when the server rejects, with a code in the response body, a
/// credential the provider refreshed moments earlier.
///
/// ``description`` is redacted, like ``HTTPResponse``'s, so logging a rejection never writes the
/// credential or the response body.
public struct AuthorizationRejection: Sendable, Equatable {
    /// The authorization the rejected request carried.
    public let authorization: AuthorizationType

    /// The `401` or `403` response that rejected it, including its headers and body.
    public let response: HTTPResponse

    /// Creates a rejection.
    /// - Parameters:
    ///   - authorization: The authorization the rejected request carried.
    ///   - response: The `401` or `403` response that rejected it.
    public init(authorization: AuthorizationType, response: HTTPResponse) {
        self.authorization = authorization
        self.response = response
    }
}

extension AuthorizationRejection: CustomStringConvertible, CustomDebugStringConvertible {
    /// A redacted summary: the response's ``HTTPResponse/description``, without the credential.
    public var description: String {
        "AuthorizationRejection(response: \(response.description))"
    }

    /// The same redacted summary as ``description``.
    public var debugDescription: String { description }
}
