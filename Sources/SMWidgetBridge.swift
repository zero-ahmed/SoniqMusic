import Foundation
import WidgetKit

@objc public class SMWidgetBridge: NSObject {
    @objc public static func reloadAll() {
        if #available(iOS 14.0, *) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
