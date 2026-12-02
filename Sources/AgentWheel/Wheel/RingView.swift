import AppKit
import SwiftUI

/// A pie wedge between two radii, with a small gap to its neighbours.
struct Wedge: Shape {
    var start: Double
    var end: Double
    var inner: CGFloat
    var outer: CGFloat
    /// The gap on each side. Sessions of the same space are only a hairline apart.
    var startGap: CGFloat = Wedge.gap
    var endGap: CGFloat = Wedge.gap
    static let gap: CGFloat = 3.5
    static let hairline: CGFloat = 0.75
    /// How round a wedge's corners are, where it has the room.
    static let corner: CGFloat = 8

    // Lets a wedge grow and shrink smoothly rather than jump.
    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(start, end), AnimatablePair(inner, outer)) }
        set { start = newValue.first.first; end = newValue.first.second; inner = newValue.second.first; outer = newValue.second.second }
    }

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        // Glass has no sharp corners. A thin or short wedge has smaller ones, and one with no
        // room for any keeps them square.
        var r = min(Self.corner, (outer - inner) / 4)
        while r >= 1 {
            if let p = rounded(round: c, by: r) { return p }
            r /= 2
        }
        var p = Path()
        p.addArc(center: c, radius: outer, startAngle: .radians(start + Double(startGap / outer)),
                 endAngle: .radians(end - Double(endGap / outer)), clockwise: false)
        p.addArc(center: c, radius: inner, startAngle: .radians(end - Double(endGap / inner)),
                 endAngle: .radians(start + Double(startGap / inner)), clockwise: true)
        p.closeSubpath()
        return p
    }

    /// The wedge with each corner rounded to `r`, or nil where it is too small for that.
    private func rounded(round c: CGPoint, by r: CGFloat) -> Path? {
        // A side is a line that runs the gap's width beside the line through the middle of the
        // wheel. The middle of a corner's round is `r` inside the side and `r` inside the rim or
        // the inner edge: how far along the side that is, and at what angle from it.
        func corner(_ gap: CGFloat, _ far: CGFloat) -> (along: CGFloat, angle: Double)? {
            let off = gap + r
            guard far > off else { return nil }
            let along = (far * far - off * off).squareRoot()
            return (along, atan2(Double(off), Double(along)))
        }
        guard let so = corner(startGap, outer - r), let si = corner(startGap, inner + r),
              let eo = corner(endGap, outer - r), let ei = corner(endGap, inner + r) else { return nil }
        let startOuter = start + so.angle, startInner = start + si.angle
        let endOuter = end - eo.angle, endInner = end - ei.angle
        guard endOuter > startOuter, endInner > startInner, so.along > si.along, eo.along > ei.along else { return nil }
        func at(_ angle: Double, _ far: CGFloat) -> CGPoint {
            CGPoint(x: c.x + CGFloat(cos(angle)) * far, y: c.y + CGFloat(sin(angle)) * far)
        }
        let quarter = Double.pi / 2
        var p = Path()
        p.addArc(center: c, radius: outer, startAngle: .radians(startOuter), endAngle: .radians(endOuter), clockwise: false)
        p.addArc(center: at(endOuter, outer - r), radius: r, startAngle: .radians(endOuter), endAngle: .radians(end + quarter), clockwise: false)
        p.addArc(center: at(endInner, inner + r), radius: r, startAngle: .radians(end + quarter), endAngle: .radians(endInner + 2 * quarter), clockwise: false)
        p.addArc(center: c, radius: inner, startAngle: .radians(endInner), endAngle: .radians(startInner), clockwise: true)
        p.addArc(center: at(startInner, inner + r), radius: r, startAngle: .radians(startInner + 2 * quarter), endAngle: .radians(start + 3 * quarter), clockwise: false)
        p.addArc(center: at(startOuter, outer - r), radius: r, startAngle: .radians(start + 3 * quarter), endAngle: .radians(startOuter + 4 * quarter), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// Part of a circle's edge, for the band that names a space.
struct Arc: Shape {
    var start: Double
    var end: Double
    var radius: CGFloat

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<Double, Double>> {
        get { AnimatablePair(radius, AnimatablePair(start, end)) }
        set { radius = newValue.first; start = newValue.second.first; end = newValue.second.second }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: radius,
                 startAngle: .radians(start), endAngle: .radians(end), clockwise: false)
        return p
    }
}

/// A short name written along a circle, kept the right way up on the lower half.
struct ArcText: View {
    let text: String
    let mid: Double       // the angle its middle sits at
    let radius: CGFloat
    let room: CGFloat     // how much of the circle's edge it may take up

    static let size: CGFloat = 11
    private static let font = NSFont.systemFont(ofSize: size, weight: .semibold)

    /// Each letter and how far along the edge its middle is from the middle of the text.
    static func letters(_ text: String, room: CGFloat) -> [(letter: String, at: CGFloat)] {
        func width(_ s: String) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: font]).width * 10) / 10 }
        // A name too long for its room loses words from the end, down to its first.
        var words = text.split(separator: " ").map(String.init)
        while words.count > 1, width(words.joined(separator: " ")) > room { words.removeLast() }
        var chars = (words.isEmpty ? text : words.joined(separator: " ")).map { String($0) }
        var widths = chars.map(width)
        // One word that is still too long is cut, which is rare: a band spans two wedges or more.
        while chars.count > 1, widths.reduce(0, +) > room { chars.removeLast(); widths.removeLast() }
        var x = -widths.reduce(0, +) / 2
        var out: [(letter: String, at: CGFloat)] = []
        for (c, w) in zip(chars, widths) {
            out.append((c, x + w / 2))
            x += w
        }
        return out
    }

    var body: some View {
        // Clockwise reads left to right along the top; along the bottom it is the other way round.
        let flipped = sin(mid) > 0
        let letters = Self.letters(text, room: room)
        return ZStack {
            ForEach(Array(letters.enumerated()), id: \.offset) { _, l in
                let angle = mid + (flipped ? -1 : 1) * Double(l.at / radius)
                Text(l.letter)
                    .font(.system(size: Self.size, weight: .semibold))
                    .fixedSize()
                    .rotationEffect(.radians(angle + (flipped ? -Double.pi / 2 : Double.pi / 2)))
                    .offset(x: CGFloat(cos(angle)) * radius, y: CGFloat(sin(angle)) * radius)
            }
        }
    }
}

