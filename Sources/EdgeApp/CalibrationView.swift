import SwiftUI
import EdgeCapture
import EdgeMetrics

struct CalibrationView: View {
    @ObservedObject var model: LabModel
    @State private var left = true
    @State private var zoom = 10
    @State private var leftMidpoint = 50.0
    @State private var rightMidpoint = 50.0

    private var accent: Color { left ? .signal : .sky }
    private var curve: CalibrationCurve {
        CalibrationCurve(midpoint: left ? leftMidpoint : rightMidpoint)
    }
    private var mismatch: Bool {
        guard !model.demo, let measured = model.selected?.firmware, let current = model.firmware else { return false }
        return measured != current
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Segments(values: [true, false], selected: $left) { $0 ? "Linker Stick" : "Rechter Stick" }
                    if let run = model.selected {
                        Text(run.kind.rawValue).fontWeight(.medium)
                        Text(run.started, format: .dateTime.day().month().hour().minute().second()).monospacedDigit()
                        if !model.demo { Text(run.profile).lineLimit(1).truncationMode(.middle) }
                    }
                    Spacer(minLength: 0)
                    Label(model.demo ? "Simulation · Beispieldaten" : (model.connected ? "USB · lokale Vorschau" : "USB getrennt"),
                          systemImage: model.demo ? "waveform.path.ecg" : "cable.connector")
                        .foregroundStyle(model.demo ? Color.gold : accent).fixedSize()
                }.font(.callout).foregroundStyle(Color.sub)
                let check = Result { try Calibration(run: model.selected, source: model.source, left: left) }
                HStack(alignment: .top, spacing: 14) {
                    switch check {
                    case .success(let calibration):
                        let input = mismatch ? nil : (left ? model.point?.left : model.point?.right)
                        comparison(calibration, input: input)
                        CalibrationChart(midpoint: left ? $leftMidpoint : $rightMidpoint, accent: accent,
                                         radius: input.flatMap { calibration.normalize($0)?.radius })
                    case .failure(let error):
                        guidance(error)
                        CalibrationChart(midpoint: left ? $leftMidpoint : $rightMidpoint, accent: accent, radius: nil)
                    }
                }
                Label("Nur zur Ansicht auf diesem Mac. Controller, Profile und Messberichte bleiben unverändert.",
                      systemImage: "lock").font(.callout).foregroundStyle(Color.sub)
            }.padding(1)
        }
        .onChange(of: model.selectedID) { _,_ in reset() }
        .onChange(of: model.source) { _,_ in reset() }
    }

    private func reset() {
        leftMidpoint = 50
        rightMidpoint = 50
    }

    private func comparison(_ calibration: Calibration, input: StickPoint?) -> some View {
        let output = input.flatMap { calibration.preview($0, curve: curve) }
        let clipped = max(input?.radius ?? 0, output?.radius ?? 0) * Double(zoom) > 1
        return VStack(spacing: 12) {
            HStack {
                Text("Vorher und nachher").font(.system(size: 17, weight: .semibold))
                Spacer()
                Segments(values: [1, 5, 10, 20], selected: $zoom) { "\($0)×" }
            }
            HStack(spacing: 6) {
                dial("Eingang", point: input, color: .gold)
                Image(systemName: "arrow.right").font(.title3).foregroundStyle(Color.sub)
                dial("Vorschau", point: output, color: accent)
            }
            Group {
                if mismatch { Text("Firmware abweichend. Bitte erneut messen.") }
                else if model.frozen { Text("Anzeige angehalten. Zum Fortsetzen die Liveansicht öffnen.") }
                else if input == nil { Text(model.demo ? "Warte auf Beispieldaten …" : "Für Livewerte den gemessenen Controller anschließen.") }
                else if clipped { Text(zoom > 1 ? "Außerhalb der Skala · Vergrößerung verringern" : "Radius über 100 % · Punkt am Rand dargestellt") }
                else { Text("Gleicher Messpunkt · Kreisrand bei \(100 / zoom) %") }
            }.font(.callout).foregroundStyle(mismatch || clipped ? Color.gold : Color.sub)
            Divider()
            HStack {
                Text("Gemessene Mitte").fontWeight(.medium)
                Spacer()
                Text("X  " + percentage(calibration.x.center))
                Text("Y  " + percentage(calibration.y.center))
            }.monospacedDigit()
            HStack {
                reach("Oben", calibration.y.negative)
                reach("Rechts", calibration.x.positive)
                reach("Unten", calibration.y.positive)
                reach("Links", calibration.x.negative)
            }
            Text("Die Vorschau zieht die Mitte ab und setzt jeden gemessenen Anschlag auf 100 %. Danach wirkt die Kennlinie.")
                .font(.callout).foregroundStyle(Color.sub).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity).plate(inset: 16)
    }

    private func reach(_ name: String, _ amount: Double) -> some View {
        VStack(spacing: 4) {
            Text(name).foregroundStyle(Color.sub)
            Text(percentage(amount)).monospacedDigit()
        }.frame(maxWidth: .infinity).padding(.vertical, 7)
            .background(Color.ink.opacity(0.65), in: RoundedRectangle(cornerRadius: 9))
    }

    private func dial(_ name: String, point: StickPoint?, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(name).font(.headline)
            Dial(points: point.map { [$0] } ?? [], zoom: zoom, zone: 0, accent: color, guide: nil)
                .frame(height: 154)
            Text(point.map { percentage($0.radius) } ?? "—")
                .font(.system(size: 24, weight: .semibold, design: .rounded)).foregroundStyle(color)
            Text(point.map { "X  " + numeric($0.x * 100) + " %   Y  " + numeric($0.y * 100) + " %" } ?? "X  —    Y  —")
                .font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.85).foregroundStyle(Color.sub)
        }.monospacedDigit().frame(maxWidth: .infinity)
    }

    private func guidance(_ error: Error) -> some View {
        let missing = (error as? Calibration.Problem) == .missing || (error as? Calibration.Problem) == .restOnly
        return VStack(alignment: .leading, spacing: 18) {
            Label(missing ? "Kompletttest erforderlich" : "Messung prüfen",
                  systemImage: missing ? "scope" : "exclamationmark.triangle")
                .font(.system(size: 18, weight: .semibold)).foregroundStyle(missing ? accent : Color.gold)
            Text(problemText(error)).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 14) {
                Label("Sticks für die Ruhelage loslassen.", systemImage: "1.circle")
                Label("Langsam bis an jeden Anschlag führen.", systemImage: "2.circle")
                Label("Danach hier Eingang und Vorschau vergleichen.", systemImage: "3.circle")
            }.font(.callout).foregroundStyle(Color.sub)
            Divider()
            if model.frozen {
                Text("Bitte die Liveanzeige fortsetzen.").foregroundStyle(Color.gold)
            } else if model.demo {
                Text("In der Simulation laufen alle Schritte automatisch mit Beispieldaten.").foregroundStyle(Color.sub)
            } else if !model.canStart {
                Text("Für die Messung den Controller per USB verbinden.").foregroundStyle(Color.gold)
            }
            Button("Kompletttest starten", systemImage: "play.fill") { model.start() }
                .buttonStyle(ActionButton(featured: true)).disabled(!model.canStart)
        }.frame(maxWidth: .infinity, minHeight: 382, alignment: .leading).plate()
    }

    private func problemText(_ error: Error) -> String {
        switch error as? Calibration.Problem {
        case .missing: return "Für die Vorschau brauchen wir die Mitte und alle vier Anschläge. Die Kennlinie kannst du schon ausprobieren."
        case .restOnly: return "Der gewählte Ruhetest enthält keine Anschläge. Wähle im Verlauf einen Kompletttest oder starte einen neuen."
        case .invalid(let message): return message
        case .center: return "Die gemessene Mitte liegt mehr als 10 % vom Nullpunkt entfernt. Bitte die Ruhelage erneut messen."
        case let .reach(index, value):
            return "\(Direction(index * 2).name) wurden \(percentage(value)) erreicht. Für die Vorschau sind in jeder Richtung mindestens 96,5 % erforderlich. Bitte bis zum Anschlag führen."
        case .span(let index):
            return "\(Direction(index * 2).name) bleiben ab der gemessenen Mitte weniger als 90 % Weg. Bitte Ausgangslage und Anschlag prüfen."
        default: return "Die Vorschau konnte nicht berechnet werden. Bitte erneut messen."
        }
    }
}

