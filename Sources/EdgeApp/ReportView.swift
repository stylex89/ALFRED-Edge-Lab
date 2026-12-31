import SwiftUI
import EdgeCapture
import EdgeMetrics

private enum Detail: String, CaseIterable {
    case overview = "Übersicht", numbers = "Messwerte", game = "Call of Duty"
}

struct ReportView: View {
    @ObservedObject var model: LabModel
    let run: CompletedRun
    @State private var page: Detail = .overview
    var demo: Bool { run.source == .simulation }

    var body: some View {
        VStack(spacing: 13) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(run.kind.rawValue)  ·  \(demo ? "Simulation" : "USB")")
                        .font(.system(size: 21, weight: .semibold)).foregroundStyle(demo ? Color.gold : Color.white)
                    Text(demo ? "Beispielergebnis mit künstlichen Daten" :
                         "\(run.profile)    ·    Firmware \(run.firmware ?? "unbekannt")")
                        .font(.callout).foregroundStyle(Color.sub).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Button("Zur Anzeige") { model.showingReport = false; model.notice = nil }
                    .buttonStyle(ActionButton())
                Button { model.exportReport() } label: { Label(model.exporting ? "Speichert …" : "JSON sichern", systemImage: "square.and.arrow.down") }
                    .buttonStyle(ActionButton()).disabled(model.exporting)
                if run.kind == .rest {
                    Button("Kompletttest", systemImage:"play.fill") { model.start() }
                        .buttonStyle(ActionButton(featured:true)).disabled(!model.canStart)
                } else if let full = run.full, full.left.stats.candidatePercent != nil, full.right.stats.candidatePercent != nil {
                    Button("Ringe anzeigen", systemImage:"scope") { model.previewResult() }
                        .buttonStyle(ActionButton(featured:true)).help("Beide Testwerte in die Anzeige übernehmen")
                }
            }
            HStack {
                Segments(values: Detail.allCases, selected: $page) { $0.rawValue }
                Spacer()
                Text(run.started, format:.dateTime.day().month().hour().minute().second())
                Text(" ·  \(run.count) Eingänge")
                if !demo && !model.connected { Text(" ·  USB getrennt").foregroundStyle(Color.gold) }
            }.foregroundStyle(Color.sub).monospacedDigit()
            if let report = run.full {
                HStack(spacing: 14) {
                    Text("Reserve").fontWeight(.semibold)
                    Segments(values: [0.0, 0.5, 1, 1.5, 2, 3], selected: Binding(get: { model.margin }, set: model.changeMargin)) {
                        "+\(numeric($0))"
                    }
                    Text("Prozentpunkte").foregroundStyle(Color.sub)
                    Spacer()
                    Text("\(numeric(report.left.neutralSeconds, digits: 0)) s Ruhe").foregroundStyle(Color.sub)
                }.plate(inset: 10)
            }
            ScrollView {
                VStack(spacing: 14) {
                    switch page {
                    case .overview:
                        pair { left in overview(left) }
                        summaryHelp
                    case .numbers:
                        pair { left in details(left) }
                        explanation
                    case .game:
                        CODPlan(run: run, update: model.observe)
                    }
                }.padding(1)
            }.id(page)
        }
    }

    private func pair<Content: View>(@ViewBuilder _ content: (Bool) -> Content) -> some View {
        HStack(alignment: .top, spacing: 14) {
            content(true)
            content(false)
        }
    }

    private func heading(_ left: Bool) -> some View {
        HStack {
            Image(systemName: left ? "l.joystick" : "r.joystick").font(.title2)
            Text(left ? "Linker Stick" : "Rechter Stick").font(.system(size: 17, weight: .semibold))
            Spacer()
        }.foregroundStyle(left ? Color.signal : Color.sky)
    }

    private func overview(_ left: Bool) -> some View {
        let color: Color = left ? .signal : .sky
        let previous = model.earlier
        return VStack(alignment: .leading, spacing: 12) {
            heading(left)
            if let report = run.full {
                let s = left ? report.left.stats : report.right.stats
                HStack(alignment:.lastTextBaseline, spacing:12) {
                    Text(s.candidatePercent.map { "\($0) %" } ?? "—")
                        .font(.system(size: 41, weight: .semibold, design: .rounded)).foregroundStyle(color)
                    Text(s.candidatePercent == nil ? "Kein Testwert" : (demo ? "Deadzone · Beispiel" : "Deadzone zum Testen"))
                        .font(.headline)
                }
                let scale = [report.left.stats, report.right.stats].reduce(0.01) { limit, stats in
                    max(limit, max(stats.neutral99, stats.release99) + report.margin, Double(stats.candidatePercent ?? 0) / 100)
                }
                bar("Ruheradius P99", s.neutral99, scale: scale, color: color)
                bar("Rückstellung P99", s.release99, scale: scale, color: color)
                if s.issues.isEmpty {
                    let driver = s.release99 > s.neutral99 ? "Rückstellung" : "Ruhelage"
                    Text("\(driver) bestimmt den Wert. \(percentage(max(s.neutral99,s.release99))) plus \(numeric(report.margin * 100)) Prozentpunkte, aufgerundet.")
                        .foregroundStyle(Color.sub).fixedSize(horizontal:false, vertical:true)
                    let old = previous?.full.map { left ? $0.left.stats : $0.right.stats }
                    comparison(max(s.neutral99,s.release99), old.flatMap { $0.issues.isEmpty ? max($0.neutral99,$0.release99) : nil }, "Radius vor Reserve")
                } else { warning(s.issues) }
            } else if let report = run.rest {
                let s = left ? report.left : report.right
                HStack(alignment:.lastTextBaseline,spacing:12) {
                    Text(percentage(s.radius99)).font(.system(size: 36, weight: .semibold, design:.rounded)).foregroundStyle(color)
                    Text("Ruheradius P99").font(.headline)
                }
                let scale = max(0.02, max(report.left.maxRadius,report.right.maxRadius) * 1.1)
                VStack(spacing:5) {
                    HStack { Text("Spitzen je Abschnitt"); Spacer(); Text("Skala bis " + percentage(scale)) }
                    PeakChart(values:s.timeline,accent:color,ceiling:scale).frame(height:65)
                    HStack { Text("0 s"); Spacer(); Text("\(Int(report.duration)) s") }
                }.font(.caption).foregroundStyle(Color.sub).plate(inset: 8)
                row("Größter Ausschlag", percentage(s.maxRadius))
                row("Verschiebung der Mitte", percentage(s.shift))
                if !s.issues.isEmpty { warning(s.issues) }
                else {
                    let old = previous?.rest.map { left ? $0.left : $0.right }
                    comparison(s.radius99, old.flatMap { $0.issues.isEmpty ? $0.radius99 : nil }, "Ruheradius P99")
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading).plate()
    }

    private func bar(_ label:String, _ value:Double, scale: Double, color:Color) -> some View {
        VStack(spacing:5) {
            row(label,percentage(value))
            GeometryReader { g in
                Capsule().fill(.white.opacity(0.09))
                Capsule().fill(color).frame(width: g.size.width * min(1,value / scale))
            }.frame(height:5)
        }
    }

    private func comparison(_ value:Double, _ old:Double?, _ label:String) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Divider()
            if let old {
                let change = (value - old) * 100
                Text("Zum vorigen Test · \(label)").font(.caption).foregroundStyle(Color.sub)
                Text("\(change > 0 ? "+" : "")\(numeric(change, digits:2)) Prozentpunkte").monospacedDigit().fontWeight(.medium)
            } else {
                Text(demo ? "Wiederhole den Test für einen Vergleich." :
                        (run.firmware == nil ? "Vergleich ohne Firmwareangabe nicht möglich." :
                        (run.profile == "Unbekannt" ? "Für künftige Vergleiche das Profil in den Messoptionen eintragen." :
                         "Für den Vergleich mit gleicher Dauer, Firmware und Profilnotiz wiederholen.")))
                    .font(.callout).foregroundStyle(Color.sub).fixedSize(horizontal:false, vertical:true)
            }
        }
    }

    private func details(_ left: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            heading(left)
            if let report = run.full {
                let result = left ? report.left : report.right
                let s = result.stats
                if !s.issues.isEmpty { warning(s.issues) }
                row("Mitte X / Y", percentage(s.centerX) + " / " + percentage(s.centerY))
                row("Rauschen P99", percentage(s.noise99))
                row("Ruheradius P99", percentage(s.neutral99))
                row("Rückstellung P99", percentage(s.release99))
                row("Streuung der Rückstellung", percentage(s.releaseSpread))
                row("Überschwingen, maximal", percentage(result.peakOvershoot))
                Divider()
                row("Oben / unten", percentage(result.cardinalReach[0]) + " / " + percentage(result.cardinalReach[2]))
                row("Links / rechts", percentage(result.cardinalReach[3]) + " / " + percentage(result.cardinalReach[1]))
                row("Maximaler Kreisradius", percentage(s.maxRange))
                row("Kreisabweichung", s.sectors == 16 ? percentage(s.circularityError) : "—")
                row("Rückstellungen · Sektoren", "\(result.releases) von 8  ·  \(s.sectors) von 16")
                row("Intervall in Ruhe, Median", s.medianIntervalMS.map { numeric($0, digits: 2) + " ms" } ?? "—")
            } else if let r = run.rest {
                let s = left ? r.left : r.right
                if !s.issues.isEmpty { warning(s.issues) }
                row("Mitte X / Y", percentage(s.centerX) + " / " + percentage(s.centerY))
                row("Abstand der Mitte", percentage(hypot(s.centerX,s.centerY)))
                row("Rauschen P99", percentage(s.noise99))
                row("Ruheradius P99", percentage(s.radius99))
                row("Maximaler Radius", percentage(s.maxRadius))
                row("Verschiebung der Mitte", percentage(s.shift))
                Divider()
                row("Messdauer", numeric(r.duration,digits:2) + " s")
                row("Median der Intervalle", numeric(r.medianIntervalMS,digits:2) + " ms")
                row("Größte Lücke", numeric(r.maxGapMS,digits:2) + " ms")
            }
        }.plate()
    }

    private var summaryHelp: some View {
        let bothValid = run.full?.left.stats.candidatePercent != nil && run.full?.right.stats.candidatePercent != nil
        return HStack(spacing: 14) {
            Image(systemName:"lightbulb").font(.title2).foregroundStyle(Color.gold)
            VStack(alignment:.leading,spacing:5) {
                Text(run.kind == .rest ? "Was zeigt die Ruhelage?" :
                        (bothValid ? "So prüfst du die Testwerte" : "Messung prüfen")).font(.headline)
                Text(run.kind == .rest ?
                     "99 % der Positionen lagen innerhalb des Ruheradius P99. Kurze Spitzen stehen separat. Erst der Kompletttest erfasst auch das Loslassen und erlaubt einen Deadzone-Vorschlag." :
                     (bothValid ? "Mit „Ringe anzeigen“ siehst du die Testwerte im Monitor. Prüfe, ob beide Sticks nach dem Loslassen im Ring bleiben. Unter „Call of Duty“ findest du einen Spieltest." :
                       "Für mindestens einen Stick fehlt ein Testwert. Prüfe die Hinweise oben. Sobald beide Werte vorliegen, kannst du sie als Ringe einblenden."))
                    .foregroundStyle(Color.sub).fixedSize(horizontal:false, vertical:true)
            }
            Spacer()
            Button("Wiederholen",systemImage:"arrow.clockwise") { model.repeatRun(run) }
                .buttonStyle(ActionButton()).disabled(!model.canStart)
        }.plate(inset:14)
    }

    private var explanation: some View {
        VStack(alignment:.leading,spacing:6) {
            Text("So liest du die Werte").font(.headline)
            Text("Der Ruheradius bezieht sich auf den Nullpunkt, das Rauschen auf die gemessene Mitte. Die 8-Bit-Auflösung kann bereits rund 0,55 % Radius ergeben. P99 schließt die obersten 1 % aus, bei acht Rückstellungen zählt der größte Endradius.")
            Text(run.kind == .rest ?
                 "Die Verschiebung vergleicht die Mitte im ersten und letzten Fünftel der Messzeit. Eine einzelne Messung belegt keinen dauerhaften Drift." :
                 "Das Überschwingen zeigt den kurzen Ausschlag in Gegenrichtung. Für den Testwert zählt die bleibende Endlage. Die Achsenwerte stammen aus gültigen, abgeschlossenen Bewegungen.")
        }.foregroundStyle(Color.sub).frame(maxWidth:.infinity,alignment:.leading)
    }

    private func warning(_ messages: [String]) -> some View {
        Text(messages.joined(separator:" ")).font(.callout).foregroundStyle(Color.gold)
            .fixedSize(horizontal:false, vertical:true)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Color.sub)
            Spacer()
            Text(value).monospacedDigit().fontWeight(.medium)
        }
    }
}
