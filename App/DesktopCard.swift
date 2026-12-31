import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class DesktopCardPanel: NSPanel {
    var openSettings: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown && !isKeyWindow { makeKey() }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard modifiers == .command, let openSettings,
              event.charactersIgnoringModifiers == "," || event.keyCode == kVK_ANSI_Comma else {
            return super.performKeyEquivalent(with: event)
        }
        openSettings()
        return true
    }
}

final class DesktopCardHostingView: NSView {
    init(rootView: DesktopCard) {
        super.init(frame: NSRect(origin: .zero, size: DesktopCard.size))
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.cornerRadius = DesktopCard.cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        let host = NSHostingView(rootView: rootView)
        host.sizingOptions = []
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        for horizontal in ResizeAxis.allCases {
            for vertical in ResizeAxis.allCases where horizontal != .fixed || vertical != .fixed {
                addSubview(ResizeHandle(horizontal: horizontal, vertical: vertical, bounds: bounds))
            }
        }
    }

    required init?(coder: NSCoder) { nil }
}

private enum ResizeAxis: CGFloat, CaseIterable {
    case start = -1, fixed = 0, end = 1
}

private final class ResizeHandle: NSView {
    private let horizontal: ResizeAxis
    private let vertical: ResizeAxis
    private var drag: (pointer: NSPoint, frame: NSRect)?
    private lazy var resizeCursor: NSCursor = {
        if horizontal == .fixed { return .resizeUpDown }
        if vertical == .fixed { return .resizeLeftRight }
        let left = horizontal == .start
        let top = vertical == .end
        if #available(macOS 15, *) {
            if top {
                return .frameResize(position: left ? .topLeft : .topRight, directions: .all)
            }
            return .frameResize(position: left ? .bottomLeft : .bottomRight, directions: .all)
        }
        let symbol = left == top ? "arrow.up.left.and.arrow.down.right" : "arrow.up.right.and.arrow.down.left"
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) else {
            return .resizeLeftRight
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: image.size.width / 2, y: image.size.height / 2))
    }()

    init(horizontal: ResizeAxis, vertical: ResizeAxis, bounds: NSRect) {
        self.horizontal = horizontal
        self.vertical = vertical
        let top = NSSize(width: 12, height: 20)
        let bottom = NSSize(width: 36, height: 30)
        let corner = vertical == .end ? top : bottom
        // The top buttons start six points below the edge in compact mode.
        let edge: CGFloat = 6
        let frame: NSRect
        let mask: NSView.AutoresizingMask
        if horizontal == .fixed {
            frame = NSRect(x: corner.width, y: vertical == .start ? 0 : bounds.height - edge,
                           width: bounds.width - 2 * corner.width, height: edge)
            mask = [.width, vertical == .start ? .maxYMargin : .minYMargin]
        } else if vertical == .fixed {
            frame = NSRect(x: horizontal == .start ? 0 : bounds.width - edge, y: bottom.height,
                           width: edge, height: bounds.height - bottom.height - top.height)
            mask = [.height, horizontal == .start ? .maxXMargin : .minXMargin]
        } else {
            frame = NSRect(x: horizontal == .start ? 0 : bounds.width - corner.width,
                           y: vertical == .start ? 0 : bounds.height - corner.height,
                           width: corner.width, height: corner.height)
            mask = [horizontal == .start ? .maxXMargin : .minXMargin,
                    vertical == .start ? .maxYMargin : .minYMargin]
        }
        super.init(frame: frame)
        autoresizingMask = mask
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .cursorUpdate,
            .mouseEnteredAndExited, .mouseMoved, .enabledDuringMouseDrag], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: resizeCursor)
    }

    override func cursorUpdate(with event: NSEvent) { showResizeCursor() }
    override func mouseMoved(with event: NSEvent) { showResizeCursor() }
    override func mouseEntered(with event: NSEvent) { showResizeCursor() }

    private func showResizeCursor() {
        // Crossing transparent pixels can leave AppKit's cached cursor out of sync with WindowServer.
        if NSCursor.current === resizeCursor { NSCursor.arrow.set() }
        resizeCursor.set()
    }

    override func mouseExited(with event: NSEvent) {
        guard drag == nil, let window else { return }
        // Resizing can queue an exit for the handle's previous position.
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        if !bounds.contains(point) { NSCursor.arrow.set() }
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        drag = (window.convertPoint(toScreen: event.locationInWindow), window.frame)
        resizeCursor.set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let drag else { return }
        let pointer = window.convertPoint(toScreen: event.locationInWindow)
        let dx = pointer.x - drag.pointer.x
        let dy = pointer.y - drag.pointer.y
        let size = DesktopCard.clampedSize(NSSize(width: drag.frame.width + horizontal.rawValue * dx,
                                                  height: drag.frame.height + vertical.rawValue * dy))
        let x = horizontal == .start ? drag.frame.maxX - size.width : drag.frame.minX
        let y = vertical == .start ? drag.frame.maxY - size.height : drag.frame.minY
        window.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
        resizeCursor.set()
    }

    override func mouseUp(with event: NSEvent) {
        drag = nil
        if let window, bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) {
            resizeCursor.set()
            // WindowServer can reset the visible cursor while AppKit still caches the resize cursor.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                guard let self, let window = self.window, window.isVisible, self.drag == nil,
                      self.bounds.contains(self.convert(window.mouseLocationOutsideOfEventStream, from: nil)) else { return }
                NSCursor.arrow.set()
                self.resizeCursor.set()
            }
        } else {
            NSCursor.arrow.set()
        }
    }
}

