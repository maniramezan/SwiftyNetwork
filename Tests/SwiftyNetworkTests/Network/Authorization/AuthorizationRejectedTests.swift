import Foundation
import TestCommons
import Testing

@testable @_spi(Testing) import SwiftyNetwork

@Suite("AuthorizationProvider.authorizationRejected", .serialized)
struct AuthorizationRejectedTests {
    private struct Endpoint: NetworkEndpoint {
        let testID: String
        var authorization: AuthorizationType = .none
        var usesProvider = true

        let baseURL = "https://api.test.com"
        var path: String { "/items" }
        var method: HTTPMethod { .get }
        var queryItems: [URLQueryItem]? { [URLQueryItem(name: "test-id", value: testID)] }
        var usesAuthorizationProvider: Bool { usesProvider }
    }

    /// Records, in order, every provider call the client makes.
    private actor OrderRecordingProvider: AuthorizationProvider {
        private(set) var events: [String] = []
        private var token = "old"

        func currentAuthorization() async -> AuthorizationType { .bearer(token: token) }

        func authorizationRejected(_ rejection: AuthorizationRejection) async {
            events.append("rejected \(rejection.response.statusCode)")
        }

        func shouldRefreshAuthorization(after response: HTTPResponse) async -> Bool {
            events.append("shouldRefresh")
            return true
        }

        func refreshAuthorization(rejecting rejected: AuthorizationType) async throws {
            events.append("refresh")
            token = "new"
        }
    }

    /// Cancels the task it runs in from the hook.
    private struct CancellingProvider: AuthorizationProvider {
        let refreshes = TestCounter()

        func currentAuthorization() async -> AuthorizationType { .bearer(token: "t") }

        func authorizationRejected(_ rejection: AuthorizationRejection) async {
            withUnsafeCurrentTask { $0?.cancel() }
        }

        func refreshAuthorization(rejecting rejected: AuthorizationType) async throws {
            await refreshes.increment()
        }
    }

    /// Sends one request of its own, through the client it is given, from the hook.
    private actor SigningOutProvider: AuthorizationProvider {
        private(set) var hookCalls = 0
        private var client: NetworkClient?
        private let signOutID: String

        init(signOutID: String) {
            self.signOutID = signOutID
        }

        func use(_ client: NetworkClient) {
            self.client = client
        }

        func currentAuthorization() async -> AuthorizationType { .bearer(token: "t") }

        func authorizationRejected(_ rejection: AuthorizationRejection) async {
            hookCalls += 1
            guard hookCalls == 1 else { return }
            _ = try? await client?.request(Endpoint(testID: signOutID))
        }

        func refreshAuthorization(rejecting rejected: AuthorizationType) async throws {}
    }

    /// Holds its first hook call open until the test releases it.
    private actor HoldingProvider: AuthorizationProvider {
        private(set) var hookCalls = 0
        let entered = AsyncGate()
        let release = AsyncGate()

        func currentAuthorization() async -> AuthorizationType { .bearer(token: "t") }

        func authorizationRejected(_ rejection: AuthorizationRejection) async {
            hookCalls += 1
            guard hookCalls == 1 else { return }
            entered.open()
            try? await release.wait()
        }

        func refreshAuthorization(rejecting rejected: AuthorizationType) async throws {}
    }

    /// Sends one request through another client from the hook.
    private actor RelayingProvider: AuthorizationProvider {
        private var otherClient: NetworkClient?
        private let otherID: String

        init(otherID: String) {
            self.otherID = otherID
        }

        func use(_ client: NetworkClient) {
            otherClient = client
        }

        func currentAuthorization() async -> AuthorizationType { .bearer(token: "t") }

        func authorizationRejected(_ rejection: AuthorizationRejection) async {
            _ = try? await otherClient?.request(Endpoint(testID: otherID))
        }

        func refreshAuthorization(rejecting rejected: AuthorizationType) async throws {}
    }

