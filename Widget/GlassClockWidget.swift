import SwiftUI
import WidgetKit

/// ホーム画面とスタンバイ（充電中に横向きに置いたとき）の、曇りガラスの時計。
/// 吐息で曇ったガラスに、指で時刻を書いたように見せる：曇りの中で、字の形だけ向こうの空がくっきり見える
@main
struct ARClockWidgets: WidgetBundle {
    var body: some Widget {
        GlassClockWidget()
    }
}

struct GlassClockWidget: Widget {
    private static let ja = Locale.preferredLanguages.first?.hasPrefix("ja") == true

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GlassClock", provider: ClockProvider()) { entry in
            ClockEntryView(entry: entry)
        }
        .configurationDisplayName(Self.ja ? "曇りガラスの時計" : "Fogged Glass Clock")
        .description(Self.ja ? "曇ったガラスに指で書いた時刻。充電中に横向きに置くと、スタンバイで置き時計になります。"
                             : "The time, wiped into fogged glass. Charge your iPhone on its side to use it as a bedside clock in StandBy.")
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
            GlassFace(date: entry.date, framed: false)
        }
    }
}

@available(iOSApplicationExtension 17.0, *)
private struct ModernClockView: View {
    let entry: ClockEntry
    /// スタンバイなどでウィジェットの背景が外されるとき false
    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    var body: some View {
        GlassFace(date: entry.date, framed: !showsBackground)
            .containerBackground(for: .widget) { Sky(date: entry.date) }
    }
}

/// ガラス一枚ぶん：向こうの空 → 曇り（雫つき） → 指で拭いた時刻
struct GlassFace: View {
    let date: Date
    /// 背景を外された場所（スタンバイ）では、自分で角丸のガラスを描く
    let framed: Bool
    @Environment(\.widgetFamily) private var family

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                Sky(date: date)
                ZStack {
                    Fog(seed: Calendar.current.component(.minute, from: date), size: size)
                    time(size: size)
                        .foregroundStyle(.black)
                        .blendMode(.destinationOut)   // 字の形だけ曇りを拭き取る
                }
                .compositingGroup()
                time(size: size)
                    .foregroundStyle(.white.opacity(0.10))   // 拭いた跡に残る薄い水の膜
                if family == .systemMedium {
                    Text(date, format: .dateTime.weekday(.abbreviated).month(.defaultDigits).day())
                        .font(.system(size: size.height * 0.11, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(size.height * 0.1)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: framed ? min(size.width, size.height) * 0.16 : 0, style: .continuous))
        }
    }

    private func time(size: CGSize) -> some View {
        Text(date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute(.twoDigits))
            .font(.system(size: min(size.height * 0.5, size.width * 0.3), weight: .black, design: .rounded))
            .monospacedDigit()
            .minimumScaleFactor(0.4)
            .lineLimit(1)
            .padding(.horizontal, size.width * 0.06)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 曇りの向こうの景色（時間帯の空の色）
struct Sky: View {
    let date: Date

    var body: some View {
        let c = SkyPalette.colors(hour: Calendar.current.component(.hour, from: date))
        LinearGradient(colors: c.map { Color(red: $0.r, green: $0.g, blue: $0.b) },
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// 吐息の曇り：白いもや（下ほど少し厚い）と、ところどころの雫
struct Fog: View {
    let seed: Int
    let size: CGSize

    var body: some View {
        ZStack {
            LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.56)], startPoint: .top, endPoint: .bottom)
            ForEach(Self.drops(seed: seed), id: \.id) { d in
                Drop(radius: d.r * min(size.width, size.height))
                    .position(x: d.x * size.width, y: d.y * size.height)
            }
        }
    }

    struct Spot { let id: Int; let x: CGFloat; let y: CGFloat; let r: CGFloat }

    /// 分ごとに少しずつ違う、決まった並びの雫（同じ分なら同じ絵になる）
    static func drops(seed: Int) -> [Spot] {
        var state = UInt64(truncatingIfNeeded: seed &* 2654435761 &+ 97)
        func next() -> CGFloat {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((state >> 33) % 10_000) / 10_000
        }
        return (0..<9).map { i in Spot(id: i, x: 0.05 + 0.9 * next(), y: 0.05 + 0.9 * next(), r: 0.018 + 0.03 * next()) }
    }
}

/// 雫：縁は暗く、上に光の点、底に明るい三日月
struct Drop: View {
    let radius: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(Color.black.opacity(0.18))
            Circle().fill(RadialGradient(colors: [.white.opacity(0.0), .white.opacity(0.35)],
                                         center: .center, startRadius: radius * 0.3, endRadius: radius))
            Circle().fill(.white.opacity(0.85))
                .frame(width: radius * 0.45, height: radius * 0.45)
                .offset(x: -radius * 0.3, y: -radius * 0.35)
        }
        .frame(width: radius * 2, height: radius * 2 * 1.08)
    }
}

private extension WidgetConfiguration {
    /// iOS 17 からの余白を外し、ガラスをウィジェットいっぱいに描く
    func fullBleed() -> some WidgetConfiguration {
        if #available(iOSApplicationExtension 17.0, *) {
            return self.contentMarginsDisabled()
        } else {
            return self
        }
    }
}
