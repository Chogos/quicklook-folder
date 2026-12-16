import AppKit

private enum BenchmarkError: Error { case arguments, enumeration }

/// Standalone release-mode timings. No directory or file names are printed.
@main
enum PerformanceBenchmarks {
    private static var checksum = 0
    private static let entryKeys: Set<URLResourceKey> = [
        .nameKey, .isDirectoryKey, .isSymbolicLinkKey, .isPackageKey,
        .isHiddenKey, .fileSizeKey, .contentModificationDateKey
    ]

    private static func milliseconds(_ body: () throws -> Void) rethrows -> Double {
        let start = ProcessInfo.processInfo.systemUptime
        try body()
        return (ProcessInfo.processInfo.systemUptime - start) * 1_000
    }

    private static func report(_ label: String, repetitions: Int = 9, body: () throws -> Void) rethrows {
        let values = try (0..<repetitions).map { _ in try milliseconds(body) }.sorted()
        print(String(format: "%@: median %.3f ms; min %.3f; max %.3f (%d runs)",
                     label, values[values.count / 2], values.first!, values.last!, repetitions))
    }

    // Mirrors the reader's metadata enumeration without the final name sort.
    // This is a component measurement, not an alternate production reader.
    private static func unsortedEntries(_ root: URL) throws -> [FolderEntry] {
        _ = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey])
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: Array(entryKeys),
            options: [.skipsSubdirectoryDescendants, .skipsPackageDescendants]
        ) else { throw BenchmarkError.enumeration }
        var entries: [FolderEntry] = []
        while let child = enumerator.nextObject() as? URL {
            if entries.count == FolderReader.defaultLimit { break }
            let values = try child.resourceValues(forKeys: entryKeys)
            let isDirectory = values.isDirectory == true
            let isLink = values.isSymbolicLink == true
            entries.append(FolderEntry(
                url: child, name: values.name ?? child.lastPathComponent,
                isDirectory: isDirectory, isSymbolicLink: isLink,
                isPackage: values.isPackage == true,
                size: !isDirectory && !isLink ? values.fileSize.map { Int64($0) } : nil,
                modified: values.contentModificationDate
            ))
        }
        return entries
    }

    private static func benchmarkDirectory(_ root: URL, label: String) throws {
        let reader = FolderReader()
        let initial = try milliseconds { checksum += try reader.read(root, showHidden: true).entries.count }
        let listing = try reader.read(root, showHidden: true)
        print("\(label): \(listing.entries.count) rows; truncated=\(listing.truncated); first read \(String(format: "%.3f", initial)) ms")
        try report("\(label) full reader") { checksum += try reader.read(root, showHidden: true).entries.count }
        try report("\(label) enumeration + metadata (no sort)") { checksum += try unsortedEntries(root).count }
        let entries = try unsortedEntries(root)
        report("\(label) natural sort of enumeration order") {
            let sorted = entries.sorted { lhs, rhs in
                if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
                let order = lhs.name.localizedStandardCompare(rhs.name)
                return order == .orderedSame ? lhs.url.path < rhs.url.path : order == .orderedAscending
            }
            checksum += sorted.count
        }
    }

    private static func benchmarkIcons() {
        _ = NSApplication.shared
        let types = ["txt", "md", "swift", "go", "png", "jpg", "pdf", "zip", "docx", "json", "mov", "public.folder"]
        let workspace = NSWorkspace.shared
        let first = milliseconds {
            for type in types { checksum += Int(workspace.icon(forFileType: type).size.width) }
        }
        print(String(format: "native icons first 12-type batch: %.3f ms", first))
        report("native icons: 2,000 NSWorkspace lookups across 12 types") {
            for index in 0..<2_000 {
                checksum += Int(workspace.icon(forFileType: types[index % types.count]).size.width)
            }
        }
        var cache: [String: NSImage] = [:]
        for type in types { cache[type] = workspace.icon(forFileType: type) }
        report("native icons: 2,000 dictionary cache hits across 12 types") {
            for index in 0..<2_000 { checksum += Int(cache[types[index % types.count]]!.size.width) }
        }
    }

    static func main() throws {
        guard CommandLine.arguments.count >= 2 else {
            print("Usage: PerformanceBenchmarks scratch-directory [additional-directory ...]")
            throw BenchmarkError.arguments
        }
        let fm = FileManager.default
        let scratch = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let fixture = scratch.appendingPathComponent("QuickLookFolderBenchmark-\(UUID().uuidString)")
        try fm.createDirectory(at: fixture, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: fixture) }
        let types = ["txt", "swift", "pdf", "png", "md", "json", "zip", "docx"]
        for index in 0..<1_900 {
            let name = String(format: "item-%04d.%@", index, types[index % types.count])
            try Data().write(to: fixture.appendingPathComponent(name))
        }
        for index in 0..<100 {
            let child = fixture.appendingPathComponent(String(format: "folder-%03d", index))
            try fm.createDirectory(at: child, withIntermediateDirectories: true)
            // These descendants must not contribute to one-level read cost.
            for nested in 0..<5 { try Data().write(to: child.appendingPathComponent("nested-\(nested).txt")) }
        }
        print("Release benchmark; one-level metadata only; nine warm runs after first read.")
        print("Synthetic fixture: 1,900 files + 100 directories; 500 nested files excluded.")
        try benchmarkDirectory(fixture, label: "synthetic 2,000-child folder")
        for (index, path) in CommandLine.arguments.dropFirst(2).enumerated() {
            try benchmarkDirectory(URL(fileURLWithPath: path, isDirectory: true), label: "additional directory #\(index + 1)")
        }
        benchmarkIcons()
        print("Checksum: \(checksum)")
    }
}