struct RingView: View {
    @ObservedObject var model: RingModel
    static let side: CGFloat = 1400
    /// How far the wedge that is pointed at lifts off the wheel.
    static let lift: CGFloat = 16

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !model.active)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let cover = Self.cover(model.notice == nil ? model.slices.first { $0.id == model.highlighted } : nil)
            ZStack {
                // A shade under the wheel. It shows in the gaps between the panes and round the hub,
                // which holds the wheel together as one thing, and it dims what the glass lets through.
                let shade = 0.34
                Circle()
                    .fill(RadialGradient(colors: [Color.black.opacity(shade), Color.black.opacity(shade * 0.65), .clear],
                                         center: .center, startRadius: 40, endRadius: model.outerRadius + 90))
                if let notice = model.notice {
                    noticeCard(notice)
                } else {
                    // A wheel that is only waiting for an answer to go in before it closes steps back,
                    // leaving the bubble that says so.
                    let fade = model.leaving ? 0.3 : 1.0
                    ForEach(model.slices) { s in
                        let on = model.highlighted == s.id
                        slice(s, on: on, cover: on ? nil : cover, t: t)
                            .faded(fade)
                            // Grown, it lies over its neighbours' edges; and one that glows does so over them.
                            .zIndex(on ? 1 : (s.agent.needsYou || s.agent.unread ? 0.5 : 0))
                    }
                    ForEach(model.bands) { b in
                        band(b).faded(fade).zIndex(2)
                    }
                    hub.faded(fade).zIndex(3)
                }
                if model.bubble == nil, let c = model.caption {
                    caption(c)
                        .offset(y: model.captionAbove ? -model.captionReach : model.captionReach)
                        .zIndex(4)
                        .transition(.opacity)
                }
                if let b = model.bubble, let a = model.slices.first(where: { $0.id == model.highlighted })?.agent {
                    // Over the wheel, wherever it is: a wedge that is pointed at used to lie on top of it.
                    SpeechBubble(agent: a, bubble: b, model: model)
                        .offset(x: b.offset.width, y: b.offset.height)
                        .zIndex(5)
                        .transition(.opacity)
                }
            }
            .frame(width: Self.side, height: Self.side)
        }
        // White words on clear glass, as Control Center has, whichever way the Mac is set.
        .environment(\.colorScheme, .dark)
        .animation(.spring(response: 0.22, dampingFraction: 0.72), value: model.highlighted)
        .animation(.easeOut(duration: 0.18), value: model.notice)
    }

    /// The ground the wedge that is pointed at takes up once it has grown and lifted, with the gap
    /// it keeps round itself. Its neighbours end there: glass is see-through, and a neighbour left
    /// whole underneath would show through it.
    static func cover(_ s: RingModel.Slice?) -> Path? {
        guard let s else { return nil }
        let grown = Wedge(start: s.start - s.widen, end: s.end + s.widen, inner: s.inner, outer: s.reach,
                          startGap: s.joinsPrevious ? Wedge.hairline : Wedge.gap, endGap: s.joinsNext ? Wedge.hairline : Wedge.gap)
        let path = grown.path(in: CGRect(x: 0, y: 0, width: side, height: side))
            .offsetBy(dx: CGFloat(cos(s.mid)) * lift, dy: CGFloat(sin(s.mid)) * lift)
        let margin = path.strokedPath(StrokeStyle(lineWidth: 2 * Wedge.gap, lineJoin: .round))
        return Path(path.cgPath.union(margin.cgPath))
    }

    // MARK: Caption

    /// Where the agent being pointed at is and what it is about, in a place that does not move.
    private func caption(_ c: RingModel.Caption) -> some View {
        VStack(spacing: 3) {
            if !c.place.isEmpty {
                Text(c.place)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle)
            }
            if !c.detail.isEmpty {
                Text(c.detail)
                    .font(.system(size: 12.5))
                    .lineLimit(2).multilineTextAlignment(.center).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: max(420, model.outerRadius * 2 - 20))
        .fixedSize(horizontal: true, vertical: true)
        .padding(.horizontal, 18).padding(.vertical, 10)
        // A small pane of the wheel's glass under the words, so that they read on any desktop.
        .background(WheelGlass(outline: { Path(roundedRect: $0, cornerRadius: 16, style: .continuous) },
                               live: model.glass, weight: .card, glowStrength: 0.22))
    }

    // MARK: Notice

    /// The wheel with nothing in it: an empty track where the wedges go, and the reason in the middle.
    private func noticeCard(_ n: RingModel.Notice) -> some View {
        let track: CGFloat = 196
        let tint = n.tint
        return ZStack {
            GlassShape(shape: Ring(radius: track, width: 34), live: model.glass, glowStrength: 0.18)
            Circle().stroke(Color.primary.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [3, 9]))
                .frame(width: track * 2, height: track * 2)
            VStack(spacing: 7) {
                Image(systemName: n.symbol)
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(tint)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(Color.primary.opacity(0.07)))
                    .overlay(Circle().stroke(tint.opacity(0.45), lineWidth: 1))
                    .padding(.bottom, 3)
                Text(n.title)
                    .font(.system(size: 16, weight: .semibold))
                    .multilineTextAlignment(.center)
                Text(n.detail)
                    .font(.system(size: 12))
                    .lineSpacing(2).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Click anywhere to close")
                    .font(.system(size: 10)).foregroundStyle(.tertiary).padding(.top, 5)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 20).padding(.vertical, 18)
            .frame(width: 264)
            .background(WheelGlass(outline: { Path(roundedRect: $0, cornerRadius: 26, style: .continuous) },
                                   live: model.glass, weight: .panel, glowStrength: 0.25))
        }
        .transition(.scale(scale: 0.9).combined(with: .opacity))
    }

    // MARK: Wedges

    private func slice(_ s: RingModel.Slice, on: Bool, cover: Path?, t: Double) -> some View {
        let a = s.agent, urgent = a.needsYou
        let pulse = 0.5 + 0.5 * sin(t * 4.2)
        let pop: CGFloat = on ? Self.lift : (urgent ? CGFloat(3 * pulse) : 0)
        let moved = CGSize(width: CGFloat(cos(s.mid)) * pop, height: CGFloat(sin(s.mid)) * pop)
        // A quiet agent's wedge rests small and grey; pointing at it brings it back to full size and colour.
        let fresh = on ? 1 : s.fresh
        let start = s.start - (on ? s.widen : 0), end = s.end + (on ? s.widen : 0)
        let outer = on ? s.reach : s.outer
        let unread = a.unread
        let tint = unread ? a.color : a.color(freshness: fresh)
        let startGap = s.joinsPrevious ? Wedge.hairline : Wedge.gap, endGap = s.joinsNext ? Wedge.hairline : Wedge.gap
        // Where the wedge that is pointed at lies over this one, this one ends.
        let away = cover?.offsetBy(dx: -moved.width, dy: -moved.height)
        let shape = Cut(wedge: Wedge(start: start, end: end, inner: s.inner, outer: outer, startGap: startGap, endGap: endGap),
                        away: away)
        // Over the glass: the accent for an agent that needs you, its own color for one that has
        // finished and not been looked at, and otherwise its project's color, so that a project
        // can be found without reading.
        let wash: Color? = urgent ? Palette.accent.opacity(on ? 0.86 : 0.74)
            : unread ? a.color.opacity(on ? 0.40 : 0.30)
            : s.project.map { Palette.projects[$0 % Palette.projects.count].opacity(on ? 0.30 : 0.12 + 0.10 * fresh) }
        // A slim light just inside the rim, in the color of what the agent is doing.
        let lampInset = Double(13 / outer)
        // Where its words go: the widest place in the wedge for a box of their height.
        let scale = on ? 1.08 : 0.86 + 0.14 * CGFloat(fresh)
        let room = labelRoom(s, on: on, start: start, end: end, outer: outer, scale: scale)
        return ZStack {
            // One that needs you glows and pulses, and one that has finished unseen glows.
            GlassShape(shape: shape, live: model.glass, wash: wash, lit: on,
                       edge: urgent ? Palette.accent : (unread ? a.color : nil),
                       glow: urgent ? Palette.accent : (unread ? a.color : nil),
                       glowStrength: urgent ? 0.50 + 0.40 * pulse : (unread ? 0.85 : (on ? 0.30 : 0.16)),
                       spread: urgent || unread ? 15 : 9, drop: urgent || unread ? 0 : (on ? 5 : 2), hidden: away)
            ZStack {
                if !urgent, end - start > 2 * lampInset + 0.02 {
                    Arc(start: start + lampInset, end: end - lampInset, radius: outer - 6.5)
                        .stroke(tint, style: StrokeStyle(lineWidth: unread ? 3.5 : 2.5, lineCap: .round))
                        .shadow(color: tint.opacity(0.8), radius: 3)
                        .opacity(a.status == "working" ? 0.45 + 0.55 * pulse : 0.9)
                }
                if room.width < 46 {
                    // Too thin to write across, so the label runs along it, the right way up on either side.
                    let middle = (s.inner + outer) / 2
                    spoke(s, t: t, length: outer - s.inner - 22, tint: tint, fresh: fresh)
                        .rotationEffect(.radians(cos(s.mid) < 0 ? s.mid + .pi : s.mid))
                        .offset(x: CGFloat(cos(s.mid)) * middle, y: CGFloat(sin(s.mid)) * middle)
                } else {
                    label(s, on: on, t: t, width: room.width / scale, tint: tint, fresh: fresh, brief: room.brief, scale: scale)
                        .offset(x: CGFloat(cos(s.mid)) * room.radius, y: CGFloat(sin(s.mid)) * room.radius)
                }
                if s.pinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9.5, weight: .semibold)).rotationEffect(.degrees(45))
                        .foregroundStyle(urgent ? Color.white.opacity(0.9) : Color.primary.opacity(0.6))
                        .offset(x: CGFloat(cos(s.mid)) * (outer - 21), y: CGFloat(sin(s.mid)) * (outer - 21))
                }
            }
            // Nothing a wedge says is ever drawn outside it, or on the part a neighbour lies over.
            .clipShape(shape)
        }
        .offset(moved)
    }

    /// Where a wedge's label goes and how wide it may be. The label is an upright box, and a
    /// wedge is widest at its rim, so the box is moved out along the wedge until it fits.
    private func labelRoom(_ s: RingModel.Slice, on: Bool, start: Double, end: Double, outer: CGFloat,
                           scale: CGFloat) -> (radius: CGFloat, width: CGFloat, brief: Bool) {
        let a = s.agent
        let rest = s.inner + (outer - s.inner) * 0.54
        let arcWidth = CGFloat(end - start) * rest
        // The picture, the name, and the line under it; a wedge with room also says what its session is about.
        let lines: CGFloat = 30 + 3 + 17 + 3 + 14
        var brief = arcWidth < 90
        var height = (lines + (s.sibling && !brief && !a.title.isEmpty ? 17 : 0)) * scale
        var found = Wedge.room(start: start, end: end, inner: s.inner, outer: outer, height: height, most: 150 * scale, near: rest)
        if !brief, found.width < 90 {
            // Not wide enough for all of that after all.
            brief = true
            height = lines * scale
            found = Wedge.room(start: start, end: end, inner: s.inner, outer: outer, height: height, most: 150 * scale, near: rest)
        }
        // A name too long for one line goes a word to a line, and the box is that much taller.
        let words = CGFloat(s.name.split(separator: " ").count)
        if words > 1, Self.nameWidth(s.name) * scale > found.width {
            height += 15 * (words - 1) * scale
            found = Wedge.room(start: start, end: end, inner: s.inner, outer: outer, height: height, most: 150 * scale, near: rest)
        }
        return (found.radius, found.width, brief)
    }

    /// How wide a name is on one line, as a wedge writes it.
    private static var nameWidths: [String: CGFloat] = [:]
    private static func nameWidth(_ name: String) -> CGFloat {
        if let w = nameWidths[name] { return w }
        let w = ceil((name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 14, weight: .semibold)]).width)
        nameWidths[name] = w
        return w
    }

    private func label(_ s: RingModel.Slice, on: Bool, t: Double, width: CGFloat, tint: Color, fresh: Double,
                       brief: Bool, scale: CGFloat) -> some View {
        let a = s.agent, urgent = a.needsYou, family = s.inFamily
        // A quiet agent says how long it has been quiet (its picture already says done or idle),
        // and a busy one how long it has been at this turn.
        let since = s.ago ?? s.busyFor.map { "working \($0)" }
        let state = since ?? a.statusWord
        // The band over a family already names the space, so each of its wedges says which session it is.
        // A wedge too narrow for all that keeps only the time.
        let detail = brief ? (s.ago ?? s.busyFor ?? "") : (a.tab.isEmpty || (family && a.title.isEmpty) ? state : "\(a.tab) · \(state)")
        return VStack(spacing: 3) {
            icon(a, t: t)
                .font(.system(size: urgent ? 28 : 23, weight: .medium))
                .foregroundStyle(urgent ? Color.white : tint)
                .frame(height: 30)
                .overlay {
                    // Up and to the right of the picture, like a badge.
                    if a.subAgents > 0, width > 76 {
                        helpersPill(a.subAgents, urgent: urgent).fixedSize().offset(x: urgent ? 31 : 28, y: -9)
                    }
                }
            name(s.name).font(.system(size: family ? (urgent ? 13.5 : 12.5) : (urgent ? 15 : 13.5), weight: .semibold))
            if s.sibling, !brief, !a.title.isEmpty {
                // What the session is about, when there is room for all of it.
                ViewThatFits(in: .horizontal) {
                    Text(a.title).font(.system(size: 11, weight: .medium)).fixedSize().opacity(0.88)
                    Color.clear.frame(width: 0, height: 0)
                }
            }
            if !detail.isEmpty {
                // When both don't fit, the tab goes and the state or time stays.
                ViewThatFits(in: .horizontal) {
                    Text(detail).lineLimit(1).fixedSize()
                    Text(brief ? detail : state).lineLimit(1).fixedSize()
                    Text(s.ago ?? s.busyFor ?? "").lineLimit(1)
                }
                .font(.system(size: 11)).opacity(urgent ? 0.9 : 0.68)
            }
        }
        .foregroundStyle(urgent ? Color.white : Color.primary)
        .shadow(color: .black.opacity(WheelGlass.wordShadow), radius: 2, y: 0.5)
        .frame(width: width)
        .opacity(0.66 + 0.34 * fresh)
        .scaleEffect(scale)
    }

    /// An agent's name, whole: on one line, or a word to a line, or as its two letters where
    /// even a word does not fit. Never with part of it left out.
    private func name(_ text: String) -> some View {
        let words = text.split(separator: " ").map(String.init)
        let small = Font.system(size: 11, weight: .semibold)
        return ViewThatFits(in: .horizontal) {
            Text(text).fixedSize()
            if words.count > 1 { VStack(spacing: 0) { ForEach(words, id: \.self) { Text($0).fixedSize() } } }
            Text(text).font(small).fixedSize()
            if words.count > 1 { VStack(spacing: 0) { ForEach(words, id: \.self) { Text($0).fixedSize() } }.font(small) }
            if words.count > 1, words[0].count > 2 { Text(words[0]).font(small).fixedSize() }
            Text(AgentNames.monogram(text)).fixedSize()
        }
    }

    /// The label of a wedge too thin to write across: its picture, name and time in one line.
    private func spoke(_ s: RingModel.Slice, t: Double, length: CGFloat, tint: Color, fresh: Double) -> some View {
        let a = s.agent
        return HStack(spacing: 4) {
            icon(a, t: t)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(a.needsYou ? Color.white : tint)
            // The whole name with the time, the name alone, or its two letters: whichever fits.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    Text(s.name).fixedSize()
                    if let since = s.ago ?? s.busyFor { Text(since).font(.system(size: 10.5)).opacity(0.7).fixedSize() }
                }
                Text(s.name).fixedSize()
                Text(s.name).font(.system(size: 10.5, weight: .semibold)).fixedSize()
                Text(AgentNames.monogram(s.name)).fixedSize()
            }
            .font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(a.needsYou ? Color.white : Color.primary)
        .shadow(color: .black.opacity(WheelGlass.wordShadow), radius: 2, y: 0.5)
        .frame(width: max(40, length))
        .opacity(0.66 + 0.34 * fresh)
    }

    /// How many sub-agents the agent has busy right now.
    private func helpersPill(_ count: Int, urgent: Bool) -> some View {
        HStack(spacing: 2) {
            Image(systemName: "arrow.triangle.branch").font(.system(size: 8, weight: .bold))
            Text("\(count)").font(.system(size: 10.5, weight: .semibold))
        }
        .foregroundStyle(urgent ? Color.white : Color.primary.opacity(0.85))
        .padding(.horizontal, 5).padding(.vertical, 1.5)
        .background(Capsule().fill(urgent ? Color.white.opacity(0.24) : Color.primary.opacity(0.12)))
        .overlay(Capsule().stroke(urgent ? Color.white.opacity(0.35) : Color.primary.opacity(0.16), lineWidth: 0.5))
    }

    /// The space's name on a strip of glass just outside its sessions.
    private func band(_ b: RingModel.Band) -> some View {
        // When one of its sessions is pointed at, the band moves out with it rather than being covered.
        let lifted = model.slices.first { $0.id == model.highlighted && b.members.contains($0.id) }
        let radius = lifted.map { $0.reach + 16 + RingModel.Band.lift } ?? b.radius
        let trim = Double(13 / radius)   // room for the strip's round ends
        return ZStack {
            GlassShape(shape: ArcStrip(start: b.start + trim, end: b.end - trim, radius: radius, width: 18),
                       live: model.glass, weight: .card, glowStrength: 0.14, spread: 6, drop: 2)
            ArcText(text: b.name, mid: (b.start + b.end) / 2, radius: radius,
                    room: CGFloat(b.end - b.start - 2 * trim) * radius)
                .foregroundStyle(Color.primary.opacity(0.85))
        }
    }

    /// A little moving picture of what the agent is doing.
    @ViewBuilder
    private func icon(_ a: AgentInfo, t: Double) -> some View {
        switch a.status {
        case "working":
            Image(systemName: "gearshape.fill")
                .rotationEffect(.degrees((t * 150).truncatingRemainder(dividingBy: 360)))
        case "blocked":
            Image(systemName: "hand.raised.fill")
                .rotationEffect(.degrees(12 * sin(t * 6)), anchor: .bottom)
                .scaleEffect(1 + 0.08 * sin(t * 6))
        case "error":
            Image(systemName: "exclamationmark.triangle.fill")
                .opacity(0.6 + 0.4 * abs(sin(t * 5)))
        case "done":
            Image(systemName: "checkmark.circle.fill")
        case "idle":
            Image(systemName: "moon.zzz.fill")
                .offset(y: CGFloat(2 * sin(t * 1.6)))
        default:
            Image(systemName: "terminal.fill")
        }
    }

    // MARK: Hub

    private var hub: some View {
        let waiting = model.slices.filter { $0.agent.needsYou }.count
        let pointed = model.slices.first { $0.id == model.highlighted }
        let focus = pointed?.agent
        let accent = Palette.accent
        return VStack(spacing: 1) {
            if model.slices.isEmpty {
                // Only seen for a moment: before herdr-core has answered for the first time.
                Text(model.looking ? "Looking for" : "No agents").font(.system(size: 13, weight: .semibold))
                Text(model.looking ? "agents…" : "running").font(.system(size: 11)).opacity(0.7)
            } else if let focus, let pointed {
                // The agent being pointed at: its name, and what it is doing. In the middle with
                // nobody waiting, that is the agent a click goes back to.
                if model.onHub, model.centreIsBack {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.uturn.backward").font(.system(size: 8.5, weight: .semibold))
                        Text("back to").font(.system(size: 9.5, weight: .medium))
                    }
                    .opacity(0.7)
                }
                name(pointed.name).font(.system(size: 13, weight: .semibold)).frame(width: RingModel.hubRadius * 2 - 14)
                Text(pointed.folded > 0 ? "idle" : (pointed.ago ?? pointed.busyFor.map { "working \($0)" } ?? focus.statusWord))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(focus.needsYou ? accent : focus.color)
                // What a click does is said the first few times, and whenever it would do nothing.
                if !model.canJump {
                    Text("no Herdr app").font(.system(size: 9.5)).opacity(0.6)
                } else if model.hints {
                    Text(pointed.folded > 0 ? "click to show" : (model.onHub ? "click opens, right-click closes" : "click to open"))
                        .font(.system(size: 9)).opacity(0.5).multilineTextAlignment(.center).frame(width: RingModel.hubRadius * 2 - 16)
                }
            } else if waiting > 0 {
                Text("\(waiting)").font(.system(size: 26, weight: .semibold)).foregroundStyle(accent)
                Text(waiting == 1 ? "needs you" : "need you").font(.system(size: 10.5)).opacity(0.75)
            } else {
                Text("\(model.slices.reduce(0) { $0 + max($1.folded, 1) })").font(.system(size: 26, weight: .semibold))
                Text("agents").font(.system(size: 10.5)).opacity(0.75)
            }
        }
        .foregroundStyle(.primary)
        .shadow(color: .black.opacity(WheelGlass.wordShadow), radius: 2, y: 0.5)
        .frame(width: RingModel.hubRadius * 2, height: RingModel.hubRadius * 2)
        // With the pointer on it, the hub is a button for the agent it names.
        .background(WheelGlass(outline: { Path(ellipseIn: $0) }, live: model.glass, weight: .panel, lit: model.onHub,
                               edge: model.onHub ? Palette.accent : nil, glow: model.onHub ? Palette.accent : nil,
                               glowStrength: model.onHub ? 0.60 : 0.22, drop: model.onHub ? 0 : 4))
    }
}

