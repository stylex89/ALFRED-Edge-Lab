import SwiftUI
import EdgeCapture
import EdgeUSB

@main
struct EdgeLabApp: App {
    @StateObject private var model = LabModel()

    var body: some Scene {
        Window("ALFRED Edge Lab", id: "edge") {
            Dashboard(model: model)
                .onAppear { model.appear() }
                .onDisappear { model.close() }
        }
        .defaultSize(width: 1120, height: 780)
        .windowResizability(.contentMinSize)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

enum LabTab: String, CaseIterable {
    case monitor = "Stickmonitor", calibration = "Kalibrierung", speed = "Sticktempo", game = "CoD-Werte", aim = "Zieltest"
    var icon: String {
        switch self {
        case .monitor: return "waveform.path.ecg"
        case .calibration: return "slider.horizontal.3"
        case .speed: return "speedometer"
        case .game: return "gamecontroller"
        case .aim: return "scope"
        }
    }
}

struct Dashboard: View {
    @ObservedObject var model: LabModel
    @State private var options = false
    @State private var history = false
    @State private var help = false
    @State private var tab = LabTab.monitor
    @StateObject private var own = GameSettings()
    private var settings: GameSettings { own }
    private func navigate(_ target:LabTab) {
        guard !model.recording else { return }
        if model.frozen { model.freeze() }
        model.showingReport = false
        model.notice = nil
        tab = target
    }

    var body: some View {
        VStack(spacing: 10) {
            header
            if !model.recording { navigation }
            if let message = model.notice {
                HStack {
                    Image(systemName: "info.circle")
                    Text(message).lineLimit(2)
                    Spacer()
                    Button("Schließen", systemImage: "xmark") { model.notice = nil }
                        .labelStyle(.iconOnly).buttonStyle(.plain)
                }.font(.callout).foregroundStyle(Color.gold)
            }
            if model.showingReport, let run = model.selected {
                ReportView(model: model, run: run).id(run.id)
            } else if model.recording || tab == .monitor {
                banner
                HStack(spacing: 14) {
                    if model.focus != .right { StickCard(model: model, left: true) }
                    if model.focus != .left { StickCard(model: model, left: false) }
                }
                controls
                status
            } else {
                Group {
                    switch tab {
                    case .calibration: CalibrationView(model:model)
                    case .speed: StickSpeedView(model:model)
                    case .game: GameView(model:model, settings:settings) { navigate(.aim) }
                    case .aim: AimLabView(model:model,settings:settings)
                    case .monitor: EmptyView()
                    }
                }.id(model.source.rawValue).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
            }
        }
        .padding(.horizontal, 22).padding(.top, 12).padding(.bottom, 14)
        .frame(minWidth: 950, maxWidth: .infinity, minHeight: 648, maxHeight: .infinity)
        .background(Color.ink)
        .foregroundStyle(Color.white)
        .tint(Color.signal)
        .preferredColorScheme(.dark)
        .onChange(of:model.recording) { _,active in if active { tab = .monitor } }
        .onChange(of:tab) { _,new in model.setMenuOpen(new == .game) }
        .onChange(of:model.profile) { _,_ in own.aimRecommendation = nil }
    }

    private var navigation: some View {
        HStack(spacing:5) {
            ForEach(LabTab.allCases,id:\.self) { item in
                let selected = item == tab && !model.showingReport
                Button { navigate(item) } label: {
                    Label(item.rawValue,systemImage:item.icon)
                        .font(.system(size:13,weight:.semibold)).foregroundStyle(selected ? Color.signal : Color.sub)
                        .frame(maxWidth:.infinity).frame(height:32)
                        .background(selected ? Color.signal.opacity(0.13) : Color.clear,in:RoundedRectangle(cornerRadius:9))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? [.isSelected] : [])
            }
            if model.showingReport {
                Divider().frame(height:16)
                Text("Ergebnis").foregroundStyle(Color.gold).fontWeight(.semibold).padding(.horizontal,10)
            }
        }.padding(3).background(Color.panel,in:RoundedRectangle(cornerRadius:11))
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "scope").font(.system(size: 26, weight: .medium)).foregroundStyle(Color.signal)
            HStack(spacing: 6) {
                Text("ALFRED").font(.system(size: 18, weight: .heavy)).tracking(1.6)
                Text("Edge Lab").font(.system(size: 18, weight: .medium)).foregroundStyle(Color.sub)
            }
            Spacer()
            if tab == .game && !model.recording {
                Label("Spielprofil · ohne USB nutzbar",systemImage:"gamecontroller")
                    .foregroundStyle(Color.sky).fontWeight(.semibold)
            } else {
            HStack(spacing: 3) {
                sourceButton(.usb, "USB", "cable.connector")
                sourceButton(.simulation, "Simulation", "waveform.path.ecg")
            }.padding(3).background(Color.panel, in: RoundedRectangle(cornerRadius: 11))
                .disabled(model.recording)
            }
            Spacer()
            Button { settings.section = .clip; navigate(.game) } label: {
                Label("PS5-Clip", systemImage: "film")
                    .font(.system(size: 13, weight: .medium)).frame(height: 32)
            }
            .buttonStyle(.plain).disabled(model.recording)
            Button { history.toggle() } label: {
                Label("Verlauf (\(model.runs.count))", systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 13, weight: .medium)).frame(height: 32)
            }
            .buttonStyle(.plain).disabled(model.recording)
            .popover(isPresented: $history, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Verlauf · \(model.demo ? "Simulation" : "USB")").font(.title2.bold())
                    Text("Die letzten sechs Tests pro Quelle bleiben bis zum Beenden in dieser Sitzung. Zum Aufbewahren als JSON sichern.")
                        .font(.callout).foregroundStyle(Color.sub)
                    if model.runs.isEmpty { Text("Noch keine Messung abgeschlossen.").padding(.top, 6) }
                    ForEach(model.runs) { run in
                        Button {
                            history = false
                            tab = .monitor
                            model.show(run.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(run.kind.rawValue + (run.longRest ? " · 30 s Ruhe" : "")).font(.headline)
                                    Text(run.profile).lineLimit(1).font(.caption).foregroundStyle(Color.sub)
                                }
                                Spacer()
                                Text(run.started, format:.dateTime.hour().minute().second()).monospacedDigit()
                                Image(systemName: "chevron.right").foregroundStyle(Color.sub)
                            }.plate(inset: 10)
                        }.buttonStyle(.plain)
                    }
                }.frame(width: 320).fixedSize(horizontal: false, vertical: true).padding(18)
            }
            Divider().frame(height: 20)
            Button { options.toggle() } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 17)).frame(width: 32, height: 32).contentShape(Rectangle())
            }
            .help("Messoptionen und Hinweise").accessibilityLabel("Messoptionen")
            .buttonStyle(.plain)
            .popover(isPresented: $options, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Messoptionen").font(.title2.bold())
                    Toggle("Lange Ruhephase · 30 Sekunden", isOn: $model.longRest)
                        .disabled(model.recording)
                    Text("Normal dauert der Ruhetest 10 Sekunden, die Ruhephase im Kompletttest 4 Sekunden.")
                        .font(.callout).foregroundStyle(Color.sub)
                    if !model.demo {
                        TextField("Aktives Profil, z. B. Standard", text: $model.profile)
                            .disabled(model.recording)
                        Text("Die Notiz gilt für den nächsten Test. Das aktive Profil wird nicht ausgelesen.").foregroundStyle(Color.sub)
                    }
                    Toggle("Bewegungsspur einblenden", isOn: $model.showTrail)
                    Toggle("Messpunkte im JSON-Export", isOn: $model.diagnostics)
                    Text("Mit relativen Zeitwerten und normierten Achsen. Keine Tasten oder Seriennummern.")
                        .font(.callout).foregroundStyle(Color.sub)
                    Divider()
                    Text("USB-Messung vorbereiten").font(.headline)
                    Text("Kalibrierungstool schließen, Datenkabel anschließen und USB wählen. Für einen Vergleich am besten mit dem Standardprofil beginnen.")
                    Text("Lupe und Deadzone-Ringe ändern nur die Darstellung. ALFRED liest die Stickwerte und schreibt keine Einstellungen auf den Controller.")
                        .foregroundStyle(Color.sub)
                    HStack { Spacer(); Button("Fertig") { options = false }.buttonStyle(ActionButton(featured: true)) }
                }.frame(width: 350).padding(22).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func sourceButton(_ source: Source, _ title: String, _ symbol: String) -> some View {
        let active = model.source == source
        let color: Color = source == .simulation ? .gold : .signal
        return Button {
            if !active { model.select(source); tab = .monitor }
        } label: {
            Label(title, systemImage: symbol).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? color : Color.sub)
                .padding(.horizontal, 13).frame(height: 30)
                .background(active ? color.opacity(0.13) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? [.isSelected] : [])
    }

    private var banner: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                let tint: Color = model.demo || model.frozen ? .gold : (model.connected ? .signal : .sub)
                Image(systemName: model.frozen ? "pause.fill" : (model.recording ? "waveform" : "gamecontroller.fill"))
                    .font(.system(size: 21)).foregroundStyle(tint)
                    .frame(width: 44, height: 44).background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.system(size: 20, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    Text(hint).font(.system(size: 13)).foregroundStyle(Color.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if model.recording {
                    Button("Abbrechen") { model.cancel() }.buttonStyle(ActionButton())
                } else if model.frozen {
                    Button("Fortsetzen", systemImage:"play.fill") { model.freeze() }.buttonStyle(ActionButton(featured:true))
                } else if model.canStart {
                    Button { model.start(.rest) } label: {
                        Label("Ruhetest · \(model.quickDuration) s", systemImage: "timer")
                    }.buttonStyle(ActionButton()).help("Nur die Ruhelage prüfen. Keine Stickbewegung nötig.")
                    Button { model.start() } label: { Label("Kompletttest", systemImage: "play.fill") }
                        .buttonStyle(ActionButton(featured: true))
                        .help("Vier Messschritte mit Deadzone-Auswertung")
                } else {
                    Button("Erneut suchen", systemImage:"arrow.clockwise") { model.select(.usb) }.buttonStyle(ActionButton())
                }
            }
            if model.recording {
                let labels = model.quick != nil ? ["Ruhetest"] : ["Ruhelage", "Loslassen", "Achsen", "Kreise"]
                let step = model.session?.phase.rawValue ?? 0
                let progress = model.quick?.progress ?? model.session?.progress ?? 0
                HStack(spacing: 14) {
                    ForEach(labels.indices, id:\.self) { i in
                        HStack(spacing: 8) {
                            Text(labels[i]).foregroundStyle(i <= step ? Color.signal : Color.sub).font(.system(size: 11,weight:.medium))
                            GeometryReader { g in
                                Capsule().fill(.white.opacity(0.09))
                                Capsule().fill(Color.signal)
                                    .frame(width:g.size.width * (i == step ? progress : (i < step ? 1 : 0)))
                            }.frame(height: 4)
                        }
                    }
                }.accessibilityElement(children: .ignore)
                    .accessibilityLabel("Fortschritt \(Int(progress * 100)) Prozent im aktuellen Schritt")
            }
        }
        .padding(.vertical, 14).padding(.horizontal, 16)
        .background(LinearGradient(colors: [.panel, Color.sky.opacity(0.075)], startPoint: .leading, endPoint: .trailing),
                    in: RoundedRectangle(cornerRadius: 16))
    }

    private var title: String {
        if model.frozen { return "Standbild" }
        if model.recording {
            let prefix = model.demo ? "Demo    ·    " : ""
            if let quick = model.quick {
                return prefix + "Ruhetest    ·    \(Int(ceil((1 - quick.progress) * quick.duration))) s"
            }
            if let c = model.session {
                switch c.phase {
                case .neutral: return prefix + "1 / 4    Ruhelage   ·   \(max(0, Int(ceil(c.restDuration - c.elapsed)))) s"
                case .release: return prefix + "2 / 4    Aus acht Richtungen loslassen"
                case .travel: return prefix + "3 / 4    Achsen langsam bewegen"
                case .sweep: return prefix + "4 / 4    Kreisbewegung   ·   \(Int(ceil(max(0, 30 - c.elapsed)))) s verbleibend"
                case .complete: break
                }
            }
        }
        if model.demo { return "Stickmonitor · Simulation" }
        if model.connected { return "DualSense Edge verbunden" }
        return model.lostConnection ? "USB-Verbindung unterbrochen" : "DualSense Edge per USB verbinden"
    }

    private var hint: String {
        if model.frozen { return "Die Anzeige ist angehalten. Fortsetzen zeigt wieder die aktuellen Werte." }
        if model.recording {
            if let quick = model.quick {
                if quick.moved { return "Bewegung erkannt. Die betroffene Seite bitte erneut prüfen." }
                return model.demo ? "Automatischer Ruhetest mit Beispieldaten." : "Controller ruhig ablegen. Die Sticks bis zum Ende nicht berühren."
            }
            if let c = model.session {
                switch c.phase {
                case .neutral:
                    if c.moved { return "Bewegung erkannt. Beide Sticks für einen Neustart loslassen." }
                    return model.demo ? "Die Simulation läuft automatisch. Beide Sticks ruhen." : "Controller ablegen und beide Sticks unberührt lassen."
                case .release: return model.demo ? "Die Simulation zeigt das Loslassen und Einschwingen." :
                    "Stick zum Ziel drücken, kurz halten und bei „Jetzt loslassen“ frei zurückfedern lassen. Jeder Stick zählt einzeln."
                case .travel: return model.demo ? "Die Sticks bewegen sich langsam in die vier Hauptrichtungen." :
                    "In einer Sekunde von der Mitte zum Anschlag und wieder zurück. Die Anzeige nennt das nächste Ziel."
                case .sweep: return model.demo ? "Die Ringsegmente zeigen je Stick zwei Umläufe." :
                    "Beide Sticks am Rand kreisen, bis beide Ringe voll sind. Mindestens vier Sekunden."
                case .complete: break
                }
            }
        }
        if model.demo { return "Beispieldaten · Beide Tests laufen automatisch. Für deinen Controller oben USB wählen." }
        if case .unavailable(let message) = model.state { return message }
        return model.connected ? "Für beide Tests den Controller zunächst ruhig ablegen." :
            "Datenkabel prüfen und anschließen. ALFRED erkennt den Controller automatisch."
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button { model.freeze() } label: {
                Label(model.frozen ? "Weiter" : "Standbild", systemImage:model.frozen ? "play.fill" : "pause.fill")
            }.buttonStyle(ActionButton()).disabled(model.point == nil || model.recording)
                .keyboardShortcut(.space, modifiers: [])
            Button { model.setLinked(!model.linked) } label: {
                Label(model.linked ? "Ringe gekoppelt" : "Ringe getrennt", systemImage: model.linked ? "link" : "link.badge.plus")
                    .foregroundStyle(model.linked ? Color.gold : Color.sub)
            }.buttonStyle(ActionButton()).disabled(model.recording)
                .help("Gekoppelt verändern sich beide Deadzone-Ringe gemeinsam. Beim Koppeln gilt der linke Wert.")
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.sub)
                Segments(values: [1,5,10,20], selected: $model.zoom) { "\($0)×" }
                Button { model.fitZone() } label: { Image(systemName:"arrow.up.left.and.arrow.down.right").frame(width:24, height:24) }
                    .buttonStyle(.plain).help("Lupe an die Deadzone anpassen").accessibilityLabel("Passende Lupe")
            }.disabled(model.recording)
            Divider().frame(height: 22)
            Segments(values: Focus.allCases, selected: $model.focus) { $0.rawValue }.disabled(model.recording)
        }.plate(inset: 10)
    }

    private var status: some View {
        HStack(spacing: 8) {
            Circle().fill(model.demo ? Color.gold : (model.connected ? Color.signal : Color.sub)).frame(width: 7, height: 7)
            Text(model.demo ? "Simulation · Keine Hardwaredaten" :
                    (model.connected ? "Firmware  " + (model.firmware ?? "nicht verfügbar") : "Kein USB-Signal"))
            Spacer()
            if !model.frozen, let rate = model.rate, let gap = model.gap {
                Text("\(rate) Meldungen/s    ·    Größte Lücke \(numeric(gap)) ms").monospacedDigit()
            } else {
                Text("X nach rechts   ·   Y nach unten")
            }
            Divider().frame(height: 13)
            Label("Nur lesen", systemImage:"lock.shield")
            Button { help.toggle() } label: { Image(systemName:"questionmark.circle").font(.system(size: 15)) }
                .buttonStyle(.plain).accessibilityLabel("Legende")
                .popover(isPresented:$help) {
                    VStack(alignment:.leading,spacing:10) {
                        Text("Die Anzeigen lesen").font(.headline)
                        Text("Der Punkt zeigt die Stickposition. Ein hohler Punkt am Rand liegt außerhalb der Skala. Die Lupe vergrößert auch die X- und Y-Balken.")
                        Text("Der goldene Kreis ist deine Vergleichsgrenze. Im Verlauf ist sie gestrichelt. Die Höhe der Kurve passt sich den letzten drei Sekunden an.")
                        Text("Die USB-Rate erfasst Eingänge am Mac. Eine Aussage über die Verzögerung im Spiel ist damit nicht möglich.")
                    }.frame(width:310).padding(18).fixedSize(horizontal:false, vertical:true)
                }
        }.font(.system(size: 12)).foregroundStyle(Color.sub)
    }
}
