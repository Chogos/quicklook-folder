import AppKit
import Quartz

final class PreviewViewController: NSViewController, QLPreviewingController {
    private let browser = FolderBrowserViewController()

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 920, height: 600))
        addChild(browser)
        browser.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(browser.view)
        NSLayoutConstraint.activate([
            browser.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            browser.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            browser.view.topAnchor.constraint(equalTo: view.topAnchor),
            browser.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        preferredContentSize = NSSize(width: 920, height: 600)
    }

    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        let prepare = {
            _ = self.view
            self.browser.showFolder(url)
            handler(nil) // Show the panel promptly; the directory listing loads asynchronously.
        }
        if Thread.isMainThread { prepare() } else { DispatchQueue.main.async(execute: prepare) }
    }
}
