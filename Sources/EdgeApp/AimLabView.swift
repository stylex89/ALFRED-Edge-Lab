import SwiftUI
import EdgeMetrics

/// Feed every USB sample into the model, while limiting plot redraw requests.
@MainActor
final class AimDriver: ObservableObject {
    private(set) var session: AimSession?
    private(set) var previewElapsed: Double?
    private(set) var message: String?
    private var previewStart: Double?
    private var lastDraw = -Double.infinity
    static let previewStep = 1.35

    var running: Bool { previewElapsed != nil || session?.complete == false }
    var previewIndex: Int { min(AimTask.targets.count - 1, Int((previewElapsed ?? 0) / Self.previewStep)) }

    func begin(_ setup: AimSetup, demo: Bool) {
        reset()
        if demo {
            previewElapsed = 0
        } else if setup.valid {
            session = AimSession(setup: setup)
        } else {
            message = "Bitte die Empfindlichkeit, Kurve und rechten Stickgrenzen prüfen."
        }
    }

    func reset(_ reason: String? = nil) {
        objectWillChange.send()
        session = nil
        previewStart = nil
        previewElapsed = nil
        message = reason
        lastDraw = -.infinity
    }

    func feed(_ input: StickPoint, demo: Bool) -> AimRecommendation? {
        guard running else { return nil }
        guard demo == (previewElapsed != nil) else {
            reset("Quelle gewechselt. Bitte neu starten.")
            return nil
        }
        if demo {
            if previewStart == nil { previewStart = input.time }
            guard let start = previewStart, input.time.isFinite, input.time >= start else {
                reset("Zeitfehler in der Vorschau.")
                return nil
            }
            previewElapsed = input.time - start
            if input.time - start >= Self.previewStep * Double(AimTask.targets.count) {
                reset("Vorschau beendet. Für einen gewerteten Test den Edge per USB verbinden.")
            }
        } else {
            session?.feed(input)
            if let error = session?.error { reset(error); return nil }
            if let session, let result = session.comparison {
                objectWillChange.send()
                guard let speed = result.fastest else { return nil }
                return AimRecommendation(mode: session.setup.mode, factor: speed.factor, description: result.message,
                                         simulated: false, baseline: session.setup.baseline)
            }
        }
        if input.time - lastDraw >= 1.0 / 60 {
            lastDraw = input.time
            objectWillChange.send()
        }
        return nil
    }
}

struct AimLabView: View {
    @ObservedObject var model: LabModel
    @ObservedObject var settings: GameSettings
    @StateObject private var test = AimDriver()
    @Environment(\.scenePhase) private var scene

    private var setup: AimSetup {
        AimSetup(horizontal: settings.horizontal, vertical: settings.vertical, aimFactor: settings.aimFactor,
                 rightMin: settings.rightMin, rightMax: settings.rightMax, mode: settings.aimMode, curve: settings.curve)
    }
    private var ready: Bool {
        !model.frozen && !model.recording && !model.showingReport
            && (model.demo || (model.connected && model.point != nil && setup.valid))
    }
    private var instruction: String {
        if let message = test.message { return message }
        if model.frozen { return "Livebild pausiert. In der Stickansicht fortsetzen." }
        if model.demo { return "Simulation · Zielvorschau ohne Wertung. Für einen eigenen Test USB wählen." }
        if !model.connected { return "DualSense Edge über ein USB-Datenkabel verbinden." }
        if !setup.valid { return "Alle drei Tempi müssen in den Einstellbereich passen. Bitte die CoD-Werte prüfen." }
        if test.session?.complete == true { return "Sechs Aufgaben je Tempo · lokaler Vergleich mit dem rechten Stick." }
        return "Rechten Stick zum Zielen bewegen. Den weißen Punkt 180 ms im Kreis halten, dann loslassen."
    }
    private var launchLabel: String {
        if test.running { return "Abbrechen" }
        if model.demo { return "Vorschau starten" }
        return test.session?.complete == true ? "Wiederholen" : "Vergleich starten"
    }