private extension View {
    /// Faded, but only when it is: glass under a view that is less than fully opaque stops
    /// blurring, so the wheel is given no opacity of its own until it steps back.
    @ViewBuilder func faded(_ amount: Double) -> some View {
        if amount < 1 { opacity(amount) } else { self }
    }
}

/// The glass the wheel is made of. On the screen it is the system's own clear glass, as Control
/// Center's is: what is behind the window shows through it, a little blurred and bent at the
/// edges, under a dim that keeps white words readable. In a picture or a test there is nothing
/// behind to show, and it is a see-through fill instead.
struct WheelGlass: View {
    enum Weight {
        /// A wedge: lets the most through.
        case pane
        /// Something to read from, such as the bubble: more dim, so that words stay clear.
        case panel
        /// A small piece to read from. The system lets more through a small piece of glass than
        /// a large one, so this takes more dim again.
        case card
    }

    /// The pane's outline, given its frame. It may reach outside the frame by up to `bleed`,
    /// as a bubble's arrow does.
    let outline: (CGRect) -> Path
    var live = false
    var weight = Weight.panel
    /// A color laid over the glass: a project's, or the accent of an agent that needs you.
    var wash: Color? = nil
    /// Brighter, with a stronger rim: what the pointer is on.
    var lit = false
    /// A rim in a color, for a pane that has something to say.
    var edge: Color? = nil
    /// The shadow round the pane is a glow in this color.
    var glow: Color? = nil
    var glowStrength = 0.24
    /// How soft the shadow is, and how far below the pane it falls.
    var spread: CGFloat = 12
    var drop: CGFloat = 5
    /// Ground, in the pane's own frame, that something else lies over: no shadow falls there.
    var hidden: Path? = nil
    /// How far outside its frame the pane is still drawn: its arrow, and its shadow.
    static let bleed: CGFloat = 40

