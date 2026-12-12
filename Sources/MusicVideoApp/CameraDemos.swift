// Small animated explanations ("show me") for each camera control. They are drawn with SwiftUI (no pictures, no video files), do not need a project, and
// are the same everywhere the control appears. With "Reduce motion" on they show one still moment instead of moving.
import SwiftUI
import MVCore

enum CameraDemoKind: Hashable {
    case how_far, how_slow, how_smooth(CameraEase), closer, tilt, look, how3D, keepStill, repeatMode(CameraRepeat), dolly, timeline, hold

    var title: String {
        switch self {
        case .how_far: "How far"; case .how_slow: "How slow"; case .how_smooth: "How smooth"; case .closer: "How close"; case .tilt: "Tilt the picture"
        case .look: "Look up, down and sideways"; case .how3D: "How 3D"; case .keepStill: "Keep this still"; case .repeatMode(let r): r.title; case .dolly: "Vertigo zoom"; case .timeline: "Stops on the timeline"; case .hold: "Stay here"
        }
    }
    var words: String {
        switch self {
        case .how_far: "How far the camera travels and how close it gets. A little is gentle; a lot is a big, slow journey (the picture is enlarged more, so it can look softer)."
        case .how_slow: "How long one round takes. Slower is calmer and uses less of the picture's detail each second."
        case .how_smooth(let e): e == .flow ? "Steady: the camera keeps the same speed all the way." : e == .smooth ? "Gentle start and stop: the camera eases in and out, like a hand on a tripod." : "Very soft: the camera barely moves at the ends and glides through the middle."
        case .closer: "The yellow frame is what the camera sees. A smaller frame means closer."
        case .tilt: "The camera turns a little to one side, like tilting your head. A small tilt gives a gentle, dreamy feel."
        case .look: "The camera turns to look around the scene. With 3D, nearer things slide more than farther things."
        case .how3D: "More 3D pulls the picture apart in depth: near things slide further than far things when the camera moves."
        case .keepStill: "The depth you choose stays put while nearer things slide one way and farther things the other."
        case .repeatMode(let r): r.explanation
        case .timeline: "Each numbered stop is a moment you choose. Press “Add a stop here” to put one where the playhead is, drag it left or right to choose exactly when it happens, then change how close the camera is at that stop. Between stops the camera glides."
        case .hold: "The camera stays perfectly still at this stop for the number of seconds you choose, and then moves on to the next stop."
        case .dolly: "The camera moves in while the lens widens, so the middle stays the same size and the background stretches."
        }
    }
}

/// The "?" button that opens one animated explanation.
struct CameraDemoButton: View {
    let kind: CameraDemoKind
    @State private var open = false
    var body: some View {
        Button { open.toggle() } label: { Image(systemName: "questionmark.circle").imageScale(.medium) }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .help("Show me: a little moving picture that explains “\(kind.title)”.")
            .popover(isPresented: $open, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(kind.title).font(.headline)
                    CameraDemoView(kind: kind).frame(width: 300, height: 150).clipShape(RoundedRectangle(cornerRadius: 8))
                    Text(kind.words).font(.callout).fixedSize(horizontal: false, vertical: true).frame(width: 300, alignment: .leading)
                }.padding(14)
            }
    }
}

/// The moving picture itself.
struct CameraDemoView: View {
    let kind: CameraDemoKind
    var body: some View {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { Canvas { ctx, size in draw(kind, ctx, size, 0.6) } }
        else {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
                Canvas { ctx, size in draw(kind, ctx, size, tl.date.timeIntervalSinceReferenceDate) }
            }
        }
    }
}

/// 0…1…0, once every `period` seconds.
private func pingpong(_ t: Double, _ period: Double = 4) -> Double { let p = (t / period).truncatingRemainder(dividingBy: 1); return smoothstep(p < 0.5 ? p * 2 : 2 - p * 2) }

