import AppKit
import PDFKit
import VofficeKit

/// A PDF shown with PDFKit (guide 10.4), so selection, search, links, forms, text services and VoiceOver come from the
/// system. Changes to the file go through the core.
final class PDFViewController: NSViewController {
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
        pdfView.pageBreakMargins = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        pdfView.backgroundColor = Palette.desk
        pdfView.pageShadowsEnabled = true
        view = pdfView
        NotificationCenter.default.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: pdfView)
    }

    @objc func pageChanged() {
        NotificationCenter.default.post(name: .vofficeDocumentChanged, object: document)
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
        thumbs.backgroundColor = .clear
        thumbs.setAccessibilityLabel("Pages")
        view = thumbs
    }
}
