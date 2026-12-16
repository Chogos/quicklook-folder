import AppKit

private final class BrowserSurface: NSView {
    override var isOpaque: Bool { return true }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

// The lease also stays alive in outstanding reads when the preview is replaced.
private final class FolderAccess {
    let url: URL
    private let scoped: Bool
    init(_ url: URL) { self.url = url; scoped = url.startAccessingSecurityScopedResource() }
    deinit { if scoped { url.stopAccessingSecurityScopedResource() } }
}

private final class BrowserNode: NSObject {
    let entry: FolderEntry?
    let message: String?
    let depth: Int
    var children: [BrowserNode]?
    var loading = false
    var sizeText: String?
    var modifiedText: String?
    init(entry: FolderEntry, depth: Int) { self.entry = entry; self.depth = depth; message = nil }
    init(message: String) { entry = nil; self.message = message; depth = 0 }
}

/// Construct constraints once; NSOutlineView recycles these cells while scrolling
/// and when a folder's loading placeholder is replaced with its real children.
private final class BrowserCell: NSTableCellView {
    private var textLeading: NSLayoutConstraint!

    init(column: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        identifier = column
        let text = NSTextField(labelWithString: "")
        text.lineBreakMode = .byTruncatingMiddle
        text.translatesAutoresizingMaskIntoConstraints = false
        addSubview(text); textField = text
        textLeading = text.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6)
        NSLayoutConstraint.activate([
            textLeading, text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            text.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        if column.rawValue == "name" {
            let icon = NSImageView()
            icon.imageScaling = .scaleProportionallyUpOrDown
            icon.translatesAutoresizingMaskIntoConstraints = false
            addSubview(icon); imageView = icon
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
                icon.centerYAnchor.constraint(equalTo: centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 18), icon.heightAnchor.constraint(equalToConstant: 18)
            ])
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func setIcon(_ image: NSImage?) {
        imageView?.image = image
        imageView?.isHidden = image == nil
        textLeading.constant = image == nil ? 6 : 30
    }
}

final class FolderBrowserViewController: NSViewController, NSOutlineViewDataSource,
    NSOutlineViewDelegate, NSSearchFieldDelegate {
    private let outline = NSOutlineView()
    private let titleLabel = NSTextField(labelWithString: "Look inside, with Space.")
    private let pathLabel = NSTextField(labelWithString: "Choose a folder to try the preview.")
    private let statusLabel = NSTextField(labelWithString: "No folder selected")
    private let hintLabel = NSTextField(labelWithString: "Read only · Subfolders load when expanded")
    private let search = NSSearchField()
    private let hidden = NSButton(checkboxWithTitle: "Hidden files", target: nil, action: nil)
    private let folderIcon = NSImageView()
    private var rootNodes: [BrowserNode] = []
    private var rootURL: URL?
    private var access: FolderAccess?
    private var generation = 0
    private var loadedCount = 0
    private var reservedCount = 0
    private var waitingReads: [(URL, BrowserNode)] = []
    private var rootTruncated = false
    private let readQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
        return queue
    }()
    private let noMatches = BrowserNode(message: "No loaded items match this filter.")
    private var visibleCache: [ObjectIdentifier: [BrowserNode]] = [:]
    private var matchCache: [ObjectIdentifier: Bool] = [:]
    private let maxNodes = 10000
    private let maxDepth = 16
    private var query: String { search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter(); formatter.dateStyle = .medium; formatter.timeStyle = .short
        return formatter
    }()