    /// Implements only the required members, so it gets the default hook.
    private struct MinimalProvider: AuthorizationProvider {
        func currentAuthorization() async -> AuthorizationType { .bearer(token: "t") }
        func refreshAuthorization(rejecting rejected: AuthorizationType) async throws {}
    }

    private actor TestCounter {
        private(set) var value = 0
        func increment() { value += 1 }
    }

    private func makeClient(
        stub: TestHTTPStub,
        provider: any AuthorizationProvider,
        maxAuthRefreshAttempts: Int = 1,
        instrumentation: (any NetworkInstrumentation)? = nil
    ) -> NetworkClient {
        NetworkClient(
            configuration: NetworkClientConfiguration(
                session: stub.session,
                authorizationProvider: provider,
                maxAuthRefreshAttempts: maxAuthRefreshAttempts,
                authRefreshDelay: .zero,
                instrumentation: instrumentation
            )
        )
    }

    private static let problem = Data(#"{"code":"account_disabled"}"#.utf8)

    @Test("The rejected credential, status and body reach the provider")
    func deliversCredentialAndResponse() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(401, data: Self.problem), .status(204)], for: id)
        let provider = TestAuthorizationProvider(
            current: .bearer(token: "old"),
            refreshResult: true,
            refreshedAuthorization: .bearer(token: "new")
        )

        try await makeClient(stub: stub, provider: provider).request(Endpoint(testID: id))

        let rejections = await provider.authorizationRejections
        #expect(rejections.map(\.authorization) == [.bearer(token: "old")])
        #expect(rejections.first?.response.statusCode == 401)
        #expect(rejections.first?.response.body == Self.problem)
    }

    @Test("The provider hears of the rejection before the client decides or refreshes")
    func notifiesBeforeRefreshing() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(401), .status(204)], for: id)
        let provider = OrderRecordingProvider()

        try await makeClient(stub: stub, provider: provider).request(Endpoint(testID: id))

        #expect(await provider.events == ["rejected 401", "shouldRefresh", "refresh"])
    }

    @Test("The last rejection, after which the client refreshes no more, reaches the provider")
    func notifiesTheFinalRejection() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(401), .status(401, data: Self.problem)], for: id)
        let provider = TestAuthorizationProvider(
            current: .bearer(token: "old"),
            refreshResult: true,
            refreshedAuthorization: .bearer(token: "new")
        )

        await #expect {
            try await makeClient(stub: stub, provider: provider).request(Endpoint(testID: id))
        } throws: { error in
            (error as? NetworkError)?.classification == .unauthorized
        }

        let rejections = await provider.authorizationRejections
        #expect(rejections.map(\.authorization) == [.bearer(token: "old"), .bearer(token: "new")])
        #expect(rejections.last?.response.body == Self.problem)
        #expect(await provider.refreshCallCount == 1)
    }

    @Test("With refreshing turned off, the rejection still reaches the provider")
    func notifiesWithoutRefreshAttempts() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(401)], for: id)
        let provider = TestAuthorizationProvider(current: .bearer(token: "t"), refreshResult: true)
        let client = makeClient(stub: stub, provider: provider, maxAuthRefreshAttempts: 0)

        await #expect(throws: NetworkError.self) {
            try await client.request(Endpoint(testID: id))
        }

        #expect(await provider.authorizationRejections.count == 1)
        #expect(await provider.refreshCallCount == 0)
    }

    @Test("A 403 reaches the provider even when it isn't refreshed")
    func notifiesForbiddenWithoutRefreshing() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(403, data: Self.problem)], for: id)
        let provider = TestAuthorizationProvider(current: .bearer(token: "t"), refreshResult: true)

        await #expect(throws: NetworkError.self) {
            try await makeClient(stub: stub, provider: provider).request(Endpoint(testID: id))
        }

        let rejections = await provider.authorizationRejections
        #expect(rejections.map(\.response.statusCode) == [403])
        #expect(await provider.refreshCallCount == 0)
    }

    @Test("A request that carries its own authorization is never reported to the provider")
    func skipsEndpointOwnAuthorization() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(401)], for: id)
        let provider = TestAuthorizationProvider(current: .bearer(token: "t"), refreshResult: true)
        let endpoint = Endpoint(testID: id, authorization: .apiKey(key: "k"), usesProvider: false)

        await #expect(throws: NetworkError.self) {
            try await makeClient(stub: stub, provider: provider).request(endpoint)
        }

        #expect(await provider.authorizationRejections.isEmpty)
    }

    @Test("A request cancelled while the provider handles the rejection is not refreshed")
    func cancellationSkipsTheRefresh() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(401), .status(204)], for: id)
        let provider = CancellingProvider()

        await #expect(throws: CancellationError.self) {
            try await makeClient(stub: stub, provider: provider).request(Endpoint(testID: id))
        }

        #expect(await provider.refreshes.value == 0)
    }

    @Test("A request cancelled while the provider handles the rejection is reported as failed")
    func cancellationClosesTheAttempt() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(401), .status(204)], for: id)
        let recorder = NetworkInstrumentationRecorder()
        let client = makeClient(stub: stub, provider: CancellingProvider(), instrumentation: recorder)

        await #expect(throws: CancellationError.self) {
            try await client.request(Endpoint(testID: id))
        }

        #expect(await recorder.failed.count == 1)
        #expect(await recorder.completed.isEmpty)
    }

    @Test("A request cancelled after its last refresh still fails with the server's status")
    func cancellationAfterTheLastRefreshKeepsTheStatusError() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(401)], for: id)
        let client = makeClient(stub: stub, provider: CancellingProvider(), maxAuthRefreshAttempts: 0)

        await #expect {
            try await client.request(Endpoint(testID: id))
        } throws: { error in
            (error as? NetworkError)?.classification == .unauthorized
        }
    }

    @Test("A 403 the provider opts to refresh is reported before the refresh")
    func notifiesForbiddenBeforeAnOptedInRefresh() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(403), .status(204)], for: id)
        let provider = OrderRecordingProvider()

        try await makeClient(stub: stub, provider: provider).request(Endpoint(testID: id))

        #expect(await provider.events == ["rejected 403", "shouldRefresh", "refresh"])
    }

    @Test("A request the provider sent with no credential is not reported")
    func skipsRequestsWithoutACredential() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(401), .status(204)], for: id)
        let provider = TestAuthorizationProvider(current: .none, refreshResult: true)

        try await makeClient(stub: stub, provider: provider).request(Endpoint(testID: id))

        #expect(await provider.authorizationRejections.isEmpty)
        #expect(await provider.refreshCallCount == 1)
    }

    @Test("A rejected request the hook awaits with the same credential does not call it again")
    func requestsFromTheHookDoNotReenterIt() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        let signOutID = UUID().uuidString
        stub.setResponses([.status(401), .status(204)], for: id)
        stub.setResponses([.status(401), .status(204)], for: signOutID)
        let provider = SigningOutProvider(signOutID: signOutID)
        let client = makeClient(stub: stub, provider: provider)
        await provider.use(client)

        try await client.request(Endpoint(testID: id))

        #expect(await provider.hookCalls == 1)
        #expect(stub.requests.count == 4)
    }

    @Test("A rejection of the same credential after the hook returned is reported again")
    func reportsAgainAfterTheHookReturns() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(401), .status(401)], for: id)
        let provider = TestAuthorizationProvider(current: .bearer(token: "t"), refreshResult: true)
        let client = makeClient(stub: stub, provider: provider, maxAuthRefreshAttempts: 0)

        for _ in 0..<2 {
            await #expect(throws: NetworkError.self) {
                try await client.request(Endpoint(testID: id))
            }
        }

        #expect(await provider.authorizationRejections.count == 2)
    }

    @Test("A concurrent rejection of a credential whose hook is running is not reported again")
    func skipsAConcurrentRejectionOfTheSameCredential() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(401), .status(401)], for: id)
        let provider = HoldingProvider()
        let client = makeClient(stub: stub, provider: provider, maxAuthRefreshAttempts: 0)

        let first = Task { try await client.request(Endpoint(testID: id)) }
        try await provider.entered.wait()
        await #expect(throws: NetworkError.self) {
            try await client.request(Endpoint(testID: id))
        }
        provider.release.open()
        await #expect(throws: NetworkError.self) {
            try await first.value
        }

        #expect(await provider.hookCalls == 1)
    }

    @Test("A hook's request through another client is reported to that client's provider")
    func otherClientsStillReport() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        let otherID = UUID().uuidString
        stub.setResponses([.status(401)], for: id)
        stub.setResponses([.status(401)], for: otherID)
        let provider = RelayingProvider(otherID: otherID)
        let otherProvider = TestAuthorizationProvider(current: .bearer(token: "t"), refreshResult: true)
        await provider.use(makeClient(stub: stub, provider: otherProvider, maxAuthRefreshAttempts: 0))

        await #expect(throws: NetworkError.self) {
            try await makeClient(stub: stub, provider: provider, maxAuthRefreshAttempts: 0)
                .request(Endpoint(testID: id))
        }

        #expect(await otherProvider.authorizationRejections.count == 1)
    }

    @Test("A provider that doesn't implement the hook refreshes as before")
    func defaultHookDoesNothing() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(401), .status(204)], for: id)

        try await makeClient(stub: stub, provider: MinimalProvider()).request(Endpoint(testID: id))
    }

    @Test("A raw request reports the body its errorBody closure reads")
    func rawRequestReportsErrorBody() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(401, data: Self.problem), .status(204)], for: id)
        let provider = TestAuthorizationProvider(
            current: .bearer(token: "old"),
            refreshResult: true,
            refreshedAuthorization: .bearer(token: "new")
        )
        let request = URLRequest(url: URL(string: "https://api.test.com/stream?test-id=\(id)")!)

        let readsBody: @Sendable (Data) async -> Data = { $0 }
        let transport:
            @Sendable (URLRequest, URLSession, (any URLSessionTaskDelegate)?) async throws -> (
                Data, URLResponse
            ) = { request, session, delegate in
                try await session.data(for: request, delegate: delegate)
            }
        _ = try await makeClient(stub: stub, provider: provider).sendAuthorized(
            request,
            errorBody: readsBody,
            transport: transport
        )

        let rejections = await provider.authorizationRejections
        #expect(rejections.map(\.authorization) == [.bearer(token: "old")])
        #expect(rejections.first?.response.body == Self.problem)
    }

    @Test("A raw request reports its last rejection before it throws")
    func rawRequestReportsTheFinalRejection() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(401, data: Self.problem)], for: id)
        let provider = TestAuthorizationProvider(current: .bearer(token: "t"), refreshResult: true)
        let client = makeClient(stub: stub, provider: provider, maxAuthRefreshAttempts: 0)
        let request = URLRequest(url: URL(string: "https://api.test.com/stream?test-id=\(id)")!)

        let readsBody: @Sendable (Data) async -> Data = { $0 }
        let transport:
            @Sendable (URLRequest, URLSession, (any URLSessionTaskDelegate)?) async throws -> (
                Data, URLResponse
            ) = { request, session, delegate in
                try await session.data(for: request, delegate: delegate)
            }
        await #expect(throws: NetworkError.self) {
            _ = try await client.sendAuthorized(request, errorBody: readsBody, transport: transport)
        }

        let rejections = await provider.authorizationRejections
        #expect(rejections.map(\.response.body) == [Self.problem])
        #expect(await provider.refreshCallCount == 0)
    }

    @Test("A rejection's description leaves out the credential and the body")
    func descriptionIsRedacted() {
        let rejection = AuthorizationRejection(
            authorization: .bearer(token: "secret-token"),
            response: HTTPResponse(statusCode: 401, body: Self.problem)
        )

        #expect(!rejection.description.contains("secret-token"))
        #expect(!rejection.description.contains("account_disabled"))
        #expect(rejection.debugDescription == rejection.description)
    }
}
