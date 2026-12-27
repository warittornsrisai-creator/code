import AppIntents
import SwiftUI
import WidgetKit

@main
struct SlipMonthWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SlipMonth", provider: Provider()) { entry in
            SlipMonthView(entry: entry).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("สลิปรายเดือน")
        .description("ยอดเงินจากสลิปในรูปภาพของแต่ละเดือน")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct Entry: TimelineEntry {
    struct Bar: Identifiable {
        var month: Month
        var satang: Int
        var id: Month { month }
    }

    var date: Date
    var month: Month
    var total: Int
    var count: Int
    /// 6 เดือนล่าสุด เก่าไปใหม่
    var bars: [Bar]

    var isCurrent: Bool { month == Month(date) }

    init(date: Date, month: Month, ledger: SlipLedger) {
        self.date = date
        self.month = month
        total = ledger.total(in: month)
        count = ledger.count(in: month)
        bars = (-5...0).map {
            let month = Month(date).adding($0)
            return Bar(month: month, satang: ledger.total(in: month))
        }
    }
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Self.sample }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? Self.sample : Entry(date: .now, month: Month(.now), ledger: SlipStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date.now
        let ledger = SlipStore.load()
        var entries: [Entry] = []
        if let selection = SlipStore.selection, selection.expires > now {
            entries.append(Entry(date: now, month: selection.month, ledger: ledger))
            entries.append(Entry(date: selection.expires, month: Month(selection.expires), ledger: ledger))
        } else {
            entries.append(Entry(date: now, month: Month(now), ledger: ledger))
        }
        // ขึ้นเดือนใหม่แล้วเริ่มนับใหม่เอง
        let nextMonth = Month(now).adding(1)
        entries.append(Entry(date: nextMonth.start(), month: nextMonth, ledger: ledger))
        completion(Timeline(entries: entries.sorted { $0.date < $1.date }, policy: .atEnd))
    }

    private static var sample: Entry {
        var ledger = SlipLedger()
        for (i, baht) in [8_200, 11_450, 9_300, 14_100, 10_750, 12_480].enumerated() {
            ledger.add(Slip(id: "\(i)", satang: baht * 100, date: Month(.now).adding(i - 5).start()))
        }
        return Entry(date: .now, month: Month(.now), ledger: ledger)
    }
}

/// ปุ่มเลื่อนเดือนบนวิดเจ็ต
struct ShowMonthIntent: AppIntent {
    static let title: LocalizedStringResource = "เลื่อนเดือน"
    static let isDiscoverable = false

    @Parameter(title: "ปี") var year: Int
    @Parameter(title: "เดือน") var month: Int

    init() {}

    init(_ target: Month) {
        year = target.year
        month = target.month
    }

    func perform() async throws -> some IntentResult {
        let date = Calendar.slip.date(from: DateComponents(year: year, month: month, day: 1)) ?? .now
        let target = Month(date)
        SlipStore.selection = target == Month(.now) ? nil : .init(month: target, expires: .now.addingTimeInterval(600))
        return .result()
    }
}

struct SlipMonthView: View {
    @Environment(\.widgetFamily) private var family
    var entry: Entry

    var body: some View {
        HStack(spacing: 20) {
            summary
            if family == .systemMedium { chart }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.month.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(bahtText(entry.total, decimals: false))
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
                .privacySensitive()
                .widgetAccentable()
            Text(entry.count == 0 ? "ยังไม่มีสลิป" : "\(entry.count) สลิป")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                step(-1, icon: "chevron.left", label: "เดือนก่อน")
                step(1, icon: "chevron.right", label: "เดือนถัดไป").disabled(entry.isCurrent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func step(_ count: Int, icon: String, label: String) -> some View {
        Button(intent: ShowMonthIntent(entry.month.adding(count))) {
            Image(systemName: icon).font(.footnote.weight(.bold)).frame(width: 24, height: 20)
        }
        .accessibilityLabel(label)
    }

    private var chart: some View {
        let peak = max(entry.bars.map(\.satang).max() ?? 0, 1)
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(entry.bars) { bar in
                VStack(spacing: 4) {
                    GeometryReader { space in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(.tint)
                            .opacity(bar.month == entry.month ? 1 : 0.3)
                            .frame(height: bar.satang == 0 ? 2 : max(4, space.size.height * Double(bar.satang) / Double(peak)))
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    Text(bar.month.shortTitle).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(bar.month.title) \(bahtText(bar.satang, decimals: false))")
            }
        }
        .privacySensitive()
        .frame(maxWidth: .infinity)
    }
}
