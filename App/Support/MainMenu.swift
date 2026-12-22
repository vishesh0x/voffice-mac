import AppKit
import VofficeKit

/// The menu bar, built in code (guide section 12). Items send their actions down the responder chain, so each window
/// kind answers the ones that apply to it and AppKit disables the rest.
enum MainMenu {
    static func build() -> NSMenu {
        let main = NSMenu()
        main.addItem(submenu(appMenu()))
        main.addItem(submenu(fileMenu()))
        main.addItem(submenu(editMenu()))
        main.addItem(submenu(formatMenu()))
        main.addItem(submenu(viewMenu()))
        main.addItem(submenu(slideMenu()))
        main.addItem(submenu(playMenu()))
        main.addItem(submenu(toolsMenu()))
        let window = windowMenu()
        main.addItem(submenu(window))
        NSApp.windowsMenu = window
        let help = NSMenu(title: "Help")
        main.addItem(submenu(help))
        NSApp.helpMenu = help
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
        m.addItem(item("Settings…", Selector(("showSettings:")), ","))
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
        m.addItem(item("New…", Selector(("newDocument:")), "n"))
        m.addItem(item("New Blank", #selector(AppDelegate.newBlank(_:)), "n", [.command, .option]))
        let newKinds = NSMenu(title: "New Blank File")
        newKinds.addItem(item("Document", #selector(AppDelegate.newBlankDocument(_:))))
        newKinds.addItem(item("Spreadsheet", #selector(AppDelegate.newBlankSpreadsheet(_:))))
        newKinds.addItem(item("Presentation", #selector(AppDelegate.newBlankPresentation(_:))))
        m.addItem(submenu(newKinds))
        m.addItem(item("Open…", Selector(("openDocument:")), "o"))
        // AppKit fills the menu that holds the Clear Menu item with the recent documents.
        let recent = NSMenu(title: "Open Recent")
        recent.addItem(item("Clear Menu", Selector(("clearRecentDocuments:"))))
        m.addItem(submenu(recent))
        m.addItem(.separator())
        m.addItem(item("Close", #selector(NSWindow.performClose(_:)), "w"))
        m.addItem(item("Save", Selector(("saveDocument:")), "s"))
        m.addItem(item("Duplicate", Selector(("duplicateDocument:")), "s", [.command, .shift]))
        m.addItem(item("Save As…", Selector(("saveDocumentAs:")), "s", [.command, .shift, .option]))
        m.addItem(item("Rename…", Selector(("renameDocument:"))))
        m.addItem(item("Move To…", Selector(("moveDocument:"))))
        let revert = NSMenu(title: "Revert To")
        revert.addItem(item("Last Saved Version", Selector(("revertDocumentToSaved:"))))
        revert.addItem(item("Browse All Versions…", Selector(("browseDocumentVersions:"))))
        m.addItem(submenu(revert))
        m.addItem(.separator())
        m.addItem(item("Show in Finder", #selector(VofficeDocument.showInFinder(_:)), "r", [.command, .shift]))
        m.addItem(.separator())
        m.addItem(item("Page Setup…", Selector(("runPageLayout:")), "p", [.command, .shift]))
        m.addItem(item("Print…", Selector(("printDocument:")), "p"))
        return m
    }

    static func editMenu() -> NSMenu {
        let m = NSMenu(title: "Edit")
        m.addItem(item("Undo", Selector(("undo:")), "z"))
        m.addItem(item("Redo", Selector(("redo:")), "z", [.command, .shift]))
        m.addItem(.separator())
        m.addItem(item("Cut", Selector(("cut:")), "x"))
        m.addItem(item("Copy", Selector(("copy:")), "c"))
        m.addItem(item("Paste", Selector(("paste:")), "v"))
        m.addItem(item("Paste and Match Style", Selector(("pasteAsPlainText:")), "v", [.command, .shift, .option]))
        m.addItem(item("Delete", Selector(("delete:"))))
        m.addItem(item("Select All", Selector(("selectAll:")), "a"))
        m.addItem(.separator())
        let find = NSMenu(title: "Find")
        find.addItem(item("Find…", Selector(("performTextFinderAction:")), "f",
                          tag: NSTextFinder.Action.showFindInterface.rawValue))
        find.addItem(item("Find and Replace…", Selector(("performTextFinderAction:")), "f", [.command, .option],
                          tag: NSTextFinder.Action.showReplaceInterface.rawValue))
        find.addItem(item("Find Next", Selector(("performTextFinderAction:")), "g",
                          tag: NSTextFinder.Action.nextMatch.rawValue))
        find.addItem(item("Find Previous", Selector(("performTextFinderAction:")), "g", [.command, .shift],
                          tag: NSTextFinder.Action.previousMatch.rawValue))
        find.addItem(item("Use Selection for Find", Selector(("performTextFinderAction:")), "e",
                          tag: NSTextFinder.Action.setSearchString.rawValue))
        find.addItem(item("Jump to Selection", Selector(("centerSelectionInVisibleArea:")), "j"))
        m.addItem(submenu(find))
        let spelling = NSMenu(title: "Spelling and Grammar")
        spelling.addItem(item("Show Spelling and Grammar", Selector(("showGuessPanel:")), ":"))
        spelling.addItem(item("Check Document Now", Selector(("checkSpelling:")), ";"))
        spelling.addItem(.separator())
        spelling.addItem(item("Check Spelling While Typing", Selector(("toggleContinuousSpellChecking:"))))
        spelling.addItem(item("Check Grammar With Spelling", Selector(("toggleGrammarChecking:"))))
        spelling.addItem(item("Correct Spelling Automatically", Selector(("toggleAutomaticSpellingCorrection:"))))
        m.addItem(submenu(spelling))
        let subs = NSMenu(title: "Substitutions")
        subs.addItem(item("Show Substitutions", Selector(("orderFrontSubstitutionsPanel:"))))
        subs.addItem(.separator())
        subs.addItem(item("Smart Copy/Paste", Selector(("toggleSmartInsertDelete:"))))
        subs.addItem(item("Smart Quotes", Selector(("toggleAutomaticQuoteSubstitution:"))))
        subs.addItem(item("Smart Dashes", Selector(("toggleAutomaticDashSubstitution:"))))
        subs.addItem(item("Smart Links", Selector(("toggleAutomaticLinkDetection:"))))
        subs.addItem(item("Text Replacement", Selector(("toggleAutomaticTextReplacement:"))))
        m.addItem(submenu(subs))
        let trans = NSMenu(title: "Transformations")
        trans.addItem(item("Make Upper Case", Selector(("uppercaseWord:"))))
        trans.addItem(item("Make Lower Case", Selector(("lowercaseWord:"))))
        trans.addItem(item("Capitalize", Selector(("capitalizeWord:"))))
        m.addItem(submenu(trans))
        let speech = NSMenu(title: "Speech")
        speech.addItem(item("Start Speaking", Selector(("startSpeaking:"))))
        speech.addItem(item("Stop Speaking", Selector(("stopSpeaking:"))))
        m.addItem(submenu(speech))
        return m
    }

    static func formatMenu() -> NSMenu {
        let m = NSMenu(title: "Format")
        let font = NSMenu(title: "Font")
        font.addItem(item("Show Fonts", #selector(NSFontManager.orderFrontFontPanel(_:)), "t"))
        font.addItem(item("Bold", #selector(NSFontManager.addFontTrait(_:)), "b", tag: Int(NSFontTraitMask.boldFontMask.rawValue)))
        font.addItem(item("Italic", #selector(NSFontManager.addFontTrait(_:)), "i", tag: Int(NSFontTraitMask.italicFontMask.rawValue)))
        font.addItem(item("Underline", Selector(("underline:")), "u"))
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
        text.addItem(item("Align Left", Selector(("alignLeft:")), "{"))
        text.addItem(item("Centre", Selector(("alignCenter:")), "|"))
        text.addItem(item("Justify", Selector(("alignJustified:"))))
        text.addItem(item("Align Right", Selector(("alignRight:")), "}"))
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