    override func loadView() {
        view = BrowserSurface(frame: NSRect(x: 0, y: 0, width: 920, height: 600))
        folderIcon.image = NativeFileIcons.shared.folder
        folderIcon.setAccessibilityLabel("Folder")
        folderIcon.imageScaling = .scaleProportionallyUpOrDown
        titleLabel.font = .systemFont(ofSize: 24, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.font = .systemFont(ofSize: 11)
        pathLabel.textColor = .secondaryLabelColor
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.isSelectable = true
        let labels = NSStackView(views: [titleLabel, pathLabel])
        labels.orientation = .vertical; labels.alignment = .leading; labels.spacing = 5
        let header = NSStackView(views: [folderIcon, labels])
        header.orientation = .horizontal; header.spacing = 16; header.alignment = .centerY
        folderIcon.translatesAutoresizingMaskIntoConstraints = false
        folderIcon.widthAnchor.constraint(equalToConstant: 48).isActive = true
        folderIcon.heightAnchor.constraint(equalToConstant: 48).isActive = true
        labels.setContentHuggingPriority(.defaultLow, for: .horizontal)

        search.placeholderString = "Filter loaded items by name"
        search.delegate = self
        search.setAccessibilityLabel("Filter loaded items by name")
        hidden.target = self; hidden.action = #selector(reloadFolder)
        let refresh = NSButton(image: NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh folder")!, target: self, action: #selector(reloadFolder))
        refresh.bezelStyle = .texturedRounded
        refresh.toolTip = "Reload the folder contents"
        let tools = NSStackView(views: [search, hidden, refresh])
        tools.orientation = .horizontal; tools.spacing = 12
        search.setContentHuggingPriority(.defaultLow, for: .horizontal)
        search.widthAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true

        let nameColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameColumn.title = "Name"; nameColumn.width = 440; nameColumn.minWidth = 220
        let kindColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("kind"))
        kindColumn.title = "Kind"; kindColumn.width = 110; kindColumn.minWidth = 70
        let sizeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("size"))
        sizeColumn.title = "Size"; sizeColumn.width = 95; sizeColumn.minWidth = 70
        let dateColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("modified"))
        dateColumn.title = "Modified"; dateColumn.width = 180; dateColumn.minWidth = 120
        [nameColumn, kindColumn, sizeColumn, dateColumn].forEach { outline.addTableColumn($0) }
        outline.outlineTableColumn = nameColumn
        outline.dataSource = self; outline.delegate = self
        outline.rowHeight = 30; outline.indentationPerLevel = 18
        outline.usesAlternatingRowBackgroundColors = true
        outline.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outline.allowsColumnReordering = false
        outline.allowsMultipleSelection = false
        outline.target = self; outline.doubleAction = #selector(toggleSelectedFolder)
        outline.setAccessibilityLabel("Folder contents")
        outline.setAccessibilityIdentifier("QuickLookFolderContents")
        let scroll = NSScrollView()
        scroll.documentView = outline; scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true; scroll.borderType = .bezelBorder

