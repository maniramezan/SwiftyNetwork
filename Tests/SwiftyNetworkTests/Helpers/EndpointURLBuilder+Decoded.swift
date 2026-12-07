import Foundation

@testable import SwiftyNetwork

extension EndpointURLBuilder {
    /// Builds a URL for a plain-text path, as every endpoint did before ``PathEncoding`` existed.
    ///
    /// Production callers must pass the endpoint's encoding, so only tests get this shorthand.
    static func url(baseURL: String, path: String, queryItems: [URLQueryItem]?) throws -> URL {
        try url(baseURL: baseURL, path: path, pathEncoding: .decoded, queryItems: queryItems)
    }
}