private struct CalibrationChart: View {
    @Binding var midpoint: Double
    let accent: Color
    let radius: Double?
    private var curve: CalibrationCurve { CalibrationCurve(midpoint: midpoint) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Kennlinie").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button("Linear", systemImage: "arrow.counterclockwise") { midpoint = 50 }
                    .buttonStyle(ActionButton()).disabled(midpoint == 50)
            }
            graph.frame(height: 164)
                .background(Color.ink.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel("Kennlinie. Aus 50 Prozent werden \(Int(midpoint)) Prozent.")
            HStack {
                Text("Bei halbem Weg")
                Spacer()
                Text("50 %   →   \(Int(midpoint)) %")
                    .font(.system(size: 21, weight: .semibold, design: .rounded))
                    .monospacedDigit().foregroundStyle(accent)
            }
            VStack(spacing: 4) {
                Slider(value: $midpoint, in: CalibrationCurve.limits, step: 1)
                    .tint(accent).accessibilityLabel("Ausgabe bei halbem Weg in Prozent")
                HStack {
                    Text("Sanfter")
                    Spacer()
                    Text("Linear")
                    Spacer()
                    Text("Direkter")
                }.font(.caption).foregroundStyle(Color.sub)
            }
            if let radius {
                Label("Nach Achsenabgleich   \(percentage(radius))  →  \(percentage(curve.output(radius)))",
                      systemImage: "circle.fill")
                    .font(.callout).monospacedDigit().foregroundStyle(Color.gold)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            Text(explanation + (midpoint == 50 ? "" : " Die gestrichelte Linie zeigt den linearen Verlauf.") + " Richtung und Endpunkte bleiben erhalten.")
                .fixedSize(horizontal: false, vertical: true).font(.callout).foregroundStyle(Color.sub)
        }.frame(maxWidth: .infinity, minHeight: 382, alignment: .top).plate(inset: 16)
    }

