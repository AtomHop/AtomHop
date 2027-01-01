import AppKit
import SwiftUI

extension Color {
  init(hex: Int) {
    self.init(
      .sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
      blue: Double(hex & 255) / 255, opacity: 1)
  }
}
struct Paint {
  let dark: Bool
  init(_ scheme: ColorScheme) { dark = scheme == .dark }
  func color(_ light: Int, _ night: Int) -> Color { Color(hex: dark ? night : light) }
  var canvas: Color { color(0xFBFBFC, 0x1D1E21) }
  var side: Color { color(0xF0F1F3, 0x27282B) }
  var card: Color { color(0xFFFFFF, 0x28292D) }
  var muted: Color { color(0x656970, 0xB0B3BA) }
  var soft: Color { color(0x848890, 0x92969E) }
  var rule: Color { color(0xE4E5E9, 0x383A3F) }
  var teal: Color { color(0x047F89, 0x57CFD5) }
  var accent: Color { color(0x0797A1, 0x20B9C5) }
  var orange: Color { color(0xE6631B, 0xFF9B51) }
  var selected: Color { color(0xD8E9EC, 0x28464B) }
  var inner: Color { color(0xF1F2F5, 0x38393D) }
  var signal: Color { color(0xFF3D30, 0xFF5448) }
  var title: Color { color(0x191A1E, 0xF4F5F7) }
}
extension View {
  func plate(_ p: Paint, _ radius: CGFloat = 15) -> some View {
    self.background(p.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(
          p.rule, lineWidth: 0.75))
  }
  func tapArea() -> some View { self.contentShape(Rectangle()) }
}
struct ThinLine: View {
  @Environment(\.colorScheme) var scheme
  var body: some View { Rectangle().fill(Paint(scheme).rule).frame(height: 0.7) }
}
struct Brand: View {
  var width: CGFloat = 31
  var body: some View {
    Canvas { ctx, s in
      for mirror in [false, true] {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
          CGPoint(
            x: (mirror ? 100 - x : x) * s.width / 100,
            y: s.height / 2 + (mirror ? -y : y) * s.width / 100)
        }
        var line = Path()
        line.move(to: pt(5, 16))
        line.addCurve(to: pt(29, 10), control1: pt(14, 19), control2: pt(22, 17))
        ctx.stroke(
          line, with: .color(Color(hex: 0x2DB6C9)),
          style: StrokeStyle(lineWidth: s.width * 0.126, lineCap: .round))
      }
      ctx.fill(
        Path(
          ellipseIn: CGRect(
            x: s.width * 0.393, y: s.height / 2 - s.width * 0.107, width: s.width * 0.214,
            height: s.width * 0.214)), with: .color(Color(hex: 0xFF8B3D)))
    }.frame(width: width, height: width * 0.6).accessibilityHidden(true)
  }
}
