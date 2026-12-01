import AVFoundation
import SwiftUI
import UserNotifications

/// 曇りが晴れていく目覚まし。
///
/// ・起きる時刻の6時間前から、画面いっぱいのガラスが曇る（曇りの中に、指で書いたような時刻だけ見える）
/// ・30分前から、曇りがゆっくり晴れていく。時刻ちょうどに晴れきる
/// ・時刻になると、アプリを開いていればガラスの鈴の音と「おはようございます」。閉じていれば通知（同じ音）で知らせる
/// 毎日くり返す。夜はアプリを開いたまま充電しておくと、曇りガラスの置き時計として使える
final class DefogAlarm: NSObject, ObservableObject {
    @Published var enabled: Bool {
        didSet { save(); reschedule(askPermission: enabled) }
    }
    /// 起きる時刻（時と分だけを使う）
    @Published var time: Date {
        didSet { save(); reschedule(askPermission: false) }
    }
    /// 通知が許可されていない（アプリを開いていれば鳴るが、閉じていると知らせられない）
    @Published private(set) var notificationsDenied = false
    /// 曇りの濃さ（0 = 晴れ、1 = いちばん曇っている）
    @Published private(set) var fog: Double = 0
    /// 鳴っている
    @Published private(set) var ringing = false

    static let fogHours: Double = 6
    static let clearMinutes: Double = 30

    private static let requestID = "arclock.defog-alarm"
    private static let chimeName = "arclock-chime-1.wav"
    private var timer: Timer?
    private var player: AVAudioPlayer?
    private var lastTick = Date()
    private var stopWork: DispatchWorkItem?

    override init() {
        let d = UserDefaults.standard
        enabled = d.bool(forKey: "alarmOn")
        let h = d.object(forKey: "alarmH") as? Int ?? 7
        let m = d.object(forKey: "alarmM") as? Int ?? 0
        time = Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Date()) ?? Date()
        super.init()
        UNUserNotificationCenter.current().delegate = self
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
        if enabled { reschedule(askPermission: false) }   // 通知の予定と許可の状態を、いまの設定にそろえ直す
    }

    /// この時刻より後で、いちばん近い起きる時刻
    func nextAlarm(after date: Date) -> Date {
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        return Calendar.current.nextDate(after: date, matching: DateComponents(hour: c.hour, minute: c.minute, second: 0),
                                         matchingPolicy: .nextTime) ?? date.addingTimeInterval(86_400)
    }

    func stopRinging() {
        stopWork?.cancel()
        player?.stop()
        player = nil
        ringing = false
    }

    // MARK: - 曇りと鳴らす

    /// 自動確認用：曇りを途中まで出したままにする（CI の画面撮影で使う）
    private static let preview = ProcessInfo.processInfo.arguments.contains("-previewFog")

    private func tick() {
        let now = Date()
        defer { lastTick = now }
        if Self.preview {
            fog = 0.8
            return
        }
        guard enabled else {
            if fog != 0 { fog = 0 }
            return
        }
        // 前の確認から今までの間に、起きる時刻をまたいだら鳴らす（ずっと前に過ぎていたら鳴らさない）
        let crossed = nextAlarm(after: lastTick)
        if crossed <= now, now.timeIntervalSince(crossed) < 120, UIApplication.shared.applicationState == .active {
            ring()
        }
        let remain = nextAlarm(after: now).timeIntervalSince(now)
        let f: Double
        if remain > Self.fogHours * 3600 {
            f = 0
        } else if remain > Self.clearMinutes * 60 {
            f = 1
        } else {
            let x = remain / (Self.clearMinutes * 60)   // 1 → 0
            f = x * x * (3 - 2 * x)                     // 晴れ始めと晴れきる直前はゆっくり
        }
        if abs(f - fog) > 0.0005 || (f == 0 && fog != 0) { fog = f }
    }

    private func ring() {
        guard !ringing else { return }
        ringing = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if let url = Self.chimeURL() {
            player = try? AVAudioPlayer(contentsOf: url)
            player?.numberOfLoops = -1
            player?.play()
        }
        // 止めなくても、しばらくしたら鳴りやむ
        let work = DispatchWorkItem { [weak self] in self?.stopRinging() }
        stopWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 90, execute: work)
    }

    // MARK: - 通知（アプリを閉じているとき）

    private func save() {
        let d = UserDefaults.standard
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        d.set(enabled, forKey: "alarmOn")
        d.set(c.hour ?? 7, forKey: "alarmH")
        d.set(c.minute ?? 0, forKey: "alarmM")
    }

    private func reschedule(askPermission: Bool) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.requestID])
        guard enabled else { return }
        center.getNotificationSettings { settings in
            DispatchQueue.main.async {
                switch settings.authorizationStatus {
                case .notDetermined:
                    guard askPermission else { return }
                    center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                        DispatchQueue.main.async {
                            self.notificationsDenied = !granted
                            if granted { self.addRequest() }
                        }
                    }
                case .denied:
                    self.notificationsDenied = true
                default:
                    self.notificationsDenied = false
                    self.addRequest()
                }
            }
        }
    }

    private func addRequest() {
        guard enabled else { return }
        let content = UNMutableNotificationContent()
        content.title = L10n.t("おはようございます", "Good morning")
        content.body = L10n.t("ガラスの曇りが晴れました。", "The fog on the glass has cleared.")
        content.sound = Self.chimeURL() != nil
            ? UNNotificationSound(named: UNNotificationSoundName(Self.chimeName))
            : .default
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: c.hour, minute: c.minute), repeats: true)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.requestID, content: content, trigger: trigger))
    }

    // MARK: - ガラスの鈴の音

    /// 鈴の音をその場で作って Library/Sounds に置く（通知の音はここから読まれる）。一度作ったら使い回す
    private static func chimeURL() -> URL? {
        let fm = FileManager.default
        guard let library = fm.urls(for: .libraryDirectory, in: .userDomainMask).first else { return nil }
        let dir = library.appendingPathComponent("Sounds", isDirectory: true)
        let url = dir.appendingPathComponent(chimeName)
        if fm.fileExists(atPath: url.path) { return url }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let rate = 44_100.0, seconds = 9.0
        let frames = AVAudioFrameCount(rate * seconds)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let out = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        // ミ・ド・ソ を3回。ガラスのような澄んだ倍音で、ゆっくり消える
        let notes: [(at: Double, hz: Double)] = [(0, 1318.5), (0.34, 1046.5), (0.68, 783.99)]
        for phrase in 0..<3 {
            for n in notes {
                let start = Int((Double(phrase) * 3 + n.at) * rate)
                let length = Int(2.4 * rate)
                for i in 0..<length where start + i < Int(frames) {
                    let t = Double(i) / rate
                    let env = exp(-t * 2.2) * min(1, t * 200)
                    let v = sin(2 * .pi * n.hz * t)
                        + 0.35 * sin(2 * .pi * n.hz * 2.76 * t) * exp(-t * 3)
                        + 0.15 * sin(2 * .pi * n.hz * 5.4 * t) * exp(-t * 6)
                    out[start + i] += Float(v * env * 0.18)
                }
            }
        }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]
        do {
            let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            try file.write(from: buffer)
        } catch {
            try? fm.removeItem(at: url)
            return nil
        }
        return url
    }
}

