import SwiftUI
import EdgeCapture
import EdgeMetrics

extension Color {
    static let ink = Color(red: 0.032, green: 0.047, blue: 0.072)
    static let panel = Color(red: 0.073, green: 0.094, blue: 0.136)
    static let signal = Color(red: 0.33, green: 0.89, blue: 0.76)
    static let sky = Color(red: 0.41, green: 0.74, blue: 1)
    static let gold = Color(red: 1, green: 0.73, blue: 0.34)
    static let sub = Color(red: 0.67, green: 0.73, blue: 0.81)
    static let hairline = Color.white.opacity(0.10)
}

func numeric(_ v: Double, digits: Int = 1) -> String {
    String(format: "%.*f", locale: Locale(identifier: "de_DE"), digits, v)
}

func percentage(_ v: Double) -> String { numeric(v * 100, digits: 2) + " %" }

extension View {
    func plate(inset: CGFloat = 18) -> some View {
        padding(inset).background(Color.panel, in: RoundedRectangle(cornerRadius: 19))
            .overlay(RoundedRectangle(cornerRadius: 19).stroke(Color.hairline))
    }
    func eyebrow() -> some View {
        font(.system(size: 10, weight: .bold)).tracking(1.45).foregroundStyle(Color.sub)
    }
}

struct ActionButton: ButtonStyle {
    var featured = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 15).frame(height: 36)
            .foregroundStyle(featured ? Color.ink : .white)
            .background(featured ? Color.signal : Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
            .opacity(enabled ? (configuration.isPressed ? 0.65 : 1) : 0.4)
            .contentShape(Rectangle())
    }
}

