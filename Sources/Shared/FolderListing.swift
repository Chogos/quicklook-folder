import Foundation

struct FolderEntry {
    let url: URL
    let name: String
    let isDirectory: Bool
    let isSymbolicLink: Bool
    let isPackage: Bool
    let size: Int64?
    let modified: Date?

    var isExpandable: Bool {
        isDirectory && !isSymbolicLink && !isPackage
    }
}

struct FolderListing {
    let entries: [FolderEntry]
    let truncated: Bool
    /// Entries whose metadata could not be read; excludes intentionally hidden items.
    let skippedCount: Int
}

enum FolderListingError: LocalizedError {
    case notFileURL
    case invalidLimit
    case notDirectory(URL)
    case symbolicLink(URL)
    case package(URL)
    case unreadable(URL, Error)

    var errorDescription: String? {
        switch self {
        case .notFileURL:
            return "Choose a local folder."
        case .invalidLimit:
            return "The folder entry limit must be greater than zero."
        case .notDirectory(let url):
            return "“\(url.lastPathComponent)” is not a folder."
        case .symbolicLink(let url):
            return "“\(url.lastPathComponent)” is a symbolic link. Open the original folder to preview it."
        case .package(let url):
            return "“\(url.lastPathComponent)” is an application or document package. Its contents are not expanded."
        case .unreadable(let url, let error):
            return "Could not read “\(url.lastPathComponent)”: \(error.localizedDescription)"
        }
    }
}

/// Reads metadata for one directory level. Does not open files or descend into children.
final class FolderReader {
    static let defaultLimit = 2_000

    /// The limit bounds entries examined, including hidden entries, not just visible rows.
    /// This keeps a directory with millions of hidden files from causing an unbounded scan.
    func read(_ url: URL, showHidden: Bool = false, limit: Int = FolderReader.defaultLimit) throws -> FolderListing {
        guard url.isFileURL else { throw FolderListingError.notFileURL }
        guard limit > 0 else { throw FolderListingError.invalidLimit }

        let rootValues: URLResourceValues
        do {
            rootValues = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey])
        } catch {
            throw FolderListingError.unreadable(url, error)
        }
        guard rootValues.isSymbolicLink != true else { throw FolderListingError.symbolicLink(url) }
        guard rootValues.isDirectory == true else { throw FolderListingError.notDirectory(url) }
        guard rootValues.isPackage != true else { throw FolderListingError.package(url) }

        let keys: Set<URLResourceKey> = [
            .nameKey, .isDirectoryKey, .isSymbolicLinkKey, .isPackageKey,
            .isHiddenKey, .fileSizeKey, .contentModificationDateKey
        ]
        var enumerationError: Error?
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsSubdirectoryDescendants, .skipsPackageDescendants],
            errorHandler: { _, error in
                enumerationError = error
                return false
            }
        ) else {
            throw FolderListingError.unreadable(url, NSError(
                domain: NSCocoaErrorDomain, code: NSFileReadUnknownError,
                userInfo: [NSLocalizedDescriptionKey: "The directory could not be enumerated."]
            ))
        }

        var entries: [FolderEntry] = []
        var examinedCount = 0
        var skippedCount = 0
        var truncated = false
        while let child = enumerator.nextObject() as? URL {
            // nextObject only reads one additional entry to detect a truncated listing.
            if examinedCount == limit {
                truncated = true
                break
            }
            examinedCount += 1
            do {
                let values = try child.resourceValues(forKeys: keys)
                let name = values.name ?? child.lastPathComponent
                if !showHidden && (name.hasPrefix(".") || values.isHidden == true) { continue }
                let isDirectory = values.isDirectory == true
                let isLink = values.isSymbolicLink == true
                let size = !isDirectory && !isLink ? values.fileSize.map { Int64($0) } : nil
                entries.append(FolderEntry(
                    url: child, name: name, isDirectory: isDirectory,
                    isSymbolicLink: isLink, isPackage: values.isPackage == true,
                    size: size, modified: values.contentModificationDate
                ))
            } catch {
                skippedCount += 1
            }
        }

        // An unreadable folder must never look like a successfully read empty folder.
        if let error = enumerationError { throw FolderListingError.unreadable(url, error) }
        entries.sort { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            let order = lhs.name.localizedStandardCompare(rhs.name)
            if order == .orderedSame { return lhs.url.path < rhs.url.path }
            return order == .orderedAscending
        }
        return FolderListing(entries: entries, truncated: truncated, skippedCount: skippedCount)
    }
}