        statusLabel.font = .systemFont(ofSize: 11, weight: .medium)
        hintLabel.font = .systemFont(ofSize: 10)
        hintLabel.textColor = .secondaryLabelColor
        let footer = NSStackView(views: [statusLabel, NSView(), hintLabel])
        footer.orientation = .horizontal; footer.spacing = 8
        let stack = NSStackView(views: [header, tools, scroll, footer])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -18)
        ])
        [header, tools, scroll, footer].forEach {
            $0.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true
        scroll.setContentHuggingPriority(.defaultLow, for: .vertical)
        rootNodes = [BrowserNode(message: "Select a folder in Finder and press Space, or choose a folder above.")]
        outline.reloadData()
    }

    func showFolder(_ url: URL) {
        precondition(Thread.isMainThread)
        _ = view
        generation += 1
        readQueue.cancelAllOperations()
        waitingReads.removeAll()
        rootURL = url; access = FolderAccess(url)
        loadedCount = 0; reservedCount = 0; rootTruncated = false
        titleLabel.stringValue = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
        pathLabel.stringValue = url.path; pathLabel.toolTip = url.path
        rootNodes = [BrowserNode(message: "Loading folder contents…")]
        invalidateFilter()
        statusLabel.stringValue = "Loading…"
        outline.reloadData()
        readDirectory(url, parent: nil)
    }

    @objc private func reloadFolder() { if let url = rootURL { showFolder(url) } }

    // Filtering uses only nodes already loaded. Typing never walks the filesystem.
    func controlTextDidChange(_ obj: Notification) {
        invalidateFilter()
        outline.reloadData()
        if !query.isEmpty { expandLoadedMatches(rootNodes) }
        updateStatus()
    }

    private func expandLoadedMatches(_ nodes: [BrowserNode]) {
        for node in nodes where node.children != nil && matches(node) {
            outline.expandItem(node)
            expandLoadedMatches(node.children ?? [])
        }
    }

    private func matches(_ node: BrowserNode) -> Bool {
        if query.isEmpty { return true }
        let key = ObjectIdentifier(node)
        if let cached = matchCache[key] { return cached }
        let result = node.entry?.name.localizedStandardContains(query) == true || node.children?.contains(where: matches) == true
        matchCache[key] = result
        return result
    }

    private func invalidateFilter() { visibleCache.removeAll(); matchCache.removeAll() }

    private func visibleChildren(of node: BrowserNode?) -> [BrowserNode] {
        let nodes = node?.children ?? (node == nil ? rootNodes : [])
        if query.isEmpty { return nodes }
        let key = node.map { ObjectIdentifier($0) } ?? ObjectIdentifier(self)
        if let cached = visibleCache[key] { return cached }
        let filtered = nodes.filter { $0.message != nil || matches($0) }
        let result = node == nil && filtered.isEmpty ? [noMatches] : filtered
        visibleCache[key] = result
        return result
    }

    private func readDirectory(_ url: URL, parent: BrowserNode?) {
        let requestGeneration = generation
        let showHidden = hidden.state == .on
        let remaining = maxNodes - loadedCount - reservedCount
        guard remaining > 0 else {
            if loadedCount < maxNodes, let parent = parent {
                parent.loading = true
                parent.children = [BrowserNode(message: "Waiting for other folders…")]
                waitingReads.append((url, parent))
            } else {
                parent?.loading = false
                parent?.children = [BrowserNode(message: "Preview limit reached (10,000 items).")]
            }
            invalidateFilter()
            if let parent = parent { outline.reloadItem(parent, reloadChildren: true) }
            return
        }
        let lease = access
        let budget = min(2000, remaining)
        reservedCount += budget
        parent?.loading = true
        readQueue.addOperation { [weak self, lease] in
            _ = lease // Keep the security scope alive through this read.
            let result = Result { try FolderReader().read(url, showHidden: showHidden, limit: budget) }
            DispatchQueue.main.async { [weak self, lease] in
                _ = lease
                guard let self = self, self.generation == requestGeneration else { return }
                self.reservedCount -= budget
                parent?.loading = false
                let nodes: [BrowserNode]
                switch result {
                case .success(let listing):
                    let available = max(0, self.maxNodes - self.loadedCount)
                    let entries = Array(listing.entries.prefix(available))
                    self.loadedCount += entries.count
                    nodes = entries.map { BrowserNode(entry: $0, depth: (parent?.depth ?? -1) + 1) }
                    var messages: [BrowserNode] = []
                    if listing.truncated || entries.count < listing.entries.count {
                        messages.append(BrowserNode(message: "Preview limit reached. More items are in this folder."))
                    }
                    if listing.skippedCount > 0 {
                        messages.append(BrowserNode(message: "\(listing.skippedCount) items could not be read."))
                    }
                    let completeNodes = nodes + messages
                    if let parent = parent {
                        parent.children = completeNodes.isEmpty ? [BrowserNode(message: "This folder is empty.")] : completeNodes
                    } else {
                        self.rootTruncated = listing.truncated
                        self.rootNodes = completeNodes.isEmpty ? [BrowserNode(message: showHidden ? "This folder is empty." : "No visible items. Try showing hidden files.")] : completeNodes
                    }
                case .failure(let error):
                    nodes = [BrowserNode(message: "Cannot read folder: \(error.localizedDescription)")]
                    if let parent = parent { parent.children = nodes } else { self.rootNodes = nodes }
                }
                self.invalidateFilter()
                if let parent = parent { self.outline.reloadItem(parent, reloadChildren: true) }
                else { self.outline.reloadData() }
                self.updateStatus()
                let waiting = self.waitingReads
                self.waitingReads.removeAll()
                for (url, node) in waiting { self.readDirectory(url, parent: node) }
            }
        }
    }

    private func updateStatus() {
        let rootEntries = rootNodes.compactMap { $0.entry }
        let folders = rootEntries.filter { $0.isDirectory }.count
        let files = rootEntries.count - folders
        if loadedCount == 0, rootEntries.isEmpty {
            statusLabel.stringValue = "\(loadedCount) items loaded"
        } else {
            statusLabel.stringValue = "\(folders) folders · \(files) files\(rootTruncated ? "+" : "") · \(loadedCount) items loaded"
        }
        hintLabel.stringValue = query.isEmpty ? "Read only · Expand folders to browse" : "Filter covers loaded names only"
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        return visibleChildren(of: item as? BrowserNode).count
    }
    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        return visibleChildren(of: item as? BrowserNode)[index]
    }
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let node = item as? BrowserNode, node.entry?.isExpandable == true else { return false }
        return node.depth < maxDepth
    }
    func outlineView(_ outlineView: NSOutlineView, shouldExpandItem item: Any) -> Bool {
        guard let node = item as? BrowserNode, let entry = node.entry else { return false }
        if node.children == nil && !node.loading {
            node.children = [BrowserNode(message: "Loading…")]
            invalidateFilter()
            readDirectory(entry.url, parent: node)
        }
        return true
    }
    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        return (item as? BrowserNode)?.entry != nil
    }
    @objc private func toggleSelectedFolder() {
        let row = outline.clickedRow
        guard row >= 0, let node = outline.item(atRow: row) as? BrowserNode,
            node.entry?.isExpandable == true else { return }
        if outline.isItemExpanded(node) { outline.collapseItem(node) }
        else { outline.expandItem(node) }
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? BrowserNode, let identifier = tableColumn?.identifier else { return nil }
        let column = identifier.rawValue
        let cell = outlineView.makeView(withIdentifier: identifier, owner: self) as? BrowserCell ?? BrowserCell(column: identifier)
        guard let text = cell.textField else { return nil }
        text.font = .systemFont(ofSize: 12)
        text.textColor = .labelColor
        cell.setIcon(column == "name" ? node.entry.map { NativeFileIcons.shared.image(for: $0) } : nil)
        guard let entry = node.entry else {
            text.stringValue = column == "name" ? (node.message ?? "") : ""
            text.textColor = .secondaryLabelColor
            text.font = .systemFont(ofSize: 11)
            cell.toolTip = node.message
            return cell
        }
        switch column {
        case "name": text.stringValue = entry.name
        case "kind":
            text.stringValue = entry.isSymbolicLink ? "Link" : entry.isPackage ? "Package" : entry.isDirectory ? "Folder" : entry.url.pathExtension.isEmpty ? "File" : entry.url.pathExtension.uppercased()
            text.textColor = .secondaryLabelColor
        case "size":
            if node.sizeText == nil {
                node.sizeText = entry.isDirectory || entry.isSymbolicLink ? "—" : entry.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "—"
            }
            text.stringValue = node.sizeText ?? "—"
            text.textColor = .secondaryLabelColor
        case "modified":
            if node.modifiedText == nil { node.modifiedText = entry.modified.map { dateFormatter.string(from: $0) } ?? "—" }
            text.stringValue = node.modifiedText ?? "—"
            text.textColor = .secondaryLabelColor
        default: break
        }
        cell.toolTip = entry.url.path + (entry.depthWarning(node.depth, maxDepth: maxDepth))
        return cell
    }
}

private extension FolderEntry {
    func depthWarning(_ depth: Int, maxDepth: Int) -> String {
        return isExpandable && depth >= maxDepth ? "\nPreview depth limit reached." : ""
    }
}
