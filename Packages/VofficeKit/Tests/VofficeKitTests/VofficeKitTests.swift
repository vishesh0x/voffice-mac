import AppKit
import XCTest
@testable import VofficeKit

/// The corpus files of voffice-core (the submodule), the same files the core and Android tests open.
func corpus(_ name: String) throws -> Data {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return try Data(contentsOf: root.appendingPathComponent("voffice-core/rust/core/tests/fixtures/corpus/\(name)"))
}

final class FormatTests: XCTestCase {
    func testCorpusFilesDetectByContent() throws {
        let cases = ["report.docx": "docx", "report.odt": "odt", "report.rtf": "rtf", "report.doc": "doc", "sales.xlsx": "xlsx",
                     "sales.ods": "ods", "sales.xls": "xls", "table.csv": "csv", "launch.pptx": "pptx", "launch.odp": "odp",
                     "launch.ppt": "ppt", "letter.pdf": "pdf", "notes.md": "md", "plain.txt": "txt"]
        for (file, want) in cases {
            XCTAssertEqual(FileFormat.detect(name: file, data: try corpus(file)).id, want, file)
        }
        XCTAssertEqual(FileFormat.detect(name: "noname", data: try corpus("report.docx")).family, .document)
    }

    func testCoreVersionMatchesTheApp() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let v = try String(contentsOf: root.appendingPathComponent("voffice-core/VERSION"), encoding: .utf8)
        XCTAssertEqual(v.trimmingCharacters(in: .whitespacesAndNewlines), CoreInfo.expectedVersion)
    }
}

final class WordFileTests: XCTestCase {
    func testEveryDocumentFormatOpens() throws {
        for name in ["report.docx", "report.odt", "report.rtf", "report.doc", "report.fodt", "notes.md", "plain.txt"] {
            let file = try WordFile.read(try corpus(name), name: name)
            XCTAssertFalse(file.doc.paras.isEmpty, name)
            XCTAssertFalse(file.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name)
        }
    }

    func testDocxSavesAndOpensAgainWithTheSameText() throws {
        let file = try WordFile.read(try corpus("report.docx"), name: "report.docx")
        for out in ["copy.docx", "copy.odt", "copy.rtf", "copy.md", "copy.txt"] {
            let again = try WordFile.read(try file.write(name: out), name: out)
            XCTAssertTrue(again.plainText.contains(file.doc.paras.first.map { runsPlain(runs: $0.runs) } ?? ""), out)
        }
    }

    func testTheDocumentBecomesTextWithItsParagraphs() throws {
        let file = try WordFile.read(try corpus("report.docx"), name: "report.docx")
        let text = DocText(doc: file.doc).attributedString()
        XCTAssertGreaterThan(text.length, 20)
        XCTAssertGreaterThan(DocText(doc: file.doc).textWidth, 72)
        let first = text.attribute(.vofficePara, at: 0, effectiveRange: nil) as? Int
        XCTAssertNotNil(first)
    }

    func testNewDocumentsAndTemplates() throws {
        XCTAssertFalse(WordFile.new().doc.paras.isEmpty)
        XCTAssertFalse(WordFile.new(template: "letter").plainText.isEmpty)
    }

    func testJunkIsAReadableError() {
        XCTAssertThrowsError(try WordFile.read(Data([1, 2, 3, 0, 0, 0]), name: "x.zip")) { error in
            XCTAssertFalse(FileProblem.from(error).message.isEmpty)
        }
    }
}

final class WorkbookTests: XCTestCase {
    func testEverySheetFormatOpensAndCalculates() throws {
        for name in ["sales.xlsx", "sales.ods", "sales.xls", "sales.fods", "table.csv"] {
            let wb = try Workbook.read(try corpus(name), name: name)
            XCTAssertGreaterThan(wb.sheetCount, 0, name)
            XCTAssertFalse(wb.shown(sheet: 0, row: 0, col: 0).isEmpty, name)
        }
    }

    func testFormulasCalculateAndSave() throws {
        let wb = Workbook.new()
        wb.set(sheet: 0, row: 0, col: 0, raw: "2")
        wb.set(sheet: 0, row: 1, col: 0, raw: "3")
        wb.set(sheet: 0, row: 2, col: 0, raw: "=SUM(A1:A2)")
        XCTAssertEqual(wb.shown(sheet: 0, row: 2, col: 0), "5")
        let again = try Workbook.read(try wb.write(name: "x.xlsx"), name: "x.xlsx")
        XCTAssertEqual(again.raw(sheet: 0, row: 2, col: 0), "=SUM(A1:A2)")
        XCTAssertEqual(again.shown(sheet: 0, row: 2, col: 0), "5")
    }
}

