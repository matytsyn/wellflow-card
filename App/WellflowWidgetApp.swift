import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = WidgetModel()
    private let preferences = UserDefaults.standard
    private var card: DesktopCardPanel?
    private var cardMenuItem: NSMenuItem?
    private var settings: NSWindow?
    private var statusItem: NSStatusItem?
    private var midnightTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Brand.loadFonts()
        NSApp.setActivationPolicy(.accessory)
        makeMenu()
        showCard()
        model.start()

        let timer = Timer(timeInterval: 300, target: self, selector: #selector(refresh), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        scheduleMidnight()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(clockChanged), name: .NSSystemTimeZoneDidChange, object: nil)
        center.addObserver(self, selector: #selector(clockChanged), name: .NSSystemClockDidChange, object: nil)
        center.addObserver(self, selector: #selector(keepCardOnScreen), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(clockChanged), name: NSWorkspace.didWakeNotification, object: nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showCard(on: NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) })
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if urls.contains(WidgetSnapshot.settingsURL) { openSettings() }
    }

    private func makeMenu() {
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = Bundle.main.image(forResource: "WellflowMark")
        image?.size = NSSize(width: 17, height: 13)
        image?.isTemplate = true
        status.button?.image = image ?? NSImage(systemSymbolName: "waveform.path", accessibilityDescription: "Wellflow")
        status.button?.toolTip = "Карточка Wellflow"
        status.button?.setAccessibilityLabel("Карточка Wellflow")
        let menu = NSMenu()
        let cardItem = NSMenuItem(title: "Показать карточку", action: #selector(toggleCard), keyEquivalent: "")
        cardItem.target = self
        menu.addItem(cardItem)
        cardMenuItem = cardItem
        let items: [(String, Selector, String)] = [
            ("Обновить данные", #selector(refresh), "r"),
            ("Настройки…", #selector(openSettings), ","),
            ("Открыть Wellflow", #selector(openDashboard), ""),
            ("Завершить Wellflow", #selector(quit), "q")
        ]
        for (title, action, shortcut) in items {
            if action == #selector(quit) { menu.addItem(.separator()) }
            let item = NSMenuItem(title: title, action: action, keyEquivalent: shortcut)
            item.target = self
            menu.addItem(item)
        }
        status.menu = menu
        statusItem = status
    }

    private func showCard(on requestedScreen: NSScreen? = nil) {
        if card == nil {
            let window = DesktopCardPanel(contentRect: NSRect(origin: .zero, size: DesktopCard.size),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.title = "Карточка Wellflow"
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications, .ignoresCycle]
            window.isOpaque = false
            window.backgroundColor = .clear
            window.acceptsMouseMovedEvents = true
            window.hasShadow = true
            window.hidesOnDeactivate = false
            window.isReleasedWhenClosed = false
            let openSettings: () -> Void = { [weak self] in self?.openSettings() }
            window.openSettings = openSettings
            let hostingView = DesktopCardHostingView(rootView: DesktopCard(model: model,
                openSettings: openSettings,
                hide: { [weak self] in self?.hideCard() }))
            window.contentView = hostingView
            window.contentMinSize = DesktopCard.minimumSize
            window.minSize = DesktopCard.minimumSize
            window.maxSize = DesktopCard.maximumSize
            card = window
            let saved = preferences.string(forKey: "desktopCardFrame").map(NSRectFromString)
            if let saved, let screen = NSScreen.screens.first(where: { $0.visibleFrame.intersects(saved) }) {
                window.setFrame(fitCard(saved, in: screen.visibleFrame), display: false)
            } else if let screen = requestedScreen ?? NSScreen.screens.first {
                positionCard(on: screen, size: saved?.size ?? DesktopCard.size)
            }
            window.delegate = self
        }
        if let requestedScreen, let card, !requestedScreen.visibleFrame.contains(card.frame) {
            positionCard(on: requestedScreen)
        }
        card?.orderFrontRegardless()
        cardMenuItem?.title = "Скрыть карточку"
    }

    private func hideCard() {
        card?.orderOut(nil)
        cardMenuItem?.title = "Показать карточку"
    }

    @objc private func toggleCard() {
        if card?.isVisible == true { hideCard() }
        else { showCard(on: NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }) }
    }

    private func positionCard(on screen: NSScreen?, size: NSSize? = nil) {
        guard let area = screen?.visibleFrame, let card else { return }
        let size = DesktopCard.clampedSize(size ?? card.frame.size)
        let frame = NSRect(x: area.maxX - size.width - 24, y: area.maxY - size.height - 24,
                           width: size.width, height: size.height)
        card.setFrame(fitCard(frame, in: area), display: true)
    }

    private func fitCard(_ frame: NSRect, in area: NSRect) -> NSRect {
        let size = DesktopCard.clampedSize(frame.size)
        let width = min(area.width, size.width)
        let height = min(area.height, size.height)
        return NSRect(x: min(area.maxX - width, max(area.minX, frame.minX)),
                      y: min(area.maxY - height, max(area.minY, frame.minY)), width: width, height: height)
    }

    @objc private func keepCardOnScreen() {
        guard let card, !NSScreen.screens.contains(where: { $0.visibleFrame.contains(card.frame) }) else { return }
        positionCard(on: NSScreen.screens.first)
    }

    func windowDidMove(_ notification: Notification) { saveCardFrame(notification) }

    func windowDidResize(_ notification: Notification) { saveCardFrame(notification) }

    private func saveCardFrame(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === card else { return }
        preferences.set(NSStringFromRect(window.frame), forKey: "desktopCardFrame")
    }

    @objc private func openSettings() {
        if settings == nil {
            let window = NSWindow()
            let controller = NSHostingController(rootView: SettingsView(model: model) { [weak window] in
                window?.close()
            })
            controller.sizingOptions = [.preferredContentSize]
            window.contentViewController = controller
            window.styleMask = [.titled, .closable]
            window.title = "Wellflow"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settings = window
        }
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    @objc private func refresh() { model.refresh() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func openDashboard() { NSWorkspace.shared.open(URL(string: "https://wellflow.dev/dashboard/")!) }

    @objc private func clockChanged() {
        model.refresh()
        scheduleMidnight()
    }

    private func scheduleMidnight() {
        midnightTimer?.invalidate()
        guard let nextDay = Calendar.autoupdatingCurrent.dateInterval(of: .day, for: .now)?.end else { return }
        let timer = Timer(fireAt: nextDay, interval: 0, target: self, selector: #selector(clockChanged), userInfo: nil, repeats: false)
        RunLoop.main.add(timer, forMode: .common)
        midnightTimer = timer
    }

    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === settings { settings = nil }
    }
}

@main
struct WellflowWidgetApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
