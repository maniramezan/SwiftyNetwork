import Foundation

/// How an endpoint's ``NetworkEndpoint/path`` is encoded.
///
/// Return it from ``NetworkEndpoint/pathEncoding``. With the default, ``decoded``, the path is
/// plain text that SwiftyNetwork percent-encodes once, and `/` always separates segments. Choose
/// ``percentEncoded`` to send a path you have already encoded, for example one whose segment
/// contains an encoded `/` (`%2F`):
///
/// ```swift
/// struct ItemEndpoint: NetworkEndpoint {
///     let id: String
///
///     let baseURL = "https://api.example.com"
///     var path: String { "/v1/items/\(PathEncoding.percentEncodedSegment(id))" }
///     var pathEncoding: PathEncoding { .percentEncoded }
///     let method: HTTPMethod = .get
/// }
/// ```
///
/// `PathEncoding` is a struct rather than an enum so that later releases can add encodings
/// without breaking an exhaustive `switch`.
public struct PathEncoding: Hashable, Sendable, CustomStringConvertible {
    /// The raw values are persisted by ``MutationRequest`` and returned by ``description``:
    /// never change them.
    enum Kind: String, Sendable {
        case decoded = "decoded"
        case percentEncoded = "percentEncoded"
    }

    let kind: Kind

    init(_ kind: Kind) {
        self.kind = kind
    }

    /// The path is plain text, percent-encoded once when the URL is built.
    ///
    /// Characters a URL path can't carry as is, such as a space, `%`, `?`, `#`, or a non-ASCII
    /// letter, are percent-encoded, so `"/v1/items/a b/é/50%"` is sent as
    /// `/v1/items/a%20b/%C3%A9/50%25`. Text that is already percent-encoded is encoded again:
    /// `%2F` is sent as `%252F`. Every `/` separates segments.
    public static let decoded = PathEncoding(.decoded)

    /// The path is already percent-encoded and is sent byte for byte.
    ///
    /// Only its leading slashes are normalized, as for any path, so it joins ``NetworkEndpoint/baseURL``
    /// with exactly one slash. SwiftyNetwork doesn't decode it, re-encode it, or change the case of
    /// its hex digits, so
    /// `"/v1/items/a%2Fb"` is sent as `/v1/items/a%2Fb`, one segment named `a/b`. It may contain
    /// only the characters a URL path allows (letters, digits, `-._~!$&'()*+,;=:@` and `/`) and
    /// `%` followed by two hex digits. Anything else, such as a raw space, `?`, `#`, a non-ASCII
    /// letter, or a malformed escape like `%2` or `%zz`, makes the request throw
    /// ``NetworkError/invalidURL(url:)`` before it is sent.
    ///
    /// Build each segment from plain text with ``percentEncodedSegment(_:)``. A link the server
    /// handed you that has a query belongs in ``NetworkEndpoint/baseURL``, with an empty path.
    public static let percentEncoded = PathEncoding(.percentEncoded)

    /// The encoding's name, `"decoded"` or `"percentEncoded"`.
    public var description: String { kind.rawValue }

    /// Percent-encodes `segment` for use as one segment of a ``percentEncoded`` path.
    ///
    /// Everything except the characters RFC 3986 calls unreserved (ASCII letters, digits, `-`,
    /// `.`, `_` and `~`) is encoded as UTF-8 bytes with uppercase hex digits, so `/`, `?`, `#`,
    /// `%`, `+`, `;` and spaces can't split the segment or be read as anything but data.
    /// `CharacterSet.urlPathAllowed` is not a substitute: it leaves `/` unescaped.
    ///
    /// A segment of exactly `.` or `..` is unreserved and comes back unchanged, and servers treat
    /// it as a dot segment. Reject such identifiers before building a path from them.
    ///
    /// ```swift
    /// PathEncoding.percentEncodedSegment("a/b c%é")
    /// // "a%2Fb%20c%25%C3%A9"
    /// ```
    ///
    /// - Parameter segment: The plain-text segment, such as an identifier.
    /// - Returns: The segment, percent-encoded.
    public static func percentEncodedSegment(_ segment: String) -> String {
        var encoded = ""
        encoded.reserveCapacity(segment.utf8.count)
        for byte in segment.utf8 {
            if isUnreserved(byte) {
                encoded.unicodeScalars.append(UnicodeScalar(byte))
            } else {
                encoded += "%"
                encoded.unicodeScalars.append(UnicodeScalar(hexDigits[Int(byte >> 4)]))
                encoded.unicodeScalars.append(UnicodeScalar(hexDigits[Int(byte & 0x0F)]))
            }
        }
        return encoded
    }

    // MARK: - Internal

    /// Whether `path` is a well-formed percent-encoded URL path: only the characters
    /// `URLComponents.percentEncodedPath` accepts, with every `%` starting a two-hex-digit escape.
    ///
    /// Assigning anything else to `URLComponents.percentEncodedPath` traps, so callers check first.
    static func isValidPercentEncodedPath(_ path: String) -> Bool {
        var bytes = path.utf8.makeIterator()
        while let byte = bytes.next() {
            if byte == UInt8(ascii: "%") {
                guard let high = bytes.next(), let low = bytes.next(), isHexDigit(high), isHexDigit(low) else {
                    return false
                }
            } else if !isPathAllowed(byte) {
                return false
            }
        }
        return true
    }

    private static let hexDigits = Array("0123456789ABCDEF".utf8)

    private static func isUnreserved(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"),
            UInt8(ascii: "0")...UInt8(ascii: "9"):
            true
        case UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "~"):
            true
        default:
            false
        }
    }

    /// RFC 3986 `pchar` minus `pct-encoded`, plus `/`: the characters `URLComponents.percentEncodedPath`
    /// accepts unescaped.
    private static func isPathAllowed(_ byte: UInt8) -> Bool {
        if isUnreserved(byte) {
            return true
        }
        switch byte {
        case UInt8(ascii: "!"), UInt8(ascii: "$"), UInt8(ascii: "&"), UInt8(ascii: "'"), UInt8(ascii: "("),
            UInt8(ascii: ")"), UInt8(ascii: "*"), UInt8(ascii: "+"), UInt8(ascii: ","), UInt8(ascii: ";"),
            UInt8(ascii: "="), UInt8(ascii: ":"), UInt8(ascii: "@"), UInt8(ascii: "/"):
            return true
        default:
            return false
        }
    }

    private static func isHexDigit(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "A")...UInt8(ascii: "F"),
            UInt8(ascii: "a")...UInt8(ascii: "f"):
            true
        default:
            false
        }
    }
}
