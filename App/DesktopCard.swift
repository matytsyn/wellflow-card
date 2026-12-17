import AppKit
import SwiftUI

@MainActor
final class DesktopCardPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

struct DesktopCard: View {
    static let size = NSSize(width: 300, height: 207)

    @ObservedObject var model: WidgetModel
    var openSettings: () -> Void
    var hide: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                if let logo = Bundle.main.image(forResource: "WellflowLogo") {
                    Image(nsImage: logo).resizable().scaledToFit()
                        .frame(width: 88, height: 15).accessibilityLabel("Wellflow")
                } else {
                    Text("Wellflow").font(Brand.font(15, "SemiBold")).foregroundStyle(.white)
                }
                Spacer()
            }
            .frame(height: 26)
            .overlay { DragArea() }
            .overlay(alignment: .trailing) {
                HStack(spacing: 6) {
                    if model.updating {
                        ProgressView().controlSize(.mini).frame(width: 25, height: 25)
                            .accessibilityLabel("Обновление")
                    } else {
                        icon(model.connected ? "arrow.clockwise" : "gearshape",
                             label: model.connected ? "Обновить" : "Настройки") {
                            if model.connected { model.refresh() } else { openSettings() }
                        }
                    }
                    icon("xmark", label: "Скрыть карточку", action: hide)
                }
            }

            Text("На балансе").font(Brand.font(11, "SemiBold")).foregroundStyle(Brand.muted)
                .padding(.top, 13)
            Text(Brand.dollars(model.balance)).font(Brand.font(43, "Bold"))
                .tracking(-1.72).monospacedDigit().foregroundStyle(Brand.accent)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 53, alignment: .leading)

            Rectangle().fill(Brand.border).frame(height: 1).padding(.top, 9)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Потрачено сегодня").font(Brand.font(12, "SemiBold")).foregroundStyle(Brand.muted)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                Text(Brand.dollars(model.spending, spending: true)).font(Brand.font(19, "Bold"))
                    .tracking(-0.55).monospacedDigit().foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            .padding(.top, 11)
            .accessibilityElement(children: .combine)

            Spacer(minLength: 6)
            footer.lineLimit(1).frame(height: 14, alignment: .bottomLeading)
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(Brand.background, in: RoundedRectangle(cornerRadius: 19))
        .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(Brand.border).allowsHitTesting(false) }
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("wellflow-desktop-card")
    }

    private func icon(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Brand.muted).frame(width: 25, height: 25)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label).help(label)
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
