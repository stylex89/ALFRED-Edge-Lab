import SwiftUI
import Combine
import UniformTypeIdentifiers
import EdgeCapture
import EdgeUSB

struct StickSpeedView: View {
    @ObservedObject var model: LabModel
    @State private var test: StickSpeedRun?
    @State private var message: String?

    private var current: StickSpeedRun? { test?.source == model.source ? test : nil }
    private var running: Bool { current?.running == true }
    private var canStart: Bool { model.canStart && !model.showingReport }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                controls
                HStack(spacing: 12) {
                    card(left: true)
                    card(left: false)
                }
                explanation
            }
            .padding(.bottom, 4)
        }
        .onReceive(model.frameStream) { frame in
            guard let test, test.running else { return }
            guard !model.recording, !model.frozen, model.demo || model.connected else {
                stop("Messung unterbrochen. Bitte neu starten.")
                return
            }
            test.receive(frame, source: model.source)
            if let error = test.error { stop(error) }
        }
        .onReceive(model.$state) { state in
            if case .connected = state { return }
            if test?.source == .usb && running { stop("USB unterbrochen. Nach dem Verbinden erneut messen.") }
        }
        .onChange(of: model.source) { _, _ in
            test = nil
            message = nil
        }
        .onReceive(model.$frozen) { frozen in
            if frozen && running { stop("Anzeige pausiert. Bitte fortsetzen und neu starten.") }
        }
        .onDisappear {
            if running { stop("Messung abgebrochen.") }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("Stickgeschwindigkeit").font(.title2.bold())
                Label(model.demo ? "Simulation" : "USB", systemImage: model.demo ? "waveform.path.ecg" : "cable.connector")
                    .font(.callout.bold()).foregroundStyle(model.demo ? Color.gold : Color.signal)
                Spacer()
                if running {
                    Text("\(Int(current?.elapsed ?? 0)) / 90 s").monospacedDigit().foregroundStyle(Color.sub)
                    Button("Abbrechen") { stop("Messung abgebrochen. Die Teilwerte wurden verworfen.") }
                        .buttonStyle(ActionButton())
                } else {
                    if let report = current?.report {
                        Button("JSON sichern", systemImage: "square.and.arrow.down") { save(report) }
                            .buttonStyle(ActionButton())
                    }
                    if model.frozen {
                        Button("Anzeige fortsetzen") { model.freeze() }.buttonStyle(ActionButton(featured: true))
                    } else if !model.demo && !model.connected {
                        Button("Erneut suchen", systemImage: "arrow.clockwise") {
                            message = nil
                            model.select(.usb)
                        }.buttonStyle(ActionButton(featured: true))
                    } else {
                        Button(startLabel, systemImage: "play.fill") {
                            message = nil
                            test = StickSpeedRun(source: model.source, firmware: model.firmware, profile: model.profile,
                                                 minimumTime: ProcessInfo.processInfo.systemUptime)
                        }.buttonStyle(ActionButton(featured: true)).disabled(!canStart)
                    }
                }
            }
            Text(instructions)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(message != nil || model.demo || !model.connected ? Color.gold : Color.sub)
                .fixedSize(horizontal: false, vertical: true)
        }.plate(inset: 14)
    }

    private var startLabel: String {
        if current?.report != nil { return "Wiederholen" }
        return model.demo ? "Simulation starten" : "Messung starten"
    }

    private var instructions: String {
        if current?.report == nil, !model.demo, case let .unavailable(reason) = model.state { return reason }
        if let message { return message }
        if let report = current?.report {
            let prefix = report.source == .simulation ? "Simulierte Werte" : "Messung abgeschlossen"
            return "\(prefix) · \(report.sampleCount) Messpunkte. Vor dem Wechsel des Bereichs oder der Quelle bei Bedarf sichern."
        }
        if model.frozen { return "Die Anzeige ist pausiert. Zum Messen die Anzeige fortsetzen." }
        if model.demo { return "Automatisches Beispiel mit je drei Auslenkungen. Für eigene Messungen oben USB wählen." }
        if !model.connected { return "Einen DualSense Edge per USB-Datenkabel verbinden und beide Sticks loslassen." }
        return "Je Stick dreimal zügig bis zum Anschlag nach oben drücken und loslassen. Dazwischen kurz in der Mitte ruhen lassen."
    }

    private func card(left: Bool) -> some View {
        let stick = left ? current?.left : current?.right
        let finished = left ? current?.leftTrace : current?.rightTrace
        return SpeedCard(left: left, demo: model.demo, stick: stick, trace: finished ?? current?.trace ?? model.trace)
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Die Geschwindigkeit in %/s bezieht sich auf den Nennradius des Sticks. Ein Strich bedeutet, dass ein verlässlicher Wert fehlt.")
            Text("Die Werte beschreiben die Bewegung im Stick-Signal. Sie sagen nichts über die Latenz oder das Drehtempo im Spiel aus.")
            if let run = current {
                Text("\(run.profile)  ·  \(run.source == .simulation ? "Testdaten" : "USB · Firmware " + (run.firmware ?? "unbekannt"))  ·  \(run.started.formatted(date: .numeric, time: .standard))")
                    .lineLimit(1)
            }
        }
        .font(.system(size: 12)).foregroundStyle(Color.sub)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 4)
    }

    private func stop(_ reason: String) {
        test?.cancel(reason)
        test = nil
        message = reason
    }

    private func save(_ report: StickSpeedReport) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.title = "Stickgeschwindigkeit sichern"
        let stamp = ISO8601DateFormatter().string(from: report.started).replacingOccurrences(of: ":", with: "-")
        let source = report.source == .simulation ? "Simulation" : "USB"
        panel.nameFieldStringValue = "ALFRED-\(source)-Sticktempo-\(stamp).json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try report.json().write(to: url, options: .atomic)
            message = "Lokal gesichert als " + url.lastPathComponent
        } catch { message = "Export fehlgeschlagen. " + error.localizedDescription }
    }
}