    private var explanation: String {
        if midpoint == 50 { return "Der Radius bleibt nach dem Achsenabgleich gleich." }
        if midpoint < 50 { return "Kleine Bewegungen ergeben einen kleineren Ausschlag." }
        return "Kleine Bewegungen ergeben einen größeren Ausschlag."
    }

    private var graph: some View {
        let response = curve
        return Canvas { ctx, size in
            let width = size.width - 66, height = size.height - 44
            func xy(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: 44 + width * x, y: 17 + height * (1 - y))
            }
            func label(_ text: String, _ point: CGPoint) {
                ctx.draw(Text(text).font(.system(size: 10, weight: .medium)).foregroundColor(.sub), at: point)
            }
            func segment(_ a: CGPoint, _ b: CGPoint, _ color: Color, dashed: Bool = false) {
                var path = Path()
                path.move(to: a)
                path.addLine(to: b)
                ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1, dash: dashed ? [4, 4] : []))
            }
            for i in 0...4 {
                let t = Double(i) / 4
                segment(xy(0, t), xy(1, t), .hairline)
                segment(xy(t, 0), xy(t, 1), .hairline)
                if i.isMultiple(of: 2) {
                    label("\(25 * i) %", CGPoint(x: 21, y: xy(0, t).y))
                    label("\(25 * i) %", CGPoint(x: xy(t, 0).x, y: size.height - 13))
                }
            }
            label("Ausgabe", CGPoint(x: 76, y: 14))
            label("Eingang", CGPoint(x: size.width - 77, y: size.height - 13))
            var stroke = Path()
            stroke.move(to: xy(0, 0))
            for i in 1...100 {
                let t = Double(i) / 100
                stroke.addLine(to: xy(t, response.output(t)))
            }
            var fill = stroke
            fill.addLine(to: xy(1, 0))
            fill.closeSubpath()
            ctx.fill(fill, with: .linearGradient(Gradient(colors: [accent.opacity(0.22), accent.opacity(0.02)]),
                                                startPoint: xy(0, 1), endPoint: xy(0, 0)))
            segment(xy(0, 0), xy(1, 1), .white.opacity(0.6), dashed: true)
            ctx.stroke(stroke, with: .color(accent), lineWidth: 2.5)
            let mid = xy(0.5, response.output(0.5))
            segment(xy(0.5, 0), mid, accent.opacity(0.55), dashed: true)
            ctx.fill(Path(ellipseIn: CGRect(x: mid.x - 4, y: mid.y - 4, width: 8, height: 8)), with: .color(accent))
            if let radius, radius <= 1 {
                let p = xy(radius, response.output(radius))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)), with: .color(.gold))
            }
        }
    }
}
