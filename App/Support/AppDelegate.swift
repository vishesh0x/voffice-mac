import AppKit
import VofficeKit

/// The app: AppKit life cycle, so documents are real NSDocuments (autosave, Versions, tabs, title-bar rename) and the
/// menu bar works through the responder chain (guide sections 4 and 12).
@main
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // The document controller must exist before the shared one is asked for, so that it is the shared one.
        _ = VofficeDocumentController()
        #if DEBUG
        Diagnostics.startWatchdog()
        #endif
        Prefs.register()
        Prefs.applyAppearance()
        NSApp.mainMenu = MainMenu.build()
        NSWindow.allowsAutomaticWindowTabbing = true
        for name in [NSWindow.didBecomeMainNotification, NSWindow.didResignMainNotification, NSWindow.willCloseNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(mainWindowChanged(_:)), name: name, object: nil)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Windows that the system restores, or files opened from Finder, arrive after launch; open the Library only
        // when none came.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if Prefs.opensLibraryAtLaunch, NSDocumentController.shared.documents.isEmpty,
               !NSApp.windows.contains(where: { $0.isVisible }) {
                self.showLibrary(nil)
            }
        }
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showLibrary(nil) }
        return true
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "Library", action: #selector(showLibrary(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "New Document", action: #selector(newBlankDocument(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "New Spreadsheet", action: #selector(newBlankSpreadsheet(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "New Presentation", action: #selector(newBlankPresentation(_:)), keyEquivalent: "")
        return menu
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    // MARK: Commands that work with no document open

    #if DEBUG
    /// Debug > Open Test Windows (debug builds only).
    @objc func openTestWindows(_ sender: Any?) { Diagnostics.openTestWindows() }
    #endif

    /// Help > Keyboard Shortcuts: the shortcuts of the menus, in one window (guide 12).
    @objc func showShortcuts(_ sender: Any?) {
        var lines: [String] = []
        func walk(_ menu: NSMenu, _ path: String) {
            for item in menu.items {
                if let sub = item.submenu { walk(sub, path.isEmpty ? item.title : "\(path) › \(item.title)"); continue }
                guard !item.keyEquivalent.isEmpty, !item.isHidden else { continue }
                var keys = ""
                let mods = item.keyEquivalentModifierMask
                if mods.contains(.control) { keys += "⌃" }
                if mods.contains(.option) { keys += "⌥" }
                if mods.contains(.shift) { keys += "⇧" }
                if mods.contains(.command) { keys += "⌘" }
                keys += item.keyEquivalent.uppercased()
                lines.append("\(keys)\t\(path) › \(item.title)")
            }
        }
        if let main = NSApp.mainMenu { walk(main, "") }
        let alert = NSAlert()
        alert.messageText = "Keyboard Shortcuts"
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 460, height: 360))
        text.string = lines.joined(separator: "\n")
        text.font = BrandFont.data
        text.isEditable = false
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 460, height: 360))
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        alert.accessoryView = scroll
        alert.runModal()
    }

    /// Help > Third-Party Licences: the font licences bundled in the app (OFL).
    @objc func showLicences(_ sender: Any?) {
        let names = ["PaperMono-OFL", "PaperMono-LICENSE", "AtkinsonHyperlegibleNext-OFL"]
        let text = names.compactMap { name -> String? in
            guard let url = Bundle.main.url(forResource: name, withExtension: "txt"),
                  let body = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            return "\(name)\n\n\(body)"
        }.joined(separator: "\n\n———\n\n")
        let alert = NSAlert()
        alert.messageText = "Third-Party Licences"
        alert.informativeText = "Paper Mono and Atkinson Hyperlegible Next are under the SIL Open Font License 1.1."
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 320))
        view.string = text.isEmpty ? "The licence files are in docs/licenses in the source." : text
        view.isEditable = false
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 480, height: 320))
        scroll.documentView = view
        scroll.hasVerticalScroller = true
        alert.accessoryView = scroll
        alert.runModal()
    }

    /// Voffice > Settings… (Cmd+,).
    @objc func showSettings(_ sender: Any?) {
        SettingsWindowController.shared.show(sender)
    }

    /// Window > Library (Shift+Cmd+L).
    @objc func showLibrary(_ sender: Any?) {
        LibraryWindowController.shared.showWindow(sender)
        LibraryWindowController.shared.window?.makeKeyAndOrderFront(sender)
    }

    /// File > New… (Cmd+N): the template chooser on the Library.
    @objc func newFromTemplate(_ sender: Any?) {
        showLibrary(sender)
        NotificationCenter.default.post(name: .vofficeShowTemplates, object: nil)
    }

    /// File > New Blank (Opt+Cmd+N): a blank file of the kind made last, with no chooser.
    @objc func newBlank(_ sender: Any?) { DocumentFactory.newBlank(DocumentFactory.lastFamily) }

    /// File > New Blank names the kind it makes; the Slide, Play and Tools menus follow the main window's kind.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(newBlank(_:)) {
            item.title = "New Blank \(DocumentFactory.label(DocumentFactory.lastFamily))"
        }
        return true
    }

    @objc private func mainWindowChanged(_ note: Notification) {
        // Read the main window after AppKit has finished the change.
        DispatchQueue.main.async {
            let family = (NSApp.mainWindow?.windowController?.document as? VofficeDocument).map { type(of: $0).family }
            MainMenu.showMenus(for: family)
        }
    }
    @objc func newBlankDocument(_ sender: Any?) { DocumentFactory.newBlank(.document) }
    @objc func newBlankSpreadsheet(_ sender: Any?) { DocumentFactory.newBlank(.sheet) }
    @objc func newBlankPresentation(_ sender: Any?) { DocumentFactory.newBlank(.slides) }
}

/// The document controller: every Voffice document class is in Info.plist, so opening, Open Recent, restoring
/// windows and the Finder all work through AppKit.
final class VofficeDocumentController: NSDocumentController {
    // File > New (the plain AppKit action) asks for the template chooser instead of an untitled file of the first type.
    override func newDocument(_ sender: Any?) {
        (NSApp.delegate as? AppDelegate)?.newFromTemplate(sender)
    }

    // A file that the core opens as a copy becomes an untitled document, so that a save never writes over it.
    override func makeDocument(withContentsOf url: URL, ofType typeName: String) throws -> NSDocument {
        let document = try super.makeDocument(withContentsOf: url, ofType: typeName)
        OpenedDates.mark(url)
        (document as? VofficeDocument)?.becomeCopyIfNeeded()
        return document
    }
}
