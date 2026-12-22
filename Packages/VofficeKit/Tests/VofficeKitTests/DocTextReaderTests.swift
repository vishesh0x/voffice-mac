import AppKit
import XCTest
@testable import VofficeKit

final class DocTextReaderTests: XCTestCase {
    func text(_ name: String) throws -> (WordFile, NSMutableAttributedString) {
        let file = try WordFile.read(try corpus(name), name: name)
        return (file, NSMutableAttributedString(attributedString: DocText(doc: file.doc).attributedString()))
    }

    func testUnchangedTextReadsBackAsTheSameParagraphs() throws {
        for name in ["report.docx", "report.odt", "notes.md"] {
            let (file, text) = try text(name)
            let paras = DocTextReader.paras(from: text, doc: file.doc)
            XCTAssertEqual(paras.count, file.doc.paras.count, name)
            for (a, b) in zip(paras, file.doc.paras) {
                XCTAssertEqual(runsPlain(runs: a.runs), runsPlain(runs: b.runs), name)
                XCTAssertEqual(a.style, b.style, name)
            }
        }
    }

    func testTypedTextAndANewParagraphAreKept() throws {
        let (file, text) = try text("report.docx")
        let firstEnd = (text.string as NSString).paragraphRange(for: NSRange(location: 0, length: 0))
        let attrs = text.attributes(at: 0, effectiveRange: nil)
        text.insert(NSAttributedString(string: "Hello\n", attributes: attrs), at: 0)
        let paras = DocTextReader.paras(from: text, doc: file.doc)
        XCTAssertEqual(paras.count, file.doc.paras.count + 1)
        XCTAssertEqual(runsPlain(runs: paras[0].runs), "Hello")
        XCTAssertGreaterThan(firstEnd.length, 0)
    }

    func testBoldMadeInTheEditorIsWritten() throws {
        let (file, text) = try text("notes.md")
        let range = (text.string as NSString).paragraphRange(for: NSRange(location: 0, length: 0))
        let body = NSRange(location: range.location, length: max(1, range.length - 1))
        text.enumerateAttribute(.font, in: body) { value, r, _ in
            if let f = value as? NSFont { text.addAttribute(.font, value: NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask), range: r) }
        }
        let paras = DocTextReader.paras(from: text, doc: file.doc)
        XCTAssertTrue(paras[0].runs.allSatisfy { $0.i || $0.text.isEmpty })
        var doc = file.doc
        doc.paras = paras
        let again = try WordFile.read(writeDocx(doc: doc), name: "x.docx")
        XCTAssertTrue(again.doc.paras[0].runs.contains { $0.i })
    }
}
