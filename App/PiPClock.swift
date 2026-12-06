import AVKit
import CoreText
import SwiftUI
import UIKit
import WebKit

/// 小窓（ピクチャ・イン・ピクチャ）の時計。
///
/// iPhone の PiP は動画しか小窓にできず、WebView をそのまま縮めることはできない。また、アプリを離れると Web は止まる。
/// そこで小窓には、Web の「パネル」と同じ時計をアプリ側で描いて流す（背景の景色を使わないので、離れても見た目が変わらない）
/// ・色は Web と同じ「時間帯の色」。毎秒、色地に白い字 ⇄ 白地に色の字 のパネルが、Web と同じく左右上下から順に差し込む
/// ・描いたコマを AVSampleBufferDisplayLayer に流し、それを PiP の中身にする
final class PiPClock: NSObject, ObservableObject {
    /// いま小窓が出ているか
    @Published private(set) var isActive = false
    /// この端末・いまの状態で小窓を出せるか
    @Published private(set) var isPossible = false
    /// アプリを離れたら自動で小窓にする
    @Published var auto: Bool {
        didSet {
            UserDefaults.standard.set(auto, forKey: PiPClock.autoKey)
            controller?.canStartPictureInPictureAutomaticallyFromInline = auto
            updatePump()
        }
    }

    static var isSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    /// 画面に置く（見えない位置でよい）コマの出口
    let layer = AVSampleBufferDisplayLayer()
    /// Web の WebView（RootView から渡す。いまは使わないが、呼び出し側との取り決めとして残す）
    var webView: () -> WKWebView? = { nil }

    private static let autoKey = "pipAuto"
    private static let size = CGSize(width: 640, height: 360)   // 小窓は横長 16:9
    private var controller: AVPictureInPictureController?
    private var possibleObservation: NSKeyValueObservation?
    private var timer: Timer?
    private var pendingStart = false
    private var lastText = ""
    private var prevText = ""
    private var changedAt = Date.distantPast
    private var inv = false          // いまのパネルが「白地に色の字」か
    private var animating = false
    // 差し込む向き：Web と同じく、横（左・右）と縦（上・下）を交互に、同じ向きが続かないように回す
    private var horiz = Bool.random(), hs = Bool.random(), vs = Bool.random()
    private var side: Character = "l"
    private let formatter: DateFormatter = {   // Web のパネルと同じ「09 41 07」
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH mm ss"
        return f
    }()
    private static let slideTime = 0.42   // Web のパネルが差し込む時間

