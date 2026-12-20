import Foundation

/// A link to one look on the Filter Market: `https://bokkiyaw.com/f/<id>`. Opened on a phone with the app, it opens the
/// market on that look's card (a universal link, once the App ID has Associated Domains); anywhere else the website shows a
/// card with the look's before and after photos and a link to the App Store (`site/f/` in the website's repository).
enum FilterLink {
    static let host = "bokkiyaw.com"
    /// The app's own address for a look, `bokkifilter://f/<id>`: for a browser inside another app (KakaoTalk) that does not
    /// hand the site's links to the app. Declared in `project.yml` (CFBundleURLTypes). The app never shares it.
    static let scheme = "bokkifilter"
    static let byoaScheme = "bokki-byoa-filter"
    private static let hosts: Set<String> = [host, "www.\(host)"]

    /// An exact, parameter-free address to open the existing AI Agents settings.
    static func isBYOAConnect(_ url: URL) -> Bool {
        url.absoluteString == "\(byoaScheme)://connect"
    }

    /// The link for a market filter id (24 hex digits, as the server makes them); nil for anything else.
    static func url(for id: String) -> URL? {
        guard isFilterID(id) else { return nil }
        return URL(string: "https://\(host)/f/\(id)")
    }

    /// The market filter a link names: the app's own address, or https on the site's own host, the path `/f/<id>` (a closing slash allowed). A query
    /// or fragment a messenger adds is ignored; any other host, scheme or path is not a filter link.
    static func filterID(from url: URL) -> String? {
        if url.scheme?.lowercased() == scheme {
            guard url.host()?.lowercased() == "f", url.port == nil, url.user() == nil else { return nil }
            let parts = url.path(percentEncoded: true).split(separator: "/", omittingEmptySubsequences: true)
            return parts.count == 1 ? validID(parts[0]) : nil
        }
        guard url.scheme?.lowercased() == "https", let host = url.host()?.lowercased(), hosts.contains(host),
              url.port == nil || url.port == 443 else { return nil }
        let parts = url.path(percentEncoded: true).split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count == 2, parts[0] == "f" else { return nil }
        return validID(parts[1])
    }

    private static func validID(_ text: Substring) -> String? {
        let id = text.lowercased()
        return isFilterID(id) ? id : nil
    }

    static func isFilterID(_ id: String) -> Bool {
        id.count == 24 && id.allSatisfy { $0.isASCII && $0.isHexDigit && !$0.isUppercase }
    }
}