private struct SpeedCard: View {
    let left: Bool
    let demo: Bool
    let stick: SpeedStick?
    let trace: PeakTrace
    private var accent: Color { left ? .signal : .sky }
    private var count: Int { stick?.trials.count ?? 0 }

    private var direction: String {
        if demo && stick?.phase != .done { return "Automatisches Beispiel" }
        return switch stick?.phase {
        case .center: "In der Mitte ruhen lassen"
        case .ready: "Jetzt zügig nach oben drücken"
        case .outward: "Bis zum Anschlag drücken"
        case .release, .inward: "Jetzt loslassen"
        case .done: "Fertig"
        case nil: "Vor dem Start loslassen"
        }
    }

    var body: some View {
        let result = stick.map(StickSpeedResult.init)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(left ? "Linker Stick" : "Rechter Stick").font(.system(size: 17, weight: .bold))
                Spacer()
                ForEach(0..<SpeedStick.target, id: \.self) { i in
                    Image(systemName: i < count ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(i < count ? accent : Color.sub.opacity(0.55)).accessibilityHidden(true)
                }
                Text("\(count) / \(SpeedStick.target)").monospacedDigit().foregroundStyle(accent)
            }
            HStack {
                Text(direction).fontWeight(.semibold).foregroundStyle(accent)
                Spacer()
                Text("Versuche  \(stick?.attempts ?? 0)").foregroundStyle(Color.sub)
            }
            chart
            HStack(spacing: 12) {
                metric("Hinweg · 10 → 80 %", result?.outward)
                Divider().frame(height: 75)
                metric("Rückweg · 80 → 10 %", result?.inward)
            }
            if let hint = stick?.hint {
                Text(hint).font(.callout).foregroundStyle(Color.gold)
            } else {
                Text("Median der gültigen Versuche").font(.callout).foregroundStyle(Color.sub)
            }
        }.plate(inset: 16)
    }

    private var chart: some View {
        let peaks = trace.bins.map { left ? $0.left : $0.right }
        let ceiling = trace.bins.contains { max($0.left, $0.right) > 1.01 } ? 1.5 : 1.0
        return VStack(spacing: 5) {
            HStack {
                Text("Radius bis \(Int(ceiling * 100)) % · 3 s")
                Text("Ziel 80 %").foregroundStyle(Color.gold)
                Spacer()
                Text("Spitze  " + (peaks.max().map { numeric($0 * 100, digits: 0) + " %" } ?? "—"))
            }.font(.system(size: 11, weight: .medium)).foregroundStyle(Color.sub).monospacedDigit()
            PeakChart(values: peaks, accent: accent, ceiling: ceiling, threshold: 0.8, ages: trace.ages)
                .frame(height: 48)
        }
        .padding(10).background(Color.ink.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
    }

    private func metric(_ label: String, _ value: SpeedMedian?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.sub)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(value.map { numeric($0.percentPerSecond, digits: 0) } ?? "—")
                    .font(.system(size: 26, weight: .bold, design: .rounded)).foregroundStyle(accent)
                Text("%/s").font(.headline).foregroundStyle(Color.sub)
            }
            Text((value.map { numeric($0.milliseconds) + " ms" } ?? "— ms") + "   ·   \(value?.count ?? 0) gültig")
                .font(.system(size: 12, weight: .medium))
        }
        .monospacedDigit().frame(maxWidth: .infinity, alignment: .leading)
    }
}
