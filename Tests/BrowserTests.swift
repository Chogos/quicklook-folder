import AppKit

private struct BrowserTestFailure: Error, CustomStringConvertible {
    let description: String
}

@main
enum BrowserTests {
    static func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        if !condition() { throw BrowserTestFailure(description: message) }
    }

    static func descendants(_ view: NSView) -> [NSView] {
        return [view] + view.subviews.flatMap(descendants)
    }

    static func waitFor(_ message: String, condition: () -> Bool) throws {
        let deadline = Date().addingTimeInterval(10)
        while !condition() {
            if Date() >= deadline { throw BrowserTestFailure(description: message) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }

    static func rowNames(_ outline: NSOutlineView) -> [String] {
        return (0..<outline.numberOfRows).compactMap { row in
            (outline.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue
        }
    }

    static func cell(_ outline: NSOutlineView, column: Int, row: Int) throws -> NSTableCellView {
        guard let cell = outline.view(atColumn: column, row: row, makeIfNecessary: true) as? NSTableCellView else {
            throw BrowserTestFailure(description: "A visible row's cell was missing.")
        }
        return cell
    }

    static func requireNativeIcon(_ imageView: NSImageView?, _ context: String) throws {
        guard let imageView = imageView, let image = imageView.image else {
            throw BrowserTestFailure(description: "\(context) should show its native icon.")
        }
        try require(!imageView.isHidden, "\(context) should not retain a placeholder's hidden icon state.")
        try require(imageView.contentTintColor == nil, "\(context) should preserve the system icon's colors.")
        try require(!image.isTemplate, "\(context) should use a full-color file icon rather than a template symbol.")
    }

    static func requireMessagePresentation(_ outline: NSOutlineView) throws {
        try require(outline.numberOfRows == 1, "A root message should occupy exactly one row.")
        let nameCell = try cell(outline, column: 0, row: 0)
        try require(nameCell.imageView?.image == nil, "A message must not retain a previous file's icon.")
        try require(nameCell.imageView?.isHidden != false, "A message must not show a stale icon view.")
        for column in 1..<outline.numberOfColumns {
            let metadataCell = try cell(outline, column: column, row: 0)
            try require(metadataCell.textField?.stringValue == "", "Message rows must clear file metadata from recycled cells.")
        }
    }

    static func requireAdaptiveBackground(_ view: NSView) throws {
        let originalAppearance = view.appearance
        defer { view.appearance = originalAppearance }

        func brightness(in appearance: NSAppearance.Name) throws -> CGFloat {
            guard let appearance = NSAppearance(named: appearance) else {
                throw BrowserTestFailure(description: "The requested macOS appearance was unavailable.")
            }
            view.appearance = appearance
            view.needsDisplay = true
            // Sample only outer padding, so text and icons cannot affect this
            // background regression check. No global appearance setting changes.
            let padding = NSRect(x: 2, y: 2, width: 8, height: 8)
            guard let bitmap = view.bitmapImageRepForCachingDisplay(in: padding) else {
                throw BrowserTestFailure(description: "The browser background could not be rendered offscreen.")
            }
            view.cacheDisplay(in: padding, to: bitmap)
            guard let color = bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB) else {
                throw BrowserTestFailure(description: "The rendered background pixel could not be sampled.")
            }
            try require(color.alphaComponent > 0.99, "The browser background should remain opaque in either appearance.")
            return (color.redComponent + color.greenComponent + color.blueComponent) / 3
        }

        let light = try brightness(in: .aqua)
        let dark = try brightness(in: .darkAqua)
        let lightAgain = try brightness(in: .aqua)
        try require(light > 0.6 && dark < 0.4 && light - dark > 0.35,
                    "The browser background should visibly adapt between light and dark appearances (light=\(light), dark=\(dark)).")
        try require(abs(lightAgain - light) < 0.02,
                    "Returning to light appearance should restore the browser background.")
    }

    static func main() throws {
        _ = NSApplication.shared
        let fm = FileManager.default
        let fixture = fm.temporaryDirectory.appendingPathComponent("QuickLookFolderBrowserTests-\(UUID().uuidString)")
        let first = fixture.appendingPathComponent("First")
        let second = fixture.appendingPathComponent("Second")
        try fm.createDirectory(at: first.appendingPathComponent("AlphaSub"), withIntermediateDirectories: true)
        try fm.createDirectory(at: second, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: fixture) }
        try Data("nested".utf8).write(to: first.appendingPathComponent("AlphaSub/needle-inside.txt"))
        try Data("root".utf8).write(to: first.appendingPathComponent("root-visible.txt"))
        try Data("hidden".utf8).write(to: first.appendingPathComponent(".hidden.txt"))
        try Data("replacement".utf8).write(to: second.appendingPathComponent("replacement.txt"))

        let browser = FolderBrowserViewController()
        let views = descendants(browser.view)
        guard let outline = views.compactMap({ $0 as? NSOutlineView }).first,
              let search = views.compactMap({ $0 as? NSSearchField }).first,
              let hidden = views.compactMap({ $0 as? NSButton }).first(where: { $0.title == "Hidden files" }),
              let refresh = views.compactMap({ $0 as? NSButton }).first(where: { $0.toolTip == "Reload the folder contents" }) else {
            throw BrowserTestFailure(description: "Browser controls were not created.")
        }
        try requireNativeIcon(views.compactMap { $0 as? NSImageView }.first, "The folder header")
        browser.view.layoutSubtreeIfNeeded()
        browser.showFolder(first)
        try waitFor("Root folder did not finish loading.") { rowNames(outline).contains("root-visible.txt") }
        try require(rowNames(outline) == ["AlphaSub", "root-visible.txt"], "Root listing should contain only visible immediate children.")
        try requireNativeIcon(try cell(outline, column: 0, row: 0).imageView, "A folder row")
        let originalFileCell = try cell(outline, column: 0, row: 1)
        try requireNativeIcon(originalFileCell.imageView, "A file row")
        let originalFileFont = originalFileCell.textField?.font
        let originalFileColor = originalFileCell.textField?.textColor
        let originalFileToolTip = originalFileCell.toolTip
        guard let subfolder = outline.item(atRow: 0) else {
            throw BrowserTestFailure(description: "The subfolder row is missing.")
        }
        outline.expandItem(subfolder)
        try waitFor("Expanded folder did not load.") { rowNames(outline).contains("needle-inside.txt") }

        search.stringValue = "needle"
        browser.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: search))
        try require(rowNames(outline) == ["AlphaSub", "needle-inside.txt"], "Filtering should preserve the loaded parent path of a matching descendant.")
        search.stringValue = "no-match"
        browser.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: search))
        try require(rowNames(outline) == ["No loaded items match this filter."], "A nonmatching filter should explain why no items are shown.")
        try requireMessagePresentation(outline)
        search.stringValue = ""
        browser.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: search))
        guard let restoredRow = rowNames(outline).firstIndex(of: "root-visible.txt") else {
            throw BrowserTestFailure(description: "Clearing a filter should restore the file row.")
        }
        let restoredFileCell = try cell(outline, column: 0, row: restoredRow)
        try requireNativeIcon(restoredFileCell.imageView, "A file row restored after filtering")
        try require(restoredFileCell.textField?.font == originalFileFont && restoredFileCell.textField?.textColor == originalFileColor,
                    "Restored file rows must clear a message row's typography and color.")
        try require(restoredFileCell.toolTip == originalFileToolTip,
                    "Restored file rows must clear a message row's tooltip.")

        hidden.state = .on
        if let action = hidden.action { _ = NSApp.sendAction(action, to: hidden.target, from: hidden) }
        try waitFor("Showing hidden files did not reload the listing.") { rowNames(outline).contains(".hidden.txt") }

        // A late completion from the first root must not replace the second root.
        browser.showFolder(first)
        browser.showFolder(second)
        try waitFor("Replacement root did not load.") { rowNames(outline).contains("replacement.txt") }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        try require(rowNames(outline) == ["replacement.txt"], "A stale asynchronous result replaced the current root.")

        // Expand every folder in one main-thread turn. In-flight reservations fill
        // the node budget before any completion can release its unused allowance.
        let burst = fixture.appendingPathComponent("Burst")
        for index in 1...12 {
            try fm.createDirectory(at: burst.appendingPathComponent("Empty \(index)"), withIntermediateDirectories: true)
        }
        browser.showFolder(burst)
        try waitFor("The burst fixture did not finish loading.") { outline.numberOfRows == 12 }
        let roots = (0..<12).compactMap { outline.item(atRow: $0) }
        try require(roots.count == 12, "All empty folders must be available for simultaneous expansion.")
        for item in roots { outline.expandItem(item) }
        try require(rowNames(outline).contains("Waiting for other folders…"), "The burst fixture must exercise waiting reads rather than only immediate reads.")
        try waitFor("Queued empty folders failed to load after temporary reservations were released.") {
            rowNames(outline).filter { $0 == "This folder is empty." }.count == 12
        }
        let completedRows = rowNames(outline)
        try require(completedRows.count == 24, "Each expanded empty folder should have exactly one empty-state child.")
        try require(!completedRows.contains { $0.hasPrefix("Loading") || $0.hasPrefix("Waiting") || $0.hasPrefix("Preview limit") }, "Temporary reservations must not leave loading or false limit states behind.")

        browser.showFolder(fixture.appendingPathComponent("Missing"))
        try waitFor("A missing folder did not show its error.") { rowNames(outline).contains { $0.hasPrefix("Cannot read folder:") } }
        try requireMessagePresentation(outline)

        // The same outline returns from an error to a normal listing, then a
        // refresh must show changed metadata rather than cached previous values.
        browser.showFolder(second)
        try waitFor("A normal listing did not recover after the error row.") { rowNames(outline) == ["replacement.txt"] }
        let recoveredCell = try cell(outline, column: 0, row: 0)
        try requireNativeIcon(recoveredCell.imageView, "A file row restored after an error")
        try require(recoveredCell.textField?.font == originalFileFont && recoveredCell.textField?.textColor == originalFileColor,
                    "Recovered file rows must restore their normal presentation.")
        let expectedRecoveredPath = second.appendingPathComponent("replacement.txt").resolvingSymlinksInPath().path
        let actualRecoveredPath = recoveredCell.toolTip.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
        try require(actualRecoveredPath == expectedRecoveredPath,
                    "Recovered file rows must show the current file path, not the prior error.")
        let originalSize = try cell(outline, column: 2, row: 0).textField?.stringValue
        let originalDate = try cell(outline, column: 3, row: 0).textField?.stringValue
        let changedFile = second.appendingPathComponent("replacement.txt")
        try Data(repeating: 65, count: 1_048_576).write(to: changedFile)
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 946_684_800)], ofItemAtPath: changedFile.path)
        if let action = refresh.action { _ = NSApp.sendAction(action, to: refresh.target, from: refresh) }
        try waitFor("Refresh did not reload changed file metadata.") {
            guard rowNames(outline) == ["replacement.txt"],
                  let size = try? cell(outline, column: 2, row: 0).textField?.stringValue,
                  let date = try? cell(outline, column: 3, row: 0).textField?.stringValue else { return false }
            return size != originalSize && date != originalDate
        }
        try requireNativeIcon(try cell(outline, column: 0, row: 0).imageView, "A refreshed file row")
        try requireAdaptiveBackground(browser.view)
        print("PASS: browser: asynchronous loading, expansion, filtering, native icons, adaptive background, presentation recovery, metadata refresh, hidden toggle, stale-result rejection, budget waiting, and errors")
    }
}
