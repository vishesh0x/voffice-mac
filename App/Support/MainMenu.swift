import AppKit
import VofficeKit

/// The menu bar, built in code (guide section 12). Items send their actions down the responder chain, so each window
/// kind answers the ones that apply to it and AppKit disables the rest.
enum MainMenu {
    /// The menus that show only in their own kind of window (guide 12): Slide and Play for slides, Tools for PDF.
    static var slideItem: NSMenuItem?
    static var playItem: NSMenuItem?
    static var toolsItem: NSMenuItem?

    /// Shows the menus of the main window's kind and hides the others.
    static func showMenus(for family: DocumentFamily?) {
        slideItem?.isHidden = family != .slides
        playItem?.isHidden = family != .slides
        toolsItem?.isHidden = family != .pdf
    }

    static func build() -> NSMenu {
        let main = NSMenu()
        main.addItem(submenu(appMenu()))
        main.addItem(submenu(fileMenu()))
        main.addItem(submenu(editMenu()))
        main.addItem(submenu(formatMenu()))
        main.addItem(submenu(viewMenu()))
        slideItem = submenu(slideMenu())
        playItem = submenu(playMenu())
        toolsItem = submenu(toolsMenu())
        for item in [slideItem, playItem, toolsItem] {
            item?.isHidden = true
            if let item { main.addItem(item) }
        }
        let window = windowMenu()
        main.addItem(submenu(window))
        NSApp.windowsMenu = window
        let help = NSMenu(title: "Help")
        help.addItem(item("Keyboard Shortcuts", #selector(AppDelegate.showShortcuts(_:)), "/", [.command]))
        help.addItem(item("Third-Party Licences", #selector(AppDelegate.showLicences(_:))))
        main.addItem(submenu(help))
        NSApp.helpMenu = help
        #if DEBUG
        let debug = NSMenu(title: "Debug")
        debug.addItem(item("Open Test Windows", #selector(AppDelegate.openTestWindows(_:))))
        main.addItem(submenu(debug))
        #endif
        return main
    }

    static func submenu(_ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    static func item(_ title: String, _ action: Selector?, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command,
                     tag: Int = 0) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.keyEquivalentModifierMask = key.isEmpty ? [] : mods
        i.tag = tag
        return i
    }

    static func appMenu() -> NSMenu {
        let m = NSMenu(title: "Voffice")
        m.addItem(item("About Voffice", #selector(NSApplication.orderFrontStandardAboutPanel(_:))))
        m.addItem(.separator())
        m.addItem(item("Settings…", #selector(StandardActions.showSettings(_:)), ","))
        m.addItem(.separator())
        let services = NSMenu(title: "Services")
        m.addItem(submenu(services))
        NSApp.servicesMenu = services
        m.addItem(.separator())
        m.addItem(item("Hide Voffice", #selector(NSApplication.hide(_:)), "h"))
        m.addItem(item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]))
        m.addItem(item("Show All", #selector(NSApplication.unhideAllApplications(_:))))
        m.addItem(.separator())
        m.addItem(item("Quit Voffice", #selector(NSApplication.terminate(_:)), "q"))
        return m
    }

    static func fileMenu() -> NSMenu {
        let m = NSMenu(title: "File")
        m.addItem(item("New…", #selector(StandardActions.newDocument(_:)), "n"))
        // The title names the kind (AppDelegate.validateMenuItem): "New Blank Document".
        m.addItem(item("New Blank Document", #selector(AppDelegate.newBlank(_:)), "n", [.command, .option]))
        let newKinds = NSMenu(title: "New Blank")
        newKinds.addItem(item("Document", #selector(AppDelegate.newBlankDocument(_:))))
        newKinds.addItem(item("Spreadsheet", #selector(AppDelegate.newBlankSpreadsheet(_:))))
        newKinds.addItem(item("Presentation", #selector(AppDelegate.newBlankPresentation(_:))))
        m.addItem(submenu(newKinds))
        m.addItem(item("Open…", #selector(StandardActions.openDocument(_:)), "o"))
        // AppKit adds its own Open Recent menu (with Clear Menu) after Open… in a document app. A second one here
        // showed twice on macOS 27.
        m.addItem(.separator())
        m.addItem(item("Close", #selector(NSWindow.performClose(_:)), "w"))
        m.addItem(item("Save", #selector(StandardActions.saveDocument(_:)), "s"))
        m.addItem(item("Duplicate", #selector(StandardActions.duplicateDocument(_:)), "s", [.command, .shift]))
        m.addItem(item("Save As…", #selector(StandardActions.saveDocumentAs(_:)), "s", [.command, .shift, .option]))
        m.addItem(item("Rename…", #selector(StandardActions.renameDocument(_:))))
        m.addItem(item("Move To…", #selector(StandardActions.moveDocument(_:))))
        let revert = NSMenu(title: "Revert To")
        revert.addItem(item("Last Saved Version", #selector(StandardActions.revertDocumentToSaved(_:))))
        revert.addItem(item("Browse All Versions…", #selector(StandardActions.browseDocumentVersions(_:))))
        m.addItem(submenu(revert))
        m.addItem(.separator())
        m.addItem(item("Show in Finder", #selector(VofficeDocument.showInFinder(_:)), "r", [.command, .shift]))
        m.addItem(.separator())
        m.addItem(item("Page Setup…", #selector(StandardActions.runPageLayout(_:)), "p", [.command, .shift]))
        m.addItem(item("Print…", #selector(StandardActions.printDocument(_:)), "p"))
        return m
    }

    static func editMenu() -> NSMenu {
        let m = NSMenu(title: "Edit")
        m.addItem(item("Undo", #selector(StandardActions.undo(_:)), "z"))
        m.addItem(item("Redo", #selector(StandardActions.redo(_:)), "z", [.command, .shift]))
        m.addItem(.separator())
        m.addItem(item("Cut", #selector(StandardActions.cut(_:)), "x"))
        m.addItem(item("Copy", #selector(StandardActions.copy(_:)), "c"))
        m.addItem(item("Paste", #selector(StandardActions.paste(_:)), "v"))
        m.addItem(item("Paste and Match Style", #selector(StandardActions.pasteAsPlainText(_:)), "v", [.command, .shift, .option]))
        m.addItem(item("Delete", #selector(StandardActions.delete(_:))))
        m.addItem(item("Select All", #selector(StandardActions.selectAll(_:)), "a"))
        m.addItem(.separator())
        let find = NSMenu(title: "Find")
        find.addItem(item("Find…", #selector(StandardActions.performTextFinderAction(_:)), "f",
                          tag: NSTextFinder.Action.showFindInterface.rawValue))
        find.addItem(item("Find and Replace…", #selector(StandardActions.performTextFinderAction(_:)), "f", [.command, .option],
                          tag: NSTextFinder.Action.showReplaceInterface.rawValue))
        find.addItem(item("Find Next", #selector(StandardActions.performTextFinderAction(_:)), "g",
                          tag: NSTextFinder.Action.nextMatch.rawValue))
        find.addItem(item("Find Previous", #selector(StandardActions.performTextFinderAction(_:)), "g", [.command, .shift],
                          tag: NSTextFinder.Action.previousMatch.rawValue))
        find.addItem(item("Use Selection for Find", #selector(StandardActions.performTextFinderAction(_:)), "e",
                          tag: NSTextFinder.Action.setSearchString.rawValue))
        find.addItem(item("Jump to Selection", #selector(StandardActions.centerSelectionInVisibleArea(_:)), "j"))
        m.addItem(submenu(find))
        let spelling = NSMenu(title: "Spelling and Grammar")
        spelling.addItem(item("Show Spelling and Grammar", #selector(StandardActions.showGuessPanel(_:)), ":"))
        spelling.addItem(item("Check Document Now", #selector(StandardActions.checkSpelling(_:)), ";"))
        spelling.addItem(.separator())
        spelling.addItem(item("Check Spelling While Typing", #selector(StandardActions.toggleContinuousSpellChecking(_:))))
        spelling.addItem(item("Check Grammar With Spelling", #selector(StandardActions.toggleGrammarChecking(_:))))
        spelling.addItem(item("Correct Spelling Automatically", #selector(StandardActions.toggleAutomaticSpellingCorrection(_:))))
        m.addItem(submenu(spelling))
        let subs = NSMenu(title: "Substitutions")
        subs.addItem(item("Show Substitutions", #selector(StandardActions.orderFrontSubstitutionsPanel(_:))))
        subs.addItem(.separator())
        subs.addItem(item("Smart Copy/Paste", #selector(StandardActions.toggleSmartInsertDelete(_:))))
        subs.addItem(item("Smart Quotes", #selector(StandardActions.toggleAutomaticQuoteSubstitution(_:))))
        subs.addItem(item("Smart Dashes", #selector(StandardActions.toggleAutomaticDashSubstitution(_:))))
        subs.addItem(item("Smart Links", #selector(StandardActions.toggleAutomaticLinkDetection(_:))))
        subs.addItem(item("Text Replacement", #selector(StandardActions.toggleAutomaticTextReplacement(_:))))
        m.addItem(submenu(subs))
        let trans = NSMenu(title: "Transformations")
        trans.addItem(item("Make Upper Case", #selector(StandardActions.uppercaseWord(_:))))
        trans.addItem(item("Make Lower Case", #selector(StandardActions.lowercaseWord(_:))))
        trans.addItem(item("Capitalize", #selector(StandardActions.capitalizeWord(_:))))
        m.addItem(submenu(trans))
        let speech = NSMenu(title: "Speech")
        speech.addItem(item("Start Speaking", #selector(StandardActions.startSpeaking(_:))))
        speech.addItem(item("Stop Speaking", #selector(StandardActions.stopSpeaking(_:))))
        m.addItem(submenu(speech))
        return m
    }

    static func formatMenu() -> NSMenu {
        let m = NSMenu(title: "Format")
        let font = NSMenu(title: "Font")
        font.addItem(item("Show Fonts", #selector(NSFontManager.orderFrontFontPanel(_:)), "t"))
        font.addItem(item("Bold", #selector(NSFontManager.addFontTrait(_:)), "b", tag: Int(NSFontTraitMask.boldFontMask.rawValue)))
        font.addItem(item("Italic", #selector(NSFontManager.addFontTrait(_:)), "i", tag: Int(NSFontTraitMask.italicFontMask.rawValue)))
        font.addItem(item("Underline", #selector(StandardActions.underline(_:)), "u"))
        font.addItem(.separator())
        font.addItem(item("Bigger", #selector(NSFontManager.modifyFont(_:)), ">", [.command],
                          tag: Int(NSFontAction.sizeUpFontAction.rawValue)))
        font.addItem(item("Smaller", #selector(NSFontManager.modifyFont(_:)), "<", [.command],
                          tag: Int(NSFontAction.sizeDownFontAction.rawValue)))
        for i in font.items where i.action == #selector(NSFontManager.addFontTrait(_:)) || i.action == #selector(NSFontManager.modifyFont(_:))
            || i.action == #selector(NSFontManager.orderFrontFontPanel(_:)) {
            i.target = NSFontManager.shared
        }
        m.addItem(submenu(font))
        let text = NSMenu(title: "Text")
        text.addItem(item("Align Left", #selector(StandardActions.alignLeft(_:)), "{"))
        text.addItem(item("Center", #selector(StandardActions.alignCenter(_:)), "|"))
        text.addItem(item("Justify", #selector(StandardActions.alignJustified(_:))))
        text.addItem(item("Align Right", #selector(StandardActions.alignRight(_:)), "}"))
        m.addItem(submenu(text))
        let styles = NSMenu(title: "Paragraph Styles")
        for style in ParaStyle.menuOrder {
            let key: String
            switch style {
            case .body: key = "0"
            case .h1: key = "1"
            case .h2: key = "2"
            case .h3: key = "3"
            default: key = ""
            }
            styles.addItem(item(style.label, #selector(WordViewController.applyParagraphStyle(_:)), key, [.command, .option],
                                tag: Int(style.rawValue)))
        }
        m.addItem(submenu(styles))
        m.addItem(item("Show Colors", #selector(NSApplication.orderFrontColorPanel(_:)), "c", [.command, .shift]))
        return m
    }

    static func viewMenu() -> NSMenu {
        let m = NSMenu(title: "View")
        m.addItem(item("Show Sidebar", #selector(NSSplitViewController.toggleSidebar(_:)), "s", [.command, .control]))
        m.addItem(item("Show Inspector", #selector(NSSplitViewController.toggleInspector(_:)), "i", [.command, .option]))
        m.addItem(item("Show Folio Bar", #selector(FolioContainer.toggleFolioBar(_:))))
        m.addItem(.separator())
        m.addItem(item("Show Toolbar", #selector(NSWindow.toggleToolbarShown(_:)), "t", [.command, .option]))
        m.addItem(item("Customize Toolbar…", #selector(NSWindow.runToolbarCustomizationPalette(_:))))
        m.addItem(.separator())
        m.addItem(item("Zoom In", #selector(WordViewController.zoomIn(_:)), "="))
        m.addItem(item("Zoom Out", #selector(WordViewController.zoomOut(_:)), "-"))
        m.addItem(item("Actual Size", #selector(WordViewController.zoomActual(_:)), "0"))
        m.addItem(.separator())
        m.addItem(item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]))
        return m
    }

    static func slideMenu() -> NSMenu {
        let m = NSMenu(title: "Slide")
        let next = item("Next Slide", #selector(SlidesViewController.nextSlide(_:)), String(utf16CodeUnits: [unichar(NSPageDownFunctionKey)], count: 1), [])
        let previous = item("Previous Slide", #selector(SlidesViewController.previousSlide(_:)),
                            String(utf16CodeUnits: [unichar(NSPageUpFunctionKey)], count: 1), [])
        m.addItem(next)
        m.addItem(previous)
        m.addItem(.separator())
        m.addItem(item("New Slide", #selector(SlidesDocument.addSlide(_:)), "n", [.command, .shift]))
        m.addItem(item("Duplicate Slide", #selector(SlidesDocument.duplicateSlide(_:)), "d"))
        m.addItem(item("Delete Slide", #selector(SlidesDocument.deleteSlide(_:))))
        m.addItem(.separator())
        m.addItem(item("Move Slide Up", #selector(SlidesDocument.moveSlideUp(_:)), String(utf16CodeUnits: [unichar(NSUpArrowFunctionKey)], count: 1), [.command, .option]))
        m.addItem(item("Move Slide Down", #selector(SlidesDocument.moveSlideDown(_:)), String(utf16CodeUnits: [unichar(NSDownArrowFunctionKey)], count: 1), [.command, .option]))
        return m
    }

    /// Play (slides only, guide section 12).
    static func playMenu() -> NSMenu {
        let m = NSMenu(title: "Play")
        m.addItem(item("Play Slideshow", #selector(SlidesDocument.playSlideshow(_:)), "p", [.command, .option]))
        m.addItem(item("Play from Start", #selector(SlidesDocument.playFromStart(_:)), "p", [.command, .option, .shift]))
        m.addItem(item("Rehearse Slideshow", #selector(SlidesDocument.rehearseSlideshow(_:))))
        m.addItem(.separator())
        let displays = NSMenu(title: "Presentation Display")
        displays.delegate = PresentationDisplayMenu.shared
        m.addItem(submenu(displays))
        m.addItem(item("Use Presenter Display", #selector(SlidesDocument.toggleUsePresenterDisplay(_:))))
        return m
    }

    /// PDF tools that act on the open PDF.
    static func toolsMenu() -> NSMenu {
        let m = NSMenu(title: "Tools")
        m.addItem(item("Rotate Left", #selector(PDFViewController.rotateLeft(_:)), "l"))
        m.addItem(item("Rotate Right", #selector(PDFViewController.rotateRight(_:)), "r"))
        m.addItem(item("Go to Page…", #selector(PDFViewController.goToPage(_:)), "g", [.command, .option]))
        m.addItem(.separator())
        m.addItem(item("Delete Page", #selector(PDFViewController.deletePage(_:))))
        return m
    }

    static func windowMenu() -> NSMenu {
        let m = NSMenu(title: "Window")
        m.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"))
        m.addItem(item("Zoom", #selector(NSWindow.performZoom(_:))))
        m.addItem(.separator())
        m.addItem(item("Library", #selector(AppDelegate.showLibrary(_:)), "l", [.command, .shift]))
        m.addItem(.separator())
        m.addItem(item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))))
        return m
    }
}

/// Play > Presentation Display: one item for each display, filled when the menu opens.
final class PresentationDisplayMenu: NSObject, NSMenuDelegate {
    static let shared = PresentationDisplayMenu()

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let chosen = SlideShow.presentationScreen()
        for screen in NSScreen.screens {
            let item = NSMenuItem(title: screen.localizedName, action: #selector(pick(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = screen.localizedName
            item.state = screen == chosen ? .on : .off
            menu.addItem(item)
        }
    }

    @objc func pick(_ sender: NSMenuItem) {
        UserDefaults.standard.set(sender.representedObject as? String, forKey: "PresentationDisplay")
    }
}

/// The standard actions of AppKit's responder chain that Swift does not see (NSResponder, NSTextView, NSDocument and
/// NSDocumentController answer them), named for `#selector`. Nothing adopts this protocol.
@objc protocol StandardActions {
    @objc(alignCenter:) func alignCenter(_ sender: Any?)
    @objc(alignJustified:) func alignJustified(_ sender: Any?)
    @objc(alignLeft:) func alignLeft(_ sender: Any?)
    @objc(alignRight:) func alignRight(_ sender: Any?)
    @objc(browseDocumentVersions:) func browseDocumentVersions(_ sender: Any?)
    @objc(capitalizeWord:) func capitalizeWord(_ sender: Any?)
    @objc(centerSelectionInVisibleArea:) func centerSelectionInVisibleArea(_ sender: Any?)
    @objc(checkSpelling:) func checkSpelling(_ sender: Any?)
    @objc(clearRecentDocuments:) func clearRecentDocuments(_ sender: Any?)
    @objc(copy:) func copy(_ sender: Any?)
    @objc(cut:) func cut(_ sender: Any?)
    @objc(delete:) func delete(_ sender: Any?)
    @objc(duplicateDocument:) func duplicateDocument(_ sender: Any?)
    @objc(lowercaseWord:) func lowercaseWord(_ sender: Any?)
    @objc(moveDocument:) func moveDocument(_ sender: Any?)
    @objc(newDocument:) func newDocument(_ sender: Any?)
    @objc(openDocument:) func openDocument(_ sender: Any?)
    @objc(orderFrontSubstitutionsPanel:) func orderFrontSubstitutionsPanel(_ sender: Any?)
    @objc(paste:) func paste(_ sender: Any?)
    @objc(pasteAsPlainText:) func pasteAsPlainText(_ sender: Any?)
    @objc(performTextFinderAction:) func performTextFinderAction(_ sender: Any?)
    @objc(printDocument:) func printDocument(_ sender: Any?)
    @objc(redo:) func redo(_ sender: Any?)
    @objc(renameDocument:) func renameDocument(_ sender: Any?)
    @objc(revertDocumentToSaved:) func revertDocumentToSaved(_ sender: Any?)
    @objc(runPageLayout:) func runPageLayout(_ sender: Any?)
    @objc(saveDocument:) func saveDocument(_ sender: Any?)
    @objc(saveDocumentAs:) func saveDocumentAs(_ sender: Any?)
    @objc(selectAll:) func selectAll(_ sender: Any?)
    @objc(showGuessPanel:) func showGuessPanel(_ sender: Any?)
    @objc(showSettings:) func showSettings(_ sender: Any?)
    @objc(startSpeaking:) func startSpeaking(_ sender: Any?)
    @objc(stopSpeaking:) func stopSpeaking(_ sender: Any?)
    @objc(toggleAutomaticDashSubstitution:) func toggleAutomaticDashSubstitution(_ sender: Any?)
    @objc(toggleAutomaticLinkDetection:) func toggleAutomaticLinkDetection(_ sender: Any?)
    @objc(toggleAutomaticQuoteSubstitution:) func toggleAutomaticQuoteSubstitution(_ sender: Any?)
    @objc(toggleAutomaticSpellingCorrection:) func toggleAutomaticSpellingCorrection(_ sender: Any?)
    @objc(toggleAutomaticTextReplacement:) func toggleAutomaticTextReplacement(_ sender: Any?)
    @objc(toggleContinuousSpellChecking:) func toggleContinuousSpellChecking(_ sender: Any?)
    @objc(toggleGrammarChecking:) func toggleGrammarChecking(_ sender: Any?)
    @objc(toggleSmartInsertDelete:) func toggleSmartInsertDelete(_ sender: Any?)
    @objc(underline:) func underline(_ sender: Any?)
    @objc(undo:) func undo(_ sender: Any?)
    @objc(uppercaseWord:) func uppercaseWord(_ sender: Any?)
}
