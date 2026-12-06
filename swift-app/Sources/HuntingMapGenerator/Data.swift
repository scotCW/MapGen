import Foundation

// MARK: - Types

/// One downloaded layer. Mirrors the Rust LayerManifestEntry: sent to the
/// frontend and stored in manifest.json in camelCase. Tauri builds up to
/// 0.0.5.1 wrote snake_case, so those keys are accepted when reading too.
struct LayerManifestEntry: Codable {
    var layerId: String
    var layerName: String
    var downloadedAt: String
    var sizeBytes: Int
    var sourceUrl: String
    var isStale: Bool

    init(layerId: String, layerName: String, downloadedAt: String,
         sizeBytes: Int, sourceUrl: String, isStale: Bool) {
        self.layerId = layerId
        self.layerName = layerName
        self.downloadedAt = downloadedAt
        self.sizeBytes = sizeBytes
        self.sourceUrl = sourceUrl
        self.isStale = isStale
    }

    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        func get<T: Decodable>(_ t: T.Type, _ camel: String, _ snake: String) throws -> T? {
            try c.decodeIfPresent(T.self, forKey: AnyKey(camel))
                ?? c.decodeIfPresent(T.self, forKey: AnyKey(snake))
        }
        guard let id = try get(String.self, "layerId", "layer_id") else {
            throw DecodingError.keyNotFound(AnyKey("layerId"),
                .init(codingPath: c.codingPath, debugDescription: "manifest entry has no layer id"))
        }
        layerId      = id
        layerName    = try get(String.self, "layerName", "layer_name") ?? id
        downloadedAt = try get(String.self, "downloadedAt", "downloaded_at") ?? ""
        sizeBytes    = try get(Int.self, "sizeBytes", "size_bytes") ?? 0
        sourceUrl    = try get(String.self, "sourceUrl", "source_url") ?? ""
        isStale      = try get(Bool.self, "isStale", "is_stale") ?? false
    }
}

struct LayerManifest: Codable {
    var layers: [LayerManifestEntry]

    static let empty = LayerManifest(layers: [])
}

struct DataDiskUsage: Codable {
    var totalBytes: Int
    var dataDir: String
}

/// Mirrors the Rust DownloadProgressState (camelCase on the wire).
struct DownloadProgressState: Codable {
    var active: Bool
    var currentLayerId: String
    var currentLayerName: String
    var overallCompleted: Int
    var overallTotal: Int
    var error: String?
    /// Bytes received so far for the current item.
    var currentBytes: Int = 0
    /// Content-Length of the current item, when the server sends one.
    var currentTotalBytes: Int?
    /// "connecting" | "downloading" | "" — lets the UI say something useful
    /// while a slow server hasn't sent the first byte yet.
    var phase: String = ""
}

/// One entry of the frontend's `items` (src/types/data.ts DownloadItem).
struct DownloadItem {
    var layerId: String
    var layerName: String
    var downloadUrl: String
    /// Further sources merged into the same FeatureCollection.
    var additionalDownloadUrls: [String]

    init(_ d: [String: Any]) {
        layerId   = d["layerId"]   as? String ?? ""
        layerName = d["layerName"] as? String ?? ""
        downloadUrl = d["downloadUrl"] as? String ?? ""
        additionalDownloadUrls = d["additionalDownloadUrls"] as? [String] ?? []
    }
}

// MARK: - Download state (shared across concurrent requests)

