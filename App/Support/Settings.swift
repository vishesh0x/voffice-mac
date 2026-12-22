import AppKit
import SwiftUI

/// The app settings (guide section 11), kept in UserDefaults. The keys are also the @AppStorage keys of the views.
enum Prefs {
    static let autosave = "AutosaveInPlace"
    static let askBeforeLoss = "AskBeforeLossySave"
    static let listTextSize = "ListTextSize"
    static let libraryAtLaunch = "OpenLibraryWhenEmpty"
    static let appearance = "Appearance"
    static let newFileFolder = "NewFileFolder"
    static let fadeWhenReduceMotion = "FadeWhenReduceMotion"
    static let usePresenterDisplay = "UsePresenterDisplay"

    static func register() {
        UserDefaults.standard.register(defaults: [
            autosave: true, askBeforeLoss: true, listTextSize: 1, libraryAtLaunch: true, appearance: 0,
            fadeWhenReduceMotion: true, usePresenterDisplay: true,
        ])
    }

    static var autosaves: Bool { UserDefaults.standard.bool(forKey: autosave) }
    static var asksBeforeLoss: Bool { UserDefaults.standard.bool(forKey: askBeforeLoss) }
    static var opensLibraryAtLaunch: Bool { UserDefaults.standard.bool(forKey: libraryAtLaunch) }

    /// The folder that the save panel shows first for a new file, or nil for the system's choice.
    static var newFilesFolder: URL? {
        guard let path = UserDefaults.standard.string(forKey: newFileFolder), !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// Text size in lists: 0 small (11 pt), 1 medium (13 pt), 2 large (15 pt). The Library scales its names, data
    /// and body text together by this factor.
    static func listScale(_ size: Int) -> CGFloat {
        switch size {
        case 0: return 11.0 / 13.0
        case 2: return 15.0 / 13.0
        default: return 1
        }
    }

    /// Appearance: 0 as the system, 1 light, 2 dark.
    static func applyAppearance() {
        switch UserDefaults.standard.integer(forKey: appearance) {
        case 1: NSApp.appearance = NSAppearance(named: .aqua)
        case 2: NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }
}

/// Voffice > Settings (Cmd+,): one window with toolbar tabs, as in the HIG. Standard forms with no own styling.
final class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()

    private init() {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.addTabViewItem(Self.tab("General", symbol: "gearshape", GeneralSettings()))
        tabs.addTabViewItem(Self.tab("Appearance", symbol: "paintbrush", AppearanceSettings()))
        tabs.addTabViewItem(Self.tab("Privacy", symbol: "hand.raised", PrivacySettings()))
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.title = "General"
        window.setFrameAutosaveName("VofficeSettings")
        super.init(window: window)
    }

    required init?(coder: NSCoder) { nil }

    private static func tab<V: View>(_ title: String, symbol: String, _ view: V) -> NSTabViewItem {
        let host = NSHostingController(rootView: view.frame(width: 560).fixedSize(horizontal: false, vertical: true))
        host.sizingOptions = .preferredContentSize
        host.title = title
        let item = NSTabViewItem(viewController: host)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        return item
    }

    @objc func show(_ sender: Any?) {
        window?.center()
        showWindow(sender)
        window?.makeKeyAndOrderFront(sender)
    }
}

private struct GeneralSettings: View {
    @AppStorage(Prefs.newFileFolder) private var folder = ""
    @AppStorage(Prefs.autosave) private var autosave = true
    @AppStorage(Prefs.askBeforeLoss) private var askBeforeLoss = true
    @AppStorage(Prefs.listTextSize) private var listTextSize = 1
    @AppStorage(Prefs.libraryAtLaunch) private var libraryAtLaunch = true

    var body: some View {
        Form {
            Section {
                LabeledContent("Default location for new files") {
                    HStack {
                        Text(folder.isEmpty ? "Chosen by macOS" : (folder as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1).truncationMode(.middle)
                        Button("Choose…", action: chooseFolder)
                    }
                }
            }
            Section {
                Toggle("Save changes automatically", isOn: $autosave)
                Toggle("Ask before saving a file that can lose content", isOn: $askBeforeLoss)
            } footer: {
                Text("A change to automatic saving applies to documents that you open after the change.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                Picker("Text size in lists", selection: $listTextSize) {
                    Text("Small").tag(0)
                    Text("Medium").tag(1)
                    Text("Large").tag(2)
                }
                Toggle("Open Library when no documents are open", isOn: $libraryAtLaunch)
            }
            Section {
                LabeledContent("App language") {
                    Button("Language & Region…", action: openLanguageSettings)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url { folder = url.path }
    }

    private func openLanguageSettings() {
        let pane = URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension")!
        if !NSWorkspace.shared.open(pane) {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
        }
    }
}

private struct AppearanceSettings: View {
    @AppStorage(Prefs.appearance) private var appearance = 0
    @AppStorage(Prefs.fadeWhenReduceMotion) private var fade = true

    var body: some View {
        Form {
            Picker("Appearance", selection: $appearance) {
                Text("System").tag(0)
                Text("Light").tag(1)
                Text("Dark").tag(2)
            }
            .pickerStyle(.radioGroup)
            Toggle("Play slide transitions as a fade when Reduce Motion is on", isOn: $fade)
        }
        .formStyle(.grouped)
        .onChange(of: appearance) { Prefs.applyAppearance() }
    }
}

private struct PrivacySettings: View {
    var body: some View {
        Form {
            Text("Voffice has no internet access. Your files stay on this Mac.")
        }
        .formStyle(.grouped)
    }
}
