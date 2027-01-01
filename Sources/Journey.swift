import SwiftUI

/// A small route illustration. Anchor positions match the endpoint captions.
struct Journey: View {
  let destination: String
  let online: Bool
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let p = Paint(scheme)
    Canvas { c, size in
      let w = size.width
      let stroke = p.color(0x297984, 0x8BD4D9)
      let line = p.color(0x1EADB6, 0x4ED2DD)
      let soft = p.color(0xA7D9DB, 0x3F727B)
      let water = p.color(0xDFF2F1, 0x284347)
      let white = p.color(0xFFFFFF, 0x223236)
      let orange = p.color(0xFF863D, 0xFF9A54)
      let start = w * 0.16
      let end = w - start
      let mid = w / 2
      func box(
        _ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat, _ radius: CGFloat, _ fill: Color,
        _ edge: Color? = nil, _ width: CGFloat = 1.25
      ) {
        let path = Path(roundedRect: CGRect(x: x, y: y, width: a, height: b), cornerRadius: radius)
        c.fill(path, with: .color(fill))
        if let edge { c.stroke(path, with: .color(edge), lineWidth: width) }
      }
      func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color) {
        c.fill(
          Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
          with: .color(color))
      }
      func linePath(_ pts: [CGPoint], _ col: Color, _ width: CGFloat = 1.3, _ bg: Color? = nil) {
        var path = Path()
        path.addLines(pts)
        if let bg { c.fill(path, with: .color(bg)) }
        c.stroke(
          path, with: .color(col),
          style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
      }
      func segment(
        _ x: CGFloat, _ y: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ col: Color,
        _ width: CGFloat = 1.25
      ) {
        linePath([CGPoint(x: x, y: y), CGPoint(x: x1, y: y1)], col, width)
      }
      for i in -32...32 {
        let xx = mid + CGFloat(i) * 15
        if xx > 4 && xx < w - 4 {
          for j in 0..<6 { dot(xx, CGFloat(j) * 14 + 6, 0.78, soft.opacity(p.dark ? 0.55 : 0.68)) }
        }
      }
      for flip in [false, true] {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
          CGPoint(x: flip ? w - x : x, y: flip ? 91 - y : y)
        }
        var path = Path()
        path.move(to: pt(start + 58, 45))
        path.addCurve(
          to: pt(mid - 15, 50), control1: pt(start + 114, 46), control2: pt(mid - 94, 85))
        c.stroke(
          path, with: .color(online ? line : soft),
          style: StrokeStyle(lineWidth: 2.6, lineCap: .round, dash: online ? [] : [4, 6]))
        dot(flip ? end - 58 : start + 58, flip ? 46 : 45, 4, white)
        dot(flip ? end - 58 : start + 58, flip ? 46 : 45, 2.8, online ? line : soft)
      }
      if online {
        dot(mid, 45.5, 12, orange.opacity(0.15))
        dot(mid, 45.5, 7, orange)
      } else {
        box(mid - 5, 39.5, 3.5, 12, 1.4, p.soft)
        box(mid + 1.5, 39.5, 3.5, 12, 1.4, p.soft)
      }
      let laptop = start
      box(laptop - 30, 21, 60, 40, 4.2, white, stroke, 1.8)
      box(laptop - 26.5, 24.5, 53, 33, 1.5, water)
      box(laptop - 5, 22, 10, 2, 1, stroke)
      box(laptop - 36, 61, 72, 4, 2, white, stroke, 1.6)
      segment(laptop - 6, 61.5, laptop + 6, 61.5, stroke, 1.8)
      dot(laptop, 41, 2.8, orange)
      for s: CGFloat in [-1, 1] {
        var pt = Path()
        pt.move(to: CGPoint(x: laptop + 6 * s, y: 41 - 2 * s))
        pt.addQuadCurve(
          to: CGPoint(x: laptop + 14 * s, y: 41 - 4 * s),
          control: CGPoint(x: laptop + 10 * s, y: 41 - 5 * s))
        c.stroke(pt, with: .color(line), style: StrokeStyle(lineWidth: 3.35, lineCap: .round))
      }

