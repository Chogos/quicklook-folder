import AppKit

/// System file-type icons, cached once per type rather than looked up per row.
/// Type icons do not inspect file contents or download cloud-file thumbnails.
final class NativeFileIcons {
    static let shared = NativeFileIcons()
    private let cache = NSCache<NSString, NSImage>()

    private init() { cache.countLimit = 128 }

    var folder: NSImage { return image(forType: "public.folder") }

    func image(for entry: FolderEntry) -> NSImage {
        if entry.isSymbolicLink { return image(forType: "public.symlink") }
        if entry.isDirectory && !entry.isPackage { return folder }
        let fileExtension = entry.url.pathExtension.lowercased()
        return image(forType: fileExtension.isEmpty ? "public.data" : fileExtension)
    }

    private func image(forType type: String) -> NSImage {
        precondition(Thread.isMainThread)
        let key = type as NSString
        if let image = cache.object(forKey: key) { return image }
        let image = NSWorkspace.shared.icon(forFileType: type)
        cache.setObject(image, forKey: key)
        return image
    }
}
