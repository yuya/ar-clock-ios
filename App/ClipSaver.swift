import UIKit
import WebKit

/// ショートクリップの保存。
///
/// Web 版は、撮ったクリップを「共有」か「ダウンロード」で保存する。アプリの中の WebView ではどちらも使えないので、
/// Web 側がクリップの中身（base64）をここへ渡し、アプリ側で一時ファイルにして共有シートを出す。
/// 共有シートの「ビデオを保存」で写真に入り、AirDrop やメッセージでそのまま送ることもできる。
final class ClipSaver: NSObject, WKScriptMessageHandler {
    static let name = "clip"

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let b64 = body["data"] as? String,
              let data = Data(base64Encoded: b64) else { return }
        let name = (body["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "ar-clock.mp4"
        let safe = name.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(safe)
        do { try data.write(to: url, options: .atomic) } catch { return }
        DispatchQueue.main.async { Self.share(url) }
    }

    private static func share(_ url: URL) {
        guard let top = topViewController() else { return }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: url) }
        if let pop = sheet.popoverPresentationController {   // iPad では画面の真ん中から出す
            pop.sourceView = top.view
            pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
            pop.permittedArrowDirections = []
        }
        top.present(sheet, animated: true)
    }

    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var vc = scene?.windows.first { $0.isKeyWindow }?.rootViewController ?? scene?.windows.first?.rootViewController
        while let presented = vc?.presentedViewController { vc = presented }
        return vc
    }
}
