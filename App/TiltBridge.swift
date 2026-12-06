import CoreMotion
import UIKit
import WebKit

/// 傾けると雫が流れる：端末の傾き（重力の向き）を CoreMotion で読み、Web の雫に伝える。
///
/// 時計の見せ方「ガラス」の雫は、Web では真下へ垂れる。アプリでは iPhone を傾けた方へ伝っていく。
/// ・平らに置くと、ほとんど動かない（水平なガラスの上の水のように）
/// ・横に倒すと横へ、逆さにすると上へ流れ、粒の形（上が細く下がふくらむ）もその向きに回る
/// 動きの中身は下のスクリプト（読み込み前に入れる）にあり、Web の dripMove を包んで向きを回す。
/// 包むための1行は scripts/patch-web.py が取り込みのときに差し込む
final class TiltBridge: ObservableObject {
    @Published var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: TiltBridge.key)
            enabled ? start() : stop()
        }
    }

    weak var webView: WKWebView?

    private static let key = "tiltDrips"
    private let motion = CMMotionManager()

    init() {
        enabled = UserDefaults.standard.object(forKey: TiltBridge.key) as? Bool ?? true
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.start() }
        nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.motion.stopDeviceMotionUpdates()   // 裏にいる間は読まない（電池のため）
        }
    }

    var isAvailable: Bool { motion.isDeviceMotionAvailable }

    func start() {
        guard enabled, motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 20
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let self, let g = data?.gravity else { return }
            self.send(g)
        }
    }

    private func stop() {
        motion.stopDeviceMotionUpdates()
        webView?.evaluateJavaScript("window.__arTiltSet && window.__arTiltSet(0, 1, false);", completionHandler: nil)
    }

    /// 端末の向きの重力を、画面の向き（右が +x、下が +y）に直して渡す
    private func send(_ g: CMAcceleration) {
        guard let web = webView else { return }
        let orientation = web.window?.windowScene?.interfaceOrientation ?? .portrait
        let x: Double, y: Double
        switch orientation {
        case .portraitUpsideDown: (x, y) = (-g.x, g.y)
        case .landscapeLeft:      (x, y) = (g.y, g.x)     // ホームが左：端末の上が画面の右
        case .landscapeRight:     (x, y) = (-g.y, -g.x)   // ホームが右：端末の上が画面の左
        default:                  (x, y) = (g.x, -g.y)
        }
        let js = String(format: "window.__arTiltSet && window.__arTiltSet(%.3f, %.3f, true);", x, y)
        web.evaluateJavaScript(js, completionHandler: nil)
    }

    /// ページの読み込み前に入れるスクリプト。Web の dripMove を包み、
    /// 雫を「真下へ動かしたもの」を重力の向きへ回す（雫の跡を描くキャンバスも同じだけ回す）
    static let script = """
    (function () {
      var tx = 0, ty = 1, gx = 0, gy = 1, on = false, last = 0;
      window.__arTiltSet = function (x, y, enabled) { tx = x; ty = y; on = !!enabled; };
      function ease() {   // 重力の向きはゆっくり追う（手ぶれで雫が震えないように）
        var n = performance.now(), dt = last ? Math.min(0.2, (n - last) / 1000) : 1; last = n;
        var k = 1 - Math.exp(-dt * 6); gx += (tx - gx) * k; gy += (ty - gy) * k;
      }
      window.__arTilt = function (move, dims) {
        return function (d, dt, c, s) {
          ease();
          if (d.tl0 === undefined) d.tl0 = d.tl;
          if (!on) { d.tl = d.tl0; return move(d, dt, c, s); }
          var m = Math.sqrt(gx * gx + gy * gy), ux = 0, uy = 1;
          if (m > 1e-3) { ux = gx / m; uy = gy / m; }
          var mag = Math.min(1, m * 1.25);                    // 平らに置くほど、滑りが遅い
          var phi = Math.atan2(-ux, uy), cs = Math.cos(phi), sn = Math.sin(phi);
          var x0 = d.x, y0 = d.y, px = x0 * s, py = y0 * s;
          c.setTransform(cs, sn, -sn, cs, px - (cs * px - sn * py), py - (sn * px + cs * py));
          try { move(d, d.st === 'slide' ? dt * mag : dt, c, s); }
          finally { c.setTransform(1, 0, 0, 1, 0, 0); }
          var ddx = d.x - x0, ddy = d.y - y0;
          d.x = x0 + cs * ddx - sn * ddy; d.y = y0 + sn * ddx + cs * ddy;
          var wh = dims();
          if (d.x < -20 || d.x > wh[0] + 20 || d.y < -20 || d.y > wh[1] + 20) d.st = 'gone';
          else if (d.st === 'gone') d.st = 'slide';
          d.tl = d.tl0 + (d.st === 'slide' ? -phi / 0.3 : -phi);   // 粒の形も重力の向きへ回す
        };
      };
    })();
    """
}
