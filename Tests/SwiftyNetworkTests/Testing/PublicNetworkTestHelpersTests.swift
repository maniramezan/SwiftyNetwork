import Foundation
@_spi(Testing) import SwiftyNetwork
import TestCommons
import Testing

@Suite("Public network test helpers integration", .serialized)
struct PublicNetworkTestHelpersTests {
    @Test("Concurrent 401s share one TestAuthorizationProvider refresh")
    func concurrentUnauthorizedResponsesShareRefresh() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let ids = (0..<5).map { _ in UUID().uuidString }
        for id in ids { stub.setResponses([.status(401), .status(204)], for: id) }
        let refreshStarted = AsyncGate()
        let finishRefresh = AsyncGate()
        let provider = TestAuthorizationProvider(
            current: .bearer(token: "original"),
            refreshResult: true,
            refreshedAuthorization: .bearer(token: "refreshed"),
            refreshOperation: {
                refreshStarted.open()
                try await finishRefresh.wait()
            }
        )
        let client = NetworkClient(
            configuration: NetworkClientConfiguration(
                session: stub.session,
                authorizationProvider: provider,
                authRefreshDelay: .zero
            )
        )
        let requests = ids.map { id in
            Task { try await client.request(makeEndpointWithTestId(id)) }
        }

        try await refreshStarted.wait()
        // Every other request must have joined the refresh before it finishes; one that arrives
        // later finds no refresh running and starts a second one.
        _ = try await waitUntil(
            timeout: testTimeout,
            operation: { await provider.joinedRefreshCount },
            matching: { $0 == ids.count - 1 }
        )
        finishRefresh.open()

