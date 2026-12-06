import SwiftUI
import UIKit

/// Web の「パネル」の時計と同じ色と字（小窓・ウィジェットで使う）
enum PanelStyle {
    /// 時間帯の色（ar-clock の ACC と同じ。0〜23時）
    static let accents: [UInt32] = [0x2a1fb0, 0x2a1fb0, 0x2a1fb0, 0x2a1fb0, 0x0b7fd0, 0x0b7fd0, 0x00a3a0, 0x00a95f, 0x00a95f, 0x8fb400, 0x8fb400, 0xe0a800,
                                    0xe0a800, 0xf28c00, 0xf28c00, 0xee5a00, 0xe60012, 0xe60012, 0xe4007f, 0xe4007f, 0x8a2be2, 0x8a2be2, 0x4b2bd0, 0x4b2bd0]

    static func rgb(hour: Int) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        let v = accents[max(0, min(23, hour))]
        return (CGFloat((v >> 16) & 255) / 255, CGFloat((v >> 8) & 255) / 255, CGFloat(v & 255) / 255)
    }
    static func uiColor(hour: Int) -> UIColor { let c = rgb(hour: hour); return UIColor(red: c.r, green: c.g, blue: c.b, alpha: 1) }
    static func color(hour: Int) -> Color { Color(uiColor(hour: hour)) }

    /// Web の時計の字（Archivo 800）。アプリとウィジェットに同梱（Shared/Fonts）。数字は等幅
    static let fontName = "ArchivoSemiBold-ExtraBold"
    static func uiFont(size: CGFloat) -> UIFont {
        let base = UIFont(name: fontName, size: size) ?? UIFont.systemFont(ofSize: size, weight: .heavy)
        let tnum: [UIFontDescriptor.FeatureKey: Int] = [.type: kNumberSpacingType, .selector: kMonospacedNumbersSelector]
        return UIFont(descriptor: base.fontDescriptor.addingAttributes([.featureSettings: [tnum]]), size: size)
    }
    static func font(size: CGFloat) -> Font { Font(uiFont(size: size) as CTFont) }
}
