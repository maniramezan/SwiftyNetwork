import Foundation
import SwiftyNetwork

actor SessionAuthProvider: AuthorizationProvider {
    private let refreshes = AuthorizationRefreshCoalescer()
    private var sessionToken: String
    private var refreshedToken: String?
    private var sessionEnded = false

    init(sessionToken: String) {
        self.sessionToken = sessionToken
    }

    func currentAuthorization() async -> AuthorizationType {
        .custom(header: "X-Session", value: sessionToken)
    }

    // Called for every 401 or 403 to a request carrying this provider's credential, the last one included.
    func authorizationRejected(_ rejection: AuthorizationRejection) async {
        // Act once: rejections that follow the end of the session change nothing.
        guard !sessionEnded else { return }
        // A late rejection can carry a token that was already replaced: act only on the new one.
        guard case .custom(_, let token) = rejection.authorization, token == refreshedToken,
            (try? rejection.response.decodeBody(APIProblem.self))?.code == "account_disabled"
        else { return }
        sessionEnded = true
        await SessionStore.shared.endSession()
    }

    func refreshAuthorization(rejecting rejected: AuthorizationType) async throws {
        guard !sessionEnded else { throw SessionEnded() }
        // Requests that fail together share one refresh; a stale rejection skips it.
        try await refreshes.refresh(rejecting: rejected, of: self) {
            // Reauthenticate via your backend, or throw when you can't.
            let token = try await SessionStore.shared.reauthenticate()
            await self.store(token)
        }
    }

    private func store(_ token: String) {
        sessionToken = token
        refreshedToken = token
    }
}

struct APIProblem: Decodable {
    let code: String?
}

struct SessionEnded: Error {}