/// A little cartoon landscape: sky, a far hill, a middle hill and a near tree. Each layer shifts by `shift × its nearness`.
private func cartoon(_ ctx: inout GraphicsContext, _ rect: CGRect, shift: Double, scale: Double = 1, layers: Bool = true) {
    func place(_ near: Double) -> CGFloat { CGFloat(shift * near) }
    ctx.fill(Path(rect), with: .linearGradient(Gradient(colors: [Color(red: 0.55, green: 0.75, blue: 0.95), Color(red: 0.95, green: 0.9, blue: 0.8)]), startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
    let w = rect.width, h = rect.height
    ctx.fill(Path(ellipseIn: CGRect(x: rect.minX + w * 0.7 + place(-0.2), y: rect.minY + h * 0.12, width: w * 0.1, height: w * 0.1)), with: .color(.yellow))
    var far = Path(); far.move(to: CGPoint(x: rect.minX - 20, y: rect.maxY)); far.addQuadCurve(to: CGPoint(x: rect.maxX + 20, y: rect.maxY), control: CGPoint(x: rect.midX + place(-0.5), y: rect.minY + h * 0.35))
    ctx.fill(far, with: .color(Color(red: 0.45, green: 0.6, blue: 0.7)))
    var mid = Path(); mid.move(to: CGPoint(x: rect.minX - 20, y: rect.maxY)); mid.addQuadCurve(to: CGPoint(x: rect.maxX + 20, y: rect.maxY), control: CGPoint(x: rect.minX + w * 0.3 + place(0), y: rect.minY + h * 0.45))
    ctx.fill(mid, with: .color(Color(red: 0.35, green: 0.55, blue: 0.35)))
    let tx = rect.minX + w * 0.72 + place(1)
    ctx.fill(Path(CGRect(x: tx - w * 0.015, y: rect.minY + h * 0.62, width: w * 0.03, height: h * 0.3)), with: .color(Color(red: 0.4, green: 0.28, blue: 0.15)))
    ctx.fill(Path(ellipseIn: CGRect(x: tx - w * 0.07, y: rect.minY + h * 0.38, width: w * 0.14, height: h * 0.34)), with: .color(Color(red: 0.2, green: 0.45, blue: 0.2)))
}

private func draw(_ kind: CameraDemoKind, _ ctx: GraphicsContext, _ size: CGSize, _ t: Double) {
    var c = ctx
    c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.12)))
    let big = CGRect(x: 8, y: 8, width: size.width * 0.52, height: size.height - 16)
    let yellow = Color.yellow
    func framePath(_ r: CGRect, _ z: Double, _ cx: Double, _ cy: Double, _ roll: Double = 0) -> Path {
        let fw = r.width / z, fh = r.height / z
        let x = r.minX + (r.width - fw) * cx, y = r.minY + (r.height - fh) * cy
        var p = Path(CGRect(x: x, y: y, width: fw, height: fh))
        if roll != 0 { p = p.applying(CGAffineTransform(translationX: -(x + fw / 2), y: -(y + fh / 2)).concatenating(CGAffineTransform(rotationAngle: roll)).concatenating(CGAffineTransform(translationX: x + fw / 2, y: y + fh / 2))) }
        return p
    }
    func result(_ r: CGRect, _ z: Double, _ cx: Double, _ cy: Double, _ roll: Double = 0) {
        let fw = big.width / z, fh = big.height / z
        let fx = big.minX + (big.width - fw) * cx, fy = big.minY + (big.height - fh) * cy
        var s = c
        s.clip(to: Path(r))
        s.translateBy(x: r.midX, y: r.midY); s.rotate(by: .radians(-roll)); let k = r.width / fw; s.scaleBy(x: k, y: k)
        s.translateBy(x: -(fx + fw / 2), y: -(fy + fh / 2))
        cartoon(&s, big, shift: 0)
    }
    let right = CGRect(x: size.width * 0.58, y: 8, width: size.width * 0.38, height: (size.width * 0.38) * big.height / big.width)
    switch kind {
    case .closer, .how_far:
        let z = 1.15 + 0.9 * pingpong(t), cx = 0.5 + 0.4 * (pingpong(t) - 0.5)
        var l = c; cartoon(&l, big, shift: 0)
        c.stroke(framePath(big, z, cx, 0.5), with: .color(yellow), lineWidth: 3)
        result(right, z, cx, 0.5)
        if case .how_far = kind { c.draw(Text("a little … a lot").font(.caption).foregroundColor(.white), at: CGPoint(x: right.midX, y: right.maxY + 14)) }
    case .tilt:
        let roll = 0.12 * sin(t * 1.6)
        var l = c; cartoon(&l, big, shift: 0)
        c.stroke(framePath(big, 1.4, 0.5, 0.5, roll), with: .color(yellow), lineWidth: 3)
        result(right, 1.4, 0.5, 0.5, roll)
    case .look, .how3D, .keepStill:
        var amp = 18.0
        if case .how3D = kind { amp = 4 + 24 * pingpong(t, 6) }
        let wide = CGRect(x: 8, y: 8, width: size.width - 16, height: size.height - 34)
        var s = c; s.clip(to: Path(wide)); cartoon(&s, wide, shift: sin(t * 1.8) * amp)
        let note: String
        switch kind { case .keepStill: note = "The middle hill stays put; near and far slide the other ways"; case .how3D: note = "More 3D: near and far slide further apart"; default: note = "Near things slide more than far things" }
        c.draw(Text(note).font(.caption.bold()).foregroundColor(.white), at: CGPoint(x: wide.midX, y: wide.maxY + 12))
    case .timeline:
        // 10 s loop: add a stop (0-3), drag it (3-6), then make it closer (6-9)
        let ph = t.truncatingRemainder(dividingBy: 10)
        let mon = CGRect(x: size.width * 0.28, y: 8, width: size.width * 0.44, height: size.height * 0.5)
        var m = c; m.clip(to: Path(mon)); cartoon(&m, mon, shift: 0)
        let zoomNow = ph < 6 ? 1.0 : 1.0 + 0.9 * smoothstep((ph - 6) / 2.2)
        c.stroke(framePath(mon, zoomNow, 0.5, 0.5), with: .color(yellow), lineWidth: 3)
        let bar = CGRect(x: 24, y: size.height - 40, width: size.width - 48, height: 6)
        c.fill(Path(roundedRect: bar, cornerRadius: 3), with: .color(.gray.opacity(0.55)))
        for i in 0...6 { let x = bar.minX + bar.width * Double(i) / 6; var tick = Path(); tick.move(to: CGPoint(x: x, y: bar.maxY + 3)); tick.addLine(to: CGPoint(x: x, y: bar.maxY + 9)); c.stroke(tick, with: .color(.white.opacity(0.6)), lineWidth: 1) }
        func stop(_ x: Double, _ n: Int, _ op: Double) {
            let r = CGRect(x: x - 11, y: bar.midY - 11, width: 22, height: 22)
            c.fill(Path(ellipseIn: r), with: .color(yellow.opacity(op))); c.draw(Text("\(n)").font(.caption.bold()).foregroundColor(.black.opacity(op)), at: CGPoint(x: x, y: bar.midY))
        }
        stop(bar.minX, 1, 1)
        let x2 = bar.minX + bar.width * (ph < 3 ? 0.4 : 0.4 + 0.3 * smoothstep((ph - 3) / 2.5))
        if ph > 1.2 { stop(x2, 2, min(1, (ph - 1.2) / 0.5)) }
        let note = ph < 3 ? "1. Add a stop" : ph < 6 ? "2. Drag it to the right moment" : "3. Make the camera closer there"
        c.draw(Text(note).font(.caption.bold()).foregroundColor(.white), at: CGPoint(x: size.width / 2, y: mon.maxY + 16))
        if ph > 3 && ph < 6 { c.draw(Text(Image(systemName: "hand.point.up.left.fill")).foregroundColor(.white), at: CGPoint(x: x2 + 8, y: bar.midY + 18)) }
    case .hold:
        let bar = CGRect(x: 24, y: size.height / 2, width: size.width - 48, height: 8)
        c.fill(Path(roundedRect: bar, cornerRadius: 4), with: .color(.gray.opacity(0.55)))
        let ph = (t / 8).truncatingRemainder(dividingBy: 1)
        let holdEnd = 0.4, moveEnd = 0.8
        let pos = ph < holdEnd ? 0.1 : (ph < moveEnd ? 0.1 + 0.8 * smoothstep((ph - holdEnd) / (moveEnd - holdEnd)) : 0.9)
        c.fill(Path(roundedRect: CGRect(x: bar.minX + bar.width * 0.1, y: bar.minY - 5, width: bar.width * 0.3, height: 18), cornerRadius: 4), with: .color(.orange.opacity(0.5)))
        c.draw(Text("stays still").font(.caption).foregroundColor(.white), at: CGPoint(x: bar.minX + bar.width * 0.25, y: bar.minY - 20))
        c.fill(Path(ellipseIn: CGRect(x: bar.minX + bar.width * pos - 11, y: bar.midY - 11, width: 22, height: 22)), with: .color(yellow))
    case .dolly:
        let wide = CGRect(x: 8, y: 8, width: size.width - 16, height: size.height - 34)
        let z = 1 + 0.3 * pingpong(t, 5)
        var bg = c; bg.clip(to: Path(wide))
        bg.translateBy(x: wide.midX, y: wide.midY); bg.scaleBy(x: 1 / z, y: 1 / z); bg.translateBy(x: -wide.midX, y: -wide.midY)
        bg.scaleBy(x: 1.3, y: 1.3); bg.translateBy(x: -wide.width * 0.1, y: -wide.height * 0.1)
        cartoon(&bg, wide, shift: 0)
        c.draw(Text("The middle keeps its size; the background stretches").font(.caption.bold()).foregroundColor(.white), at: CGPoint(x: wide.midX, y: wide.maxY + 12))
        c.stroke(Path(ellipseIn: CGRect(x: wide.midX - 18 * z, y: wide.midY - 18 * z, width: 36 * z * 0 + 36, height: 36)), with: .color(.yellow), lineWidth: 3)
    case .how_slow:
        let a = CGRect(x: 20, y: 30, width: size.width - 40, height: 6), b = CGRect(x: 20, y: 80, width: size.width - 40, height: 6)
        c.fill(Path(roundedRect: a, cornerRadius: 3), with: .color(.gray.opacity(0.5))); c.fill(Path(roundedRect: b, cornerRadius: 3), with: .color(.gray.opacity(0.5)))
        let fast = (t / 2).truncatingRemainder(dividingBy: 1), slow = (t / 6).truncatingRemainder(dividingBy: 1)
        c.fill(Path(ellipseIn: CGRect(x: a.minX + a.width * fast - 9, y: a.midY - 9, width: 18, height: 18)), with: .color(yellow))
        c.fill(Path(ellipseIn: CGRect(x: b.minX + b.width * slow - 9, y: b.midY - 9, width: 18, height: 18)), with: .color(yellow))
        c.draw(Text("quicker").font(.caption).foregroundColor(.white), at: CGPoint(x: a.minX + 30, y: a.minY - 12)); c.draw(Text("slower").font(.caption).foregroundColor(.white), at: CGPoint(x: b.minX + 26, y: b.minY - 12))
    case .how_smooth(let e):
        let box = CGRect(x: 30, y: 16, width: size.width - 60, height: size.height - 40)
        func ease(_ x: Double, _ k: CameraEase) -> Double { switch k { case .flow: x; case .smooth: x * x * (3 - 2 * x); case .soft: x * x * x * (x * (x * 6 - 15) + 10) } }
        var path = Path()
        for i in 0...60 { let x = Double(i) / 60; let p = CGPoint(x: box.minX + box.width * x, y: box.maxY - box.height * ease(x, e)); i == 0 ? path.move(to: p) : path.addLine(to: p) }
        c.stroke(path, with: .color(.white.opacity(0.8)), lineWidth: 2)
        let x = (t / 3).truncatingRemainder(dividingBy: 1)
        c.fill(Path(ellipseIn: CGRect(x: box.minX + box.width * x - 8, y: box.maxY - box.height * ease(x, e) - 8, width: 16, height: 16)), with: .color(yellow))
        c.draw(Text("time →").font(.caption).foregroundColor(.white), at: CGPoint(x: box.midX, y: size.height - 10))
    case .repeatMode(let mode):
        let box = CGRect(x: 40, y: 20, width: size.width - 80, height: size.height - 60)
        let ph = (t / 5).truncatingRemainder(dividingBy: 1)
        switch mode {
        case .roundTrip:
            var l = Path(); l.move(to: CGPoint(x: box.minX, y: box.midY)); l.addLine(to: CGPoint(x: box.maxX, y: box.midY)); c.stroke(l, with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
            let x = pingpong(t, 5); c.fill(Path(ellipseIn: CGRect(x: box.minX + box.width * x - 10, y: box.midY - 10, width: 20, height: 20)), with: .color(yellow))
            c.draw(Text("goes there and comes back").font(.caption).foregroundColor(.white), at: CGPoint(x: box.midX, y: box.maxY + 24))
        case .oneWayBlend:
            var l = Path(); l.move(to: CGPoint(x: box.minX, y: box.midY)); l.addLine(to: CGPoint(x: box.maxX, y: box.midY)); c.stroke(l, with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
            let move = min(1, ph / 0.8), fade = smoothstep((ph - 0.8) / 0.2)
            c.fill(Path(ellipseIn: CGRect(x: box.minX + box.width * move - 10, y: box.midY - 10, width: 20, height: 20)), with: .color(yellow.opacity(1 - fade)))
            c.fill(Path(ellipseIn: CGRect(x: box.minX - 10, y: box.midY - 10, width: 20, height: 20)), with: .color(yellow.opacity(fade)))
            c.draw(Text("one steady move, then a soft dissolve to the start").font(.caption).foregroundColor(.white), at: CGPoint(x: box.midX, y: box.maxY + 24))
        case .endless:
            c.stroke(Path(ellipseIn: CGRect(x: box.midX - 50, y: box.midY - 30, width: 100, height: 60)), with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
            let a = ph * 2 * .pi
            c.fill(Path(ellipseIn: CGRect(x: box.midX + 50 * cos(a) - 10, y: box.midY + 30 * sin(a) - 10, width: 20, height: 20)), with: .color(yellow))
            c.draw(Text("a smooth loop that never stops").font(.caption).foregroundColor(.white), at: CGPoint(x: box.midX, y: box.maxY + 24))
        }
    }
}
