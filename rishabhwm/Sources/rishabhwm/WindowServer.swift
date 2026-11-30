import CoreGraphics
import Foundation
import RishabhWMCore

/// The public CoreGraphics window list: every window WindowServer has, on any Space, including
/// minimized ones and those of hidden apps. A closed window drops out of it right away, even when
/// its app never sends the Accessibility "destroyed" notification.
enum WindowServer {
    /// Layer of every existing window (0 = normal). Nil if WindowServer can't be asked.
    static func layers() -> [WindowID: Int]? {
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]]
        else { return nil }
        return list.reduce(into: [WindowID: Int]()) { result, info in
            guard let number = info[kCGWindowNumber as String] as? NSNumber,
                  let layer = info[kCGWindowLayer as String] as? NSNumber
            else { return }
            result[number.uint32Value] = layer.intValue
        }
    }
}