    var body: some View {
        GeometryReader { g in
            let b = Self.bleed
            let path = outline(CGRect(origin: .zero, size: g.size))
            let wide = CGSize(width: g.size.width + 2 * b, height: g.size.height + 2 * b)
            let moved = path.offsetBy(dx: b, dy: b)
            // Everything is placed from the pane's top-left corner; what reaches outside it starts `bleed` before.
            ZStack(alignment: .topLeading) {
                // A shadow round the outside only: under glass it would show through as a stain.
                moved.fill((glow ?? Color.black).opacity(glowStrength))
                    .frame(width: wide.width, height: wide.height)
                    .blur(radius: spread).offset(y: drop)
                    .mask(Self.outside(moved, and: hidden?.offsetBy(dx: b, dy: b), in: wide).fill(style: FillStyle(eoFill: true)))
                    .offset(x: -b, y: -b)
                if live {
                    backdrop(moved, wide).offset(x: -b, y: -b)
                } else {
                    path.fill(Self.standIn)
                }
                path.fill(dim)
                if let wash { path.fill(wash) }
                // Light catches the top edge of glass and leaves the bottom one.
                path.stroke(rim, lineWidth: 1)
                if let edge { path.stroke(edge.opacity(0.85), lineWidth: 1.5) }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
        }
    }

    /// What shows the desktop through. Liquid Glass where the system has it, and before that a
    /// view that blurs what is behind the window.
    @ViewBuilder private func backdrop(_ path: Path, _ size: CGSize) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            Color.clear.frame(width: size.width, height: size.height).glassEffect(.clear, in: Outline(path: path))
        } else {
            BlurBehind(path: path, size: size).frame(width: size.width, height: size.height)
        }
        #else
        BlurBehind(path: path, size: size).frame(width: size.width, height: size.height)
        #endif
    }

    /// Clear glass is as bright as what is behind it, so over a white window white words on it
    /// would be lost. A dim over the glass keeps the two apart. These are the numbers to change
    /// for glass that is clearer or more solid.
    private var dim: Color {
        switch weight {
        // The pane the pointer is on is clearer than the rest, and no brighter: over a white
        // window a brighter one would lose its words.
        case .pane: return Color.black.opacity(lit ? 0.12 : 0.30)
        case .panel: return Color.black.opacity(lit ? 0.26 : 0.40)
        case .card: return Color.black.opacity(0.50)
        }
    }

    /// Light catches the top edge of glass and leaves the bottom one.
    private var rim: LinearGradient {
        LinearGradient(colors: [Color.white.opacity(lit ? 0.70 : 0.38), Color.white.opacity(lit ? 0.26 : 0.10)],
                       startPoint: .top, endPoint: .bottom)
    }

    /// The glass where nothing can be blurred.
    static let standIn = Color(white: 0.14).opacity(0.62)
    /// A soft shadow under words written straight on a pane, for the times a bright window is behind it.
    static let wordShadow = 0.45

    /// Everything but the pane, and but the ground something else lies over.
    private static func outside(_ path: Path, and hidden: Path?, in size: CGSize) -> Path {
        var p = Path(CGRect(origin: .zero, size: size))
        p.addPath(hidden.map { Path(path.cgPath.union($0.cgPath)) } ?? path)
        return p
    }

    private struct Outline: Shape {
        let path: Path
        func path(in rect: CGRect) -> Path { path }
    }

    /// What is behind the window, blurred, in the shape of the pane.
    private struct BlurBehind: NSViewRepresentable {
        let path: Path
        let size: CGSize

        final class Coordinator {
            var path: Path?
            var size = CGSize.zero
        }

        func makeCoordinator() -> Coordinator { Coordinator() }

        func makeNSView(context: Context) -> NSVisualEffectView {
            let v = NSVisualEffectView()
            v.material = .hudWindow
            v.blendingMode = .behindWindow
            // The wheel's window is never the active one, and the glass must not go flat for that.
            v.state = .active
            v.appearance = NSAppearance(named: .vibrantDark)
            return v
        }

        func updateNSView(_ v: NSVisualEffectView, context: Context) {
            let c = context.coordinator
            guard c.path != path || c.size != size else { return }
            c.path = path
            c.size = size
            let shape = path.cgPath
            v.maskImage = NSImage(size: size, flipped: true) { _ in
                guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
                ctx.addPath(shape)
                ctx.setFillColor(.black)
                ctx.fillPath()
                return true
            }
        }
    }
}

