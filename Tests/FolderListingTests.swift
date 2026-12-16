import Foundation

private struct TestFailure: Error, CustomStringConvertible {
    let description: String
}

@main
enum FolderListingTests {
    static func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        if !condition() { throw TestFailure(description: message) }
    }

    static func expectError(_ message: String, body: () throws -> Void) throws {
        do {
            try body()
        } catch is FolderListingError {
            return
        }
        throw TestFailure(description: message)
    }

    static func main() throws {
        let fm = FileManager.default
        let fixture = fm.temporaryDirectory.appendingPathComponent("QuickLookFolderTests-\(UUID().uuidString)")
        try fm.createDirectory(at: fixture, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: fixture) }
        let root = fixture.appendingPathComponent("Test Folder ü")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let reader = FolderReader()
        let empty = try reader.read(root)
        try require(empty.entries.isEmpty && !empty.truncated && empty.skippedCount == 0, "Empty directory should succeed.")

        func write(_ path: String, _ contents: String = "hello") throws {
            try Data(contents.utf8).write(to: root.appendingPathComponent(path))
        }
        try write("file10.txt")
        try write("file2.txt", "1234567")
        try write(".hidden")
        let hiddenByFlag = root.appendingPathComponent("Finder Hidden.txt")
        try write("Finder Hidden.txt")
        var hiddenURL = hiddenByFlag
        var hiddenValues = URLResourceValues()
        hiddenValues.isHidden = true
        try hiddenURL.setResourceValues(hiddenValues)

        let nested = root.appendingPathComponent("Nested")
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data("secret".utf8).write(to: nested.appendingPathComponent("only-in-child.txt"))
        let package = root.appendingPathComponent("Sample.app")
        try fm.createDirectory(at: package.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        let outside = fixture.appendingPathComponent("Outside")
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        try Data("outside".utf8).write(to: outside.appendingPathComponent("outside.txt"))
        let outsideLink = root.appendingPathComponent("Outside Link")
        try fm.createSymbolicLink(at: outsideLink, withDestinationURL: outside)
        let cycle = root.appendingPathComponent("Cycle")
        try fm.createSymbolicLink(at: cycle, withDestinationURL: root)
        try fm.createSymbolicLink(at: root.appendingPathComponent("Broken Link"), withDestinationURL: fixture.appendingPathComponent("absent-target"))

        let listing = try reader.read(root)
        try require(!listing.truncated && listing.skippedCount == 0, "Complete listing should not be truncated or skip valid metadata.")
        try require(!listing.entries.contains { $0.name == ".hidden" || $0.name == "Finder Hidden.txt" }, "Both dot and Finder-hidden items should be hidden.")
        try require(!listing.entries.contains { $0.name == "only-in-child.txt" || $0.name == "outside.txt" || $0.name == "Contents" }, "Enumeration must stay one level deep.")
        try require(listing.entries.filter { $0.name.hasPrefix("file") }.map { $0.name } == ["file2.txt", "file10.txt"], "Files must sort naturally.")
        try require(listing.entries.prefix { $0.isDirectory }.count == listing.entries.filter { $0.isDirectory }.count, "All folders must precede files.")
        try require(listing.entries.first { $0.name == "Nested" }?.isExpandable == true, "Ordinary subfolders must be expandable.")
        try require(listing.entries.first { $0.name == "Sample.app" }?.isExpandable == false, "App packages must stay closed.")
        try require(listing.entries.first { $0.name == "Outside Link" }?.isSymbolicLink == true, "Symbolic links must be identified.")
        try require(listing.entries.first { $0.name == "Outside Link" }?.isExpandable == false, "Symbolic links must not be expandable.")
        try require(listing.entries.first { $0.name == "Broken Link" }?.isSymbolicLink == true, "Broken links should remain visible as links.")
        let file = listing.entries.first { $0.name == "file2.txt" }
        try require(file?.size == 7 && file?.modified != nil, "File sizes and modification dates must come from metadata.")
        let hidden = try reader.read(root, showHidden: true)
        try require(hidden.entries.count == listing.entries.count + 2, "Show hidden should include both hidden items.")
        let unicodeName = "Résumé 🗂️ 100% #?.txt"
        try write(unicodeName)
        let unicodeListing = try reader.read(root)
        try require(unicodeListing.entries.contains { $0.name == unicodeName && $0.url.lastPathComponent == unicodeName }, "Unicode, spaces, percent signs, and URL punctuation must remain literal filenames.")
        let bounded = try reader.read(root, showHidden: true, limit: 3)
        try require(bounded.entries.count == 3 && bounded.truncated, "The read limit must bound examined entries.")
        let exactRoot = fixture.appendingPathComponent("Exact")
        try fm.createDirectory(at: exactRoot, withIntermediateDirectories: true)
        try Data().write(to: exactRoot.appendingPathComponent("one"))
        let exactListing = try reader.read(exactRoot, limit: 1)
        try require(!exactListing.truncated, "A listing exactly at the limit is complete.")

        try expectError("A file must be rejected.") { _ = try reader.read(root.appendingPathComponent("file2.txt")) }
        try expectError("A missing folder must produce an error.") { _ = try reader.read(fixture.appendingPathComponent("missing")) }
        try expectError("A root symbolic link must be rejected.") { _ = try reader.read(outsideLink) }
        try expectError("A root cycle must be rejected.") { _ = try reader.read(cycle) }
        try expectError("A package root must be rejected.") { _ = try reader.read(package) }
        try expectError("A zero limit must be rejected.") { _ = try reader.read(root, limit: 0) }
        try expectError("A remote URL must be rejected.") { _ = try reader.read(URL(string: "https://example.com")!) }

        let unreadable = fixture.appendingPathComponent("Unreadable")
        try fm.createDirectory(at: unreadable, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: unreadable.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: unreadable.path) }
        try expectError("An unreadable folder must produce an error rather than an empty listing.") { _ = try reader.read(unreadable) }
        print("PASS: folder listing: empty, hidden, natural sort, one-level reads, packages, links, metadata, caps, and unreadable/error states")
    }
}