    override init() {
        auto = UserDefaults.standard.object(forKey: PiPClock.autoKey) as? Bool ?? true
        super.init()
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = UIColor.black.cgColor

        if PiPClock.isSupported {
            let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: layer, playbackDelegate: self)
            let c = AVPictureInPictureController(contentSource: source)
            c.delegate = self
            c.requiresLinearPlayback = true                               // 早送り・巻き戻しのボタンを出さない
            c.canStartPictureInPictureAutomaticallyFromInline = auto      // ホームに戻ったら自動で小窓に
            possibleObservation = c.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] c, _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isPossible = c.isPictureInPicturePossible
                    if self.pendingStart && c.isPictureInPicturePossible {
                        self.pendingStart = false
                        c.startPictureInPicture()
                    }
                }
            }
            controller = c
        }

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(willResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(willEnterForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
        updatePump()
    }

    /// 設定画面の「いま小窓で出す」
    func start() {
        guard let controller else { return }
        pendingStart = true
        updatePump()
        enqueueFrame(force: true)
        if controller.isPictureInPicturePossible {
            pendingStart = false
            controller.startPictureInPicture()
        }
    }

    func stop() { controller?.stopPictureInPicture() }

    // MARK: - コマを流す

    /// 自動の小窓が有効なとき・小窓が出ているときだけ、コマを作り続ける
    private func updatePump() {
        let needed = controller != nil && (auto || isActive || pendingStart)
        if needed, timer == nil {
            let t = Timer(timeInterval: 1.0 / 20, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
            tick()
        } else if !needed {
            timer?.invalidate()
            timer = nil
        }
    }

    private func tick() {
        enqueueFrame(force: false)
    }

    @objc private func willResignActive() {
        enqueueFrame(force: true)
    }

    @objc private func willEnterForeground() {
        // アプリに戻ったら小窓はしまう（時計は全画面に戻る）
        if isActive { stop() }
    }

    private func enqueueFrame(force: Bool) {
        let now = Date()
        let text = formatter.string(from: now)
        if text != lastText {   // 秒が変わった：新しいパネルが差し込む
            prevText = lastText.isEmpty ? text : lastText
            lastText = text
            inv.toggle()
            horiz.toggle()
            if horiz { hs.toggle(); side = hs ? "r" : "l" } else { vs.toggle(); side = vs ? "b" : "t" }
            changedAt = now
            animating = true
        }
        let p = min(1, now.timeIntervalSince(changedAt) / Self.slideTime)
        guard force || animating else { return }
        if p >= 1 { animating = false }
        guard let buffer = render(text: text, prev: prevText, progress: p), let sample = Self.sampleBuffer(from: buffer) else { return }
        if layer.status == .failed { layer.flush() }
        layer.enqueue(sample)
    }

    // MARK: - 描く

    private static let rendererFormat: UIGraphicsImageRendererFormat = {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return f
    }()

    private func render(text: String, prev: String, progress p: Double) -> CVPixelBuffer? {
        let size = PiPClock.size
        let w = Int(size.width), h = Int(size.height)
        var pb: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as [CFString: Any]
        ]
        guard CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pb) == kCVReturnSuccess,
              let pb else { return nil }
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(pb), width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }

        // UIKit と同じ「上から下」の向きで描く
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }
        let rect = CGRect(origin: .zero, size: size)
        let acc = Self.accent(hour: Calendar.current.component(.hour, from: Date()))

        // 前のパネルを全面に、その上へ新しいパネルを差し込む（Web と同じ動き：cubic-bezier(.7,0,.2,1)）
        let e = CGFloat(Self.ease(p))
        drawPanel(text: prev, inv: !inv, acc: acc, in: ctx, rect: rect, clip: rect)
        let cw = (size.width * e).rounded(), ch = (size.height * e).rounded()
        let reveal: CGRect
        switch side {
        case "r": reveal = CGRect(x: size.width - cw, y: 0, width: cw, height: size.height)   // 右から
        case "t": reveal = CGRect(x: 0, y: 0, width: size.width, height: ch)                  // 上から
        case "b": reveal = CGRect(x: 0, y: size.height - ch, width: size.width, height: ch)   // 下から
        default:  reveal = CGRect(x: 0, y: 0, width: cw, height: size.height)                 // 左から
        }
        if reveal.width > 0 && reveal.height > 0 { drawPanel(text: text, inv: inv, acc: acc, in: ctx, rect: rect, clip: reveal) }
        return pb
    }

    /// Web の EASE と同じ cubic-bezier(.7,0,.2,1)：x から y を求める（二分探索）
    private static func ease(_ x: Double) -> Double {
        let x1 = 0.7, y1 = 0.0, x2 = 0.2, y2 = 1.0
        func b(_ t: Double, _ a: Double, _ c: Double) -> Double { 3 * a * t * (1 - t) * (1 - t) + 3 * c * t * t * (1 - t) + t * t * t }
        var lo = 0.0, hi = 1.0, t = x
        for _ in 0..<24 { t = (lo + hi) / 2; if b(t, x1, x2) < x { lo = t } else { hi = t } }
        return b(t, y1, y2)
    }

    /// パネル1枚：色地に白い字（inv なら白地に色の字）
    private func drawPanel(text: String, inv: Bool, acc: UIColor, in ctx: CGContext, rect: CGRect, clip: CGRect) {
        ctx.saveGState()
        ctx.clip(to: clip)
        ctx.setFillColor((inv ? UIColor.white : acc).cgColor)
        ctx.fill(rect)
        let font = Self.clockFont(size: 150)
        let attr = NSAttributedString(string: text, attributes: [.font: font, .kern: 150 * 0.05, .foregroundColor: inv ? acc : UIColor.white])
        let natural = attr.size()
        let scale = min((rect.width * 0.84) / max(natural.width, 1), (rect.height * 0.5) / max(natural.height, 1))
        ctx.translateBy(x: rect.midX, y: rect.midY)
        ctx.scaleBy(x: scale, y: scale)
        attr.draw(at: CGPoint(x: -natural.width / 2, y: -natural.height / 2))
        ctx.restoreGState()
    }

    /// Web と同じ時間帯の色（ar-clock の ACC。0〜23時）
    private static let accents: [UInt32] = [0x2a1fb0, 0x2a1fb0, 0x2a1fb0, 0x2a1fb0, 0x0b7fd0, 0x0b7fd0, 0x00a3a0, 0x00a95f, 0x00a95f, 0x8fb400, 0x8fb400, 0xe0a800,
                                            0xe0a800, 0xf28c00, 0xf28c00, 0xee5a00, 0xe60012, 0xe60012, 0xe4007f, 0xe4007f, 0x8a2be2, 0x8a2be2, 0x4b2bd0, 0x4b2bd0]
    private static func accent(hour: Int) -> UIColor {
        let v = accents[max(0, min(23, hour))]
        return UIColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }

    /// 時刻の字（Web のパネルの Archivo 800 に近い、太いゴシック。数字は等幅）
    private static func clockFont(size: CGFloat) -> UIFont {
        UIFont.monospacedDigitSystemFont(ofSize: size, weight: .heavy)
    }

    private static func sampleBuffer(from pixelBuffer: CVPixelBuffer) -> CMSampleBuffer? {
        var format: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixelBuffer, formatDescriptionOut: &format) == noErr,
              let format else { return nil }
        var timing = CMSampleTimingInfo(duration: .invalid,
                                        presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixelBuffer, formatDescription: format,
                                                       sampleTiming: &timing, sampleBufferOut: &sample) == noErr,
              let sample else { return nil }
        // 届いたらすぐ出す（時刻はアプリ側で決めるので、再生の時計に合わせない）
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true), CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict,
                                 Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return sample
    }
}

// MARK: - PiP の取り決め

extension PiPClock: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        isActive = true
        updatePump()
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        isActive = false
        updatePump()
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        isActive = false
        pendingStart = false
        updatePump()
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        completionHandler(true)
    }
}

extension PiPClock: AVPictureInPictureSampleBufferPlaybackDelegate {
    // 時計は「生中継」として扱う：一時停止も早送りもない
    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {}

    func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool { false }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                    didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                    skipByInterval skipInterval: CMTime,
                                    completion completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}

/// 小窓のコマの出口を画面に置く。Web の後ろに全画面で敷くので目には見えない
/// （PiP は、コマの出口が画面上にあるときだけ始められる）
struct PiPHostView: UIViewRepresentable {
    let pip: PiPClock

    func makeUIView(context: Context) -> HostView {
        let v = HostView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .black
        v.layer.addSublayer(pip.layer)
        return v
    }

    func updateUIView(_ view: HostView, context: Context) {}

    final class HostView: UIView {
        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.sublayers?.forEach { $0.frame = bounds }
            CATransaction.commit()
        }
    }
}
