import AppKit
import SwiftUI
import VofficeKit

/// Checks for the empty document window (debug builds only). Each check prints lines that start with "voffice-" to
/// the Xcode console, so that one run on a Mac tells which part of the window stops the drawing.
enum Diagnostics {
    /// Counts calls of a function that can loop (for example a layout that changes a frame that starts the layout
    /// again). More than `limit` calls in one second prints one "voffice-loop:" line and returns false, so the caller
    /// can stop the loop.
    final class LoopCounter {
        let name: String
        let limit: Int
        private var windowStart = Date()
        private var count = 0
        private var reported = false

        init(_ name: String, limit: Int) {
            self.name = name
            self.limit = limit
        }

        /// True if the caller can go on; false while the calls run in a loop.
        func tick() -> Bool {
            let now = Date()
            if now.timeIntervalSince(windowStart) > 1 {
                windowStart = now
                count = 0
            }
            count += 1
            if count > limit {
                if !reported {
                    reported = true
                    print("voffice-loop: \(name) ran more than \(limit) times in 1 s; stopped it. Stack:")
                    Thread.callStackSymbols.prefix(24).forEach { print("voffice-loop:   \($0)") }
                }
                return false
            }
            return true
        }
    }

    #if DEBUG
    private static var watchdog: DispatchSourceTimer?
    private static var lastAnswer = Date()

    /// A timer off the main thread asks the main thread to answer every 0.5 s. When it does not answer for 2 s, one
    /// "voffice-hang:" line is printed (pause in Xcode then, and send the stack of Thread 1).
    static func startWatchdog() {
        guard watchdog == nil else { return }
        let queue = DispatchQueue(label: "voffice.watchdog", qos: .utility)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        var reported = false
        timer.schedule(deadline: .now() + 2, repeating: 0.5)
        timer.setEventHandler {
            DispatchQueue.main.async { lastAnswer = Date() }
            let late = Date().timeIntervalSince(lastAnswer)
            if late > 2, !reported {
                reported = true
                print("voffice-hang: the main thread has not answered for \(String(format: "%.1f", late)) s. Pause in Xcode now and send the Thread 1 stack.")
            } else if late < 1, reported {
                reported = false
                print("voffice-hang: the main thread answers again.")
            }
        }
        timer.resume()
        watchdog = timer
    }

    /// Debug > Open Test Windows: five windows, each with one more part of the document window frame (A to E). Each
    /// shows a red square with its letter and a line of text. A window that stays empty shows the part that stops the
    /// drawing.
    static func openTestWindows() {
        let parts = [
            "A: plain window",
            "B: A + split view controller",
            "C: B + full-size content + unified toolbar",
            "D: C + collapsed SwiftUI inspector",
            "E: D + desk and folio bar (the real frame)",
        ]
        for (i, title) in parts.enumerated() {
            let letter = String(title.prefix(1))
            var style: NSWindow.StyleMask = [.titled, .closable, .resizable, .miniaturizable]
            if i >= 2 { style.insert(.fullSizeContentView) }
            let window = NSWindow(contentRect: NSRect(x: 80 + i * 60, y: 80 + i * 40, width: 520, height: 360),
                                  styleMask: style, backing: .buffered, defer: false)
            window.title = title
            window.isReleasedWhenClosed = false
            let test = TestController(letter: letter)
            if i == 0 {
                window.contentViewController = test
            } else {
                let split = NSSplitViewController()
                let content: NSViewController
                if i >= 4 {
                    let folio = FolioBar()
                    folio.text = "folio bar · test \(letter)"
                    content = FolioContainer(content: test, folio: folio)
                } else {
                    content = test
                }
                let item = NSSplitViewItem(viewController: content)
                item.minimumThickness = 200
                split.addSplitViewItem(item)
                if i >= 3 {
                    let inspector = NSHostingController(rootView: Text("Inspector").padding())
                    inspector.sizingOptions = []
                    let side = NSSplitViewItem(inspectorWithViewController: inspector)
                    side.isCollapsed = true
                    split.addSplitViewItem(side)
                }
                window.contentViewController = split
                if i >= 2 {
                    let toolbar = NSToolbar(identifier: "VofficeTestToolbar.\(letter)")
                    toolbar.displayMode = .iconOnly
                    window.toolbar = toolbar
                    window.toolbarStyle = .unified
                }
            }
            window.setContentSize(NSSize(width: 520, height: 360))
            window.makeKeyAndOrderFront(nil)
            testWindows.append(window)
        }
        print("voffice-test: opened test windows A to E. Send a screenshot of all five.")
    }

    private static var testWindows: [NSWindow] = []
    #endif
}

#if DEBUG
/// A red square with a letter, drawn in draw(_:), and an AppKit text field under it.
private final class TestController: NSViewController {
    let letter: String

    init(letter: String) {
        self.letter = letter
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        let root = TestSquareView(letter: letter)
        let label = NSTextField(labelWithString: "Text field in window \(letter)")
        label.font = .systemFont(ofSize: 15)
        label.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -24),
        ])
        root.frame = NSRect(x: 0, y: 0, width: 520, height: 360)
        view = root
    }
}

private final class TestSquareView: NSView {
    let letter: String
    init(letter: String) {
        self.letter = letter
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemYellow.withAlphaComponent(0.25).setFill()
        bounds.fill()
        let square = NSRect(x: bounds.midX - 60, y: bounds.midY - 40, width: 120, height: 120)
        NSColor.systemRed.setFill()
        square.fill()
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 64), .foregroundColor: NSColor.white]
        let size = (letter as NSString).size(withAttributes: attrs)
        (letter as NSString).draw(at: NSPoint(x: square.midX - size.width / 2, y: square.midY - size.height / 2), withAttributes: attrs)
    }
}
#endif
