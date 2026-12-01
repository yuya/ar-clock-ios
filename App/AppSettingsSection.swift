import SwiftUI

/// 設定画面のいちばん下に出す、アプリだけの設定（小窓・傾き・目覚まし・ウィジェット）
struct AppSettingsSection: View {
    @ObservedObject var pip: PiPClock
    @ObservedObject var tilt: TiltBridge
    @ObservedObject var alarm: DefogAlarm

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            if PiPClock.isSupported {
                AppGroup(title: L10n.t("小窓", "Picture in Picture")) {
                    AppToggle(title: L10n.t("アプリを離れたら小窓で時計を出す", "Show the clock in a floating window when you leave"),
                              isOn: $pip.auto)
                    AppButton(title: pip.isActive ? L10n.t("小窓をしまう", "Close the window") : L10n.t("いま小窓で出す", "Float it now"),
                              on: pip.isActive) {
                        pip.isActive ? pip.stop() : pip.start()
                    }
                    AppNote(text: L10n.t("曇りガラスに指で書いた時刻が、ほかのアプリの上で動き続けます。",
                                         "The time, wiped into fogged glass, keeps ticking on top of other apps."))
                }
            }
            if tilt.isAvailable {
                AppGroup(title: L10n.t("傾き", "Tilt")) {
                    AppToggle(title: L10n.t("傾けた方へ雫が流れる", "Drops run the way you tilt"), isOn: $tilt.enabled)
                    AppNote(text: L10n.t("時計の見せ方が「ガラス」のとき、iPhone を傾けると曇りについた雫がその向きへ伝っていきます。平らに置くと止まります。",
                                         "With the Glass clock, drops on the fog run whichever way you tilt your iPhone, and settle when it lies flat."))
                }
            }
            AppGroup(title: L10n.t("目覚まし", "Alarm")) {
                AppToggle(title: L10n.t("曇りが晴れていく目覚まし", "Wake up as the fog clears"), isOn: $alarm.enabled)
                if alarm.enabled {
                    DatePicker(L10n.t("起きる時刻", "Wake up at"), selection: $alarm.time, displayedComponents: .hourAndMinute)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    if alarm.notificationsDenied {
                        AppNote(text: L10n.t("通知が許可されていないので、アプリを閉じていると知らせられません。",
                                             "Notifications are off, so the alarm can only ring while the app is open."))
                        AppButton(title: L10n.t("通知を許可する（設定を開く）", "Allow notifications in Settings")) {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    }
                }
                AppNote(text: L10n.t("起きる6時間前からガラスが曇り、30分前からゆっくり晴れていきます。時刻になると、ガラスの鈴の音と通知で知らせます。夜はアプリを開いたまま充電しておくのがおすすめです。消音モードでは通知の音は鳴りません（アプリを開いていれば鳴ります）。",
                                     "The glass fogs up 6 hours before, then slowly clears over the last 30 minutes. At the time, a glass chime and a notification wake you. Leave the app open on the charger overnight. In silent mode the notification makes no sound, but the app still rings while it is open."))
            }
            AppGroup(title: L10n.t("ウィジェット", "Widget")) {
                AppNote(text: L10n.t("ホーム画面を長押しして「＋」から「AR CLOCK」を選ぶと、曇りガラスの時計を置けます。充電中の iPhone を横向きに置くと、スタンバイで置き時計になります。",
                                     "Touch and hold the Home Screen, tap +, and pick AR CLOCK to add the fogged glass clock. Charge your iPhone on its side and it becomes a bedside clock in StandBy."))
            }
        }
    }
}

// MARK: - 部品（Web から作る設定と同じ見た目にそろえる）

struct AppGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .kerning(1.2)
                .foregroundStyle(.secondary)
            content
        }
    }
}

struct AppToggle: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: Binding(get: { isOn }, set: { Haptics.select(); isOn = $0 })) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .tint(.white.opacity(0.85))
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct AppButton: View {
    let title: String
    var on = false
    let action: () -> Void

    var body: some View {
        Button { Haptics.tap(); action() } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .foregroundStyle(on ? Color.black : Color.white)
        .background(on ? Color.white : Color.white.opacity(0.14))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct AppNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