extension DefogAlarm: UNUserNotificationCenterDelegate {
    /// アプリを開いているときは、アプリの中で鳴らすので通知は出さない
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler(notification.request.identifier == Self.requestID ? [] : [.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}

// MARK: - 画面

/// 時計の上にかかる曇り。曇っている間も、指で書いたような時刻だけは読める
struct AlarmFogView: View {
    @ObservedObject var alarm: DefogAlarm

    var body: some View {
        if alarm.fog > 0.001 {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.30)], startPoint: .top, endPoint: .bottom)
                    Text(context.date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute(.twoDigits))
                        .font(.system(size: 160, weight: .black, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.3)
                        .lineLimit(1)
                        .padding(.horizontal, 24)
                        .foregroundStyle(.black)
                        .blendMode(.destinationOut)   // 字の形だけ曇りを拭き取る
                }
                .compositingGroup()
            }
            .opacity(alarm.fog)
            .animation(.linear(duration: 1), value: alarm.fog)
            .ignoresSafeArea()
            .allowsHitTesting(false)   // 曇っていても、時計の操作はそのままできる
            .transition(.opacity)
        }
    }
}

/// 鳴っている間の「おはようございます」
struct AlarmRingingView: View {
    @ObservedObject var alarm: DefogAlarm

    var body: some View {
        if alarm.ringing {
            VStack(spacing: 14) {
                Text(L10n.t("おはようございます", "Good morning"))
                    .font(.title2.weight(.bold))
                Text(Date(), format: .dateTime.hour().minute())
                    .font(.system(size: 44, weight: .black, design: .rounded))
                    .monospacedDigit()
                Button {
                    Haptics.tap()
                    alarm.stopRinging()
                } label: {
                    Text(L10n.t("止める", "Stop"))
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .foregroundStyle(.black)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .foregroundStyle(.white)
            .padding(24)
            .frame(maxWidth: 360)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .environment(\.colorScheme, .dark)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
        }
    }
}