      // A tiny local landmark drawn for each demo city.
      let x = end
      dot(x + 22, 24, 8, orange.opacity(online ? 0.87 : 0.22))
      for (dx, h) in [(-36, 17), (-26, 26), (-14, 13), (10, 17), (22, 25), (34, 12)] {
        let bx = x + CGFloat(dx)
        box(bx - 4.5, 65 - CGFloat(h), 10, CGFloat(h), 1.5, water, soft, 1.1)
        for j in stride(from: 4, to: h - 2, by: 5) {
          segment(bx - 1.7, 65 - CGFloat(h - j), bx + 2, 65 - CGFloat(h - j), soft, 1)
        }
      }
      func v(_ pts: [(CGFloat, CGFloat)], _ col: Color, _ width: CGFloat = 1.5, _ bg: Color? = nil)
      {
        linePath(pts.map { CGPoint(x: x + $0.0, y: $0.1) }, col, width, bg)
      }
      if destination == "auto" {
        box(x - 19, 24, 38, 38, 19, white, stroke)
        segment(x - 10, 43, x + 10, 43, stroke, 2)
      } else if destination == "tokyo" || destination == "frankfurt" {
        v(
          [(-16, 65), (-9, 50), (-5, 37), (-2, 25), (0, 12), (2, 25), (5, 37), (9, 50), (16, 65)],
          stroke, 1.7, white)
        v([(-9, 65), (-7, 59), (0, 55), (7, 59), (9, 65)], stroke, 1.4)
        v([(-9, 50), (6, 40), (-6, 40), (9, 50), (-9, 50)], stroke, 1.25)
        box(x - 10, 48.8, 20, 3.5, 1.2, white, stroke, 1.4)
        box(x - 6, 34, 12, 3.4, 1, white, stroke, 1.4)
        segment(x, 9, x, 20, stroke, 1.6)
        dot(x, 8, 1.8, stroke)
      } else if destination == "singapore" {
        for i: CGFloat in [-19, 0, 19] {
          v([(i - 6, 65), (i - 4, 33), (i + 5, 33), (i + 7, 65)], stroke, 1.6, white)
          segment(x + i, 40, x + i, 62, soft, 2)
        }
        v([(-32, 27), (32, 27), (29, 32), (-25, 32), (-32, 27)], stroke, 1.8, white)
        segment(x - 20, 22, x + 6, 22, stroke)
      } else if destination == "sanfrancisco" {
        for i: CGFloat in [-21, 21] {
          box(x + i - 2.5, 26, 5, 39, 0.6, white, stroke, 1.5)
          for j: CGFloat in [32, 39, 46] { segment(x + i - 2, j, x + i + 2, j, stroke) }
        }
        v([(-43, 47), (-21, 29), (-12, 40), (0, 44), (12, 40), (21, 29), (43, 47)], stroke)
        segment(x - 42, 52, x + 42, 52, stroke, 2.2)
      } else {
        box(x - 20, 31, 14, 34, 2, white, stroke)
        box(x + 7, 39, 15, 26, 1, white, stroke)
        v([(-9, 65), (-9, 18), (10, 29), (10, 65)], stroke, 1.6, white)
        v([(-9, 19), (10, 44), (-9, 60)], stroke)
        v([(9, 29), (-9, 43), (10, 61)], stroke)
        segment(x - 8.5, 11, x - 8.5, 24, stroke)
      }
      segment(x - 45, 65, x + 45, 65, stroke, 1.5)
    }.frame(height: 81).accessibilityHidden(true)
  }
}
struct Spark: View {
  let upload: Bool
  let samples: [Double]
  @Environment(\.colorScheme) var scheme
  var body: some View {
    Canvas { ctx, size in
      let p = Paint(scheme)
      let active = samples.contains(where: { $0 > 0 })
      let values =
        Array(repeating: CGFloat.zero, count: max(0, 32 - samples.count))
        + samples.map { CGFloat($0) }
      let peak = max(1, values.max() ?? 0)
      var path = Path()
      for (i, v) in values.enumerated() {
        let x = CGFloat(i) * size.width / CGFloat(values.count - 1)
        let point = CGPoint(x: x, y: size.height - (active ? 1 + v / peak * (size.height - 2) : 2))
        if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
      }
      let color = active ? (upload ? p.orange : p.accent) : p.soft
      ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.3, lineJoin: .round))
      path.addLine(to: CGPoint(x: size.width, y: size.height))
      path.addLine(to: CGPoint(x: 0, y: size.height))
      ctx.fill(path, with: .color(color.opacity(0.09)))
    }.frame(width: 76, height: 26).accessibilityHidden(true)
  }
}
