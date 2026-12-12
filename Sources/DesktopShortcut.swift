import AppKit
import ApplicationServices
import Carbon

enum DesktopFocusPolicy {
    // Finder's desktop is a scroll area directly below its application, not a window.
    static func matches(bundleID:String?,roles:[String]) -> Bool {
        guard bundleID == "com.apple.finder", roles.count >= 2 else { return false }
        let excluded:Set<String> = [kAXTextFieldRole,kAXTextAreaRole,kAXComboBoxRole,kAXWindowRole,kAXSheetRole,kAXMenuRole,kAXMenuItemRole,"AXSearchField","AXDialog"]
        guard !roles.contains(where:{excluded.contains($0)}) else { return false }
        return Array(roles.suffix(2)) == [kAXScrollAreaRole,kAXApplicationRole]
    }
    static func isDesktopFocused() -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == "com.apple.finder" else { return false }
        // If Accessibility is enabled, use Finder's focused element for an exact
        // distinction between the desktop and a Finder text field/window.
        guard AXIsProcessTrusted() else { return desktopWithoutAccessibility() }
        let app = AXUIElementCreateApplication(front.processIdentifier)
        AXUIElementSetMessagingTimeout(app,0.15)
        guard let focused = attribute(app,kAXFocusedUIElementAttribute), CFGetTypeID(focused) == AXUIElementGetTypeID() else { return false }
        var element = focused as! AXUIElement; var roles:[String] = []
        for _ in 0..<18 {
            guard let role = attribute(element,kAXRoleAttribute) as? String else { return false }; roles.append(role)
            if role == kAXApplicationRole { break }
            guard let parent = attribute(element,kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID() else { return false }
            element = parent as! AXUIElement
        }
        return matches(bundleID:front.bundleIdentifier,roles:roles)
    }
    // Carbon hotkeys can still be registered without Accessibility. In that
    // case, only claim Space when Finder has no normal on-screen window, which
    // is the macOS desktop state. Finder windows retain their usual Space key.
    private static func desktopWithoutAccessibility() -> Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String:Any]] else { return false }
        return !windows.contains { info in
            guard (info[kCGWindowOwnerName as String] as? String) == "Finder",
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let bounds = info[kCGWindowBounds as String] as? [String:Any],
                  let width = (bounds["Width"] as? NSNumber)?.doubleValue,
                  let height = (bounds["Height"] as? NSNumber)?.doubleValue else { return false }
            return width > 120 && height > 80
        }
    }
    private static func attribute(_ element:AXUIElement,_ name:String) -> CFTypeRef? {
        var value:CFTypeRef?
        return AXUIElementCopyAttributeValue(element,name as CFString,&value) == .success ? value : nil
    }
}

@MainActor final class DesktopShortcut:ObservableObject {
    @Published private(set) var permissionGranted = AXIsProcessTrusted()
    @Published private(set) var spaceRegistered = false
    @Published private(set) var registrationError = false
    var onOpen:(()->Void)?
    private var desktopHotKey:EventHotKeyRef?
    private var fallbackHotKey:EventHotKeyRef?
    private var eventHandler:EventHandlerRef?
    private var finderObserver:AXObserver?
    private var workspaceTokens:[NSObjectProtocol] = []
    private var permissionTimer:Timer?
    private var started = false
    func start() {
        guard !started else { return }; started = true
        var type = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _,event,context in
            guard let context,let event else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&id) == noErr, id.signature == 0x4C444553 else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated { Unmanaged<DesktopShortcut>.fromOpaque(context).takeUnretainedValue().pressed(id.id) }
            return noErr
        },1,&type,Unmanaged.passUnretained(self).toOpaque(),&eventHandler)
        RegisterEventHotKey(UInt32(kVK_Space),UInt32(controlKey | optionKey),EventHotKeyID(signature:0x4C444553,id:1),GetApplicationEventTarget(),0,&fallbackHotKey)
        for name in [NSWorkspace.didActivateApplicationNotification,NSWorkspace.activeSpaceDidChangeNotification,NSWorkspace.didWakeNotification] {
            workspaceTokens.append(NSWorkspace.shared.notificationCenter.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in Task { @MainActor in self?.refresh() } })
        }
        // Only trust changes are polled. Finder focus is observed through native notifications.
        permissionTimer = Timer.scheduledTimer(withTimeInterval:2,repeats:true) { [weak self] _ in Task { @MainActor in guard let self else { return }; if self.permissionGranted != AXIsProcessTrusted() { self.refresh() } } }
        permissionTimer?.tolerance = 0.5
        refresh()
    }
    func requestPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    func refresh() {
        permissionGranted = AXIsProcessTrusted()
        if permissionGranted && finderObserver == nil { observeFinder() }
        let shouldRegister = permissionGranted && DesktopFocusPolicy.isDesktopFocused()
        if shouldRegister && desktopHotKey == nil {
            let status = RegisterEventHotKey(UInt32(kVK_Space),0,EventHotKeyID(signature:0x4C444553,id:2),GetApplicationEventTarget(),0,&desktopHotKey)
            registrationError = status != noErr
        } else if !shouldRegister { unregisterSpace() }
        spaceRegistered = desktopHotKey != nil
    }
    private func observeFinder() {
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.finder").first else { return }
        var observer:AXObserver?
        guard AXObserverCreate(finder.processIdentifier,{ _,_,_,context in
            guard let context else { return }; MainActor.assumeIsolated { Unmanaged<DesktopShortcut>.fromOpaque(context).takeUnretainedValue().refresh() }
        },&observer) == .success,let observer else { return }
        let app = AXUIElementCreateApplication(finder.processIdentifier)
        AXUIElementSetMessagingTimeout(app,0.15)
        var registered = false
        for name in [kAXFocusedUIElementChangedNotification,kAXFocusedWindowChangedNotification,kAXWindowCreatedNotification] {
            let result = AXObserverAddNotification(observer,app,name as CFString,Unmanaged.passUnretained(self).toOpaque())
            registered = registered || result == .success
        }
        guard registered else { return }
        finderObserver = observer
        CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(observer),.commonModes)
    }
    private func pressed(_ id:UInt32) {
        if id == 1 { onOpen?(); return }
        guard id == 2 else { return }
        if DesktopFocusPolicy.isDesktopFocused() { unregisterSpace(); onOpen?() }
        else {
            unregisterSpace()
            let source = CGEventSource(stateID:.privateState)
            CGEvent(keyboardEventSource:source,virtualKey:CGKeyCode(kVK_Space),keyDown:true)?.post(tap:.cghidEventTap)
            CGEvent(keyboardEventSource:source,virtualKey:CGKeyCode(kVK_Space),keyDown:false)?.post(tap:.cghidEventTap)
        }
    }
    private func unregisterSpace() { if let key = desktopHotKey { UnregisterEventHotKey(key) }; desktopHotKey = nil; spaceRegistered = false }
    func stop() {
        unregisterSpace(); if let key = fallbackHotKey { UnregisterEventHotKey(key) }; fallbackHotKey = nil
        if let eventHandler { RemoveEventHandler(eventHandler) }; eventHandler = nil
        if let observer = finderObserver { CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(observer),.commonModes) }; finderObserver = nil
        for token in workspaceTokens { NSWorkspace.shared.notificationCenter.removeObserver(token) }; workspaceTokens = []
        permissionTimer?.invalidate(); permissionTimer = nil; started = false
    }
}
