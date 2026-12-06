import Combine
import UIKit
import WebKit

/// アプリだけの設定（小窓・傾き・目覚まし・ウィジェット）を、Web の設定パネルの「アプリ」タブに出す。
///
/// 設定パネルは Web のものをそのまま使う（タブ・サムネイル・スライダーまで Web と同じ）。
/// アプリだけの項目は、ここで中身（一覧）を作って window.ARClock.appSettings に渡し、Web が同じ部品で並べる。
/// 押す・変えると Web から { id, value } が届くので、アプリ側の状態を変えて、一覧を渡し直す。
final class AppSettingsBridge: NSObject {
    private weak var bridge: WebBridge?
    private let pip: PiPClock
    private let tilt: TiltBridge
    private let alarm: DefogAlarm
    private var bag = Set<AnyCancellable>()
    private var lastJSON = ""

    init(pip: PiPClock, tilt: TiltBridge, alarm: DefogAlarm, bridge: WebBridge) {
        self.pip = pip
        self.tilt = tilt
        self.alarm = alarm
        self.bridge = bridge
        super.init()
        bridge.onAppSet = { [weak self] id, value in self?.receive(id: id, value: value) }
        // どれかの状態が変わったら渡し直す（Web の言語が変わったときも、文言を合わせて渡し直す）
        Publishers.MergeMany(pip.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
                             tilt.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
                             alarm.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
                             bridge.$schema.map { _ in () }.eraseToAnyPublisher())
            .debounce(for: .milliseconds(80), scheduler: RunLoop.main)
            .sink { [weak self] in self?.push() }
            .store(in: &bag)
    }

    /// Web の読み込みが終わったとき・状態が変わったときに、一覧を渡す
    func push(force: Bool = false) {
        guard let webView = bridge?.webView, let data = try? JSONSerialization.data(withJSONObject: descriptor()),
              let json = String(data: data, encoding: .utf8) else { return }
        if json == lastJSON && !force { return }
        lastJSON = json
        webView.evaluateJavaScript("window.ARClock && window.ARClock.appSettings && window.ARClock.appSettings(\(json));", completionHandler: nil)
    }

    private func receive(id: String, value: Any?) {
        switch id {
        case "pip.auto": pip.auto = value as? Bool ?? !pip.auto
        case "pip.now": pip.isActive ? pip.stop() : pip.start()
        case "tilt.enabled": tilt.enabled = value as? Bool ?? !tilt.enabled
        case "alarm.enabled": alarm.enabled = value as? Bool ?? !alarm.enabled
        case "alarm.time":
            if let s = value as? String {
                let p = s.split(separator: ":").compactMap { Int($0) }
                if p.count >= 2, let d = Calendar.current.date(bySettingHour: p[0], minute: p[1], second: 0, of: Date()) { alarm.time = d }
            }
        case "alarm.notif":
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        default: break
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.push(force: true) }
    }

    // MARK: - 一覧

    private func descriptor() -> [String: Any] {
        var groups: [[String: Any]] = []
        func toggle(_ id: String, _ label: String, _ on: Bool) -> [String: Any] { ["t": "toggle", "id": id, "label": label, "on": on] }
        func button(_ id: String, _ label: String, _ on: Bool = false) -> [String: Any] { ["t": "button", "id": id, "label": label, "on": on] }
        func note(_ text: String) -> [String: Any] { ["t": "note", "text": text] }

        if PiPClock.isSupported {
            groups.append(["title": L10n.t("小窓", "Picture in Picture"), "items": [
                toggle("pip.auto", L10n.t("アプリを離れたら小窓で時計を出す", "Float the clock when you leave"), pip.auto),
                button("pip.now", pip.isActive ? L10n.t("小窓をしまう", "Close the window") : L10n.t("いま小窓で出す", "Float it now"), pip.isActive),
                note(L10n.t("パネルの時計が、ほかのアプリの上で動き続けます。",
                            "The panel clock keeps ticking on top of other apps."))
            ]])
        }
        if tilt.isAvailable {
            groups.append(["title": L10n.t("傾き", "Tilt"), "items": [
                toggle("tilt.enabled", L10n.t("傾けた方へ雫が流れる", "Drops run the way you tilt"), tilt.enabled),
                note(L10n.t("時計の見せ方が「ガラス」のとき、iPhone を傾けると曇りについた雫がその向きへ伝っていきます。平らに置くと止まります。",
                            "With the Glass clock, drops on the fog run whichever way you tilt your iPhone, and settle when it lies flat."))
            ]])
        }
        var alarmItems: [[String: Any]] = [toggle("alarm.enabled", L10n.t("曇りが晴れていく目覚まし", "Wake up as the fog clears"), alarm.enabled)]
        if alarm.enabled {
            let c = Calendar.current.dateComponents([.hour, .minute], from: alarm.time)
            alarmItems.append(["t": "time", "id": "alarm.time", "label": L10n.t("起きる時刻", "Wake up at"),
                               "value": String(format: "%02d:%02d", c.hour ?? 7, c.minute ?? 0)])
            if alarm.notificationsDenied {
                alarmItems.append(note(L10n.t("通知が許可されていないので、アプリを閉じていると知らせられません。",
                                              "Notifications are off, so the alarm can only ring while the app is open.")))
                alarmItems.append(button("alarm.notif", L10n.t("通知を許可する（設定を開く）", "Allow notifications in Settings")))
            }
        }
        alarmItems.append(note(L10n.t("起きる6時間前からガラスが曇り、30分前からゆっくり晴れていきます。時刻になると、ガラスの鈴の音と通知で知らせます。夜はアプリを開いたまま充電しておくのがおすすめです。消音モードでは通知の音は鳴りません（アプリを開いていれば鳴ります）。",
                                      "The glass fogs up 6 hours before, then slowly clears over the last 30 minutes. At the time, a glass chime and a notification wake you. Leave the app open on the charger overnight. In silent mode the notification makes no sound, but the app still rings while it is open.")))
        groups.append(["title": L10n.t("目覚まし", "Alarm"), "items": alarmItems])
        groups.append(["title": L10n.t("ウィジェット", "Widget"), "items": [
            note(L10n.t("ホーム画面を長押しして「＋」から「AR CLOCK」を選ぶと、パネルの時計を置けます。充電中の iPhone を横向きに置くと、スタンバイで置き時計になります。",
                        "Touch and hold the Home Screen, tap +, and pick AR CLOCK to add the panel clock. Charge your iPhone on its side and it becomes a bedside clock in StandBy."))
        ]])
        return ["tab": L10n.t("アプリ", "App"), "groups": groups]
    }
}
