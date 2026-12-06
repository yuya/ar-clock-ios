import SwiftUI

/// 全画面の Web。設定は Web の設定パネル（歯車）をそのまま使い、アプリだけの設定はその「アプリ」タブに出す
struct RootView: View {
    @StateObject private var bridge = WebBridge()
    @StateObject private var pip = PiPClock()
    @StateObject private var tilt = TiltBridge()
    @StateObject private var alarm = DefogAlarm()
    @State private var appSettings: AppSettingsBridge?

    private var args: [String] { ProcessInfo.processInfo.arguments }

    var body: some View {
        ZStack {
            // 小窓（PiP）のコマの出口。Web の後ろに敷くので見えない
            PiPHostView(pip: pip)
                .ignoresSafeArea()

            WebScreen(bridge: bridge, tilt: tilt, autostart: args.contains("-autostart"))
                .ignoresSafeArea()

            // 目覚ましの曇り（起きる時刻に向けて晴れていく）
            AlarmFogView(alarm: alarm)
                .allowsHitTesting(false)

            AlarmRingingView(alarm: alarm)
        }
        .animation(.easeOut(duration: 0.3), value: alarm.ringing)
        .background(Color.black)
        .onAppear {
            let b = bridge
            pip.webView = { [weak b] in b?.webView }
            if appSettings == nil { appSettings = AppSettingsBridge(pip: pip, tilt: tilt, alarm: alarm, bridge: bridge) }
            // 自動確認用：起動して少し待ってから設定を開く
            if args.contains("-openSettings") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                    bridge.webView?.evaluateJavaScript("window.ARClock && ARClock.openSettings && ARClock.openSettings();", completionHandler: nil)
                }
            }
        }
    }
}