        for request in requests { try await request.value }
        #expect(await provider.refreshCallCount == 1)
        #expect(await provider.rejectedAuthorizations == Array(repeating: .bearer(token: "original"), count: ids.count))
        for id in ids {
            #expect(stub.getLastRequestHeaders(for: id)?["Authorization"] == "Bearer refreshed")
        }
    }

    @Test("TestAuthorizationProvider refreshes even when the rejected value differs from its current one")
    func refreshesRejectionThatDiffersFromCurrent() async throws {
        let provider = TestAuthorizationProvider(
            current: .bearer(token: "current"),
            refreshResult: true,
            refreshedAuthorization: .bearer(token: "refreshed")
        )

        try await provider.refreshAuthorization(rejecting: .bearer(token: "older"))

        #expect(await provider.refreshCallCount == 1)
        #expect(await provider.currentAuthorization() == .bearer(token: "refreshed"))
    }

    @Test("Repeated 401 responses exhaust the refresh budget and close the retried attempt")
    func repeatedUnauthorizedResponses() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(401), .status(401)], for: id)
        let provider = TestAuthorizationProvider(
            current: .bearer(token: "original"), refreshResult: true,
            refreshedAuthorization: .bearer(token: "refreshed")
        )
        let recorder = NetworkInstrumentationRecorder()
        let client = NetworkClient(
            configuration: NetworkClientConfiguration(
                session: stub.session, authorizationProvider: provider,
                maxAuthRefreshAttempts: 1, authRefreshDelay: .zero, instrumentation: recorder
            ))

        await #expect {
            try await client.request(makeEndpointWithTestId(id), responseType: TestUser.self)
        } throws: { error in
            (error as? NetworkError)?.classification == .unauthorized
        }

        #expect(await provider.refreshCallCount == 1)
        #expect(await provider.rejectedAuthorizations == [.bearer(token: "original")])
        #expect(stub.getLastRequestHeaders(for: id)?["Authorization"] == "Bearer refreshed")
        let started = await recorder.started
        let retried = await recorder.retried
        let failed = await recorder.failed
        #expect(started.map(\.attempt) == [1, 2])
        #expect(retried.map(\.attempt) == [2])
        #expect(failed.map(\.attempt) == [2])
        #expect(failed.first?.error.classification == .unauthorized)
        #expect(await recorder.completed.isEmpty)
        let startedIDs = Set(started.map(\.requestID))
        let retriedIDs = Set(retried.map(\.requestID))
        let failedIDs = Set(failed.map(\.requestID))
        #expect(startedIDs.count == 1)
        #expect(retriedIDs == startedIDs)
        #expect(failedIDs == startedIDs)
    }

    @Test("A failed refresh retains the rejected credential and never starts another attempt")
    func failedRefreshKeepsOriginalAuthorization() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(401)], for: id)
        let provider = TestAuthorizationProvider(
            current: .bearer(token: "original"), refreshResult: false,
            refreshedAuthorization: .bearer(token: "must-not-be-used")
        )
        let recorder = NetworkInstrumentationRecorder()
        let client = NetworkClient(
            configuration: NetworkClientConfiguration(
                session: stub.session, authorizationProvider: provider,
                authRefreshDelay: .zero, instrumentation: recorder
            ))

        await #expect {
            try await client.request(makeEndpointWithTestId(id), responseType: TestUser.self)
        } throws: { error in
            (error as? NetworkError)?.classification == .authorizationRefreshFailed
        }

        #expect(await provider.currentAuthorization() == .bearer(token: "original"))
        #expect(await provider.refreshCallCount == 1)
        #expect(await provider.rejectedAuthorizations == [.bearer(token: "original")])
        let started = try #require(await recorder.started.first)
        let failure = try #require(await recorder.failed.first)
        #expect(await recorder.started.count == 1)
        #expect(await recorder.failed.count == 1)
        #expect(failure.requestID == started.requestID)
        #expect(failure.attempt == 1)
        #expect(failure.error.classification == .authorizationRefreshFailed)
        #expect(await recorder.retried.isEmpty)
        #expect(await recorder.completed.isEmpty)
    }

    @Test("Malformed JSON after a refresh records decoding failure rather than completion")
    func decodingFailureAfterRefresh() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let id = UUID().uuidString
        stub.setResponses([.status(401), .success(Data("not-json".utf8))], for: id)
        let provider = TestAuthorizationProvider(
            current: .bearer(token: "original"), refreshResult: true,
            refreshedAuthorization: .bearer(token: "refreshed")
        )
        let recorder = NetworkInstrumentationRecorder()
        let client = NetworkClient(
            configuration: NetworkClientConfiguration(
                session: stub.session, authorizationProvider: provider,
                authRefreshDelay: .zero, instrumentation: recorder
            ))

        await #expect {
            try await client.request(makeEndpointWithTestId(id), responseType: TestUser.self)
        } throws: { error in
            (error as? NetworkError)?.classification == .decodingFailed
        }

        let started = await recorder.started
        let retry = try #require(await recorder.retried.first)
        let failure = try #require(await recorder.failed.first)
        #expect(started.map(\.attempt) == [1, 2])
        #expect(await recorder.failed.count == 1)
        #expect(await recorder.retried.count == 1)
        #expect(failure.attempt == 2)
        #expect(failure.error.classification == .decodingFailed)
        #expect(started.allSatisfy { $0.requestID == failure.requestID })
        #expect(retry.requestID == failure.requestID)
        #expect(await recorder.completed.isEmpty)
    }

    @Test("One public recorder correlates concurrent successful and failed requests independently")
    func concurrentMixedOutcomes() async throws {
        let stub = try TestHTTPStub()
        defer { stub.invalidate() }
        let successID = UUID().uuidString
        let failureID = UUID().uuidString
        let user = TestUser(id: "1", name: "Ada", email: "ada@example.com")
        stub.setResponses([.success(try JSONEncoder().encode(user))], for: successID)
        stub.setResponses([.status(500)], for: failureID)
        let recorder = NetworkInstrumentationRecorder()
        let client = NetworkClient(
            configuration: NetworkClientConfiguration(
                session: stub.session, instrumentation: recorder
            ))

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                let response = try await client.request(
                    makeEndpointWithTestId(successID), responseType: TestUser.self
                )
                #expect(response == user)
            }
            group.addTask {
                await #expect {
                    try await client.request(makeEndpointWithTestId(failureID), responseType: TestUser.self)
                } throws: { error in
                    (error as? NetworkError)?.classification == .serverError(statusCode: 500)
                }
            }
            try await group.waitForAll()
        }

        let started = await recorder.started
        let completed = await recorder.completed
        let failed = await recorder.failed
        #expect(started.count == 2)
        #expect(Set(started.map(\.requestID)).count == 2)
        #expect(completed.count == 1)
        #expect(failed.count == 1)
        let startedIDs = Set(started.map(\.requestID))
        let completedIDs = Set(completed.map(\.requestID))
        let failedIDs = Set(failed.map(\.requestID))
        #expect(startedIDs == completedIDs.union(failedIDs))
        let completion = try #require(completed.first)
        let failure = try #require(failed.first)
        #expect(completion.requestID != failure.requestID)
        #expect(completion.statusCode == 200)
        #expect(failure.error.classification == .serverError(statusCode: 500))
        #expect(started.first { $0.requestID == completion.requestID }?.url == completion.url)
        #expect(started.first { $0.requestID == failure.requestID }?.url == failure.url)
        #expect(completion.url.query?.contains(successID) == true)
        #expect(failure.url.query?.contains(failureID) == true)
        #expect(await recorder.retried.isEmpty)
    }

    @Test("NetworkRetryPolicy.immediate creates a zero-delay policy for tests")
    func immediateNetworkRetryPolicy() {
        let policy = NetworkRetryPolicy.immediate(maxRetries: 4)
        #expect(policy.maxRetries == 4)
        #expect(policy.backoff == .immediate)
        #expect(policy.delay(forRetry: 1) == .zero)
        #expect(policy.delay(forRetry: 2, after: .tooManyRequests(.status(429, retryAfter: 30))) == .zero)
    }

    @Test("RecordedRequest conforms to NetworkEndpoint and builds URLRequest")
    func recordedRequestConformsToNetworkEndpoint() throws {
        let endpoint = makeEndpointWithTestId("endpoint-test-id")
        let recorded = RecordedRequest(endpoint)
        #expect(recorded.baseURL == endpoint.baseURL)
        #expect(recorded.path == endpoint.path)
        #expect(recorded.method == endpoint.method)
        #expect(recorded.queryItems == endpoint.queryItems)

        let urlRequest = try recorded.makeURLRequest()
        #expect(urlRequest.url?.absoluteString.contains("endpoint-test-id") == true)
        #expect(urlRequest.httpMethod == "GET")
    }

    @Test("RecordedRequest keeps a percent-encoded path and replays it as is")
    func recordedRequestKeepsPathEncoding() async throws {
        struct ItemEndpoint: NetworkEndpoint {
            let baseURL = "https://api.example.test"
            let path = "/v1/items/a%2Fb"
            var pathEncoding: PathEncoding { .percentEncoded }
            let method: HTTPMethod = .get
        }
        let client = MockAPIClient()
        await client.stub(.get, "/v1/items/a%2Fb", with: .empty)

        try await client.request(ItemEndpoint())
        let recorded = try #require(await client.recordedRequests.first)

        #expect(recorded.path == "/v1/items/a%2Fb")
        #expect(recorded.pathEncoding == .percentEncoded)
        #expect(try recorded.makeURLRequest().url?.absoluteString == "https://api.example.test/v1/items/a%2Fb")
    }
}