    var body: some View {
        VStack(spacing: 13) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Zieltest  ·  \(setup.mode)").font(.system(size: 21, weight: .semibold))
                    Text(instruction).font(.system(size: 13))
                        .foregroundStyle(model.demo || test.message != nil ? Color.gold : Color.sub)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Button(action: toggle) {
                    Label(launchLabel, systemImage: test.running ? "stop.fill" : "play.fill")
                }
                .buttonStyle(ActionButton(featured: !test.running))
                .disabled(!test.running && !ready)
            }
            if let result = test.session?.comparison, !model.demo {
                resultView(result)
            } else {
                HStack(spacing: 14) {
                    field
                    Group {
                        if test.running { currentTask }
                        else { comparisonPlan }
                    }
                    .frame(width: 247, alignment: .leading)
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                    .plate(inset: 16)
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "lock.shield")
                Text("Lokales Modell · keine Verbindung zum Spiel")
                Spacer(minLength: 6)
                Text("\(setup.curve)  ·  Stick rechts \(numeric(setup.rightMin))–\(numeric(setup.rightMax)) %  ·  H/V \(numeric(setup.horizontal,digits:2)) / \(numeric(setup.vertical,digits:2))")
                    .lineLimit(1).minimumScaleFactor(0.8)
            }.font(.system(size: 12)).foregroundStyle(Color.sub)
        }
        .onReceive(model.frameStream) { frame in
            guard test.running else { return }
            if !model.demo && !model.connected { interrupted(); return }
            if let candidate = test.feed(frame.right, demo: model.demo), !model.demo, !settings.demo {
                settings.aimRecommendation = candidate
            }
        }
        .onReceive(model.$state) { state in
            if test.running && !model.demo {
                if case .connected = state { return }
                interrupted()
            }
        }
        .onChange(of: model.source) { _,_ in test.reset() }
        .onChange(of: model.frozen) { _, frozen in if frozen && test.running { interrupted() } }
        .onChange(of: model.recording) { _, value in if value && test.running { interrupted() } }
        .onChange(of: setup) { _,_ in test.reset() }
        .onChange(of: model.profile) { _,_ in test.reset() }
        .onChange(of: scene) { _, phase in if phase != .active && test.running { interrupted() } }
        .onDisappear { test.reset() }
    }

    private func interrupted() {
        test.reset("Test unterbrochen. Bitte neu starten.")
    }

    private func toggle() {
        if test.running { test.reset(); return }
        guard ready else { return }
        if !model.demo { settings.aimRecommendation = nil }
        test.begin(setup, demo: model.demo)
    }

    private var field: some View {
        let session = test.session
        let active = session?.active == true
        let target = active ? session?.next?.target : (session == nil ? AimTask.targets[test.previewIndex] : nil)
        return VStack(spacing: 9) {
            HStack {
                Label(model.demo ? "VORSCHAU" : "RECHTER STICK", systemImage: "r.joystick").eyebrow()
                Spacer()
                Text(fieldHint).font(.system(size: 12, weight: .semibold)).foregroundStyle(model.demo ? Color.gold : .signal)
            }
            AimField(target: target, reticle: session?.reticle ?? .zero,
                     held: (session?.held ?? 0) / AimSession.hold, preview: session == nil)
                .frame(minHeight: 225, maxHeight: .infinity)
                .accessibilityLabel("Zielfeld")
            HStack {
                Circle().fill(.white).frame(width: 6, height: 6)
                Text("Fadenkreuz")
                Circle().strokeBorder(Color.gold, lineWidth: 2).frame(width: 11, height: 11)
                Text("Ziel")
                Spacer()
                Text(active ? "Noch \(numeric(AimSession.limit - (session?.elapsed ?? 0))) s" : "Halten · 180 ms")
                    .monospacedDigit()
            }.font(.callout).foregroundStyle(Color.sub)
        }.plate(inset: 16)
    }

    private var fieldHint: String {
        if model.demo { return test.running ? "Ziel \(test.previewIndex + 1) von 6" : "Ohne Wertung" }
        guard let session = test.session else { return "Vom Mittelpunkt starten" }
        if !session.active { return "Stick loslassen" }
        return session.held > 0 ? "Ruhig halten" : "Zum Kreis bewegen"
    }

    private var comparisonPlan: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("3 Tempi · 6 Ziele je Tempo").font(.headline)
            Text(setup.hip ? "Horizontal / Vertikal" : "Multiplikator für \(setup.mode)").eyebrow()
            ForEach(AimSpeed.allCases, id: \.self) { speed in
                HStack {
                    Text(speed.label)
                    Spacer()
                    Text(setting(speed)).fontWeight(.semibold).monospacedDigit()
                }
                .foregroundStyle(speed == .base ? Color.signal : Color.white)
            }
            Divider()
            Text("Ablauf").fontWeight(.semibold)
            Text("Jedes Tempo erhält dieselben sechs Ziele. Die Reihenfolge der Tempi wechselt. Erst am Ende siehst du die Zuordnung.")
                .fixedSize(horizontal: false, vertical: true)
            Text("2,4 Sekunden je Ziel. Kein Tastendruck nötig.").foregroundStyle(Color.sub)
                .fixedSize(horizontal: false, vertical: true)
        }.font(.system(size: 13))
    }

    private func setting(_ speed: AimSpeed) -> String {
        if setup.hip {
            return numeric(setup.horizontal * speed.factor, digits: 2) + " / " + numeric(setup.vertical * speed.factor, digits: 2)
        }
        return numeric(setup.aimFactor * speed.factor, digits: 2) + "×"
    }

    private var currentTask: some View {
        let session = test.session
        let completed = session?.attempts.count ?? test.previewIndex
        let total = session?.tasks.count ?? 6
        return VStack(alignment: .leading, spacing: 14) {
            Text(model.demo ? "ZIELVORSCHAU" : "AUFGABE").eyebrow()
            Text("\(min(total, completed + 1)) / \(total)").font(.system(size: 32, weight: .bold, design: .rounded)).monospacedDigit()
            ProgressView(value: Double(completed) / Double(total)).progressViewStyle(.linear)
            Text(session?.next?.kind ?? "Beispielziele").font(.headline)
            if let session {
                Text("\(session.attempts.filter(\.hit).count) Treffer").foregroundStyle(Color.signal)
                if let last = session.attempts.last {
                    Text(last.hit ? "Zuletzt \(numeric(last.seconds,digits:2)) s" : "Letztes Ziel verfehlt").foregroundStyle(Color.sub)
                }
                Text("Nach jeder Aufgabe den Stick loslassen. Die nächste startet in der Mitte.")
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Die Vorschau zeigt nur die Zielpositionen. Das Fadenkreuz bleibt in der Mitte.")
                    .fixedSize(horizontal: false, vertical: true)
                Text("Keine Empfehlung aus Testdaten.").foregroundStyle(Color.gold)
            }
        }.font(.system(size: 13))
    }

    private func resultView(_ result: AimComparison) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(result.fastest.map { "Im Modell vorn · " + $0.label } ?? "Kein eindeutiges Tempo")
                .font(.system(size: 20,weight: .semibold)).foregroundStyle(result.fastest == nil ? Color.gold : .signal)
            Text(result.message).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                ForEach(result.summaries, id: \.speed) { summary in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(summary.speed.label).font(.headline)
                            Spacer()
                            Text(setting(summary.speed)).foregroundStyle(Color.sub)
                        }
                        Text(numeric(summary.median,digits:2) + " s").font(.system(size: 28, weight: .semibold, design: .rounded))
                            .foregroundStyle(result.fastest == summary.speed ? Color.signal : .white)
                        Divider()
                        row("Streuung", numeric(summary.spread,digits:2) + " s")
                        row("Treffer", "\(summary.hits) / 6")
                        row("Überschossen", "\(summary.overshoots) / 6")
                    }.frame(maxWidth: .infinity).plate(inset: 15)
                }
            }
            Text("Zeit als Median inklusive Halt. Fehlversuche zählen mit 2,4 s. Streuung ist der Median der absoluten Abstände von diesem Zeitwert. Ein Versuch mit Überschwingen kann trotzdem treffen.")
                .font(.callout).foregroundStyle(Color.sub).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func row(_ title: String, _ detail: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Color.sub)
            Spacer()
            Text(detail).monospacedDigit()
        }
    }
}