/// Downloads run inside this actor, so progress updates and the cancel flag
/// need no further locking. Mirrors the Rust download_one / ArcGIS paging.
actor DownloadActor {
    static let shared = DownloadActor()

    /// Features requested per page from an ArcGIS query endpoint.
    static let arcgisPageSize = 1000
    /// Hard stop for a runaway paging loop (1000 × 500 = 500k features).
    static let arcgisMaxPages = 500

    private var progress = DownloadProgressState(
        active: false, currentLayerId: "", currentLayerName: "",
        overallCompleted: 0, overallTotal: 0, error: nil
    )
    private var cancelRequested = false
    private var task: Task<Void, Never>?

    /// No overall time limit — a large layer on a slow connection can
    /// legitimately take many minutes — only a stall timeout: no data for 90s.
    private let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 90
        cfg.timeoutIntervalForResource = 7 * 24 * 3600
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg)
    }()

    func getProgress() -> DownloadProgressState { progress }

    func requestCancel() { cancelRequested = true }

    func start(stateId: String, items: [DownloadItem]) throws {
        guard !progress.active else { throw DataError.alreadyDownloading }
        cancelRequested = false
        progress = DownloadProgressState(
            active: true, currentLayerId: "", currentLayerName: "",
            overallCompleted: 0, overallTotal: items.count, error: nil
        )
        task = Task { await self.run(stateId: stateId, items: items) }
    }

    private func run(stateId: String, items: [DownloadItem]) async {
        for (i, item) in items.enumerated() {
            if cancelRequested {
                finish(error: "Download cancelled")
                return
            }
            progress.currentLayerId    = item.layerId
            progress.currentLayerName  = item.layerName
            progress.overallCompleted  = i
            progress.currentBytes      = 0
            progress.currentTotalBytes = nil
            progress.phase             = "connecting"
            do {
                let size = try await downloadOne(stateId: stateId, item: item)
                try DataStore.updateManifest(stateId: stateId, layerId: item.layerId,
                                             layerName: item.layerName,
                                             urlString: item.downloadUrl, size: size)
            } catch DataError.cancelled {
                finish(error: "Download cancelled")
                return
            } catch {
                finish(error: "\(item.layerName): \(Self.describe(error))")
                return
            }
        }
        progress.overallCompleted = items.count
        finish(error: nil)
    }

    private func finish(error: String?) {
        progress.active = false
        progress.phase = ""
        progress.error = error
        if error == nil {
            progress.currentLayerId = ""
            progress.currentLayerName = ""
        }
    }

    /// Downloads one layer to disk and returns the byte count written.
    /// ArcGIS feature-service query URLs are paged and merged into one
    /// FeatureCollection; anything else is saved as served.
    private func downloadOne(stateId: String, item: DownloadItem) async throws -> Int {
        try DataStore.validateId(stateId)
        try DataStore.validateId(item.layerId)
        let body: Foundation.Data
        if item.additionalDownloadUrls.isEmpty {
            if Self.isArcgisQuery(item.downloadUrl) {
                body = try Self.featureCollection(
                    try await arcgisFeatures(item.downloadUrl, baseBytes: 0))
            } else {
                body = try await fetch(item.downloadUrl, baseBytes: 0)
            }
        } else {
            // Several sources: fetch each and merge their features.
            var features: [Any] = []
            var received = 0
            for url in [item.downloadUrl] + item.additionalDownloadUrls {
                if Self.isArcgisQuery(url) {
                    let f = try await arcgisFeatures(url, baseBytes: received)
                    received = progress.currentBytes
                    features += f
                } else {
                    let data = try await fetch(url, baseBytes: received)
                    received += data.count
                    features += try Self.parseArcgisPage(data).features
                }
            }
            body = try Self.featureCollection(features)
        }

        let dest = try DataStore.layerFilePath(stateId: stateId, layerId: item.layerId)
        let tmp  = dest.appendingPathExtension("part")
        try body.write(to: tmp)
        let fm = FileManager.default
        if fm.fileExists(atPath: dest.path) {
            _ = try fm.replaceItemAt(dest, withItemAt: tmp)
        } else {
            try fm.moveItem(at: tmp, to: dest)
        }
        return body.count
    }

    /// Pages through an ArcGIS `/query?...&f=geojson` endpoint.
    private func arcgisFeatures(_ url: String, baseBytes: Int) async throws -> [Any] {
        var features: [Any] = []
        var received = baseBytes
        for page in 0..<Self.arcgisMaxPages {
            let pageURL = Self.arcgisPageURL(url, offset: page * Self.arcgisPageSize,
                                             count: Self.arcgisPageSize)
            let data = try await fetch(pageURL, baseBytes: received)
            received += data.count
            let (pageFeatures, more) = try Self.parseArcgisPage(data)
            features += pageFeatures
            if pageFeatures.isEmpty || !more { break }
        }
        return features
    }

    /// Fetches one URL into memory, reporting `baseBytes + received` as
    /// progress and honouring cancellation between chunks.
    private func fetch(_ urlString: String, baseBytes: Int) async throws -> Foundation.Data {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http"
        else { throw DataError.invalidURL(urlString) }

        let (bytes, response) = try await session.bytes(from: url)
        guard let http = response as? HTTPURLResponse else { throw DataError.httpError(0) }
        guard (200..<300).contains(http.statusCode) else { throw DataError.httpError(http.statusCode) }

        progress.phase = "downloading"
        let expected = http.expectedContentLength
        progress.currentTotalBytes = (baseBytes == 0 && expected > 0) ? Int(expected) : nil

        var body = Foundation.Data()
        if expected > 0 { body.reserveCapacity(Int(expected)) }
        var chunk = [UInt8]()
        chunk.reserveCapacity(64 * 1024)
        for try await byte in bytes {
            chunk.append(byte)
            if chunk.count == 64 * 1024 {
                if cancelRequested { throw DataError.cancelled }
                body.append(contentsOf: chunk)
                chunk.removeAll(keepingCapacity: true)
                progress.currentBytes = baseBytes + body.count
            }
        }
        body.append(contentsOf: chunk)
        progress.currentBytes = baseBytes + body.count
        if cancelRequested { throw DataError.cancelled }
        return body
    }

    // MARK: ArcGIS helpers (pure; mirror data.rs)

    static func isArcgisQuery(_ url: String) -> Bool {
        let l = url.lowercased()
        return l.contains("/query?") && l.contains("f=geojson")
    }

    static func arcgisPageURL(_ base: String, offset: Int, count: Int) -> String {
        "\(base)&resultOffset=\(offset)&resultRecordCount=\(count)"
    }

    /// Splits one page into its features and whether more pages follow.
    /// ArcGIS reports errors with HTTP 200 and an `error` object, and flags a
    /// truncated page with `exceededTransferLimit` (top level, or under
    /// `properties` in GeoJSON responses).
    static func parseArcgisPage(_ data: Foundation.Data) throws -> (features: [Any], more: Bool) {
        guard let doc = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw DataError.notGeoJSON
        }
        if let err = doc["error"] as? [String: Any] {
            throw DataError.serviceError(err["message"] as? String ?? "unknown error")
        }
        let more = (doc["exceededTransferLimit"] as? Bool)
            ?? ((doc["properties"] as? [String: Any])?["exceededTransferLimit"] as? Bool)
            ?? false
        guard let features = doc["features"] as? [Any] else { throw DataError.noFeatures }
        return (features, more)
    }

    static func featureCollection(_ features: [Any]) throws -> Foundation.Data {
        try JSONSerialization.data(withJSONObject: ["type": "FeatureCollection", "features": features])
    }

    static func describe(_ error: Error) -> String {
        if let u = error as? URLError {
            switch u.code {
            case .timedOut:
                return "timed out — the connection stalled. Check your network and try again."
            case .cannotConnectToHost, .cannotFindHost, .notConnectedToInternet, .networkConnectionLost:
                return "could not connect (\(u.localizedDescription)). Check your network and try again."
            default: break
            }
        }
        return error.localizedDescription
    }
}

