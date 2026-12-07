# ``SwiftyNetwork``

A Swift networking library built for Swift 6 strict concurrency.

## Overview

SwiftyNetwork provides:

- **Type-safe endpoints** via ``NetworkEndpoint`` and ``TypedEndpoint``.
- **Actor-based requests** with ``NetworkClient``, including auth refresh on `401`.
- **Composable caching** with ``InMemoryCache``, ``DiskCache``, and ``LayeredCache``.
- **Repository coordination** with ``GenericRepository``, ``RepositoryResult``, and ``CachePolicy``.
- **Pluggable authentication** via ``AuthorizationProvider`` and ``OAuthAuthorizationProvider``.
- **Optional SSL pinning** via ``SSLPinningConfiguration`` for controlled hosts.
- **Safe redirects** via ``RedirectPolicy``: credentials are stripped from cross-origin redirects, and HTTPS downgrades are refused.
- **Opt-in request retries** with ``NetworkRetryPolicy``: idempotent requests retry on `429`, 5xx, timeouts, lost connectivity, and unreachable hosts, with jittered, capped backoff.
- **Mutations** with ``MutationQueue``, including background retry, coalescing, waiting for connectivity, and pluggable persistence via ``MutationStore`` or ``FileMutationStore``.
- **Single-flight remote data caching** with ``RemoteDataCache`` -- deduplicates concurrent fetches for the same key, composable with any ``Cache`` for app-configurable memory/disk layering.
- **Pluggable instrumentation** via ``NetworkInstrumentation`` for OpenTelemetry-style request tracing, with
  ``NetworkError/classification`` for retry policies and ``NetworkError/category`` for user-facing outcomes.

For tests and previews, `@_spi(Testing) import SwiftyNetwork` provides `MockAPIClient`, a
scriptable ``APIClient`` that records every request, and `TestAuthorizationProvider`, a
scriptable ``AuthorizationProvider`` that counts refreshes. See <doc:TestingWithSwiftyNetwork>.

For streaming or other transports ``NetworkClient`` cannot model, use
``NetworkClient/sendAuthorized(_:operationName:errorBody:transport:)`` to keep its authorization, `401` refresh-once,
and redirect handling.

### Versioning

SwiftyNetwork follows Semantic Versioning. Its public enums, such as ``NetworkError``,
``MutationStatus``, and ``MutationFailureReason/Category``, gain new cases only in a major
release, so an exhaustive `switch` over them keeps compiling across minor and patch releases.
Types meant to grow, such as ``HTTPMethod``, ``PathEncoding``, and ``RedirectPolicy``, are structs.

## Topics

### Upgrading

- <doc:MigratingTo2>

### Essentials

- ``NetworkEndpoint``
- ``TypedEndpoint``
- ``HTTPMethod``
- ``PathEncoding``
- ``NetworkClient``
- ``NetworkClientConfiguration``
- ``NetworkRetryPolicy``
- ``BackoffPolicy``
- ``APIClient``
- ``DecodedResponse``
- ``EmptyResponse``
- ``NetworkError``
- ``NetworkErrorClassification``
- ``NetworkErrorCategory``
- ``HTTPResponse``

### Request Bodies

- ``FormURLEncodedBody``
- ``MultipartFormData``

### Instrumentation

- ``NetworkInstrumentation``
- ``NetworkRequestAttempt``
- ``NetworkRequestCompletion``
- ``NetworkRequestFailure``

### Authentication

- ``AuthorizationType``
- ``AuthorizationProvider``
- ``AuthorizationRejection``
- ``OAuthAuthorizationProvider``
- ``AuthorizationRefreshCoalescer``
- ``ReentrantRefreshError``

### Security

- ``SSLPinningConfiguration``
- ``RedirectPolicy``

### Caching

- ``Cache``
- ``CacheEntry``
- ``InMemoryCache``
- ``DiskCache``
- ``LayeredCache``
- ``CacheKey``
- ``CachePolicy``
- ``SingleFlightCache``
- ``RemoteDataCache``

### Repository

- ``Repository``
- ``GenericRepository``
- ``RepositoryResult``

### Mutations

- ``MutationQueue``
- ``MutationRequest``
- ``MutationKey``
- ``MutationStatus``
- ``MutationFailureReason``
- ``MutationRetryPolicy``
- ``MutationStore``
- ``InMemoryMutationStore``
- ``FileMutationStore``

### Guides

- <doc:BuildingRequests>
- <doc:KeepingRepositoryDataCurrent>
- <doc:HandlingErrorsAndRetries>
- <doc:OfflineMutations>
- <doc:SecuringConnections>
- <doc:StreamingResponses>
- <doc:CustomDiskCache>
- <doc:TestingWithSwiftyNetwork>

### Reachability

- ``NetworkMonitor``
- ``NetworkReachability``

### Logging

- ``LogLevel``

### Tutorials

- <doc:GettingStarted>
- <doc:Caching>
- <doc:Authentication>
