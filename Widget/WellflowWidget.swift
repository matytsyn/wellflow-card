import AppKit
import SwiftUI
import WidgetKit

private struct Entry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    var unavailable = false
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, snapshot: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : read())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let entry = read()
        let next = entry.date.addingTimeInterval(15 * 60)
        let midnight = Calendar.autoupdatingCurrent.dateInterval(of: .day, for: entry.date)?.end
        var entries = [entry]
        if let midnight {
            entries.append(Entry(date: midnight, snapshot: entry.snapshot, unavailable: entry.unavailable))
        }
        completion(Timeline(entries: entries, policy: .after(next)))
    }

    private func read() -> Entry {
        do { return Entry(date: .now, snapshot: try WidgetSnapshot.load()) }
        catch {
            NSLog("Wellflow snapshot: %@", error.localizedDescription)
            return Entry(date: .now, snapshot: nil, unavailable: true)
        }
    }
}

private struct BalanceView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let wide = family == .systemMedium
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                if let mark = Bundle.main.image(forResource: "WellflowMark") {
                    Image(nsImage: mark).resizable().scaledToFit().frame(width: 17, height: 13)
                }
                Text("Wellflow").font(Brand.font(13, "SemiBold"))
            }
            .foregroundStyle(.white)
            .padding(.bottom, 8)
            Text("На балансе").font(Brand.font(10, "SemiBold")).foregroundStyle(Brand.muted)
            Text(Brand.dollars(entry.snapshot?.balance))
                .font(Brand.font(wide ? 38 : 33, "Bold")).tracking(wide ? -1.52 : -1.32)
                .monospacedDigit().foregroundStyle(Brand.accent).widgetAccentable()
                .lineLimit(1).minimumScaleFactor(0.45)
                .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(Brand.border).frame(height: 1).padding(.vertical, 4)
            if wide {
                HStack(alignment: .firstTextBaseline) {
                    spendingLabel
                    Spacer(minLength: 6)
                    spendingValue
                }
            } else {
                spendingLabel
                spendingValue
            }
            Spacer(minLength: 2)
            if entry.unavailable {
                Text("Открой Wellflow").font(Brand.font(9, "SemiBold")).foregroundStyle(Brand.accent)
            } else if entry.snapshot?.connected != true {
                Text("Подключить аккаунт").font(Brand.font(9, "SemiBold")).foregroundStyle(Brand.accent)
            } else if entry.snapshot?.needsAttention == true {
                Text("Данные не обновились").font(Brand.font(9)).foregroundStyle(.orange)
            } else if let asOf = entry.snapshot?.asOf {
                Text(asOf, style: .time).font(Brand.font(9)).foregroundStyle(Brand.muted)
                    .accessibilityLabel("Время обновления")
            }
        }
        .lineLimit(1)
        .padding(.horizontal, wide ? 19 : 13)
        .padding(.vertical, 10)
        .containerBackground(for: .widget) { Brand.background }
        .widgetURL(WidgetSnapshot.settingsURL)
    }

    private var spendingLabel: some View {
        Text("Потрачено сегодня").font(Brand.font(10, "SemiBold")).foregroundStyle(Brand.muted)
    }

    private var spendingValue: some View {
        Text(Brand.dollars(entry.snapshot?.spending(on: entry.date), spending: true))
            .font(Brand.font(17, "Bold")).monospacedDigit().foregroundStyle(.white)
            .lineLimit(1).minimumScaleFactor(0.5)
    }
}

@main
struct WellflowBalanceWidget: Widget {
    init() { Brand.loadFonts() }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.kind, provider: Provider()) { entry in
            BalanceView(entry: entry)
        }
        .configurationDisplayName("Wellflow")
        .description("Баланс Wellflow и расходы с начала дня.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
        .containerBackgroundRemovable(false)
    }
}
