import AppKit
import VofficeKit

/// Guide section 8.6: the first save over a file that the core says can lose content asks first. The answer
/// "Don't ask again for this file" is kept for each file path.
enum SaveLossMemory {
    private static let key = "SaveLossDoNotAsk"

    static func skips(_ url: URL) -> Bool {
        (UserDefaults.standard.stringArray(forKey: key) ?? []).contains(url.standardizedFileURL.path)
    }

    static func remember(_ url: URL) {
        var paths = UserDefaults.standard.stringArray(forKey: key) ?? []
        let path = url.standardizedFileURL.path
        guard !paths.contains(path) else { return }
        paths.append(path)
        // Keep the list short: the oldest answers go first.
        if paths.count > 500 { paths.removeFirst(paths.count - 500) }
        UserDefaults.standard.set(paths, forKey: key)
    }
}

/// The answer on the save-loss sheet.
enum SaveLossChoice {
    case save, saveCopy, dontSave, cancel
}

extension VofficeDocument {
    /// What a save as `typeName` over `url` can lose and the person has not yet said yes to. Empty when nothing needs a
    /// question: a new file, a copy, an answer given before, a check that finds no loss, or a write that fails (the save
    /// itself then shows the error).
    func lossQuestion(for url: URL, ofType typeName: String) -> [SaveLoss] {
        guard let own = fileURL, own.standardizedFileURL == url.standardizedFileURL, !opensAsCopy, !lossAccepted,
              typeName == fileType, Prefs.asksBeforeLoss, !SaveLossMemory.skips(url), originalBytes?.isEmpty == false else { return [] }
        return (try? prepareSave(ofType: typeName)) ?? []
    }

    /// Shows the sheet on the document's window (or as a dialog when it has none) and gives the answer.
    func askBeforeLossySave(_ losses: [SaveLoss], closing: Bool, done: @escaping (SaveLossChoice) -> Void) {
        let name = fileURL?.lastPathComponent ?? displayName ?? "this file"
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Some parts of “\(name)” can change when Voffice saves it"
        let list = SaveLossText.list(losses).map { "• \($0)" }.joined(separator: "\n")
        alert.informativeText = list + "\n\nVoffice can’t keep these parts. Save writes the file without them. "
            + "Save a Copy As… keeps this file as it is."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Save a Copy As…")
        if closing { alert.addButton(withTitle: "Don’t Save") }
        alert.addButton(withTitle: "Cancel")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don’t ask again for this file"

        let url = fileURL
        let finish: (NSApplication.ModalResponse) -> Void = { [weak self, weak alert] response in
            let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            let choice: SaveLossChoice
            switch (index, closing) {
            case (0, _): choice = .save
            case (1, _): choice = .saveCopy
            case (2, true): choice = .dontSave
            default: choice = .cancel
            }
            if choice == .save {
                self?.lossAccepted = true
                if alert?.suppressionButton?.state == .on, let url { SaveLossMemory.remember(url) }
            }
            done(choice)
        }
        if let window = windowForSheet {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(alert.runModal())
        }
    }

    /// Saves the document as a new file; the file that was open stays as it is.
    func saveCopyAs() {
        DispatchQueue.main.async { [weak self] in
            self?.runModalSavePanel(for: .saveAsOperation, delegate: nil, didSave: nil, contextInfo: nil)
        }
    }

    /// Calls the `shouldClose` callback of `canClose(withDelegate:shouldClose:contextInfo:)`.
    func answerClose(_ delegate: Any, _ selector: Selector?, _ contextInfo: UnsafeMutableRawPointer?, _ ok: Bool) {
        guard let selector, let target = delegate as? NSObject else { return }
        typealias Callback = @convention(c) (AnyObject, Selector, AnyObject, Bool, UnsafeMutableRawPointer?) -> Void
        let callback = unsafeBitCast(target.method(for: selector), to: Callback.self)
        callback(target, selector, self, ok, contextInfo)
    }
}
