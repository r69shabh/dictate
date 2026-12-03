import AppKit
import SwiftUI
import AVFoundation

@main
enum DictateApp {
    @MainActor static func main() async {
        #if DICTATE_BROWSER_CHECK
        if CommandLine.arguments.dropFirst().first == "--check-browser-insertion" {
            _ = NSApplication.shared
            do { try await BrowserInsertionCheck.run() }
            catch { FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8)); exit(1) }
            return
        }
        #endif
        if CommandLine.arguments.dropFirst().first == "--benchmark" {
            do { try await Benchmark.run(Array(CommandLine.arguments.dropFirst(2))) }
            catch { FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8)); exit(1) }
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

private final class IndicatorHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let studio = Studio()
    private let menuActivity = MenuActivity()
    private var item: NSStatusItem!
    private let menu = NSMenu()
    private var settingsWindow: SettingsWindow?
    private var bar: FloatingPanel?
    private var barScreen: NSScreen?
    private var observers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        menu.delegate = self
        item.button?.target = self
        item.button?.action = #selector(statusClick)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        installEditingMenu()
        updateIcon()
        observeActivity()
        studio.showResult = { [weak self] in self?.showWindow(.transcript) }
        studio.configure()
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.studio.cancel() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.studio.interrupted() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.studio.editorActivated(app) }
        })
        if !UserDefaults.standard.bool(forKey: "settingsIntroduced") || CommandLine.arguments.contains("--typing-setup") {
            showWindow(.settings)
            UserDefaults.standard.set(true, forKey: "settingsIntroduced")
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { studio.handleRecordingLink(url) }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        studio.refreshTypingAccess()
        menuActivity.becameActive(studio: studio)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await menuActivity.finish()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private func observeActivity() {
        withObservationTracking {
            menuActivity.sync(studio: studio)
        } onChange: { [weak self] in Task { @MainActor in self?.observeActivity() } }
    }

    private func updateIcon() {
        withObservationTracking {
            if studio.showsFloatingBar {
                if bar?.isVisible != true { showBar() }
            } else if bar?.isVisible == true {
                bar?.orderOut(nil)
            }
            item.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Dictate, " + studio.status)
            item.button?.image?.isTemplate = true
            item.button?.toolTip = studio.usesLiveActivity ? "Dictate Settings" :
                studio.busy ? studio.status : "Click to dictate · Right-click for settings"
        } onChange: { [weak self] in Task { @MainActor in self?.updateIcon() } }
    }

    @objc private func statusClick() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true,
           let button = item.button {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -3), in: button)
        } else if studio.usesLiveActivity {
            settings()
        } else {
            studio.toggle(.external)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if studio.usesLiveActivity, !studio.activityNotice.isEmpty, studio.phase == .listening {
            menu.addItem(withTitle: "Stop Dictation", action: #selector(stopDictation), keyEquivalent: "").target = self
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: "Settings…", action: #selector(settings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Dictate", action: #selector(quit), keyEquivalent: "q").target = self
    }

    private func installEditingMenu() {
        let main = NSMenu()
        let appMenu = NSMenu()
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        main.addItem(appItem)
        appMenu.addItem(withTitle: "Settings…", action: #selector(settings), keyEquivalent: ",").target = self
        appMenu.addItem(withTitle: "Quit Dictate", action: #selector(quit), keyEquivalent: "q").target = self
        let edit = NSMenu(title: "Edit")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)
        for (title, action, key) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
                                    ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        edit.addItem(.separator())
        edit.addItem(withTitle: "Search Settings", action: #selector(SettingsWindow.focusSettingsSearch(_:)), keyEquivalent: "f")
        NSApp.mainMenu = main
    }

    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func stopDictation() { studio.stop() }
    @objc private func settings() { showWindow(.settings) }

    private func showWindow(_ page: Page) {
        if settingsWindow == nil { settingsWindow = SettingsWindow(studio: studio) }
        studio.refreshDevices()
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.reveal(page)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow(.settings)
        return true
    }

    private func showBar() {
        barScreen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        if bar == nil {
            let panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 210, height: 54),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            panel.hidesOnDeactivate = false
            panel.isFloatingPanel = true
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            self.bar = panel
            panel.contentView = IndicatorHostingView(rootView: RecordingBar(studio: studio).padding(5))
        }
        let size = RecordingBar.size
        placeBar(CGSize(width: size.width + 10, height: size.height + 10))
        bar?.orderFrontRegardless()
    }

    private func placeBar(_ size: CGSize) {
        guard let frame = barScreen?.visibleFrame, size.width > 0, size.height > 0 else { return }
        bar?.setFrame(NSRect(x: round(frame.midX - size.width / 2), y: frame.minY + 22,
                             width: ceil(size.width), height: ceil(size.height)), display: true)
    }
}
