import AppKit
import ApplicationServices
import ServiceManagement

// DialogSort: sets the "Group by" option of macOS open/save dialogs depending on the shown folder.
// Rules live in UserDefaults (domain de.coderchen.DialogSort):
//   rules        – dictionary folder name → menu item title, e.g. {"Downloads" = "Hinzugefügt am";}
//   defaultGroup – menu item title for all other folders, e.g. "Art"

let defaultRules = ["Downloads": "Hinzugefügt am"]
let defaultGroup = "Art"
let pollInterval: TimeInterval = 0.4

// MARK: - Accessibility helpers

func axAttr(_ el: AXUIElement, _ name: String) -> AnyObject? {
    var value: AnyObject?
    return AXUIElementCopyAttributeValue(el, name as CFString, &value) == .success ? value : nil
}

func axString(_ el: AXUIElement, _ name: String) -> String? {
    guard let v = axAttr(el, name), CFGetTypeID(v) == CFStringGetTypeID() else { return nil }
    return v as? String
}

func axChildren(_ el: AXUIElement) -> [AXUIElement] {
    (axAttr(el, kAXChildrenAttribute) as? [AXUIElement]) ?? []
}

/// Depth-limited search that never descends into web content.
func axFind(_ el: AXUIElement, maxDepth: Int, where match: (AXUIElement) -> Bool) -> AXUIElement? {
    if match(el) { return el }
    if maxDepth == 0 || axString(el, kAXRoleAttribute) == "AXWebArea" { return nil }
    for child in axChildren(el) {
        if let hit = axFind(child, maxDepth: maxDepth - 1, where: match) { return hit }
    }
    return nil
}

func hasIdentifier(_ id: String) -> (AXUIElement) -> Bool {
    { axString($0, kAXIdentifierAttribute) == id }
}

// MARK: - Dialog handling

struct Dialog {
    let element: AXUIElement
    let folder: String
    let groupButton: AXUIElement
}

final class DialogWatcher {
    private var timer: Timer?
    private var lastDialog: AXUIElement?
    private var lastApplied: String?
    private var lastFolder: String?
    var enabled = true

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in self?.tick() }
    }

    private func tick() {
        guard enabled, AXIsProcessTrusted(),
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != getpid(),
              let dialog = findDialog(in: AXUIElementCreateApplication(app.processIdentifier)) else {
            lastDialog = nil
            return
        }

        let isNewDialog = lastDialog.map { !CFEqual($0, dialog.element) } ?? true
        if isNewDialog {
            lastDialog = dialog.element
            lastApplied = nil
            lastFolder = nil
        }
        guard dialog.folder != lastFolder else { return }
        lastFolder = dialog.folder

        let target = groupFor(folder: dialog.folder)
        // The app persists the grouping per app, so after the first change in a dialog we only
        // touch the menu again when the target differs; a manual choice in the same dialog stays.
        guard target != lastApplied else { return }
        if select(item: target, via: dialog.groupButton) {
            lastApplied = target
        }
    }

    private func findDialog(in app: AXUIElement) -> Dialog? {
        let windows = (axAttr(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        for window in windows {
            // Dialogs are either sheets attached to a window or standalone panel windows.
            let candidates = axChildren(window).filter { axString($0, kAXRoleAttribute) == "AXSheet" } + [window]
            for candidate in candidates {
                guard let wherePopup = axFind(candidate, maxDepth: 4, where: hasIdentifier("where popup")),
                      let groupButton = axFind(candidate, maxDepth: 4, where: hasIdentifier("Group or Sort By")),
                      let folder = axString(wherePopup, kAXValueAttribute) else { continue }
                return Dialog(element: candidate, folder: folder, groupButton: groupButton)
            }
        }
        return nil
    }

    private func select(item title: String, via button: AXUIElement) -> Bool {
        guard AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else { return false }
        var menu: AXUIElement?
        for _ in 0..<10 where menu == nil {
            Thread.sleep(forTimeInterval: 0.03)
            menu = axFind(button, maxDepth: 1) { axString($0, kAXRoleAttribute) == "AXMenu" }
        }
        guard let menu else { return false }
        guard let item = axChildren(menu).first(where: { axString($0, kAXTitleAttribute) == title }) else {
            NSLog("DialogSort: menu item '%@' not found", title)
            AXUIElementPerformAction(menu, kAXCancelAction as CFString)
            return false
        }
        return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
    }

    private func groupFor(folder: String) -> String {
        let defaults = UserDefaults.standard
        let rules = defaults.dictionary(forKey: "rules") as? [String: String] ?? defaultRules
        return rules[folder] ?? defaults.string(forKey: "defaultGroup") ?? defaultGroup
    }
}

// MARK: - Menu bar app

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let watcher = DialogWatcher()
    private var statusItem: NSStatusItem!
    private let permissionItem = NSMenuItem(title: "", action: #selector(openAccessibilitySettings), keyEquivalent: "")
    private let enabledItem = NSMenuItem(title: "Aktiv", action: #selector(toggleEnabled), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Bei Anmeldung starten", action: #selector(toggleLogin), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(prompt)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "arrow.up.arrow.down.square", accessibilityDescription: "DialogSort")

        let menu = NSMenu()
        menu.delegate = self
        for item in [permissionItem, enabledItem, loginItem] { item.target = self }
        menu.addItem(permissionItem)
        menu.addItem(.separator())
        menu.addItem(enabledItem)
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu

        watcher.start()
    }

    @objc private func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func toggleEnabled() {
        watcher.enabled.toggle()
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            NSLog("DialogSort: login item change failed: %@", error.localizedDescription)
        }
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        let trusted = AXIsProcessTrusted()
        permissionItem.title = trusted ? "Bedienungshilfen: freigegeben" : "Bedienungshilfen freigeben …"
        permissionItem.isEnabled = !trusted
        enabledItem.state = watcher.enabled ? .on : .off
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