/// A pane of the wheel's glass in a shape that is drawn on the whole wheel, as a wedge is. The
/// glass is only as large as the shape, and it follows the shape while that grows or moves.
struct GlassShape<S: Shape>: View, Animatable {
    var shape: S
    var live = false
    var weight = WheelGlass.Weight.pane
    var wash: Color? = nil
    var lit = false
    var edge: Color? = nil
    var glow: Color? = nil
    var glowStrength = 0.24
    var spread: CGFloat = 12
    var drop: CGFloat = 5
    /// Ground on the wheel that something else lies over.
    var hidden: Path? = nil

    var animatableData: S.AnimatableData {
        get { shape.animatableData }
        set { shape.animatableData = newValue }
    }

    var body: some View {
        GeometryReader { g in
            let path = shape.path(in: CGRect(origin: .zero, size: g.size))
            if !path.isEmpty {
                let box = path.boundingRect.integral
                WheelGlass(outline: { _ in path.offsetBy(dx: -box.minX, dy: -box.minY) }, live: live, weight: weight, wash: wash,
                           lit: lit, edge: edge, glow: glow, glowStrength: glowStrength, spread: spread, drop: drop,
                           hidden: hidden?.offsetBy(dx: -box.minX, dy: -box.minY))
                    .frame(width: box.width, height: box.height)
                    .position(x: box.midX, y: box.midY)
            }
        }
    }
}