final class SlideFileTests: XCTestCase {
    func testEverySlidesFormatOpensAndDraws() throws {
        for name in ["launch.pptx", "launch.odp", "launch.ppt", "notes.pptx"] {
            let file = try SlideFile.read(try corpus(name), name: name)
            let deck = file.deck()
            XCTAssertFalse(deck.slides.isEmpty, name)
            let image = SlideRenderer.image(deck.slides[0], deck: deck, pixelWidth: 320)
            XCTAssertNotNil(image, name)
            XCTAssertFalse(try file.write(name: "copy.pptx").isEmpty, name)
        }
    }

    func testANewDeckHasOneSlide() throws {
        let file = try SlideFile.new()
        XCTAssertEqual(file.deck().slides.count, 1)
        let again = try SlideFile.read(try file.write(name: "new.pptx"), name: "new.pptx")
        XCTAssertEqual(again.deck().slides.count, 1)
    }

    func testTheRendererDrawsTheBackground() throws {
        let slide = DeckSlide(shapes: [], bg: Int32(bitPattern: 0xFF102030), notes: "", transition: 0, hidden: false, fx: nil, anims: [])
        let deck = SlideDeck(slides: [slide], wPt: 960, hPt: 540)
        let image = try XCTUnwrap(SlideRenderer.image(slide, deck: deck, pixelWidth: 64))
        XCTAssertEqual(image.width, 64)
        XCTAssertEqual(image.height, 36)
    }
}

final class WorkbookSheetTests: XCTestCase {
    func testAddDuplicateMoveAndDelete() {
        let book = Workbook.new()
        book.set(sheet: 0, row: 0, col: 0, raw: "7")
        XCTAssertEqual(book.addSheet(after: 0), 1)
        XCTAssertEqual(book.sheetNames, ["Sheet1", "Sheet2"])
        let copy = book.duplicateSheet(0)
        XCTAssertEqual(copy, 1)
        XCTAssertEqual(book.sheetCount, 3)
        XCTAssertEqual(book.raw(sheet: 1, row: 0, col: 0), "7")
        XCTAssertNotEqual(book.sheetNames[1], "Sheet1")
        book.moveSheet(1, to: 2)
        XCTAssertEqual(book.raw(sheet: 2, row: 0, col: 0), "7")
        XCTAssertTrue(book.deleteSheet(2))
        XCTAssertEqual(book.sheetCount, 2)
        XCTAssertTrue(book.deleteSheet(1))
        XCTAssertFalse(book.deleteSheet(0), "the last sheet stays")
    }

    func testRenameMovesReferencesOnOtherSheets() {
        let book = Workbook.new()
        book.addSheet(after: 0)
        book.set(sheet: 0, row: 0, col: 0, raw: "5")
        book.set(sheet: 1, row: 0, col: 0, raw: "=Sheet1!A1*2")
        XCTAssertEqual(book.shown(sheet: 1, row: 0, col: 0), "10")
        XCTAssertTrue(book.renameSheet(0, to: "Costs 2027"))
        XCTAssertEqual(book.sheetNames[0], "Costs 2027")
        XCTAssertTrue(book.raw(sheet: 1, row: 0, col: 0).contains("Costs 2027"))
        XCTAssertEqual(book.shown(sheet: 1, row: 0, col: 0), "10")
        XCTAssertFalse(book.canRename(1, to: "Costs 2027"), "two sheets cannot have one name")
        XCTAssertFalse(book.canRename(1, to: "a/b"))
    }

    func testUndoSnapshotPutsBackSheetsAndNames() {
        let book = Workbook.new()
        book.set(sheet: 0, row: 2, col: 1, raw: "x")
        let before = book.snapshot()
        book.addSheet(after: 0)
        _ = book.renameSheet(0, to: "Main")
        book.restore(before)
        XCTAssertEqual(book.sheetNames, ["Sheet1"])
        XCTAssertEqual(book.raw(sheet: 0, row: 2, col: 1), "x")
    }

    func testStatsCountSumOfNumbers() {
        let book = Workbook.new()
        book.set(sheet: 0, row: 0, col: 0, raw: "2")
        book.set(sheet: 0, row: 1, col: 0, raw: "3.5")
        book.set(sheet: 0, row: 2, col: 0, raw: "text")
        book.set(sheet: 0, row: 3, col: 0, raw: "=A1+A2")
        let s = book.stats(sheet: 0, rows: 0...9, cols: 0...3)
        XCTAssertEqual(s.count, 4)
        XCTAssertEqual(s.numbers, 3)
        XCTAssertEqual(s.sum, 11, accuracy: 1e-9)
    }
}