private struct AimField: View {
    let target: AimPosition?
    let reticle: AimPosition
    let held: Double
    let preview: Bool

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / AimSession.width, size.height)
            let mid = CGPoint(x: size.width / 2, y: size.height / 2)
            func point(_ p: AimPosition) -> CGPoint { CGPoint(x: mid.x + p.x * scale, y: mid.y + p.y * scale) }
            func disk(_ center: CGPoint, _ r: Double) -> Path {
                Path(ellipseIn: CGRect(x: center.x-r, y: center.y-r, width: r*2, height: r*2))
            }
            let arena = CGRect(x: mid.x - scale * AimSession.width / 2, y: mid.y - scale / 2,
                               width: scale * AimSession.width, height: scale)
            let rect = Path(roundedRect: arena, cornerRadius: 10)
            context.fill(rect, with: .radialGradient(Gradient(colors: [Color.sky.opacity(0.12), .ink]),
                                                    center: mid, startRadius: 0, endRadius: scale * 0.9))
            context.stroke(rect, with: .color(Color.hairline), lineWidth: 1)
            func line(_ p: CGPoint, _ q: CGPoint, _ color: Color, _ width: Double = 1) {
                var path = Path()
                path.move(to: p)
                path.addLine(to: q)
                context.stroke(path, with: .color(color), lineWidth: width)
            }
            for i in -8...8 {
                let x = Double(i) / 10
                line(point(AimPosition(x,-0.5)), point(AimPosition(x,0.5)), .white.opacity(i == 0 ? 0.14 : 0.05))
            }
            for i in -4...4 {
                let y = Double(i) / 10
                line(point(AimPosition(-0.9,y)), point(AimPosition(0.9,y)), .white.opacity(i == 0 ? 0.14 : 0.05))
            }
            let radius = AimSession.radius * scale
            if preview {
                for p in AimTask.targets where p != target {
                    context.stroke(disk(point(p), radius), with: .color(.white.opacity(0.16)),
                                   style: StrokeStyle(lineWidth: 1.2, dash: [4,3]))
                }
            }
            if let target {
                let center = point(target)
                let accent: Color = held > 0 ? .signal : .gold
                context.fill(disk(center,radius), with:.color(accent.opacity(0.22)))
                context.stroke(disk(center,radius), with:.color(accent), lineWidth: 2)
                context.fill(disk(center,2.4), with:.color(accent))
                if held > 0 {
                    var arc = Path()
                    arc.addArc(center:center, radius:radius + 5, startAngle:.degrees(-90),
                               endAngle:.degrees(-90 + 360 * min(held,1)), clockwise:false)
                    context.stroke(arc, with:.color(accent), lineWidth:3)
                }
            }
            let p = point(reticle)
            for i in [-1.0,1.0] {
                line(CGPoint(x:p.x+4*i, y:p.y), CGPoint(x:p.x+11*i,y:p.y), .white, 1.6)
                line(CGPoint(x:p.x,y:p.y+4*i), CGPoint(x:p.x,y:p.y+11*i), .white, 1.6)
            }
            context.fill(disk(p,2), with:.color(.white))
        }
    }
}
