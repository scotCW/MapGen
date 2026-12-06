import Foundation

/// Content Security Policy for the web view. Keep it in step with
/// `app.security.csp` in src-tauri/tauri.conf.json.
///
/// The page may only run its own scripts and talk to the public services the
/// frontend calls directly: USGS basemap tiles, Census TIGERweb county
/// boundaries and OpenStreetMap Nominatim place search. Layer downloads run in
/// native code (Data.swift), not in the page, so their hosts aren't listed. A
/// new tile source in public/regions/*.json needs its host added here.
enum WebPolicy {
    static let hosts = [
        "https://basemap.nationalmap.gov",
        "https://tigerweb.geo.census.gov",
        "https://nominatim.openstreetmap.org",
    ].joined(separator: " ")

    static let csp = [
        "default-src 'self'",
        "script-src 'self'",
        "style-src 'self' 'unsafe-inline'",
        "img-src 'self' data: blob: \(hosts)",
        "connect-src 'self' data: blob: \(hosts)",
        "worker-src 'self' blob:",
        "font-src 'self' data:",
        "object-src 'none'",
        "base-uri 'self'",
        "form-action 'none'",
    ].joined(separator: "; ")
}
