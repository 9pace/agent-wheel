import SwiftUI

/// The app's icon: the wheel, with one wedge aimed at. Drawn here so it can be made again
/// (`AgentWheel --icon Resources/AppIcon.png`); install.sh turns the picture into the bundle's icon.
struct IconView: View {
    static let side: CGFloat = 1024

    var body: some View {
        Canvas { ctx, size in
            let s = size.width, centre = CGPoint(x: s / 2, y: s / 2)
            // The rounded tile macOS icons sit on, with the margin the system leaves around it.
            let tile = Path(roundedRect: CGRect(x: s * 0.098, y: s * 0.098, width: s * 0.804, height: s * 0.804),
                            cornerRadius: s * 0.18, style: .continuous)
            ctx.fill(tile, with: .linearGradient(Gradient(colors: [Color(white: 0.24), Color(white: 0.08)]),
                                                 startPoint: CGPoint(x: s / 2, y: s * 0.098), endPoint: CGPoint(x: s / 2, y: s * 0.902)))
            ctx.stroke(tile, with: .color(.white.opacity(0.10)), lineWidth: s * 0.004)

            // Six wedges. The one at the upper right is the agent being aimed at: brighter, and it reaches further.
            let quiet = Color(white: 0.38)
            let colors = [Palette.accent, Palette.projects[2], quiet, Palette.projects[0], quiet, Palette.projects[1]]
            let step = 60.0, gap = 10.0
            for (i, color) in colors.enumerated() {
                let aimed = i == 0
                let start = -90.0 + Double(i) * step + gap / 2, end = start + step - gap
                let inner = s * 0.130, outer = s * (aimed ? 0.325 : 0.290)
                var wedge = Path()
                wedge.addArc(center: centre, radius: outer, startAngle: .degrees(start), endAngle: .degrees(end), clockwise: false)
                wedge.addArc(center: centre, radius: inner, startAngle: .degrees(end), endAngle: .degrees(start), clockwise: true)
                wedge.closeSubpath()
                ctx.fill(wedge, with: .color(color))
                // A stroke in the same color rounds the corners.
                ctx.stroke(wedge, with: .color(color), style: StrokeStyle(lineWidth: s * 0.022, lineJoin: .round))
            }
            // The hub in the middle.
            let hub = s * 0.062
            ctx.fill(Path(ellipseIn: CGRect(x: centre.x - hub, y: centre.y - hub, width: hub * 2, height: hub * 2)),
                     with: .color(.white.opacity(0.92)))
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
