import Foundation

/// One HTTP response. Returned for *every* completed transfer regardless of status:
/// 304 (ETag hit), 404, 422 and the 201/204 that write actions produce are all legitimate
/// outcomes the API layer must interpret. Only transport/TLS failures surface as an Error.
struct HTTPResponse {
    let data: Data
    let statusCode: Int
    /// Header names lowercased — GitHub's casing is not guaranteed stable.
    let headers: [String: String]

    var etag: String? { return headers["etag"] }
    var rateLimitRemaining: Int? { return headers["x-ratelimit-remaining"].flatMap { Int($0) } }
    var rateLimitReset: Date? {
        return headers["x-ratelimit-reset"].flatMap { Double($0) }.map { Date(timeIntervalSince1970: $0) }
    }
    /// Secondary rate limiting / 403 backoff hint.
    var retryAfter: TimeInterval? { return headers["retry-after"].flatMap { Double($0) } }
    var contentType: String {
        return (headers["content-type"]?.components(separatedBy: ";").first ?? "")
            .trimmingCharacters(in: .whitespaces).lowercased()
    }
}

/// URLSession fetcher.
///
/// The iOS 6 build had to carry a static libcurl + OpenSSL because GitHub refuses TLS 1.0,
/// the only version iOS 6's Secure Transport speaks. iOS 12 negotiates TLS 1.2 (and the
/// GCM suites GitHub wants) natively, so the system stack is used again: system trust
/// store, HTTP/2, transparent gzip, and no app-wide lock — requests run in parallel.
///
/// The shared `URLCache` is switched off on purpose. `ResponseCache` owns conditional
/// requests: with URLSession's own cache in the way, a 304 would be turned back into a 200
/// from *its* copy and `GitHubAPI` could no longer tell a free revalidation from a fetch.
enum HTTPClient {

    static let userAgent = "githubold/2.0 (iOS 12; legacy-iOS GitHub client)"

    enum Method: String { case get = "GET", post = "POST", patch = "PATCH", put = "PUT", delete = "DELETE" }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.httpAdditionalHeaders = ["User-Agent": userAgent]
        c.timeoutIntervalForRequest = 20
        c.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: c)
    }()

    /// The completion always runs on the main queue.
    @discardableResult
    static func request(url: URL,
                        method: Method = .get,
                        headers: [String: String] = [:],
                        body: Data? = nil,
                        timeout: TimeInterval = 20,
                        completion: @escaping (HTTPResponse?, Error?) -> Void) -> URLSessionDataTask? {
        if Demo.isOn {
            let resp = Demo.response(for: url, method: method, headers: headers, body: body)
            // A short delay, so loading states are visible in the previews as on a device.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { completion(resp, nil) }
            return nil
        }

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.httpMethod = method.rawValue
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if let body = body {
            req.httpBody = body
        } else if method != .get {
            // GitHub answers 411 to a PUT with no Content-Length (star/unstar, mark all
            // read). An empty body makes URLSession send "Content-Length: 0"; the header
            // itself is one URLSession reserves and may drop if set by hand.
            req.httpBody = Data()
        }

        CrashLogger.breadcrumb("http: \(method.rawValue) \(url.absoluteString)")
        let task = session.dataTask(with: req) { data, response, error in
            var result: (HTTPResponse?, Error?)
            if let error = error {
                result = (nil, error)
            } else if let http = response as? HTTPURLResponse {
                var headers: [String: String] = [:]
                for (k, v) in http.allHeaderFields {
                    if let k = k as? String, let v = v as? String { headers[k.lowercased()] = v }
                }
                result = (HTTPResponse(data: data ?? Data(), statusCode: http.statusCode, headers: headers), nil)
            } else {
                result = (nil, NSError(domain: "HTTPClient", code: -1, userInfo: [
                    NSLocalizedDescriptionKey: "No HTTP response."]))
            }
            CrashLogger.breadcrumb("http done \(result.0?.statusCode ?? -1)")
            DispatchQueue.main.async { completion(result.0, result.1) }
        }
        task.resume()
        return task
    }
}
