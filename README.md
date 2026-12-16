# QuickLook Folder

Browse folder contents in Finder's Quick Look preview. Select a folder and press
Space to see its files, sizes and modification dates. Expand subfolders without
leaving the preview.

## Build

Requires macOS 11 or later and Apple's Command Line Tools. Install the tools with
`xcode-select --install` if you don't have them.

Run from the repository root:

```sh
./scripts/build.sh
```

For a build that runs on Apple Silicon and Intel Macs:

```sh
./scripts/build.sh --universal
```

The build writes `dist/QuickLook Folder.app` and `dist/QuickLook-Folder.zip`.
It signs the app and extension locally. The build is ad-hoc signed and isn't
Apple-notarized. No developer account or package downloads are required.

## Install

1. Unzip `dist/QuickLook-Folder.zip`.
2. Move `QuickLook Folder.app` to Applications and open it once.
3. Open System Settings > General > Login Items & Extensions > Quick Look and
   enable QuickLook Folder. The app's **Extension Settings** button opens this page.
   On older macOS versions, look under Extensions > Quick Look.
4. Select a folder in Finder and press Space.

You can close the app after setup. **Choose Folder...** lets you try the browser
in a separate window.

## Use

- Click a disclosure triangle or double-click a folder to expand it.
- Filter by name across items already loaded. Expand a folder to include its
  children in the filter.
- Use **Hidden files** to include hidden items, or **Refresh** to reload the listing.

Folders sort first, followed by files in natural name order. Icons come from
macOS. The browser reads metadata and has read-only access to selected folders.
It has no network access, login item or background helper.

Each directory read examines up to 2,000 entries, including hidden items. A preview
holds up to 10,000 entries and supports 16 levels of expansion. Larger listings
show a limit message. Symbolic links and application or document packages stay
closed. Sizes are shown for files; recursive folder sizes aren't calculated.

Finder can keep control of the arrow keys while Quick Look is open. Use the
pointer to navigate the tree. Cloud and network folders can take longer to load.

## Development

```sh
./scripts/test.sh
./scripts/test.sh --ui
```

The first command tests the filesystem reader. The second also tests the AppKit
browser and needs a logged-in graphical session. See [Performance](docs/performance.md)
for the benchmark command.

The extension is bundled inside the app. `Sources/Shared` contains the directory
reader and browser, `Sources/Extension` handles Quick Look requests, and
`Sources/App` contains the setup window. The build generates the app icon from
the local macOS folder icon.

Tested on macOS 26.7.3 with Apple Silicon. Both architectures compile; Intel
execution and older macOS versions still need testing.

## Troubleshooting

If Quick Look shows the standard folder icon, open QuickLook Folder once, check
its extension toggle, then close and reopen the preview. If another folder preview
extension is enabled, disable it while testing QuickLook Folder.

Use the ZIP when moving the build out of a cloud-synced directory. File providers
can attach Finder metadata to live app bundles and invalidate signature checks.
The build creates the ZIP outside the synced directory.

To uninstall, disable the extension and move `QuickLook Folder.app` to the Trash.

## License

[MIT](LICENSE).
