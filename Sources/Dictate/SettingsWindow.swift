import AppKit
import SwiftUI

@MainActor @Observable
final class SettingsNavigation {
    private var history: [Page] = [.settings]
    private var position = 0
    var search = ""
    var page: Page { history[position] }
    var canGoBack: Bool { position > 0 }
    var canGoForward: Bool { position + 1 < history.count }

    func select(_ page: Page) {
        guard self.page != page else { return }
        history.removeSubrange((position + 1)..<history.count)
        history.append(page)
        position += 1
    }

    func move(_ offset: Int) {
        guard history.indices.contains(position + offset) else { return }
        search = ""
        position += offset
    }

    var matches: [Page] {
        let terms = search.split(whereSeparator: \.isWhitespace)
        return Page.allCases.filter { page in
            let words = page.rawValue + " " + page.searchTerms
            return terms.allSatisfy { words.localizedCaseInsensitiveContains($0) }
        }
    }
}

private extension Page {
    var icon: (symbol: String, color: Color) {
        switch self {
        case .settings: ("mic.fill", .cyan)
        case .language: ("character.bubble.fill", .blue)
        case .dictionary: ("book.closed.fill", .orange)
        case .transcript: ("text.alignleft", .indigo)
        }
    }
}

private struct SidebarSearch: NSViewRepresentable {
    @Binding var query: String
    var selectFirst: () -> Void

    @MainActor final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: SidebarSearch
        init(_ parent: SidebarSearch) { self.parent = parent }
        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSSearchField { parent.query = field.stringValue }
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                parent.selectFirst()
                control.window?.makeFirstResponder(nil)
                return true
            case #selector(NSResponder.cancelOperation(_:)) where !parent.query.isEmpty:
                parent.query = ""
                return true
            default: return false
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = "Search"
        field.controlSize = .large
        field.sendsSearchStringImmediately = true
        field.setAccessibilityLabel("Search settings")
        field.delegate = context.coordinator
        field.identifier = NSUserInterfaceItemIdentifier("SettingsSearch")
        return field
    }
    func updateNSView(_ view: NSSearchField, context: Context) {
        context.coordinator.parent = self
        if view.stringValue != query { view.stringValue = query }
    }
}

private struct SettingsSidebar: View {
    @Bindable var navigation: SettingsNavigation

    var body: some View {
        VStack(spacing: 0) {
            SidebarSearch(query: $navigation.search) {
                if let first = navigation.matches.first { navigation.select(first) }
            }
            .frame(height: 28).padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 12)
            if navigation.matches.isEmpty {
                Text("No matching settings").foregroundStyle(.secondary).padding(.horizontal, 12)
                Spacer()
            } else {
                List(selection: Binding<Page?>(get: { navigation.page }, set: { page in
                    if let page { navigation.select(page) }
                })) {
                    ForEach(navigation.matches) { page in
                        Label {
                            Text(page.rawValue).lineLimit(1)
                        } icon: {
                            Image(systemName: page.icon.symbol)
                                .font(.system(size: 12, weight: .semibold))
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(page.icon.color)
                                .frame(width: 22, height: 22)
                                .background(Color(white: 0.12).gradient, in: .rect(cornerRadius: 5))
                                .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(0.13), lineWidth: 0.5) }
                        }
                        .tag(page).padding(.vertical, 2)
                    }
                }.listStyle(.sidebar).scrollContentBackground(.hidden)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct SettingsDetail: View {
    let navigation: SettingsNavigation
    let studio: Studio
    var body: some View {
        switch navigation.page {
        case .settings: GeneralSettings(studio: studio)
        case .language: LanguageSettings(studio: studio)
        case .dictionary: DictionarySettings(studio: studio)
        case .transcript: TranscriptView(studio: studio)
        }
    }
}

@MainActor
final class SettingsWindow: NSWindowController, NSToolbarDelegate {
    private let navigation = SettingsNavigation()
    private let arrows = NSSegmentedControl()
    private static let historyItem = NSToolbarItem.Identifier("DictateSettingsHistory")

    init(studio: Studio) {
        let split = NSSplitViewController()
        let sidebar = NSSplitViewItem(sidebarWithViewController: NSHostingController(rootView: SettingsSidebar(navigation: navigation)))
        sidebar.minimumThickness = 190
        sidebar.maximumThickness = 290
        sidebar.preferredThicknessFraction = 0.30
        sidebar.canCollapse = false
        sidebar.titlebarSeparatorStyle = .none
        let detail = NSSplitViewItem(viewController: NSHostingController(rootView: SettingsDetail(navigation: navigation, studio: studio)))
        detail.minimumThickness = 400
        detail.titlebarSeparatorStyle = .line
        split.splitView.isVertical = true
        split.addSplitViewItem(sidebar)
        split.addSplitViewItem(detail)

        let window = NSWindow(contentViewController: split)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = navigation.page.rawValue
        window.toolbarStyle = .unified
        window.setContentSize(NSSize(width: 760, height: 600))
        window.contentMinSize = NSSize(width: 610, height: 430)
        window.isReleasedWhenClosed = false
        // Keep open settings visible while editors and the menu bar take focus.
        window.level = .floating
        window.hidesOnDeactivate = false
        split.splitView.setPosition(224, ofDividerAt: 0)
        window.center()
        window.setFrameAutosaveName("DictateSettingsSidebar")
        super.init(window: window)

        arrows.segmentCount = 2
        arrows.trackingMode = .momentary
        arrows.segmentStyle = .automatic
        for (index, symbol) in ["chevron.backward", "chevron.forward"].enumerated() {
            let title = index == 0 ? "Back" : "Forward"
            arrows.setImage(NSImage(systemSymbolName: symbol, accessibilityDescription: title), forSegment: index)
            arrows.setToolTip(title, forSegment: index)
            arrows.setWidth(30, forSegment: index)
        }
        arrows.target = self
        arrows.action = #selector(navigate)
        let toolbar = NSToolbar(identifier: "DictateSettings")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        observeNavigation()
    }

    required init?(coder: NSCoder) { nil }

    func reveal(_ page: Page) {
        navigation.search = ""
        navigation.select(page)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private func observeNavigation() {
        withObservationTracking {
            window?.title = navigation.page.rawValue
            arrows.setEnabled(navigation.canGoBack, forSegment: 0)
            arrows.setEnabled(navigation.canGoForward, forSegment: 1)
        } onChange: { [weak self] in Task { @MainActor in self?.observeNavigation() } }
    }

    @objc func focusSettingsSearch(_ sender: Any?) {
        func search(in view: NSView) -> NSSearchField? {
            if let field = view as? NSSearchField { return field }
            for child in view.subviews {
                if let field = search(in: child) { return field }
            }
            return nil
        }
        if let root = window?.contentView, let field = search(in: root) {
            window?.makeFirstResponder(field)
            field.selectText(nil)
        }
    }

    @objc private func navigate() { navigation.move(arrows.selectedSegment == 0 ? -1 : 1) }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.sidebarTrackingSeparator, Self.historyItem, .flexibleSpace]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard id == Self.historyItem else { return nil }
        let item = NSToolbarItem(itemIdentifier: id)
        item.label = "Navigation"
        item.isNavigational = true
        item.view = arrows
        return item
    }
}
