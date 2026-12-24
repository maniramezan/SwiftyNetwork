---
name: swiftynetwork
description: Use when integrating SwiftyNetwork in a Swift client, designing an endpoint, selecting a repository cache policy, handling streaming responses, or testing transport and cancellation.
---

# Integrate SwiftyNetwork

Check the resolved version and existing client configuration first. Read the relevant guide in the matching checkout under `Sources/SwiftyNetwork/SwiftyNetwork.docc`. Reuse the configured client so authentication, redirects and instrumentation stay consistent.

| Task | Start here |
| --- | --- |
| Define a request | `BuildingRequests.md`. Use `NetworkEndpoint` for the URL, method, headers and body. Choose `TypedEndpoint` when the response type is fixed. |
| Cache decoded values | `KeepingRepositoryDataCurrent.md`. Use `GenericRepository` with a cache key scoped to the resource, account and query. Choose a policy based on freshness. Use `fetchResult` when the UI needs provenance. |
| Consume a live stream | `StreamingResponses.md`. Use `sendAuthorized` with the supplied session and delegate for trusted API requests. Decode frames incrementally and cancel the underlying task when consumption ends. |
| Recover from failure | `HandlingErrorsAndRetries.md`. Check idempotency before enabling retries. Keep user cancellation distinct from transport failures. |
| Queue offline writes | `OfflineMutations.md`. Decide how to identify, persist and reconcile pending writes. |

Repository `updates(forKey:)` publishes stored values. A streaming HTTP response needs its own frame parser and completion rules. Avoid caching or replaying a live request. Check `SecuringConnections.md` before forwarding credentials across hosts.

Use `TestingWithSwiftyNetwork.md` to choose between a client double and an injected session. Test request encoding, response status, decoding failure and cancellation. For streams, exercise split frames and premature termination. Build and run the affected consumer tests without live credentials.
