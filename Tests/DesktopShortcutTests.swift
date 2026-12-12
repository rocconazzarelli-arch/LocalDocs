import Foundation
import ApplicationServices

@main struct DesktopShortcutTests {
    static func expect(_ result:Bool,_ message:String) { precondition(result,message); print("PASS: "+message) }
    @MainActor static func main() {
        let desktop = [kAXGroupRole,kAXScrollAreaRole,kAXApplicationRole]
        expect(DesktopFocusPolicy.matches(bundleID:"com.apple.finder",roles:desktop),"Space enabled for Finder desktop")
        expect(DesktopFocusPolicy.matches(bundleID:"com.apple.finder",roles:[kAXImageRole]+desktop),"Space enabled with a desktop file selected")
        expect(!DesktopFocusPolicy.matches(bundleID:"com.apple.finder",roles:[kAXTextFieldRole]+desktop),"Space preserved while renaming a desktop file")
        expect(!DesktopFocusPolicy.matches(bundleID:"com.apple.finder",roles:[kAXGroupRole,kAXScrollAreaRole,kAXWindowRole,kAXApplicationRole]),"Space preserved in a Finder window")
        expect(!DesktopFocusPolicy.matches(bundleID:"com.apple.finder",roles:[kAXMenuItemRole,kAXMenuRole,kAXApplicationRole]),"Space preserved in Finder menus")
        expect(!DesktopFocusPolicy.matches(bundleID:"com.apple.TextEdit",roles:desktop),"Space preserved in other apps")
        expect(!DesktopFocusPolicy.matches(bundleID:nil,roles:[]),"Unknown focus never captures Space")
        print("ALL DESKTOP SHORTCUT POLICY CHECKS PASSED")
    }
}
