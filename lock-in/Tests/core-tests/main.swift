import Foundation
import LockInCore

var failures = 0
func check(_ ok: Bool, _ name: String) {
    if !ok { failures += 1; print("✗ \(name)") }
}

check(Blocklist.blocks(bundleID: "com.apple.MobileSMS", title: ""), "Messages app is blocked")
check(Blocklist.blocks(bundleID: "com.vivaldi.Vivaldi", title: "lofi beats - YouTube - Vivaldi"), "YouTube tab is blocked")
check(Blocklist.blocks(bundleID: "com.google.Chrome", title: "(3) Feed | LinkedIn"), "LinkedIn tab is blocked")
check(Blocklist.blocks(bundleID: "net.whatsapp.WhatsApp", title: ""), "WhatsApp app is blocked")
check(Blocklist.blocks(bundleID: "com.hnc.Discord", title: ""), "Discord app is blocked")
check(Blocklist.blocks(bundleID: "com.vivaldi.Vivaldi", title: "(2) WhatsApp - Vivaldi"), "WhatsApp Web is blocked")
check(Blocklist.blocks(bundleID: "com.google.Chrome", title: "Discord | #general | FTC"), "Discord in a browser is blocked")
check(!Blocklist.blocks(bundleID: "com.google.Chrome", title: "CIS 1210 – Canvas"), "other tabs pass")
check(!Blocklist.blocks(bundleID: "com.microsoft.VSCode", title: "youtube-dl.py"), "lowercase file names pass")
check(!Blocklist.blocks(bundleID: nil, title: ""), "nothing in front passes")

print(failures == 0 ? "✓ all tests passed" : "\(failures) failure(s)")
exit(failures == 0 ? 0 : 1)