struct Segments<Value: Hashable>: View {
    let values: [Value]
    @Binding var selected: Value
    let label: (Value) -> String
    var body: some View {
        HStack(spacing: 2) {
            ForEach(values, id: \.self) { item in
                Button {
                    selected = item
                } label: {
                    Text(label(item)).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        .padding(.horizontal, 10).frame(height: 26)
                        .foregroundStyle(item == selected ? Color.white : .sub)
                        .background(item == selected ? Color.white.opacity(0.14) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item == selected ? [.isSelected] : [])
            }
        }.padding(3).background(Color.black.opacity(0.26), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct Dial: View {
    let points: [StickPoint]
    let zoom: Int
    let zone: Double
    let accent: Color
    let guide: Guide?

    var body: some View {
        Canvas { context, size in
            let mid = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(mid.x, mid.y) * 0.83
            let scale = Double(zoom)
            func point(_ angle: Double, _ r: Double) -> CGPoint {
                CGPoint(x: mid.x + cos(angle) * radius * r, y: mid.y + sin(angle) * radius * r)
            }
            func disk(_ m: CGPoint, _ r: Double) -> Path {
                Path(ellipseIn: CGRect(x: m.x - r, y: m.y - r, width: r * 2, height: r * 2))
            }
            func line(_ p: CGPoint, _ q: CGPoint, _ c: Color, _ w: Double = 1) {
                var path = Path()
                path.move(to: p)
                path.addLine(to: q)
                context.stroke(path, with: .color(c), lineWidth: w)
            }
            func caption(_ s: String, _ at: CGPoint, _ color: Color) {
                let text = Text(s).font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundColor(color)
                context.draw(text, at: at)
            }
            context.fill(disk(mid, radius), with: .radialGradient(
                Gradient(colors: [accent.opacity(0.09), Color.ink.opacity(0.75)]),
                center: mid, startRadius: 0, endRadius: radius))
            for i in 1...4 {
                let r = Double(i) / 4
                context.stroke(disk(mid, radius * r), with: .color(.white.opacity(i == 4 ? 0.28 : 0.095)), lineWidth: 1)
            }
            for i in 0..<72 {
                let angle = Double(i) * .pi / 36
                let strong = i.isMultiple(of: 9)
                line(point(angle, 1.02), point(angle, strong ? 1.09 : 1.045),
                     accent.opacity(strong ? 0.86 : 0.31), strong ? 1.6 : 1)
                if i < 36 && strong { line(point(angle, 1), point(angle + .pi, 1), .white.opacity(i % 18 == 0 ? 0.21 : 0.075)) }
            }
            if scale >= 10 {
                // One grid step corresponds to one USB axis increment.
                let unit = scale / 127.5
                for i in 1...Int(1 / unit) {
                    let r = Double(i) * unit, edge = sqrt(1 - r * r)
                    for sign in [-1.0, 1.0] {
                        let shift = r * sign * radius, extent = edge * radius
                        line(CGPoint(x: mid.x + shift, y: mid.y - extent), CGPoint(x: mid.x + shift, y: mid.y + extent), .white.opacity(0.048))
                        line(CGPoint(x: mid.x - extent, y: mid.y + shift), CGPoint(x: mid.x + extent, y: mid.y + shift), .white.opacity(0.048))
                    }
                }
            }
            let dead = zone * scale / 100
            if dead > 0 {
                context.fill(disk(mid, min(1, dead) * radius), with: .color(.gold.opacity(0.105)))
                if dead <= 1 { context.stroke(disk(mid, dead * radius), with: .color(.gold), lineWidth: 1.7) }
            }
            if let guide, !guide.sectors.isEmpty {
                for (i, visits) in guide.sectors.enumerated() {
                    let center = Double(i) * 22.5
                    for n in 0..<2 {
                        var arc = Path()
                        arc.addArc(center: mid, radius: radius * (1.1 + Double(n) * 0.047),
                                   startAngle: .degrees(center - 9.5), endAngle: .degrees(center + 9.5), clockwise: false)
                        context.stroke(arc, with: .color(visits > n ? accent : .white.opacity(0.19)), lineWidth: 3)
                    }
                }
            } else if let d = guide?.direction {
                let color: Color = guide?.action == .letGo ? .signal : .gold
                line(point(d.angle, 0.16), point(d.angle, 0.79), color.opacity(0.65), 2)
                for side in [-1.0, 1.0] {
                    line(point(d.angle, 0.73), point(d.angle + side * 0.12, 0.62), color, 2)
                }
                context.stroke(disk(point(d.angle, 0.90), 11), with: .color(color), lineWidth: 2)
                context.fill(disk(point(d.angle, 0.90), 7), with: .color(color.opacity(0.34)))
            } else {
                for i in [2, 4] {
                    let r = Double(i) / 4
                    let v = 100 * r / scale
                    let pos = point(-.pi / 4, r)
                    let rect = CGRect(x: pos.x-17, y: pos.y-7, width: 34, height: 14)
                    context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(.panel.opacity(0.94)))
                    caption(numeric(v, digits: v == floor(v) ? 0 : 1) + "%", pos, .sub)
                }
            }
            if let current = points.last {
                func position(_ p: StickPoint) -> CGPoint {
                    let factor = radius * scale / max(1, scale * p.radius)
                    return CGPoint(x: mid.x + factor * p.x, y: mid.y + factor * p.y)
                }
                for (i,p) in points.enumerated() where p.radius * scale <= 1 {
                    let intensity = Double(i + 1) / Double(points.count)
                    context.fill(disk(position(p), 1.2 + intensity * 1.7), with: .color(accent.opacity(intensity * 0.45)))
                }
                let here = position(current)
                context.fill(disk(here, 12), with: .color(accent.opacity(0.19)))
                context.fill(disk(here, 6), with: .color(current.radius * scale > 1 ? .ink : accent))
                context.stroke(disk(here, 6), with: .color(.white), lineWidth: 1.5)
            }
        }
        .accessibilityHidden(true)
    }
}

struct PeakChart: View {
    let values: [Double]
    let accent: Color
    let ceiling: Double
    var threshold: Double? = nil
    var ages: [Double]? = nil

    var body: some View {
        Canvas { ctx, size in
            let top = max(0.001, ceiling)
            func y(_ v: Double) -> Double { size.height - 2 - min(1, v / top) * (size.height - 5) }
            for i in 0...4 {
                let x = size.width * Double(i) / 4
                var grid = Path()
                grid.move(to: CGPoint(x:x,y:0))
                grid.addLine(to: CGPoint(x:x,y:size.height))
                ctx.stroke(grid, with: .color(.white.opacity(0.075)))
            }
            if !values.isEmpty {
                let step = size.width / Double(max(1, (ages == nil ? values.count : PeakTrace.capacity) - 1))
                func x(_ i: Int) -> Double {
                    size.width - step * (ages?[i] ?? Double(values.count - 1 - i))
                }
                var path = Path()
                var fill = Path()
                for i in values.indices {
                    let point = CGPoint(x:x(i),y:y(values[i]))
                    if i == 0 || (ages.map { $0[i-1] - $0[i] > 1 } ?? false) {
                        if i > 0 {
                            fill.addLine(to: CGPoint(x:x(i-1),y:size.height))
                            fill.closeSubpath()
                        }
                        path.move(to: point)
                        fill.move(to: CGPoint(x:x(i),y:size.height))
                        ctx.fill(Path(ellipseIn:CGRect(x:x(i)-1.2,y:point.y-1.2,width:2.4,height:2.4)),with:.color(accent))
                    } else { path.addLine(to: point) }
                    fill.addLine(to: point)
                }
                fill.addLine(to: CGPoint(x:size.width, y:size.height))
                fill.closeSubpath()
                ctx.fill(fill, with: .linearGradient(Gradient(colors:[accent.opacity(0.32), accent.opacity(0.025)]),
                                                   startPoint: .zero, endPoint: CGPoint(x:0,y:size.height)))
                ctx.stroke(path, with: .color(accent), style: StrokeStyle(lineWidth:1.55,lineJoin:.round))
                ctx.fill(Path(ellipseIn:CGRect(x:size.width-4, y:y(values.last ?? 0)-2,width:4,height:4)), with:.color(accent))
            }
            if let threshold, threshold > 0 && threshold <= top {
                var bar = Path()
                bar.move(to: CGPoint(x:0, y:y(threshold)))
                bar.addLine(to: CGPoint(x:size.width, y:y(threshold)))
                ctx.stroke(bar, with: .color(.gold.opacity(0.9)), style: StrokeStyle(lineWidth:1,dash:[4,4]))
            }
        }.accessibilityHidden(true)
    }
}

struct StickCard: View {
    @ObservedObject var model: LabModel
    let left: Bool
    var accent: Color { left ? .signal : .sky }
    var values: [StickPoint] { model.trail.suffix(model.showTrail ? 47 : 1).map { left ? $0.left : $0.right } }
    var current: StickPoint? { left ? model.point?.left : model.point?.right }
    var guide: Guide? { model.recording ? model.session?.guide(left: left) : nil }
    var zone: Double { left ? model.zone : model.rightZone }
    var outside: Bool { (current?.radius ?? 0) * 100 > zone && zone > 0 }
    var label: String {
        if let guide {
            if let hint = guide.hint { return hint }
            switch guide.action {
            case .done: return "Fertig"
            case .letGo: return "Jetzt loslassen"
            case .wait: return "Ruhen lassen …"
            case .returnToCenter: return "Zur Mitte"
            case .aim: return guide.direction?.name ?? "Am Rand drehen"
            }
        }
        guard current != nil else { return "Kein Signal" }
        if zone == 0 { return "Ring aus" }
        return outside ? "Außerhalb" : "In der Deadzone"
    }

    var body: some View {
        let marker: Color = guide == nil ? (outside ? .gold : accent) : (guide?.action == .done ? accent : .gold)
        VStack(spacing: 9) {
            HStack(spacing: 9) {
                Text(left ? "L" : "R").font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(accent).frame(width: 26, height: 26)
                    .background(accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 8))
                Text(left ? "Linker Stick" : "Rechter Stick").font(.system(size: 17, weight: .semibold))
                Spacer(minLength: 2)
                if let guide { Text("\(guide.count)/\(guide.total)").monospacedDigit().foregroundStyle(Color.sub) }
                HStack(spacing: 6) {
                    Circle().fill(marker).frame(width: 6, height: 6)
                    Text(label).font(.system(size: guide == nil ? 12 : 14, weight: .semibold))
                }
                .foregroundStyle(marker).lineLimit(1).minimumScaleFactor(0.76)
                .padding(.horizontal, 10).frame(height: 25).background(marker.opacity(0.105), in: Capsule())
            }
            HStack(spacing: 14) {
                Dial(points: values, zoom: model.zoom, zone: zone, accent: accent, guide: guide)
                    .frame(minWidth: 180, maxWidth: .infinity, minHeight: 180, maxHeight: .infinity)
                VStack(alignment: .leading, spacing: 15) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("RADIUS").eyebrow()
                        Text(current.map { percentage($0.radius) } ?? "—")
                            .font(.system(size: 30, weight: .semibold, design: .rounded))
                            .monospacedDigit().foregroundStyle(accent).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    axis("X", current?.x)
                    axis("Y", current?.y)
                    HStack(spacing: 5) {
                        let clipped = (current?.radius ?? 0) * Double(model.zoom) > 1
                        Image(systemName: clipped ? "arrow.up.right.circle" : "scope")
                        Text(clipped ? "Außerhalb der Skala" :
                                zone * Double(model.zoom) > 100 ? "Ring größer als Skala" : "Rand bei \(100 / model.zoom) %")
                    }.font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.82).foregroundStyle(Color.sub)
                }.frame(width: model.focus == .both ? 135 : 194, alignment: .leading)
            }
            let peaks = model.trace.bins.map { left ? $0.left : $0.right }
            let peak = peaks.max() ?? 0
            let ceiling = model.trace.ceiling(focus: model.focus, leftZone: model.zone, rightZone: model.rightZone)
            VStack(spacing: 4) {
                HStack {
                    Text("Radius · letzte 3 s   /   Skala bis \(Int(ceiling * 100)) %")
                    Spacer()
                    Text("Spitze  " + (peaks.isEmpty ? "—" : percentage(peak))).monospacedDigit()
                }.font(.system(size: 11, weight: .medium)).foregroundStyle(Color.sub)
                PeakChart(values: peaks, accent: accent, ceiling: ceiling,
                          threshold: zone/100, ages: model.trace.ages).frame(height: 35)
            }.padding(.horizontal, 10).padding(.vertical, 7).background(Color.ink.opacity(0.65), in: RoundedRectangle(cornerRadius: 9))
            HStack(spacing: 8) {
                Circle().strokeBorder(Color.gold, lineWidth: 2).frame(width: 12, height: 12)
                Text("Deadzone").font(.system(size: 12, weight: .medium))
                Slider(value: Binding(get: { zone }, set: { model.setZone($0, left: left) }), in: 0...20, step: 0.5)
                    .tint(.gold).accessibilityLabel("Deadzone \(left ? "links" : "rechts") in Prozent")
                adjust(-0.5)
                Text(numeric(zone) + " %").foregroundStyle(Color.gold).fontWeight(.semibold)
                    .monospacedDigit().frame(width: 52)
                adjust(0.5)
            }.disabled(model.recording)
        }.plate(inset: 16)
    }

    private func adjust(_ step: Double) -> some View {
        Button { model.setZone(zone + step, left: left) } label: {
            Image(systemName: step < 0 ? "minus" : "plus").font(.system(size: 10, weight: .bold))
                .frame(width: 22,height: 22).background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
        }.buttonStyle(.plain)
        .disabled(step < 0 ? zone <= 0 : zone >= 20)
        .accessibilityLabel("Deadzone \(left ? "links" : "rechts") \(step < 0 ? "senken" : "erhöhen")")
    }

    private func axis(_ title: String, _ v: Double?) -> some View {
        VStack(spacing: 5) {
            HStack {
                Text(title).eyebrow()
                Spacer()
                Text(v.map(percentage) ?? "—").font(.system(size: 14, weight: .medium, design: .monospaced))
            }
            GeometryReader { g in
                let d = min(1, max(-1, (v ?? 0) * Double(model.zoom))) * g.size.width / 2
                Capsule().fill(.white.opacity(0.1))
                Capsule().fill(accent).frame(width: abs(d)).offset(x: g.size.width / 2 + min(0,d))
                Rectangle().fill(.white.opacity(0.7)).frame(width: 1, height: 9).offset(x:g.size.width/2, y:-2)
            }.frame(height: 5)
        }
    }
}