/// A wedge with the ground something else lies over taken out of it.
struct Cut: Shape {
    var wedge: Wedge
    var away: Path?

    var animatableData: Wedge.AnimatableData {
        get { wedge.animatableData }
        set { wedge.animatableData = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let whole = wedge.path(in: rect)
        guard let away, away.boundingRect.intersects(whole.boundingRect) else { return whole }
        return Path(whole.cgPath.subtracting(away.cgPath))
    }
}

extension Wedge {
    /// The widest upright box of a height that fits inside a wedge, and how far from the middle
    /// of the wheel its own middle is. Places near `near` are tried first, and the first one
    /// with room for the widest box wanted is taken.
    static func room(start: Double, end: Double, inner: CGFloat, outer: CGFloat, height: CGFloat, most: CGFloat,
                     near: CGFloat) -> (radius: CGFloat, width: CGFloat) {
        let mid = (start + end) / 2, half = (end - start) / 2
        let ux = CGFloat(cos(mid)), uy = CGFloat(sin(mid))
        // Clear of the gap on each side, of the light inside the rim, and of the inner edge.
        func inside(_ x: CGFloat, _ y: CGFloat) -> Bool {
            let r = hypot(x, y)
            guard r >= inner + 5, r <= outer - 12 else { return false }
            var d = atan2(Double(y), Double(x)) - mid
            while d > .pi { d -= 2 * .pi }
            while d < -.pi { d += 2 * .pi }
            return abs(d) <= half - Double((gap + 5) / r)
        }
        func fits(_ rho: CGFloat, _ w: CGFloat) -> Bool {
            let cx = ux * rho, cy = uy * rho
            for dx in [-w / 2, 0, w / 2] {
                for dy in [-height / 2, 0, height / 2] where !(dx == 0 && dy == 0) {
                    if !inside(cx + dx, cy + dy) { return false }
                }
            }
            return true
        }
        func widest(at rho: CGFloat) -> CGFloat {
            guard fits(rho, 8) else { return 0 }
            if fits(rho, most) { return most }
            var low: CGFloat = 8, high = most
            for _ in 0..<7 {
                let w = (low + high) / 2
                if fits(rho, w) { low = w } else { high = w }
            }
            return low
        }
        var places: [CGFloat] = [near]
        for step in 0...14 { places.append(inner + (outer - inner) * CGFloat(step) / 14) }
        places.sort { (a: CGFloat, b: CGFloat) -> Bool in abs(a - near) < abs(b - near) }
        var best: (radius: CGFloat, width: CGFloat) = (near, 0)
        for rho in places {
            let w = widest(at: rho)
            if w >= most { return (rho, most) }
            if w > best.width + 1 { best = (rho, w) }
        }
        return best
    }
}

/// A strip along part of a circle with round ends, as an outline that glass can take.
struct ArcStrip: Shape {
    var start: Double
    var end: Double
    var radius: CGFloat
    var width: CGFloat

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<Double, Double>> {
        get { AnimatablePair(radius, AnimatablePair(start, end)) }
        set { radius = newValue.first; start = newValue.second.first; end = newValue.second.second }
    }

