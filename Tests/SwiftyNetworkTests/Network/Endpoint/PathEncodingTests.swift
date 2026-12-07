import Foundation
import Testing

@testable import SwiftyNetwork

@Suite("Endpoint path encoding")
struct PathEncodingTests {
    private static let base = "https://api.example.test"

    private struct ItemEndpoint: NetworkEndpoint {
        var baseURL = PathEncodingTests.base
        var path = "/v1/items/a%2Fb%20c/"
        var pathEncoding: PathEncoding = .percentEncoded
        var method: HTTPMethod = .get
        var queryItems: [URLQueryItem]?
        var headers: [String: String]?
    }

    private func url(
        _ path: String,
        encoding: PathEncoding,
        baseURL: String = PathEncodingTests.base,
        queryItems: [URLQueryItem]? = nil
    ) throws -> String {
        try EndpointURLBuilder.url(baseURL: baseURL, path: path, pathEncoding: encoding, queryItems: queryItems)
            .absoluteString
    }

    // MARK: - Decoded paths keep their 2.1 behavior

    @Test("A decoded path is percent-encoded once and keeps its trailing slash")
    func decodedPathIsEncodedOnce() throws {
        #expect(
            try url("/v1/items/a b/é/50%/", encoding: .decoded)
                == "https://api.example.test/v1/items/a%20b/%C3%A9/50%25/")
        #expect(try url("/v1/items/a%2Fb", encoding: .decoded) == "https://api.example.test/v1/items/a%252Fb")
        #expect(try url("/search?q=x#top", encoding: .decoded) == "https://api.example.test/search%3Fq=x%23top")
    }

    @Test("A decoded path keeps a colon in its first segment unescaped")
    func decodedPathKeepsColon() throws {
        #expect(try url("a:b/c", encoding: .decoded) == "https://api.example.test/a:b/c")
    }

    @Test("Endpoints default to a decoded path")
    func defaultIsDecoded() throws {
        struct E: NetworkEndpoint {
            let baseURL = "https://api.example.test"
            let path = "/v1/items/a%2Fb"
            let method: HTTPMethod = .get
        }

        #expect(E().pathEncoding == .decoded)
        #expect(try E().makeURLRequest().url?.absoluteString == "https://api.example.test/v1/items/a%252Fb")
    }

    // MARK: - Percent-encoded paths

    @Test("A percent-encoded path is sent byte for byte")
    func percentEncodedPathIsSentAsIs() throws {
        #expect(
            try url("/v1/items/a%2Fb%20c/", encoding: .percentEncoded)
                == "https://api.example.test/v1/items/a%2Fb%20c/")
        #expect(
            try url("/v1/items/a%2Fb%20c/", encoding: .percentEncoded, queryItems: [.init(name: "page", value: "2")])
                == "https://api.example.test/v1/items/a%2Fb%20c/?page=2")
        #expect(try url("/a%2fb/%E9", encoding: .percentEncoded) == "https://api.example.test/a%2fb/%E9")
    }

    @Test("A percent-encoded path joins the base path with one slash")
    func percentEncodedPathJoinsBasePath() throws {
        #expect(
            try url("v1/items/a%2Fb", encoding: .percentEncoded, baseURL: "https://api.example.test/api/")
                == "https://api.example.test/api/v1/items/a%2Fb")
        #expect(
            try url("///v1/items", encoding: .percentEncoded, baseURL: "https://api.example.test/api///")
                == "https://api.example.test/api/v1/items")
    }

    @Test(
        "An invalid percent-encoded path throws invalidURL instead of trapping",
        arguments: [
            "/a%zz", "/a%2", "/a%", "/a%G0", "/a?b", "/a#b", "/a b", "/é", "/a[b]", "/a\\b", "/a\u{0}b",
            "/a\u{7F}b",
        ]
    )
    func invalidPercentEncodedPathThrows(path: String) {
        let error = #expect(throws: NetworkError.self) {
            try url(path, encoding: .percentEncoded)
        }
        guard case .invalidURL(let reported)? = error else {
            Issue.record("Expected NetworkError.invalidURL, got \(String(describing: error))")
            return
        }
        #expect(reported == Self.base + path)
    }

    @Test("Every character and escape the validator accepts reaches the URL unchanged")
    func everyAcceptedByteRoundTrips() throws {
        let allowed = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~!$&'()*+,;=:@"
        let upper = (0...255).map { String(format: "%%%02X", $0) }.joined()
        let lower = (0...255).map { String(format: "%%%02x", $0) }.joined()
        let path = "/\(allowed)/\(upper)/\(lower)/"

        #expect(try url(path, encoding: .percentEncoded) == Self.base + path)
    }

    @Test("A percent-encoded path keeps a base path's escapes and collapses a slash-only path")
    func percentEncodedPathWithEscapedBase() throws {
        #expect(
            try url("c%2Fd", encoding: .percentEncoded, baseURL: "https://api.example.test/files/a%2Fb/")
                == "https://api.example.test/files/a%2Fb/c%2Fd")
        #expect(
            try url("///", encoding: .percentEncoded, baseURL: "https://api.example.test/api///")
                == "https://api.example.test/api/")
    }

    @Test("A plus sign in a decoded path stays bare")
    func decodedPathKeepsPlus() throws {
        #expect(try url("/v1/items/a+b", encoding: .decoded) == "https://api.example.test/v1/items/a+b")
    }

    @Test("makeURLRequest sends a percent-encoded path as is")
    func makeURLRequestUsesEncoding() throws {
        let request = try ItemEndpoint().makeURLRequest()

        #expect(request.url?.absoluteString == "https://api.example.test/v1/items/a%2Fb%20c/")
    }

    // MARK: - Base URL paths are kept as given

    @Test("A complete URL keeps its path escapes and query exactly")
    func completeURLIsUnchanged() throws {
        let presigned = "https://api.example.test/files/a%2Fb%2Bc?sig=x%2By"

        #expect(try url("", encoding: .decoded, baseURL: presigned) == presigned)
        #expect(try url("", encoding: .percentEncoded, baseURL: presigned) == presigned)
    }

    @Test("A base path whose escapes aren't UTF-8 is kept, not dropped")
    func nonUTF8BasePathIsKept() throws {
        let base = "https://api.example.test/files/%E9"

        #expect(try url("", encoding: .decoded, baseURL: base) == base)
        #expect(try url("/x", encoding: .decoded, baseURL: base) == base + "/x")
    }

    @Test("A base path's reserved escapes survive appending a path")
    func basePathEscapesSurviveJoin() throws {
        #expect(
            try url("/x y", encoding: .decoded, baseURL: "https://api.example.test/files/a%2Fb%2Bc/")
                == "https://api.example.test/files/a%2Fb%2Bc/x%20y")
    }

    @Test("A complete URL keeps its trailing slash")
    func completeURLKeepsTrailingSlash() throws {
        let base = "https://api.example.test/v1/items/?page=2"

        #expect(try url("", encoding: .decoded, baseURL: base) == base)
    }

    // MARK: - Segment helper

    @Test("percentEncodedSegment escapes everything but unreserved characters")
    func segmentHelperEscapes() {
        #expect(PathEncoding.percentEncodedSegment("a/b c%é") == "a%2Fb%20c%25%C3%A9")
        #expect(PathEncoding.percentEncodedSegment("?#+;=:@[]") == "%3F%23%2B%3B%3D%3A%40%5B%5D")
        #expect(PathEncoding.percentEncodedSegment("AZaz09-._~") == "AZaz09-._~")
        #expect(PathEncoding.percentEncodedSegment("") == "")
    }

    @Test("A path built from encoded segments is valid and round-trips")
    func segmentHelperBuildsValidPath() throws {
        let id = "a/b c%é?#"
        let path = "/v1/items/" + PathEncoding.percentEncodedSegment(id)
        let sent = try #require(URL(string: try url(path, encoding: .percentEncoded)))

        let segments = try #require(URLComponents(url: sent, resolvingAgainstBaseURL: false))
            .percentEncodedPath.split(separator: "/")
        #expect(segments.count == 3)
        #expect(segments.last.flatMap { String($0).removingPercentEncoding } == id)
    }

    // MARK: - The URL NetworkClient sends

    private func makeClient(_ stub: TestHTTPStub) -> NetworkClient {
        NetworkClient(configuration: NetworkClientConfiguration(session: stub.session, authRefreshDelay: .zero))
    }

    private func sentURLs(_ stub: TestHTTPStub) -> [String] {
        stub.requests.compactMap { $0.url?.absoluteString }
    }

    private func expectedURL(testID: String) -> String {
        "https://api.example.test/v1/items/a%2Fb%20c/?test-id=\(testID)"
    }

    @Test("NetworkClient sends a percent-encoded path as is")
    func clientSendsEncodedPath() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        stub.setResponses([.success(Data())], for: "encoded-plain")
        let endpoint = ItemEndpoint(queryItems: [URLQueryItem(name: "test-id", value: "encoded-plain")])

        try await makeClient(stub).request(endpoint)

        #expect(sentURLs(stub) == [expectedURL(testID: "encoded-plain")])
    }

    @Test("NetworkClient keeps a percent-encoded path when it encodes a body")
    func clientSendsEncodedPathWithBody() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        stub.setResponses([.success(Data())], for: "encoded-body")
        let endpoint = ItemEndpoint(
            method: .put, queryItems: [URLQueryItem(name: "test-id", value: "encoded-body")])

        try await makeClient(stub).request(endpoint, body: ["name": "Item"])

        #expect(sentURLs(stub) == [expectedURL(testID: "encoded-body")])
        #expect(stub.requests.first?.httpBody != nil)
    }

    @Test("A repository revalidation keeps a percent-encoded path")
    func repositoryRevalidationSendsEncodedPath() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let user = TestUser(id: "a/b c", name: "Ada", email: "ada@example.com")
        stub.setResponses(
            [.status(200, data: try JSONEncoder().encode(user), headers: ["ETag": "\"v1\""]), .status(304)],
            for: "encoded-revalidate"
        )
        let repository = GenericRepository(
            client: makeClient(stub), cache: InMemoryCache<TestUser>(), validators: InMemoryCache<String>())
        let endpoint = ItemEndpoint(queryItems: [URLQueryItem(name: "test-id", value: "encoded-revalidate")])

        _ = try await repository.fetchResult(using: endpoint, cacheKey: "item", policy: .reloadElseReturnCache)
        let second = try await repository.fetchResult(
            using: endpoint, cacheKey: "item", policy: .reloadElseReturnCache)

        #expect(second.value == user)
        #expect(stub.requests.last?.value(forHTTPHeaderField: "If-None-Match") == "\"v1\"")
        #expect(sentURLs(stub) == Array(repeating: expectedURL(testID: "encoded-revalidate"), count: 2))
    }

    @Test("A persisted MutationRequest keeps a percent-encoded path")
    func mutationRequestRoundTripSendsEncodedPath() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        stub.setResponses([.success(Data())], for: "encoded-mutation")
        let endpoint = ItemEndpoint(
            method: .post, queryItems: [URLQueryItem(name: "test-id", value: "encoded-mutation")])

        let persisted = try JSONEncoder().encode(MutationRequest(endpoint: endpoint))
        let restored = try JSONDecoder().decode(MutationRequest.self, from: persisted)
        try await makeClient(stub).request(restored)

        #expect(restored.pathEncoding == .percentEncoded)
        #expect(sentURLs(stub) == [expectedURL(testID: "encoded-mutation")])
    }

    @Test("A MutationRequest with an encodable body keeps a percent-encoded path")
    func mutationRequestWithBodySendsEncodedPath() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        stub.setResponses([.success(Data())], for: "encoded-mutation-body")
        let endpoint = ItemEndpoint(
            method: .put, queryItems: [URLQueryItem(name: "test-id", value: "encoded-mutation-body")])

        let request = try MutationRequest(endpoint: endpoint, encodableBody: ["name": "Item"])
        try await makeClient(stub).request(request)

        #expect(request.pathEncoding == .percentEncoded)
        #expect(sentURLs(stub) == [expectedURL(testID: "encoded-mutation-body")])
    }

    @Test("NetworkClient rejects an invalid percent-encoded path without sending it")
    func clientRejectsInvalidEncodedPath() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let endpoint = ItemEndpoint(path: "/v1/items/a%zz")

        await #expect(throws: NetworkError.self) {
            try await makeClient(stub).request(endpoint)
        }
        #expect(stub.requests.isEmpty)
    }

    // MARK: - Query items

    @Test("A plus sign in a query item is sent as %2B")
    func queryItemPlusIsEscaped() throws {
        let sent = try url(
            "/v1/items", encoding: .decoded,
            queryItems: [URLQueryItem(name: "tz", value: "+01:00"), URLQueryItem(name: "a+b", value: "c d")])

        #expect(sent == "https://api.example.test/v1/items?tz=%2B01:00&a%2Bb=c%20d")
        let decoded = try #require(URLComponents(string: sent)?.queryItems)
        #expect(decoded == [URLQueryItem(name: "tz", value: "+01:00"), URLQueryItem(name: "a+b", value: "c d")])
    }

    @Test("A plus sign in the base URL's query is kept as written")
    func baseQueryPlusIsKept() throws {
        let sent = try url(
            "", encoding: .decoded, baseURL: "https://api.example.test/search?q=a+b",
            queryItems: [URLQueryItem(name: "tz", value: "+01:00")])

        #expect(sent == "https://api.example.test/search?q=a+b&tz=%2B01:00")
    }
}
