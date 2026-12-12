import Foundation

/// Picks the Mac update from GitHub's list of releases.
public enum MacRelease {
    /// The newest published "mac-v<version>" release with a Dayline-mac zip. GitHub doesn't list releases
    /// newest first (it put 1.3.9 and 1.3.8 above 1.3.10), so every release is compared by version.
    public static func newest(in list: [[String: Any]]) -> (version: String, url: URL, notes: String)? {
        var best: (version: String, url: URL, notes: String)?
        for rel in list {
            guard (rel["draft"] as? Bool) != true, (rel["prerelease"] as? Bool) != true,
                  let tag = rel["tag_name"] as? String, tag.hasPrefix("mac-v"),
                  let assets = rel["assets"] as? [[String: Any]],
                  let asset = assets.first(where: { let n = ($0["name"] as? String) ?? ""; return n.hasPrefix("Dayline-mac") && n.hasSuffix(".zip") }),
                  let url = (asset["browser_download_url"] as? String).flatMap(URL.init(string:)) else { continue }
            let version = String(tag.dropFirst(5))
            if best.map({ isNewer(version, than: $0.version) }) ?? true { best = (version, url, (rel["body"] as? String) ?? "") }
        }
        return best
    }

    public static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }
}
