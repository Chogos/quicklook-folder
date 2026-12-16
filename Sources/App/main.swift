import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private let browser = FolderBrowserViewController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        makeMenu()
        let controller = NSViewController()
        controller.view = NSView(frame: NSRect(x: 0, y: 0, width: 960, height: 720))
        let intro = NSTextField(wrappingLabelWithString: "Enable QuickLook Folder in System Settings → General → Login Items & Extensions → Quick Look. Then select a folder in Finder and press Space.")
        intro.font = .systemFont(ofSize: 12)
        intro.textColor = .secondaryLabelColor
        let choose = NSButton(title: "Choose Folder…", target: self, action: #selector(chooseFolder))
        choose.bezelStyle = .rounded
        let settings = NSButton(title: "Extension Settings", target: self, action: #selector(openSettings))
        settings.bezelStyle = .rounded
        let buttons = NSStackView(views: [choose, settings, NSView()])
        buttons.orientation = .horizontal; buttons.spacing = 8
        let onboarding = NSStackView(views: [intro, buttons])
        onboarding.orientation = .vertical; onboarding.alignment = .leading; onboarding.spacing = 10
        onboarding.translatesAutoresizingMaskIntoConstraints = false
        controller.addChild(browser)
        browser.view.translatesAutoresizingMaskIntoConstraints = false
        controller.view.addSubview(onboarding); controller.view.addSubview(browser.view)
        NSLayoutConstraint.activate([
            onboarding.topAnchor.constraint(equalTo: controller.view.topAnchor, constant: 18),
            onboarding.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor, constant: 24),
            onboarding.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor, constant: -24),
            intro.widthAnchor.constraint(equalTo: onboarding.widthAnchor),
            browser.view.topAnchor.constraint(equalTo: onboarding.bottomAnchor, constant: 6),
            browser.view.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor),
            browser.view.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor),
            browser.view.bottomAnchor.constraint(equalTo: controller.view.bottomAnchor)
        ])
        window = NSWindow(contentViewController: controller)
        window.title = "QuickLook Folder"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.minSize = NSSize(width: 700, height: 480)
        window.setContentSize(NSSize(width: 960, height: 720))
        window.center(); window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        let args = CommandLine.arguments
        if let index = args.firstIndex(of: "--preview"), index + 1 < args.count {
            browser.showFolder(URL(fileURLWithPath: args[index + 1], isDirectory: true))
        }
    }

    @objc private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Preview"
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK, let url = panel.url { self?.browser.showFolder(url) }
        }
    }
    @objc private func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences?extensionPointIdentifier=com.apple.quicklook.preview") {
            NSWorkspace.shared.open(url)
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { return true }
    private func makeMenu() {
        let menu = NSMenu()
        let appItem = NSMenuItem(); menu.addItem(appItem)
        let appMenu = NSMenu(); appItem.submenu = appMenu
        appMenu.addItem(withTitle: "About QuickLook Folder", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit QuickLook Folder", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let fileItem = NSMenuItem(); menu.addItem(fileItem)
        let fileMenu = NSMenu(title: "File"); fileItem.submenu = fileMenu
        let open = fileMenu.addItem(withTitle: "Choose Folder…", action: #selector(chooseFolder), keyEquivalent: "o")
        open.target = self
        let editItem = NSMenuItem(); menu.addItem(editItem)
        let edit = NSMenu(title: "Edit"); editItem.submenu = edit
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        NSApp.mainMenu = menu
    }
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.regular)
application.run()
