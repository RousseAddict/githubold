import Foundation

// MARK: - C callbacks (file scope — @convention(c) allows no captures)

private let curlWriteCallback: @convention(c)
    (UnsafeRawPointer?, Int, Int, UnsafeMutableRawPointer?) -> Int = { ptr, size, nmemb, userdata in
        guard let ptr = ptr, let userdata = userdata else { return 0 }
        let bytes = size * nmemb
        Unmanaged<NSMutableData>.fromOpaque(userdata).takeUnretainedValue().append(ptr, length: bytes)
        return bytes
    }

/// One response from libcurl. Note this is returned for *every* completed transfer
/// regardless of status: 304 (ETag hit), 404, 422 and the 201/204 that write actions
/// produce are all legitimate outcomes the API layer must interpret. Only genuine
/// transport/TLS failures surface as an Error.
struct CurlResponse {
    let data: Data
    let statusCode: Int
    /// Header names lowercased — GitHub's casing is not guaranteed stable.
    let headers: [String: String]

    var etag: String? { headers["etag"] }
    var rateLimitRemaining: Int? { headers["x-ratelimit-remaining"].flatMap { Int($0) } }
    var rateLimitReset: Date? {
        headers["x-ratelimit-reset"].flatMap { Double($0) }.map { Date(timeIntervalSince1970: $0) }
    }
    /// Secondary rate limiting / 403 backoff hint.
    var retryAfter: TimeInterval? { headers["retry-after"].flatMap { Double($0) } }
}

/// libcurl + OpenSSL fetcher. Mandatory on iOS 6: GitHub rejects TLS 1.0 outright
/// (verified — api.github.com answers a TLS 1.0 ClientHello with
/// "tlsv1 alert protocol version") and iOS 6's Secure Transport cannot negotiate the
/// TLS 1.2 GCM suites it requires, so NSURLConnection simply cannot reach the API.
///
/// Unlike oldpipe/podcold/reddiold, TLS verification is ON here, against a bundled
/// cacert.pem. Those apps fetch public read-only feeds; githubold sends a Personal
/// Access Token on every request, so an unverified connection would hand that token
/// to any MITM.
enum CurlFetcher {

    static let userAgent = "githubold/1.0 (legacy-iOS GitHub client)"

    private static let curlQueue = DispatchQueue(label: "com.githubold.curl")
    private static let globalInit: Bool = { curl_bridge_global_init(); return true }()

    /// Serializes every libcurl transfer app-wide. This libcurl is statically linked
    /// against an OpenSSL built without per-thread locking callbacks; a sibling project
    /// (oldpipe) confirmed on real hardware that concurrent TLS handshakes across
    /// separate handles corrupt shared OpenSSL state. Do not remove — the throughput
    /// cost is acceptable because every transfer here is a small bounded JSON fetch.
    private static let performLock = NSLock()

    /// CA bundle shipped in the app bundle. Fetched from curl.se (Mozilla's CA store).
    private static let caBundlePath: String? =
        Bundle.main.path(forResource: "cacert", ofType: "pem")

    enum Method: String { case get = "GET", post = "POST", patch = "PATCH", put = "PUT", delete = "DELETE" }

    static func request(url: URL,
                        method: Method = .get,
                        headers: [String: String] = [:],
                        body: Data? = nil,
                        timeout: TimeInterval = 20,
                        completion: @escaping (CurlResponse?, Error?) -> Void) {
        curlQueue.async {
            let result = syncRequest(url: url, method: method, headers: headers, body: body, timeout: timeout)
            DispatchQueue.main.async { completion(result.0, result.1) }
        }
    }

    /// Synchronous variant, for callers already off the main thread.
    static func syncRequest(url: URL,
                            method: Method = .get,
                            headers: [String: String] = [:],
                            body: Data? = nil,
                            timeout: TimeInterval = 20) -> (CurlResponse?, Error?) {
        _ = globalInit

        guard let ca = caBundlePath else {
            return (nil, NSError(domain: "CurlFetcher", code: -10, userInfo: [
                NSLocalizedDescriptionKey:
                    "cacert.pem missing from app bundle — refusing to connect unverified."
            ]))
        }

        guard let h = curl_bridge_init() else {
            return (nil, NSError(domain: "CurlFetcher", code: -11,
                                 userInfo: [NSLocalizedDescriptionKey: "curl_easy_init failed"]))
        }
        defer { curl_bridge_cleanup(h) }

        let bodyBuf = NSMutableData()
        let headerBuf = NSMutableData()

        url.absoluteString.withCString { curl_bridge_set_url(h, $0) }
        userAgent.withCString { curl_bridge_set_user_agent(h, $0) }
        ca.withCString { curl_bridge_set_cainfo(h, $0) }
        curl_bridge_set_follow_redirects(h)
        curl_bridge_set_accept_encoding(h)
        curl_bridge_set_timeout(h, CLong(timeout))
        curl_bridge_set_write_fn(h, curlWriteCallback, Unmanaged.passUnretained(bodyBuf).toOpaque())
        curl_bridge_set_header_fn(h, curlWriteCallback, Unmanaged.passUnretained(headerBuf).toOpaque())

        if method != .get { method.rawValue.withCString { curl_bridge_set_method(h, $0) } }
        for (k, v) in headers { "\(k): \(v)".withCString { curl_bridge_add_header(h, $0) } }
        if let body = body, !body.isEmpty {
            body.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                curl_bridge_set_body(h, raw.baseAddress!, body.count)
            }
        }

        CrashLogger.breadcrumb("curl perform: \(method.rawValue) \(url.absoluteString)")
        performLock.lock()
        let rc = curl_bridge_perform(h)
        let httpCode = curl_bridge_response_code(h)
        performLock.unlock()

        CrashLogger.breadcrumb("curl done rc=\(rc) http=\(httpCode)")
        guard rc == 0 else {
            return (nil, NSError(domain: "CurlFetcher", code: Int(rc), userInfo: [
                NSLocalizedDescriptionKey: String(cString: curl_bridge_strerror(rc))
            ]))
        }

        return (CurlResponse(data: bodyBuf as Data,
                             statusCode: Int(httpCode),
                             headers: parseHeaders(headerBuf as Data)), nil)
    }

    /// Parses the raw header block. Redirects mean several blocks may arrive; later
    /// values intentionally overwrite earlier ones so the final response wins.
    private static func parseHeaders(_ raw: Data) -> [String: String] {
        guard let text = String(data: raw, encoding: .utf8) else { return [:] }
        var out: [String: String] = [:]
        for line in text.components(separatedBy: "\r\n") {
            guard let colon = line.range(of: ":") else { continue }
            let name = line[line.startIndex..<colon.lowerBound]
                .trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[colon.upperBound...].trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { out[name] = value }
        }
        return out
    }
}
