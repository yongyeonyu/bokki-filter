import Foundation

/// A link to one look on the Filter Market: `https://bokkiyaw.com/f/<id>`. Opened on a phone with the app, it opens the
/// market on that look's card (a universal link, once the App ID has Associated Domains); anywhere else the website shows a
/// card with the look's before and after photos and a link to the App Store (`site/f/` in the website's repository).
enum FilterLink {
    static let host = "bokkiyaw.com"
    private static let hosts: Set<String> = [host, "www.\(host)"]

    /// The link for a market filter id (24 hex digits, as the server makes them); nil for anything else.
    static func url(for id: String) -> URL? {
        guard isFilterID(id) else { return nil }
        return URL(string: "https://\(host)/f/\(id)")
    }

    /// The market filter a link names: https on the site's own host, the path `/f/<id>` (a closing slash allowed). A query
    /// or fragment a messenger adds is ignored; any other host, scheme or path is not a filter link.
    static func filterID(from url: URL) -> String? {
        guard url.scheme?.lowercased() == "https", let host = url.host()?.lowercased(), hosts.contains(host),
              url.port == nil || url.port == 443 else { return nil }
        let parts = url.path(percentEncoded: true).split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count == 2, parts[0] == "f" else { return nil }
        let id = String(parts[1]).lowercased()
        return isFilterID(id) ? id : nil
    }

    static func isFilterID(_ id: String) -> Bool {
        id.count == 24 && id.allSatisfy { $0.isASCII && $0.isHexDigit && !$0.isUppercase }
    }
}
