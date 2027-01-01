import AppKit

enum AtomHopMark {
  static let size = NSSize(width: 20, height: 12)
  static func color(_ hex: Int) -> NSColor {
    NSColor(
      srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
      blue: CGFloat(hex & 255) / 255, alpha: 1)
  }

  // The 20 × 12 drawing space has its origin at the top left.
  static func draw(wave: NSColor?, center: NSColor?) {
    if let ink = wave {
      let p = NSBezierPath()
      for reversed in [false, true] {
        func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
          reversed ? NSPoint(x: 20 - x, y: 12 - y) : NSPoint(x: x, y: y)
        }
        p.move(to: pt(1.35, 9.05))
        p.curve(to: pt(5.90, 7.85), controlPoint1: pt(3.15, 9.60), controlPoint2: pt(4.65, 9.10))
      }
      p.lineWidth = 2.5
      p.lineCapStyle = .round
      ink.setStroke()
      p.stroke()
    }
    if let dot = center {
      dot.setFill()
      NSBezierPath(ovalIn: NSRect(x: 7.90, y: 3.90, width: 4.20, height: 4.20)).fill()
    }
  }
  static func orange(dark: Bool) -> NSColor {
    color(dark ? 0xFF942E : 0xE15B00)
  }

  // The system tints the waves in both states and the center when stopped.
  static func template(running: Bool) -> NSImage {
    let result = NSImage(size: size, flipped: true) { _ in
      draw(wave: .black, center: running ? nil : .black)
      return true
    }
    result.isTemplate = true
    result.accessibilityDescription = "AtomHop"
    return result
  }
}

@MainActor final class AtomHopStatusIcon: NSView {
  private weak var button: NSStatusBarButton?
  override var isFlipped: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  init(button: NSStatusBarButton) {
    super.init(frame: NSRect(origin: .zero, size: AtomHopMark.size))
    self.button = button
    button.imagePosition = .imageOnly
    translatesAutoresizingMaskIntoConstraints = false
    setAccessibilityElement(false)
    button.addSubview(self)
    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: AtomHopMark.size.width),
      heightAnchor.constraint(equalToConstant: AtomHopMark.size.height),
      centerXAnchor.constraint(equalTo: button.centerXAnchor),
      centerYAnchor.constraint(equalTo: button.centerYAnchor),
    ])
    setRunning(false)
  }
  required init?(coder: NSCoder) { nil }
  func setRunning(_ running: Bool) {
    button?.image = AtomHopMark.template(running: running)
    isHidden = !running
    needsDisplay = true
  }
  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }
  override func draw(_ dirtyRect: NSRect) {
    let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    AtomHopMark.draw(wave: nil, center: AtomHopMark.orange(dark: dark))
  }
}
