# Building requests

Encode paths, add headers to every request, and send JSON, form, or multipart bodies.

## Overview

An endpoint describes one request: its URL, method, headers, and body. ``NetworkClient`` adds
what every request shares, such as default headers and authorization, before sending it.

### Put identifiers in the path

``NetworkEndpoint/path`` is plain text by default. SwiftyNetwork percent-encodes it once when it
builds the URL, so an identifier with a space, `%`, or a non-ASCII letter needs no encoding of
its own:

```swift
struct ItemEndpoint: NetworkEndpoint {
    let id: String

    let baseURL = "https://api.example.com"
    // An id of "a b%é" is sent as /v1/items/a%20b%25%C3%A9
    var path: String { "/v1/items/\(id)" }
    let method: HTTPMethod = .get
}
```

In a plain-text path every `/` separates segments, and `?` and `#` are sent as path data
(`%3F`, `%23`); put query parameters in ``NetworkEndpoint/queryItems``. Text that is already
percent-encoded is encoded again: `a%2Fb` is sent as `a%252Fb`.

An identifier that may contain `/`, such as a file path or a composite key, can only be one
segment when its `/` is sent as `%2F`. Encode each segment with
``PathEncoding/percentEncodedSegment(_:)`` and return ``PathEncoding/percentEncoded`` from
``NetworkEndpoint/pathEncoding``, so the path is sent byte for byte:

```swift
struct ItemEndpoint: NetworkEndpoint {
    let id: String

    let baseURL = "https://api.example.com"
    // An id of "a/b c%é" is sent as /v1/items/a%2Fb%20c%25%C3%A9
    var path: String { "/v1/items/\(PathEncoding.percentEncodedSegment(id))" }
    var pathEncoding: PathEncoding { .percentEncoded }
    let method: HTTPMethod = .get
}
```

The same works for a path the server handed you already encoded. A complete link with a query
belongs in ``NetworkEndpoint/baseURL``, with an empty path. An encoded path may hold only
the characters a URL path allows and `%` followed by two hex digits; anything else, such as a
raw space, `?`, or `%zz`, throws ``NetworkError/invalidURL(url:)`` before the request is sent.
Don't use `CharacterSet.urlPathAllowed` to encode a segment: it leaves `/` unescaped. An
identifier of exactly `.` or `..` stays a dot segment however it is encoded, so reject it first.

A wrapper endpoint of your own must forward ``NetworkEndpoint/pathEncoding`` along with
``NetworkEndpoint/path``, and a custom ``MutationStore`` that persists fields one by one must store
it, or the path is encoded a second time.

The path encoding travels with the endpoint: requests with an `Encodable` body, repository
revalidations, and a ``MutationRequest`` persisted by a ``MutationStore`` all send the path as
encoded. A complete URL in ``NetworkEndpoint/baseURL`` with an empty path is sent as given,
including its percent escapes and any trailing slash.

Query parameters in ``NetworkEndpoint/queryItems`` are plain text too. A `+` in a name or value is
sent as `%2B`, so `+01:00` reaches a server that form-decodes its query as a plus sign, not a
space. A query already in ``NetworkEndpoint/baseURL`` is kept as written.

### Add headers to every request

Set ``NetworkClientConfiguration/defaultHeaders`` for headers every request needs, such as a
language or an app version:

```swift
var configuration = NetworkClientConfiguration()
configuration.defaultHeaders = ["Accept-Language": "en-GB", "X-App-Version": "4.2.0"]
let client = NetworkClient(configuration: configuration)
```

A header set by the endpoint wins over a default with the same name, compared
case-insensitively. Default headers also apply to raw requests sent through
``NetworkClient/sendAuthorized(_:operationName:errorBody:transport:)``.

Don't put credentials in default headers. Authorization from an ``AuthorizationType`` or an
``AuthorizationProvider`` is applied after them, refreshed on a `401`, and stripped from
cross-origin redirects; a default header gets none of that.

### Send a JSON body

Pass an `Encodable` value with the request. The client encodes it with its configured
`JSONEncoder` and sets `Content-Type: application/json` unless the endpoint sets a
`Content-Type` of its own:

```swift
struct UpdateProfileEndpoint: NetworkEndpoint {
    let baseURL = "https://api.example.com"
    let path = "/me"
    let method: HTTPMethod = .patch
}

let saved = try await client.request(UpdateProfileEndpoint(), body: draft, responseType: User.self)
```

### Send a form body

OAuth token endpoints and HTML-style forms expect `application/x-www-form-urlencoded`. Build
the fields with ``FormURLEncodedBody`` and return its bytes and content type from the endpoint:

```swift
struct TokenEndpoint: NetworkEndpoint {
    let form: FormURLEncodedBody

    let baseURL = "https://auth.example.com"
    let path = "/oauth/token"
    let method: HTTPMethod = .post
    var usesAuthorizationProvider: Bool { false }
    var headers: [String: String]? { ["Content-Type": FormURLEncodedBody.contentType] }
    var body: Data? { form.encoded() }
}

let form = FormURLEncodedBody([
    URLQueryItem(name: "grant_type", value: "refresh_token"),
    URLQueryItem(name: "refresh_token", value: refreshToken),
])
let token = try await client.request(TokenEndpoint(form: form), responseType: Token.self)
```

Fields are encoded in order, and a name can repeat.

### Upload files with a multipart body

Use ``MultipartFormData`` to upload files alongside text fields. Its content type carries the
boundary, so take the header and the body from the same value:

```swift
struct UploadAvatarEndpoint: NetworkEndpoint {
    let form: MultipartFormData

    let baseURL = "https://api.example.com"
    let path = "/avatar"
    let method: HTTPMethod = .post
    var headers: [String: String]? { ["Content-Type": form.contentType] }
    var body: Data? { form.encoded() }
}

var form = MultipartFormData()
form.append("Profile photo", name: "caption")
form.append(jpegData, name: "file", fileName: "avatar.jpg", mimeType: "image/jpeg")
try await client.request(UploadAvatarEndpoint(form: form))
```

The whole body is held in memory, which suits images and documents up to a few megabytes. For
larger files, stream from disk with `URLSession.upload(for:fromFile:)` through
``NetworkClient/sendAuthorized(_:operationName:errorBody:transport:)``, as
<doc:StreamingResponses> shows for downloads.

## See Also

- ``NetworkEndpoint``
- ``PathEncoding``
- ``NetworkClientConfiguration``
- ``FormURLEncodedBody``
- ``MultipartFormData``
