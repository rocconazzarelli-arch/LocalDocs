import AppKit
import ApplicationServices

func attr(_ e:AXUIElement,_ name:String) -> CFTypeRef? { var value:CFTypeRef?; let error = AXUIElementCopyAttributeValue(e,name as CFString,&value); return error == .success ? value : nil }
@main struct DesktopProbe {
    static func main() {
        print("Trusted",AXIsProcessTrusted(),"Front",NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none")
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.finder").first else { return }
        let app = AXUIElementCreateApplication(finder.processIdentifier)
        var focused:CFTypeRef?
        let result = AXUIElementCopyAttributeValue(app,kAXFocusedUIElementAttribute as CFString,&focused)
        print("Focus result",result.rawValue)
        if let focused,CFGetTypeID(focused) == AXUIElementGetTypeID() {
            var element = focused as! AXUIElement
            for _ in 0..<15 {
                print("Role",attr(element,kAXRoleAttribute) ?? "none" as CFString,"Subrole",attr(element,kAXSubroleAttribute) ?? "none" as CFString,"Description",attr(element,kAXDescriptionAttribute) ?? "none" as CFString)
                guard let parent = attr(element,kAXParentAttribute),CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }; element = parent as! AXUIElement
            }
        }
        var window:CFTypeRef?
        print("Window result",AXUIElementCopyAttributeValue(app,kAXFocusedWindowAttribute as CFString,&window).rawValue)
    }
}
