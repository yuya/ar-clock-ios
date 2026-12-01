import CoreGraphics

/// 時間帯の空の色（アプリの小窓とウィジェットで共通）。曇りガラスの向こうに見える景色の代わりに使う
enum SkyPalette {
    typealias RGB = (r: CGFloat, g: CGFloat, b: CGFloat)

    /// 左上 → 右下 の2色
    static func colors(hour: Int) -> [RGB] {
        switch hour {
        case 5..<7:   return [(0.98, 0.70, 0.55), (0.55, 0.52, 0.85)]   // 夜明け：桃色と藤色
        case 7..<11:  return [(0.45, 0.78, 0.98), (0.30, 0.62, 0.70)]   // 朝：水色と青緑
        case 11..<16: return [(0.35, 0.68, 0.98), (0.55, 0.85, 0.80)]   // 昼：青空
        case 16..<19: return [(0.99, 0.62, 0.32), (0.78, 0.30, 0.55)]   // 夕方：橙と赤紫
        case 19..<23: return [(0.40, 0.30, 0.75), (0.10, 0.14, 0.38)]   // 宵：紫と紺
        default:      return [(0.08, 0.12, 0.32), (0.22, 0.16, 0.45)]   // 夜：紺と藍
        }
    }
}
