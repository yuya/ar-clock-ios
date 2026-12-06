import AVKit
import CoreImage
import CoreText
import SwiftUI
import UIKit
import WebKit

/// 小窓（ピクチャ・イン・ピクチャ）の時計。
///
/// iPhone の PiP は動画しか小窓にできず、WebView をそのまま縮めることはできない。そこで
/// ・アプリを開いている間、Web の画面を数秒ごとに撮っておく
/// ・その写真を曇りガラス（ぼかし＋白い曇り）にして、時刻の字の形だけ拭き取ったコマをアプリ側で描く
/// ・描いたコマを AVSampleBufferDisplayLayer に流し、それを PiP の中身にする
/// アプリを離れると Web は止まるが、コマはアプリ側で描くので、小窓の時計は秒まで進み続ける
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
    /// Web の画面を撮るための WebView（RootView から渡す）
    var webView: () -> WKWebView? = { nil }

    private static let autoKey = "pipAuto"
    private static let size = CGSize(width: 640, height: 360)   // 小窓は横長 16:9
    private var controller: AVPictureInPictureController?
    private var possibleObservation: NSKeyValueObservation?
    private var timer: Timer?
    private var pendingStart = false
    private var lastText = ""
    private var lastSnapshot = Date.distantPast
    private var sharp: CGImage?     // 撮った Web の画面（拭いた字の中に見える景色）
    private var frosted: CGImage?   // それをぼかしたもの（曇りの向こうの景色）
    private var backgroundChanged = true
    private let ci = CIContext(options: [.cacheIntermediates: false])
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        // 端末の 12 / 24 時間表示に合わせる。午前・午後は小窓では省く
        let pattern = DateFormatter.dateFormat(fromTemplate: "jmmss", options: 0, locale: .current) ?? "HH:mm:ss"
        f.dateFormat = pattern.replacingOccurrences(of: "a", with: "").trimmingCharacters(in: .whitespaces)
        return f
    }()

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
            let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
            tick()
        } else if !needed {
            timer?.invalidate()
            timer = nil
        }
    }

    private func tick() {
        if UIApplication.shared.applicationState == .active, Date().timeIntervalSince(lastSnapshot) > 4 {
            snapshot()
        }
        enqueueFrame(force: false)
    }

    /// Web の画面を撮る（WebGL の描画も入る。撮れなければ時間帯の色で代わりにする）
    private func snapshot() {
        guard let web = webView(), web.window != nil else { return }
        lastSnapshot = Date()
        let config = WKSnapshotConfiguration()
        config.snapshotWidth = NSNumber(value: Double(PiPClock.size.width))
        web.takeSnapshot(with: config) { [weak self] image, _ in
            guard let self, let cg = image?.cgImage else { return }
            self.setBackground(cg)
        }
    }

    @objc private func willResignActive() {
        // 離れる直前の景色を小窓の背景にする（間に合わなければ前に撮ったもの）
        snapshot()
        enqueueFrame(force: true)
    }

    @objc private func willEnterForeground() {
        // アプリに戻ったら小窓はしまう（時計は全画面に戻る）
        if isActive { stop() }
    }

    private func setBackground(_ image: CGImage) {
        let size = PiPClock.size
        let fill = UIGraphicsImageRenderer(size: size, format: Self.rendererFormat).image { _ in
            UIImage(cgImage: image).draw(in: Self.aspectFill(CGSize(width: image.width, height: image.height), in: size))
        }
        guard let crisp = fill.cgImage else { return }
        let input = CIImage(cgImage: crisp)
        let blurred = input.clampedToExtent().applyingGaussianBlur(sigma: 9).cropped(to: input.extent)
        sharp = crisp
        frosted = ci.createCGImage(blurred, from: input.extent)
        backgroundChanged = true
        enqueueFrame(force: true)
    }

    private func enqueueFrame(force: Bool) {
        let text = formatter.string(from: Date())
        guard force || text != lastText || backgroundChanged else { return }
        lastText = text
        backgroundChanged = false
        guard let buffer = render(text: text), let sample = Self.sampleBuffer(from: buffer) else { return }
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

    private func render(text: String) -> CVPixelBuffer? {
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

        // 曇りの向こうの景色
        if let frosted {
            UIImage(cgImage: frosted).draw(in: rect)
        } else {
            Self.drawSky(in: ctx, rect: rect, bright: false)
        }
        // 曇り：白いもや（下ほど少し厚い）
        let fog = [UIColor(white: 1, alpha: 0.26).cgColor, UIColor(white: 1, alpha: 0.38).cgColor] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: fog, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }

        // 指で拭いた時刻：字の形の中だけ、くっきりした景色が見える
        let font = Self.clockFont(size: 150)
        var path = Self.glyphPath(text, font: font)
        let box = path.boundingBoxOfPath
        if box.width > 0 {
            let scale = min(1, (size.width * 0.86) / box.width, (size.height * 0.62) / box.height)
            var t = CGAffineTransform(translationX: size.width / 2, y: size.height / 2)
                .scaledBy(x: scale, y: -scale)
                .translatedBy(x: -box.midX, y: -box.midY)
            path = path.copy(using: &t) ?? path
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            if let sharp {
                UIImage(cgImage: sharp).draw(in: rect)
            } else {
                Self.drawSky(in: ctx, rect: rect, bright: true)
            }
            ctx.restoreGState()
            // 拭いた跡の縁に残る、薄い水の光
            ctx.addPath(path)
            ctx.setStrokeColor(UIColor(white: 1, alpha: 0.32).cgColor)
            ctx.setLineWidth(2)
            ctx.strokePath()
        }
        return pb
    }

    /// 時刻の字（太い丸ゴシック、数字は等幅）
    private static func clockFont(size: CGFloat) -> UIFont {
        let base = UIFont.monospacedDigitSystemFont(ofSize: size, weight: .black)
        if let rounded = base.fontDescriptor.withDesign(.rounded) {
            return UIFont(descriptor: rounded, size: size)
        }
        return base
    }

    /// 文字列を字の輪郭（パス）にする。Core Text の向き（上が +y）のまま返す
    private static func glyphPath(_ text: String, font: UIFont) -> CGPath {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let path = CGMutablePath()
        guard let runs = CTLineGetGlyphRuns(line) as? [CTRun] else { return path }
        for run in runs {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard let value = attributes[kCTFontAttributeName] else { continue }
            let runFont = value as! CTFont
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
            for i in 0..<count {
                if let glyph = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) {
                    path.addPath(glyph, transform: CGAffineTransform(translationX: positions[i].x, y: positions[i].y))
                }
            }
        }
        return path
    }

    /// まだ Web の画面を撮れていないときの景色（時間帯の空の色）
    private static func drawSky(in ctx: CGContext, rect: CGRect, bright: Bool) {
        let hour = Calendar.current.component(.hour, from: Date())
        let pair = SkyPalette.colors(hour: hour)
        let k: CGFloat = bright ? 1 : 0.7
        let colors = pair.map { UIColor(red: $0.r * k, green: $0.g * k, blue: $0.b * k, alpha: 1).cgColor } as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: rect.width, y: rect.height), options: [])
        }
    }

    private static func aspectFill(_ image: CGSize, in box: CGSize) -> CGRect {
        let s = max(box.width / max(image.width, 1), box.height / max(image.height, 1))
        let w = image.width * s, h = image.height * s
        return CGRect(x: (box.width - w) / 2, y: (box.height - h) / 2, width: w, height: h)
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
