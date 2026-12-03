#if DICTATE_BROWSER_CHECK
import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Runs inside a developer build to exercise the same macOS permission and
/// insertion path as dictation. Only targets a newly launched temporary profile.
@MainActor
enum BrowserInsertionCheck {
    static func run() async throws {
        let electron = CommandLine.arguments.dropFirst(2).first.map { URL(fileURLWithPath: $0) }
        let browserID = electron == nil ? "com.google.Chrome" : "com.github.Electron"
        guard let host = electron ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: browserID),
              Bundle(url: host)?.bundleIdentifier == browserID else {
            throw FlowError("Install Chrome or supply the path to a standalone Electron.app.")
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("editor.html")
        let token = UUID().uuidString
        let phrase = "Dictate browser test."
        let html = """
        <meta charset="utf-8"><title>\(token)-loading</title>
        <textarea id="plain" aria-label="Plain text"></textarea>
        <div contenteditable="true" id="rich" aria-label="Rich text"></div>
        <script>
        const plain = document.querySelector('#plain'), rich = document.querySelector('#rich');
        function focusEditor() {
          if (document.title.endsWith('-loading')) { plain.focus(); document.title = '\(token)-plain'; }
        }
        window.addEventListener('focus', focusEditor); focusEditor();
        plain.oninput = () => {
          if (plain.value === '\(phrase)') {
            setTimeout(() => { rich.focus(); document.title = '\(token)-rich'; }, 100);
          }
        };
        rich.oninput = () => { if (rich.textContent === '\(phrase)') document.title = '\(token)-passed'; };
        </script>
        """
        try html.write(to: file, atomically: true, encoding: .utf8)
        let options = NSWorkspace.OpenConfiguration()
        options.createsNewApplicationInstance = true
        options.arguments = ["--user-data-dir=" + root.appendingPathComponent("profile").path,
                             "--no-first-run", "--no-default-browser-check", "--disable-background-networking",
                             "--app=" + file.absoluteString]
        if electron != nil {
            let main = root.appendingPathComponent("main.cjs")
            try """
            const {app, BrowserWindow, Menu} = require('electron');
            let win;
            app.whenReady().then(() => {
              Menu.setApplicationMenu(Menu.buildFromTemplate([{ role: 'appMenu' }, { role: 'editMenu' }]));
              win = new BrowserWindow({ width: 600, height: 280 });
              win.loadFile(require('path').join(__dirname, 'editor.html'));
              win.focus();
            });
            app.on('window-all-closed', () => app.quit());
            """.write(to: main, atomically: true, encoding: .utf8)
            options.arguments = ["--user-data-dir=" + root.appendingPathComponent("profile").path, main.path]
        }
        let existingPIDs = Set(NSRunningApplication.runningApplications(withBundleIdentifier: browserID).map(\.processIdentifier))
        let browser = try await NSWorkspace.shared.openApplication(at: host, configuration: options)
        guard !existingPIDs.contains(browser.processIdentifier) else { throw FlowError("Chrome reused an existing profile.") }
        defer { browser.terminate() }
        let app = AXUIElementCreateApplication(browser.processIdentifier)
        for stage in ["plain", "rich", "passed"] {
            let deadline = ContinuousClock.now.advanced(by: .seconds(15))
            while !hasWindowTitle(token + "-" + stage, in: app) {
                guard ContinuousClock.now < deadline else { throw FlowError("Browser did not reach stage: " + stage) }
                try await Task.sleep(for: .milliseconds(100))
            }
            if stage == "passed" { print("PASS: textarea and contenteditable received the exact test phrase."); return }
            let front = NSWorkspace.shared.frontmostApplication
            var item: CFTypeRef?
            let focusError = AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &item)
            var role: CFTypeRef?
            if let item, CFGetTypeID(item) == AXUIElementGetTypeID() {
                AXUIElementCopyAttributeValue(item as! AXUIElement, kAXRoleAttribute as CFString, &role)
            }
            print("Fixture frontmost=\(front?.processIdentifier == browser.processIdentifier) browserPolicy=\(browser.activationPolicy.rawValue) AXFocus=\(focusError.rawValue) role=\(role as? String ?? "none") secureInput=\(IsSecureEventInputEnabled())")
            guard front?.processIdentifier == browser.processIdentifier,
                  let target = await InsertionTarget.resolve(in: browser), target.pid == browser.processIdentifier,
                  hasWindowTitle(token + "-" + stage, in: app) else { throw FlowError("No focused field in test window: " + stage) }
            let studio = Studio()
            studio.phase = .finishing
            studio.last = phrase
            await studio.deliver(phrase, destination: .external, to: .general,
                                 startingCount: NSPasteboard.general.changeCount, target: target, bundleID: browserID)
            guard studio.phase == .idle, !studio.showsFloatingBar, studio.last == phrase else {
                throw FlowError("Recording indicator stayed open after delivery to " + stage)
            }
            print("Indicator dismissed after delivery to " + stage)
        }
    }

    private static func hasWindowTitle(_ title: String, in app: AXUIElement) -> Bool {
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window, CFGetTypeID(window) == AXUIElementGetTypeID() else { return false }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &value) == .success,
              let text = value as? String else { return false }
        return text.contains(title)
    }
}
#endif
