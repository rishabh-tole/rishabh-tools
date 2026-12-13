/// What lock-in mode blurs. Edit these lists and rerun scripts/install.sh.
public enum Blocklist {
    /// Apps blocked outright, by bundle ID (`osascript -e 'id of app "Name"'` prints one).
    public static let apps: Set<String> = [
        "com.apple.MobileSMS", // Messages
        "net.whatsapp.WhatsApp",
        "com.hnc.Discord",
    ]

    /// A window whose title contains one of these is blocked, which catches browser tabs.
    /// Case-sensitive, so the brand spelling matches and a file like youtube-dl.py does not.
    // shortcut: matches titles, not URLs, so any window titled "…YouTube…" counts; read URLs over AppleScript if that misfires.
    public static let titles = ["YouTube", "LinkedIn", "WhatsApp", "Discord"] // the last two catch the web versions

    public static func blocks(bundleID: String?, title: String) -> Bool {
        if let bundleID, apps.contains(bundleID) { return true }
        return titles.contains { title.contains($0) }
    }
}