    func path(in rect: CGRect) -> Path {
        Arc(start: start, end: end, radius: radius).path(in: rect)
            .strokedPath(StrokeStyle(lineWidth: width, lineCap: .round))
    }
}

/// A whole ring, as an outline that glass can take.
struct Ring: Shape {
    var radius: CGFloat
    var width: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(ellipseIn: CGRect(x: rect.midX - radius, y: rect.midY - radius, width: radius * 2, height: radius * 2))
            .strokedPath(StrokeStyle(lineWidth: width))
    }
}

/// A panel of the wheel's glass with the agent's question in it, and an arrow towards the agent's wedge.
struct SpeechBubble: View {
    let agent: AgentInfo
    let bubble: RingModel.Bubble

    /// A small arrow on the side of the panel that faces the wedge, like a popover's. It points
    /// straight out of that side, from the spot nearest the wedge that is clear of the corners.
    private struct Arrow: Shape {
        let toward: CGSize
        var corner: CGFloat
        /// How far it reaches past the panel's edge, and half its width there.
        static let reach: CGFloat = 12
        static let half: CGFloat = 11

        func path(in rect: CGRect) -> Path {
            let c = CGPoint(x: rect.midX, y: rect.midY)
            let tx = toward.width, ty = toward.height
            guard abs(tx) > 0.001 || abs(ty) > 0.001 else { return Path() }
            // How far from the centre the line towards the wedge leaves the panel, by each pair of sides.
            let across = abs(tx) > 0.001 ? rect.width / 2 / abs(tx) : CGFloat.infinity
            let along = abs(ty) > 0.001 ? rect.height / 2 / abs(ty) : CGFloat.infinity
            let clear = corner + Self.half + 2
            let foot: CGPoint, out: CGSize
            if along <= across {
                // Through the top or the bottom.
                foot = CGPoint(x: min(max(c.x + tx * along, rect.minX + clear), rect.maxX - clear), y: ty < 0 ? rect.minY : rect.maxY)
                out = CGSize(width: 0, height: ty < 0 ? -1 : 1)
            } else {
                foot = CGPoint(x: tx < 0 ? rect.minX : rect.maxX, y: min(max(c.y + ty * across, rect.minY + clear), rect.maxY - clear))
                out = CGSize(width: tx < 0 ? -1 : 1, height: 0)
            }
            // It starts a little inside the panel, so that the two join without a gap.
            let side = CGSize(width: -out.height * Self.half, height: out.width * Self.half)
            let one = CGPoint(x: foot.x + side.width - out.width * 2, y: foot.y + side.height - out.height * 2)
            let other = CGPoint(x: foot.x - side.width - out.width * 2, y: foot.y - side.height - out.height * 2)
            let tip = CGPoint(x: foot.x + out.width * Self.reach, y: foot.y + out.height * Self.reach)
            var p = Path()
            p.move(to: one)
            p.addArc(tangent1End: tip, tangent2End: other, radius: 3)
            p.addLine(to: other)
            p.closeSubpath()
            return p
        }
    }

    @ObservedObject var model: RingModel

    /// The panel and its arrow as one outline, so that glass has no seam where they meet.
    static func outline(_ rect: CGRect, toward: CGSize) -> Path {
        let corner: CGFloat = 22
        let box = Path(roundedRect: rect, cornerRadius: corner, style: .continuous)
        let arrow = Arrow(toward: toward, corner: corner).path(in: rect)
        return arrow.isEmpty ? box : Path(box.cgPath.union(arrow.cgPath))
    }

