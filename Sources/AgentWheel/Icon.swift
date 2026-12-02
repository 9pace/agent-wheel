import SwiftUI

/// The app's icon: the wheel, with the agent that needs you aimed at. Drawn here so it can be made again
/// (`AgentWheel --icon Resources/AppIcon.png`); install.sh turns the picture into the bundle's icon.
struct IconView: View {
    static let side: CGFloat = 1024

    var body: some View {
        Canvas { ctx, size in
            let s = size.width, centre = CGPoint(x: s / 2, y: s / 2)
            // The rounded tile macOS icons sit on, with the margin the system leaves around it.
            let tile = Path(roundedRect: CGRect(x: s * 0.098, y: s * 0.098, width: s * 0.804, height: s * 0.804),
                            cornerRadius: s * 0.18, style: .continuous)
            ctx.fill(tile, with: .linearGradient(Gradient(colors: [Color(white: 0.22), Color(white: 0.11)]),
                                                 startPoint: CGPoint(x: s / 2, y: s * 0.098), endPoint: CGPoint(x: s / 2, y: s * 0.902)))
            ctx.stroke(tile, with: .color(.white.opacity(0.08)), lineWidth: s * 0.004)

            // A wedge whose sides stay the same distance from its neighbours' all the way in.
            let gap = s * 0.036
            func wedge(_ start: Double, _ end: Double, _ inner: CGFloat, _ outer: CGFloat) -> Path {
                func trim(_ r: CGFloat) -> Double { asin(Double(gap / 2 / r)) * 180 / .pi }
                var p = Path()
                p.addArc(center: centre, radius: outer, startAngle: .degrees(start + trim(outer)), endAngle: .degrees(end - trim(outer)), clockwise: false)
                p.addArc(center: centre, radius: inner, startAngle: .degrees(end - trim(inner)), endAngle: .degrees(start + trim(inner)), clockwise: true)
                p.closeSubpath()
                return p
            }

            // Six wedges, one per agent, in see-through white like the wheel's glass. Where the stroke that
            // rounds the corners lies over the fill, it is brighter, which gives each wedge its edge.
            // The one at the top asks for you: it is the accent, and it reaches further, the way the
            // wedge that is pointed at does.
            let round = StrokeStyle(lineWidth: s * 0.014, lineJoin: .round)
            let inner = s * 0.128, outer = s * 0.272
            for i in 0..<6 {
                let start = -120.0 + Double(i) * 60, end = start + 60
                let asks = i == 0
                let shape = wedge(start, end, inner, asks ? s * 0.312 : outer)
                let color = asks ? Palette.accent : Color.white.opacity(0.22)
                if asks {
                    // A soft glow round it, as the wheel gives the agent that needs you.
                    var glow = ctx
                    glow.addFilter(.shadow(color: Palette.accent.opacity(0.5), radius: s * 0.03))
                    glow.fill(shape, with: .color(color))
                }
                ctx.fill(shape, with: .color(color))
                ctx.stroke(shape, with: .color(color), style: round)
            }
        }
        .frame(width: Self.side, height: Self.side)
    }

    @MainActor
    static func write(to path: String) {
        let renderer = ImageRenderer(content: IconView())
        renderer.scale = 1
        guard let image = renderer.cgImage else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