// MARK: - DataStore (filesystem helpers)

enum DataStore {
    /// State and layer ids become path components; refuse anything that could
    /// leave the data directory.
    static func validateId(_ s: String) throws {
        let ok = !s.isEmpty && s.unicodeScalars.allSatisfy {
            ($0.isASCII && CharacterSet.alphanumerics.contains($0)) || $0 == "_" || $0 == "-"
        }
        if !ok { throw DataError.invalidId(s) }
    }

    static func stateDir(stateId: String) throws -> URL {
        try validateId(stateId)
        let dir = try Storage.baseDataDir()
            .appendingPathComponent("data")
            .appendingPathComponent(stateId.lowercased())
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func layerFilePath(stateId: String, layerId: String) throws -> URL {
        try validateId(layerId)
        return try stateDir(stateId: stateId).appendingPathComponent("\(layerId).geojson")
    }

    static func manifestPath(stateId: String) throws -> URL {
        try stateDir(stateId: stateId).appendingPathComponent("manifest.json")
    }

    static func readManifest(stateId: String) -> LayerManifest {
        guard let path = try? manifestPath(stateId: stateId),
              let data = try? Data(contentsOf: path),
              let m = try? JSONDecoder().decode(LayerManifest.self, from: data)
        else { return .empty }
        return m
    }

    static func writeManifest(stateId: String, manifest: LayerManifest) throws {
        let path = try manifestPath(stateId: stateId)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        let data = try enc.encode(manifest)
        try data.write(to: path, options: .atomic)
    }

    static func updateManifest(stateId: String, layerId: String, layerName: String, urlString: String, size: Int) throws {
        var manifest = readManifest(stateId: stateId)
        manifest.layers.removeAll { $0.layerId == layerId }
        let iso = Projects.nowISO()
        manifest.layers.append(LayerManifestEntry(
            layerId: layerId, layerName: layerName,
            downloadedAt: iso, sizeBytes: size,
            sourceUrl: urlString, isStale: false
        ))
        try writeManifest(stateId: stateId, manifest: manifest)
    }

    static func listDownloadedLayers(stateId: String) throws -> [LayerManifestEntry] {
        let dir  = try stateDir(stateId: stateId)
        var manifest = readManifest(stateId: stateId)
        let threshold: TimeInterval = 90 * 24 * 3600
        let now = Date()
        manifest.layers = manifest.layers.filter { entry in
            dir.appendingPathComponent("\(entry.layerId).geojson").exists
        }.map { entry in
            var e = entry
            if let d = DataStore.parseISO(entry.downloadedAt) {
                e.isStale = now.timeIntervalSince(d) > threshold
            }
            return e
        }
        return manifest.layers
    }

    /// Parses RFC 3339 timestamps with or without fractional seconds (Rust's
    /// to_rfc3339 writes nanoseconds; Swift's default formatter rejects them).
    static func parseISO(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    /// The layer's GeoJSON text, for the map to draw.
    static func readLayerData(stateId: String, layerId: String) throws -> String {
        let file = try layerFilePath(stateId: stateId, layerId: layerId)
        guard let text = try? String(contentsOf: file, encoding: .utf8) else {
            throw DataError.notDownloaded(layerId)
        }
        return text
    }

    static func deleteLayer(stateId: String, layerId: String) throws {
        let file = try layerFilePath(stateId: stateId, layerId: layerId)
        if file.exists { try FileManager.default.removeItem(at: file) }
        var manifest = readManifest(stateId: stateId)
        manifest.layers.removeAll { $0.layerId == layerId }
        try writeManifest(stateId: stateId, manifest: manifest)
    }

    static func dataDiskUsage() throws -> DataDiskUsage {
        let root = try Storage.baseDataDir().appendingPathComponent("data")
        let bytes = dirSize(root)
        return DataDiskUsage(totalBytes: bytes, dataDir: root.path)
    }

    private static func dirSize(_ url: URL) -> Int {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total = 0
        for case let fileURL as URL in enumerator {
            total += (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
        return total
    }
}

// MARK: - Downloads IPC helpers (called from IPCHandler)

enum Downloads {
    static func listDownloadedLayers(stateId: String) throws -> [[String: Any]] {
        let entries = try DataStore.listDownloadedLayers(stateId: stateId)
        let enc = JSONEncoder()
        enc.outputFormatting = []
        return try entries.map { entry in
            let d = try enc.encode(entry)
            return (try JSONSerialization.jsonObject(with: d) as? [String: Any]) ?? [:]
        }
    }

    static func startDownload(stateId: String, items: [[String: Any]]) async throws {
        try await DownloadActor.shared.start(stateId: stateId, items: items.map(DownloadItem.init))
    }

    static func getDownloadProgress() async -> [String: Any] {
        let p = await DownloadActor.shared.getProgress()
        let enc = JSONEncoder()
        enc.outputFormatting = []
        let d = (try? enc.encode(p)) ?? Foundation.Data()
        return (try? JSONSerialization.jsonObject(with: d) as? [String: Any]) ?? [:]
    }

    static func cancelDownload() async {
        await DownloadActor.shared.requestCancel()
    }

    static func deleteLayer(stateId: String, layerId: String) throws {
        try DataStore.deleteLayer(stateId: stateId, layerId: layerId)
    }

    static func diskUsage() throws -> [String: Any] {
        let usage = try DataStore.dataDiskUsage()
        let enc = JSONEncoder()
        let d = (try? enc.encode(usage)) ?? Foundation.Data()
        return (try? JSONSerialization.jsonObject(with: d) as? [String: Any]) ?? [:]
    }
}

// MARK: - Errors

enum DataError: LocalizedError {
    case alreadyDownloading
    case invalidURL(String)
    case httpError(Int)
    case cancelled
    case notGeoJSON
    case noFeatures
    case serviceError(String)
    case invalidId(String)
    case notDownloaded(String)

    var errorDescription: String? {
        switch self {
        case .alreadyDownloading:      return "Download already in progress"
        case .invalidURL(let u):       return "Invalid URL: \(u)"
        case .httpError(let code):     return "HTTP \(code)"
        case .cancelled:               return "cancelled"
        case .notGeoJSON:              return "server returned something other than GeoJSON"
        case .noFeatures:              return "server response has no features list"
        case .serviceError(let m):     return "map service error: \(m)"
        case .invalidId(let s):        return "Invalid id: \(s)"
        case .notDownloaded(let l):    return "\(l) is not downloaded"
        }
    }
}

// MARK: - URL exists helper

private extension URL {
    var exists: Bool { FileManager.default.fileExists(atPath: path) }
}