    var body: some View {
        let speech = agent.speech(full: bubble.expanded)
        let ink = Color.primary
        let quiet = Color.secondary
        let accent = Palette.accent
        let approval = agent.needsYou ? agent.permission : nil
        let slice = model.slices.first { $0.id == agent.id }
        let ago = slice?.ago ?? (agent.needsYou ? nil : slice?.busyFor)
        let heading = approval != nil
            ? "Needs approval" + (approval!.tool.isEmpty ? "" : " · \(approval!.tool)")
            : agent.needsYou
                ? (agent.kind.isEmpty ? "Waiting for you" : "Asks: \(agent.kind)")
                : agent.statusWord.capitalized
        return ZStack(alignment: .topLeading) {
            WheelGlass(outline: { Self.outline($0, toward: bubble.toward) }, live: model.glass)
                .frame(width: bubble.size.width, height: bubble.size.height)

            HStack(spacing: 6) {
                if approval != nil {
                    Image(systemName: "exclamationmark.shield.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(accent)
                } else {
                    Circle().fill(agent.needsYou ? accent : agent.color).frame(width: 7, height: 7)
                }
                (Text(agent.space).fontWeight(.semibold).foregroundColor(ink)
                 + Text("  ·  \(heading)").foregroundColor(agent.needsYou ? accent : quiet)
                 + Text(ago.map { "  ·  \($0)" } ?? "").foregroundColor(quiet))
                    .font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .frame(width: bubble.size.width - 2 * RingModel.pad, height: RingModel.headerHeight, alignment: .leading)
            .offset(x: RingModel.pad, y: RingModel.pad)

            Text(speech.text.isEmpty ? agent.title : speech.text)
                .font(approval != nil ? .system(size: 13, design: .monospaced) : .system(size: 14))
                .foregroundStyle(ink)
                .lineSpacing(2)
                .frame(width: bubble.size.width - 2 * RingModel.pad, height: bubble.textHeight, alignment: .topLeading)
                .offset(x: RingModel.pad, y: RingModel.pad + RingModel.headerHeight + 6)

            if bubble.optionCount > 0 {
                ForEach(0..<bubble.optionCount, id: \.self) { i in
                    let r = RingModel.optionRect(i, in: bubble)
                    let own = i >= speech.options.count
                    answerButton(i, own ? "Type your own answer…" : speech.options[i], own: own,
                                 deny: !own && speech.options[i].lowercased().hasPrefix("no"),
                                 hot: model.canAnswer && model.hoveredOption == i, state: model.buttonState(i))
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX, y: r.minY)
                        // Faint until the question has been checked to be the one the agent is asking now.
                        .opacity(model.confirmed ? 1 : 0.45)
                }
                if let i = model.hoveredOption, let hint = agent.hints[i + 1], !hint.isEmpty {
                    let r = RingModel.optionRect(i, in: bubble)
                    hintCard(hint)
                        .offset(x: bubble.hintOnLeft ? -(300 + 14) : bubble.size.width + 14, y: r.minY - 6)
                        .transition(.opacity)
                }
                Text(model.answerNote
                     ?? (!model.confirmed ? "Checking that this is still what it asks…"
                     : (!bubble.expanded && agent.isLongQuestion) ? "Move onto the bubble to read the whole question"
                     : approval != nil ? "\(agent.prompt.isEmpty ? "Do you want to proceed?" : agent.prompt)  Click an answer to send it"
                     : "Point at an answer and click to send it"))
                    .font(.system(size: 10.5))
                    .lineLimit(1).minimumScaleFactor(0.85)
                    .foregroundStyle(quiet)
                    .frame(width: bubble.size.width - 2 * RingModel.pad, height: RingModel.hintHeight, alignment: .center)
                    .offset(x: RingModel.pad, y: bubble.size.height - RingModel.pad - RingModel.hintHeight + 6)
            }
        }
        .frame(width: bubble.size.width, height: bubble.size.height, alignment: .topLeading)
        .animation(.spring(response: 0.18, dampingFraction: 0.7), value: model.hoveredOption)
        .animation(.easeOut(duration: 0.15), value: model.sentOption)
        .animation(.easeOut(duration: 0.15), value: model.delivery)
    }

    /// The explanation for the choice under the pointer, on its own small panel beside the bubble.
    private func hintCard(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12.5))
            .foregroundStyle(.primary)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14).padding(.vertical, 11)
            .frame(width: 300, alignment: .leading)
            .background(WheelGlass(outline: { Path(roundedRect: $0, cornerRadius: 14, style: .continuous) }, live: model.glass,
                                   weight: .card))
            .frame(width: 300, height: RingModel.optionHeight, alignment: .topLeading)
    }

    /// An answer as a row in a list, with its number on a key cap. The row under the pointer is
    /// filled, the way the selected result is in Spotlight.
    private func answerButton(_ i: Int, _ text: String, own: Bool, deny: Bool = false, hot: Bool,
                              state: RingModel.ButtonState) -> some View {
        // The picked row says what became of the answer. On its way is the blue of an agent at
        // work, and only an answer that herdr-core has pressed is the green of done.
        let tint: Color?
        switch state {
        case .resting: tint = nil
        case .sending: tint = Color(red: 0.26, green: 0.55, blue: 0.98)
        case .sent: tint = Color(red: 0.20, green: 0.68, blue: 0.40)
        case .failed: tint = Color(red: 0.86, green: 0.27, blue: 0.25)
        }
        // Refusing looks different from agreeing, so a "No" is never picked by mistake.
        let face: Color = tint?.opacity(0.92)
            ?? (hot ? (deny ? Color.primary.opacity(0.26) : Palette.accent.opacity(0.94)) : Color.primary.opacity(0.07))
        // White on a filled row; a "No" keeps the panel's own text color on its grey.
        let lit = tint != nil || (hot && !deny)
        let row = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(lit ? Color.white.opacity(0.24) : Color.primary.opacity(0.10))
                Group {
                    switch state {
                    case .sent: Image(systemName: "checkmark")
                    case .sending: Image(systemName: "paperplane.fill")
                    case .failed: Image(systemName: "exclamationmark")
                    case .resting:
                        if own { Image(systemName: "pencil") } else { Text("\(i + 1)") }
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(lit ? Color.white : Color.primary.opacity(0.7))
            }
            .frame(width: 24, height: 24)
            Text(text)
                .font(.system(size: 14, weight: .medium))
                .italic(own)
                .foregroundStyle(lit ? Color.white : Color.primary.opacity(own ? 0.55 : 1))
                .lineLimit(1).minimumScaleFactor(0.78)
            Spacer(minLength: 0)
            if hot && tint == nil {
                Image(systemName: "arrow.right").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(lit ? Color.white.opacity(0.9) : Color.primary.opacity(0.6)).padding(.trailing, 4)
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(row.fill(face))
        .overlay(row.stroke(lit ? Color.white.opacity(0.28) : Color.primary.opacity(0.08), lineWidth: 1))
        .scaleEffect(hot ? 1.012 : 1)
    }
}
