import AppKit
import PDFKit
import VofficeKit

/// A PDF shown with PDFKit (guide 10.4), so selection, search, links, forms, text services and VoiceOver come from the
/// system. Changes to the file go through the core.
final class PDFViewController: NSViewController, Zoomable {
    let document: PDFFileDocument

    init(document: PDFFileDocument) {
        self.document = document
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        let pdfView = document.pdfView
        pdfView.document = document.pdf
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displaysPageBreaks = true
        pdfView.pageBreakMargins = NSEdgeInsets(top: 12, left: 24, bottom: 12, right: 24)
        pdfView.backgroundColor = Palette.desk
        pdfView.pageShadowsEnabled = true
        view = pdfView
        NotificationCenter.default.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: pdfView)
        NotificationCenter.default.addObserver(self, selector: #selector(scaleChanged), name: .PDFViewScaleChanged, object: pdfView)
    }

    var zoomPercent: Int { Int((document.pdfView.scaleFactor * 100).rounded()) }

    @objc func scaleChanged() {
        NotificationCenter.default.post(name: .vofficeFolioChanged, object: document)
    }

    @objc func pageChanged() {
        NotificationCenter.default.post(name: .vofficeDocumentChanged, object: document)
    }

    // MARK: Page tools (Tools menu): each is one undoable step.

    /// Tools > Rotate Left (Cmd+L) and Rotate Right (Cmd+R): the current page.
    @objc func rotateLeft(_ sender: Any?) { rotate(by: -90) }
    @objc func rotateRight(_ sender: Any?) { rotate(by: 90) }

    func rotate(by degrees: Int) {
        guard let pdf = document.pdf, let page = document.pdfView.currentPage else { return }
        let current = pdf.index(for: page)
        let edits = (0..<pdf.pageCount).map { PageEditRec(src: Int32($0), rotation: $0 == current ? Int32(degrees) : 0) }
        change(edits, name: degrees < 0 ? "Rotate Left" : "Rotate Right", page: current)
    }

    /// Tools > Delete Page: the current page (Undo puts it back).
    @objc func deletePage(_ sender: Any?) {
        guard let pdf = document.pdf, let page = document.pdfView.currentPage, pdf.pageCount > 1 else { NSSound.beep(); return }
        let current = pdf.index(for: page)
        let edits = (0..<pdf.pageCount).filter { $0 != current }.map { PageEditRec(src: Int32($0), rotation: 0) }
        change(edits, name: "Delete Page", page: max(0, current - 1))
    }

    /// Runs a page change through the core. A signed PDF asks first, because the change makes the signature not valid.
    private func change(_ edits: [PageEditRec], name: String, page: Int) {
        let run = { [weak self] in
            guard let self else { return }
            do {
                try self.document.organize(edits, name: name, page: page)
            } catch {
                _ = self.presentError(error)
            }
        }
        guard document.isSigned(), let window = view.window else { run(); return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "This PDF is signed"
        alert.informativeText = "If you change its pages, the signature is no longer valid."
        alert.addButton(withTitle: "Change Pages")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn { run() }
        }
    }

    /// Tools > Go to Page… (Opt+Cmd+G).
    @objc func goToPage(_ sender: Any?) {
        guard let pdf = document.pdf, let window = view.window else { return }
        let alert = NSAlert()
        alert.messageText = "Go to Page"
        alert.informativeText = "Type a page number from 1 to \(pdf.pageCount)."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        field.font = BrandFont.dataLarge
        alert.accessoryView = field
        alert.addButton(withTitle: "Go")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn, let n = Int(field.stringValue), n >= 1, n <= pdf.pageCount,
                  let page = pdf.page(at: n - 1) else { return }
            self.document.pdfView.go(to: page)
        }
    }

    @objc func zoomIn(_ sender: Any?) { document.pdfView.zoomIn(sender) }
    @objc func zoomOut(_ sender: Any?) { document.pdfView.zoomOut(sender) }
    @objc func zoomActual(_ sender: Any?) { document.pdfView.scaleFactor = 1 }
}

/// The thumbnails sidebar of a PDF, as in Preview.
final class PDFThumbnailsController: NSViewController {
    let document: PDFFileDocument

    init(document: PDFFileDocument) {
        self.document = document
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        let thumbs = PDFThumbnailView()
        thumbs.pdfView = document.pdfView
        thumbs.thumbnailSize = NSSize(width: 120, height: 160)
        thumbs.labelFont = BrandFont.data
        thumbs.backgroundColor = .clear
        thumbs.setAccessibilityLabel("Pages")
        view = thumbs
    }
}
