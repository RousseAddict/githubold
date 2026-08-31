import Foundation

/// Disk cache of (ETag, body) keyed by request URL.
///
/// This is the main defence against GitHub's 5000 req/hr limit: a conditional GET
/// carrying If-None-Match returns 304 with an empty body, and **304s are not charged
/// against the rate limit**. So a cache hit costs a round trip but no quota.
///
/// Stored under Caches/ deliberately — the OS may evict it under disk pressure, which
/// is correct for regenerable data and keeps it out of device backups.
///
/// Paths are plain Strings, never `URL`. Swift's URL overlay force-unwraps the result
/// of -[NSURL URLByAppendingPathComponent:isDirectory:], which traps (SIGTRAP) rather
/// than returning nil when this decade-old Foundation hands it back nothing.
/// NSSearchPathForDirectoriesInDomains + NSString path helpers are iOS 2-era and have
/// no such failure mode.
final class ResponseCache {

    static let shared = ResponseCache()

    private let dir: String
    private let io = DispatchQueue(label: "com.githubold.cache")

    private init() {
        let caches = NSSearchPathForDirectoriesInDomains(.cachesDirectory, .userDomainMask, true).first
            ?? NSTemporaryDirectory()
        dir = (caches as NSString).appendingPathComponent("api")
        try? FileManager.default.createDirectory(atPath: dir,
                                                 withIntermediateDirectories: true,
                                                 attributes: nil)
    }

    struct Entry {
        let etag: String
        let body: Data
    }

    /// FNV-1a over the URL. Avoids building filenames out of user-controlled strings
    /// (repo and branch names contain "/" and ".."), which would otherwise allow a
    /// crafted name to escape the cache directory.
    private func key(_ url: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in url.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(format: "%016llx", hash)
    }

    private func paths(_ url: String) -> (body: String, etag: String) {
        let base = (dir as NSString).appendingPathComponent(key(url))
        return (base + ".body", base + ".etag")
    }

    func load(_ url: String) -> Entry? {
        let p = paths(url)
        guard let body = FileManager.default.contents(atPath: p.body),
              let etagData = FileManager.default.contents(atPath: p.etag),
              let etag = String(data: etagData, encoding: .utf8), !etag.isEmpty
        else { return nil }
        return Entry(etag: etag, body: body)
    }

    func store(url: String, etag: String, body: Data) {
        guard !etag.isEmpty else { return }
        let p = paths(url)
        io.async {
            _ = (body as NSData).write(toFile: p.body, atomically: true)
            if let e = etag.data(using: .utf8) {
                _ = (e as NSData).write(toFile: p.etag, atomically: true)
            }
        }
    }

    /// File count and total bytes on disk, reported on the main queue.
    ///
    /// The walk runs on `io`, the same serial queue as `store` and `clear`, so a size
    /// requested straight after a clear is measured after that clear has actually run.
    func size(completion: @escaping (Int, Int64) -> Void) {
        io.async {
            let fm = FileManager.default
            let names = (try? fm.contentsOfDirectory(atPath: self.dir)) ?? []
            var bytes: Int64 = 0
            for n in names {
                let p = (self.dir as NSString).appendingPathComponent(n)
                let attrs = try? fm.attributesOfItem(atPath: p)
                bytes += ((attrs?[.size] as? NSNumber)?.int64Value) ?? 0
            }
            // Bodies and ETags are two files per entry; the count the user cares about is
            // how many responses are cached.
            let entries = names.filter { ($0 as NSString).pathExtension == "body" }.count
            DispatchQueue.main.async { completion(entries, bytes) }
        }
    }

    /// Nothing to rewrite on a 304 — the cached body is still current by definition.
    /// This exists for sign-out, where the previous session's data must not survive, and
    /// for the manual clear in Settings.
    func clear() {
        io.async {
            try? FileManager.default.removeItem(atPath: self.dir)
            try? FileManager.default.createDirectory(atPath: self.dir,
                                                     withIntermediateDirectories: true,
                                                     attributes: nil)
        }
    }
}