struct DesktopCard: View {
    static let cornerRadius: CGFloat = 19
    static let size = NSSize(width: 300, height: 207)
    static let minimumSize = NSSize(width: 180, height: 116)

    static let maximumSize = NSSize(width: 600, height: 414)

    static func clampedSize(_ size: NSSize) -> NSSize {
        NSSize(width: min(maximumSize.width, max(minimumSize.width, size.width)),
               height: min(maximumSize.height, max(minimumSize.height, size.height)))
    }

    @ObservedObject var model: WidgetModel
    var openSettings: () -> Void
    var hide: () -> Void

    var body: some View {
        GeometryReader { geometry in
            content(size: geometry.size)
        }
    }

    private func content(size: CGSize) -> some View {
        let compact = size.height < 174
        let narrow = size.width < 245
        let balanceSize: CGFloat = compact ? 29 : min(64, 43 + (size.height - 207) / 5)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                if let logo = Bundle.main.image(forResource: "WellflowLogo") {
                    Image(nsImage: logo).resizable().scaledToFit()
                        .frame(width: 88, height: 15).accessibilityLabel("Wellflow")
                } else {
                    Text("Wellflow").font(Brand.font(15, "SemiBold")).foregroundStyle(.white)
                }
                Spacer()
            }
            .frame(height: compact ? 21 : 26)
            .overlay { DragArea() }
            .overlay(alignment: .trailing) {
                HStack(spacing: 6) {
                    if model.connected {
                        icon("arrow.clockwise", label: "Обновить", inProgress: model.updating) { model.refresh() }
                    } else if !model.loadingKey || !compact && !narrow {
                        icon("gearshape", label: "Настройки", action: openSettings)
                    }
                    icon("xmark", label: "Скрыть карточку", action: hide)
                }
            }

            if !compact {
                Text("На балансе").font(Brand.font(11, "SemiBold")).foregroundStyle(Brand.muted)
                    .padding(.top, 10)
            }
            Text(Brand.dollars(model.balance)).font(Brand.font(balanceSize, "Bold"))
                .tracking(-1.72).monospacedDigit().foregroundStyle(Brand.accent)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: balanceSize + 7, alignment: .leading)

            Rectangle().fill(Brand.border).frame(height: 1).padding(.top, compact ? 2 : 7)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(narrow ? "Сегодня" : "Потрачено сегодня").font(Brand.font(12, "SemiBold")).foregroundStyle(Brand.muted)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                Text(Brand.dollars(model.spending, spending: true)).font(Brand.font(compact ? 14 : 19, "Bold"))
                    .tracking(-0.55).monospacedDigit().foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            .padding(.top, compact ? 4 : 8)
            .accessibilityElement(children: .combine)

            Spacer(minLength: 0)
            if size.height >= 196 {
                footer.lineLimit(1).frame(height: 14, alignment: .bottomLeading)
            }
        }
        .padding(.horizontal, narrow ? 12 : 18).padding(.vertical, compact ? 8 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Brand.background, in: RoundedRectangle(cornerRadius: Self.cornerRadius))
        .overlay { RoundedRectangle(cornerRadius: Self.cornerRadius).strokeBorder(Brand.border).allowsHitTesting(false) }
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("wellflow-desktop-card")
    }

    private func icon(_ symbol: String, label: String, inProgress: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                if inProgress {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Brand.muted)
                }
            }
                .frame(width: 25, height: 25)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(inProgress)
        .accessibilityLabel(inProgress ? "Обновление…" : label).help(label)
    }

    @ViewBuilder private var footer: some View {
        if let issue = model.issue {
            Label("Данные не обновились", systemImage: "exclamationmark.circle")
                .font(Brand.font(10, "SemiBold")).foregroundStyle(.orange).help(issue)
        } else if model.loadingKey {
            Text("Загрузка аккаунта…").font(Brand.font(10)).foregroundStyle(Brand.muted)
        } else if !model.connected {
            Button("Подключить аккаунт", action: openSettings)
                .buttonStyle(.plain).font(Brand.font(10, "SemiBold")).foregroundStyle(Brand.accent)
        } else if let date = model.lastUpdated {
            Text("Обновлено в \(date.formatted(.dateTime.hour().minute().locale(Locale(identifier: "ru_RU"))))")
                .font(Brand.font(10)).foregroundStyle(Brand.muted)
        }
    }
}

private struct DragArea: NSViewRepresentable {
    final class Handle: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }

    func makeNSView(context: Context) -> NSView { Handle() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
