import SwiftUI

/// 全画面の Web と、その上に置くアプリ側の設定ボタン
struct RootView: View {
    @StateObject private var bridge = WebBridge()
    @StateObject private var pip = PiPClock()
    @StateObject private var tilt = TiltBridge()
    @StateObject private var alarm = DefogAlarm()
    @State private var showSettings = false

    private var args: [String] { ProcessInfo.processInfo.arguments }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // 小窓（PiP）のコマの出口。Web の後ろに敷くので見えない
            PiPHostView(pip: pip)
                .ignoresSafeArea()

            WebScreen(bridge: bridge, tilt: tilt, autostart: args.contains("-autostart"))
                .ignoresSafeArea()

            // 目覚ましの曇り（起きる時刻に向けて晴れていく）
            AlarmFogView(alarm: alarm)

            if bridge.schema?.running == true {
                GearButton(
                    label: bridge.schema?.title ?? "Settings",
                    dimmed: bridge.dimmed && !showSettings,
                    onTap: { Haptics.tap(); showSettings = true },
                    onTouch: { bridge.wake() }
                )
            }

            AlarmRingingView(alarm: alarm)
        }
        .animation(.easeOut(duration: 0.3), value: alarm.ringing)
        .background(Color.black)
        .sheet(isPresented: $showSettings, onDismiss: { bridge.wake() }) {
            SettingsView(bridge: bridge, pip: pip, tilt: tilt, alarm: alarm)
        }
        .onAppear {
            let b = bridge
            pip.webView = { [weak b] in b?.webView }
            // 自動確認用：起動して少し待ってから設定を開く
            if args.contains("-openSettings") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 8) { showSettings = true }
            }
        }
    }
}
