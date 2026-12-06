import SwiftUI
import WidgetKit

/// ホーム画面とスタンバイ（充電中に横向きに置いたとき）の、パネルの時計。
/// Web の「パネル」と同じ：時間帯の色の板に、Archivo の太い数字。1分ごとに 色地に白い字 ⇄ 白地に色の字 が入れ替わる
@main
struct ARClockWidgets: WidgetBundle {
    var body: some Widget {
        PanelClockWidget()
    }
}

struct PanelClockWidget: Widget {
    private static let ja = Locale.preferredLanguages.first?.hasPrefix("ja") == true

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PanelClock", provider: ClockProvider()) { entry in
            ClockEntryView(entry: entry)
        }
        .configurationDisplayName(Self.ja ? "パネルの時計" : "Panel Clock")
        .description(Self.ja ? "時間帯で色が変わるパネルの時計。充電中に横向きに置くと、スタンバイで置き時計になります。"
                             : "A panel clock in the color of the hour. Charge your iPhone on its side to use it as a bedside clock in StandBy.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .fullBleed()
    }
}

// MARK: - 時刻の流れ（1分ごと）

struct ClockEntry: TimelineEntry {
    let date: Date
}

struct ClockProvider: TimelineProvider {
    func placeholder(in context: Context) -> ClockEntry { ClockEntry(date: Date()) }

    func getSnapshot(in context: Context, completion: @escaping (ClockEntry) -> Void) {
        completion(ClockEntry(date: Date()))
    }

    /// 次の1時間半ぶんを、1分刻みで先に渡しておく
    func getTimeline(in context: Context, completion: @escaping (Timeline<ClockEntry>) -> Void) {
        let now = Date()
        let start = Calendar.current.dateInterval(of: .minute, for: now)?.start ?? now
        let entries = (0..<90).map { ClockEntry(date: start.addingTimeInterval(Double($0) * 60)) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

// MARK: - 見た目

struct ClockEntryView: View {
    let entry: ClockEntry

    var body: some View {
        if #available(iOSApplicationExtension 17.0, *) {
            ModernClockView(entry: entry)
        } else {
            PanelFace(date: entry.date, framed: false)
        }
    }
}

@available(iOSApplicationExtension 17.0, *)
private struct ModernClockView: View {
    let entry: ClockEntry
    /// スタンバイなどでウィジェットの背景が外されるとき false
    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    var body: some View {
        let s = PanelFace.scheme(entry.date)
        PanelFace(date: entry.date, framed: !showsBackground)
            .containerBackground(for: .widget) { s.bg }   // 色合い・クリアのときは、システムがこの背景を外してくれる
    }
}

/// パネル1枚
struct PanelFace: View {
    let date: Date
    /// 背景を外された場所（スタンバイ）では、自分で角丸のパネルを描く
    let framed: Bool
    @Environment(\.widgetFamily) private var family
    /// ホーム画面の「色合い（ティント）」「クリア」では、システムが単色に塗り直す。
    /// そのとき自分で塗った板は字と同じ色になって何も見えなくなるので、板は描かず字だけにする
    @Environment(\.widgetRenderingMode) private var renderingMode

    /// 1分ごとに 色地に白い字 ⇄ 白地に色の字
    static func scheme(_ date: Date) -> (bg: Color, fg: Color) {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let acc = PanelStyle.color(hour: c.hour ?? 0)
        return (c.minute ?? 0) % 2 == 0 ? (acc, .white) : (.white, acc)
    }

    private static let timeFormat: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH mm"; return f }()
    private static let dateFormat: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy.MM.dd EEE"; return f }()

    var body: some View {
        GeometryReader { geo in
            let size = geo.size, full = renderingMode == .fullColor, s = Self.scheme(date)
            ZStack {
                if full { s.bg }
                VStack(spacing: size.height * 0.05) {
                    Text(Self.timeFormat.string(from: date))
                        .font(PanelStyle.font(size: min(size.height * 0.42, size.width * 0.27)))
                        .kerning(min(size.height * 0.42, size.width * 0.27) * 0.05)
                        .minimumScaleFactor(0.4)
                        .lineLimit(1)
                    if family == .systemMedium {
                        Text(Self.dateFormat.string(from: date).uppercased())
                            .font(PanelStyle.font(size: size.height * 0.09))
                            .kerning(size.height * 0.09 * 0.2)
                            .opacity(0.85)
                    }
                }
                .foregroundStyle(full ? s.fg : Color.white)
                .widgetAccentable()
                .padding(.horizontal, size.width * 0.06)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: framed ? min(size.width, size.height) * 0.16 : 0, style: .continuous))
        }
    }
}

private extension WidgetConfiguration {
    /// iOS 17 からの余白を外し、パネルをウィジェットいっぱいに描く
    func fullBleed() -> some WidgetConfiguration {
        if #available(iOSApplicationExtension 17.0, *) {
            return self.contentMarginsDisabled()
        } else {
            return self
        }
    }
}
