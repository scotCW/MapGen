import Foundation
import WebKit

/// Serves the compiled Vite output (dist/) from the app bundle via the
/// custom `mapgen://` URL scheme so WKWebView can load local files without
/// relaxing security policies or requiring a running dev server.
class MapGenSchemeHandler: NSObject, WKURLSchemeHandler {

    // MARK: - WKURLSchemeHandler

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let requestURL = urlSchemeTask.request.url else {
            fail(urlSchemeTask, status: 400, message: "Bad request URL")
            return
        }

        // Normalise the path: bare "/" or empty → "index.html"
        var path = requestURL.path
        if path.isEmpty || path == "/" { path = "/index.html" }

        // Resolve against the dist/ directory bundled with the app.
        guard let distBase = distDirectory() else {
            fail(urlSchemeTask, status: 500, message: "Bundle resource directory not found")
            return
        }

        // Strip the leading "/" and resolve against dist/, refusing anything
        // that ends up outside it ("..", or a symlink pointing elsewhere).
        let relative = path.hasPrefix("/") ? String(path.dropFirst()) : path
        let root     = distBase.standardizedFileURL.resolvingSymlinksInPath()
        let fileURL  = root.appendingPathComponent(relative)
            .standardizedFileURL.resolvingSymlinksInPath()
        guard fileURL.path.hasPrefix(root.path + "/") else {
            fail(urlSchemeTask, status: 403, message: "Forbidden")
            return
        }

        guard
            FileManager.default.fileExists(atPath: fileURL.path),
            let data = try? Data(contentsOf: fileURL)
        else {
            fail(urlSchemeTask, status: 404, message: "File not found: \(relative)")
            return
        }

        let mime = mimeType(for: path)
        let response = HTTPURLResponse(
            url: requestURL,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Type":   mime,
                "Content-Length": "\(data.count)",
                "Content-Security-Policy": MapGenSchemeHandler.contentSecurityPolicy,
            ]
        )!

        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        // Nothing to cancel — all I/O is synchronous.
    }

    // MARK: - Helpers

    /// Same policy as the Tauri build's `app.security.csp`: the app's own
    /// scripts only, with network access limited to the public map and data
    /// services it uses.
    static let contentSecurityPolicy = WebPolicy.csp

    /// Finds the frontend build (`dist/`):
    /// - in a packaged app: `HuntingMapGenerator.app/Contents/Resources/dist`
    /// - in a `swift build` / `swift run` tree: `dist/` next to the executable
    ///   (scripts/build-swift-app.sh puts it there).
    ///
    /// SPM's `Bundle.module` isn't used: its generated accessor embeds the
    /// absolute build path (and so the builder's home folder) in the binary.
    private func distDirectory() -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let res = Bundle.main.resourceURL { candidates.append(res.appendingPathComponent("dist")) }
        if let exe = Bundle.main.executableURL {
            candidates.append(exe.deletingLastPathComponent().appendingPathComponent("dist"))
        }
        #if DEBUG
        // Run from Xcode (binary in DerivedData): use the source tree's copy,
        // which build-swift-app.sh refreshes. Debug builds only, so release
        // binaries don't embed this path.
        candidates.append(URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().appendingPathComponent("Resources/dist"))
        #endif
        return candidates.first { fm.fileExists(atPath: $0.appendingPathComponent("index.html").path) }
    }

    private func fail(_ task: WKURLSchemeTask, status: Int, message: String) {
        guard let url = task.request.url else { return }
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "text/plain"]
        )!
        task.didReceive(response)
        task.didReceive((message + "\n").data(using: .utf8)!)
        task.didFinish()
    }

    private func mimeType(for path: String) -> String {
        let ext = (path as NSString).pathExtension.lowercased()
        switch ext {
        case "html":        return "text/html; charset=utf-8"
        case "js", "mjs":  return "application/javascript"
        case "css":         return "text/css"
        case "json":        return "application/json"
        case "png":         return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif":         return "image/gif"
        case "svg":         return "image/svg+xml"
        case "ico":         return "image/x-icon"
        case "woff":        return "font/woff"
        case "woff2":       return "font/woff2"
        case "ttf":         return "font/ttf"
        case "otf":         return "font/otf"
        case "map":         return "application/json"
        case "webp":        return "image/webp"
        case "txt":         return "text/plain"
        default:            return "application/octet-stream"
        }
    }
}
