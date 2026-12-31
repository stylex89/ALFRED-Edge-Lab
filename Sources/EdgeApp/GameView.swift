import SwiftUI
import EdgeCapture

/// Text entry accepts German and international decimal separators. Stepping
/// operates on the model value, so display rounding never accumulates.
struct MenuNumber: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 0.05
    var digits = 2
    var suffix = ""
    @State private var draft = ""
    @FocusState private var editing: Bool
    var body: some View {
        HStack(spacing:5) {
            Text(title).foregroundStyle(Color.sub).lineLimit(1)
            Spacer(minLength:4)
            TextField(title,text:$draft).labelsHidden().multilineTextAlignment(.trailing)
                .monospacedDigit().frame(width:64).focused($editing)
                .onAppear { sync() }.onSubmit { commit(); editing = false }
                .onChange(of:editing) { _,active in if !active { commit() } }
                .onChange(of:value) { _,_ in if !editing { sync() } }
                .help("Bereich \(numeric(range.lowerBound,digits:digits)) bis \(numeric(range.upperBound,digits:digits))")
            Stepper(title,value:$value,in:range,step:step).labelsHidden()
            if !suffix.isEmpty { Text(suffix).foregroundStyle(Color.sub) }
        }
    }
    private func sync() { draft = numeric(value,digits:digits) }
    private func commit() {
        if let n = Double(draft.replacingOccurrences(of:",",with:".").trimmingCharacters(in:.whitespacesAndNewlines)),
           range.contains(n) {
            let places = pow(10,Double(digits))
            value = (n * places).rounded() / places
        }
        sync()
    }
}

struct GameView: View {
    @ObservedObject var model: LabModel
    @ObservedObject var settings: GameSettings
    let openAim: () -> Void
    private var measurement: CompletedRun? { model.demo || model.selected?.full == nil ? nil : model.selected }
    private var color: Color { settings.demo ? .gold : .signal }

    var body: some View {
        VStack(spacing:10) {
            HStack(spacing:12) {
                Segments(values:GameSection.allCases,selected:$settings.section) { $0.rawValue }
                Spacer()
                if settings.demo {
                    Label("Beispiele · Eigene Werte unter USB",systemImage:"info.circle").foregroundStyle(Color.gold)
                } else {
                    Button("Lokal sichern",systemImage:"square.and.arrow.down") { settings.save() }
                        .buttonStyle(ActionButton()).disabled(!settings.profile.valid)
                }
                Button("Zum Zieltest",systemImage:"scope",action:openAim).buttonStyle(ActionButton(featured:true))
            }
            if !settings.feedback.isEmpty {
                HStack {
                    Label(settings.feedback, systemImage:"info.circle").foregroundStyle(color)
                    Spacer()
                    Button("Schließen",systemImage:"xmark") { settings.feedback = "" }.labelStyle(.iconOnly).buttonStyle(.plain)
                }.font(.callout)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    switch settings.section {
                    case .clip: ClipView(settings:settings)
                    case .sticks: sticks
                    case .zoom: zoom
                    case .timing: GameTiming(settings:settings)
                    case .sheet: sheet
                    }
                    if let advice = settings.aimText {
                        Label(advice,systemImage:"scope").foregroundStyle(Color.signal).fixedSize(horizontal:false,vertical:true)
                            .frame(maxWidth:.infinity,alignment:.leading).plate(inset:12)
                    }
                }.padding(1)
            }.id(settings.section)
        }.onChange(of:settings.profile) { _,_ in
            if settings.feedback.contains("gesichert") || settings.feedback.contains("geladen") { settings.feedback = "" }
        }
    }

    private var sticks: some View {
        HStack(alignment:.top,spacing:14) {
            VStack(alignment:.leading,spacing:13) {
                Label("Deine Spielwerte",systemImage:"gamecontroller").font(.title3.bold())
                HStack {
                    TextField("Spiel oder Edition",text:$settings.profile.edition)
                    Picker("Plattform",selection:$settings.profile.platform) {
                        ForEach(["PS5","Xbox","PC","Andere"],id:\.self) { Text($0) }
                    }.labelsHidden().frame(width:100)
                }
                Text("Trage die Werte aus deinem Spielmenü ein. Die Vorgaben sind Beispiele.").font(.callout).foregroundStyle(Color.sub)
                HStack(spacing:20) {
                    MenuNumber(title:"Horizontal",value:$settings.profile.horizontal,range:0.05...30)
                    MenuNumber(title:"Vertikal",value:$settings.profile.vertical,range:0.05...30)
                }
                MenuNumber(title:"Sichtfeld im Spiel",value:$settings.profile.fov,range:50...150,step:1,digits:0,suffix:"°")
                Divider()
                HStack {
                    Text("Zielkurve").fontWeight(.semibold)
                    Spacer()
                    Segments(values:GameProfile.curves,selected:$settings.profile.curve) { $0 }
                }
                GameCurve(profile:settings.profile).frame(height:114)
                HStack {
                    Text("Rechter Stick · Eingang → Ausgabe")
                    Spacer()
                    Text("Modell").foregroundStyle(Color.gold)
                }.font(.callout).foregroundStyle(Color.sub)
                Text("Die Vorschau verwendet vereinfachte Kurven. Das Sichtfeld dient als Notiz.").font(.callout).foregroundStyle(Color.sub)
            }.frame(maxWidth:.infinity,alignment:.leading).plate()
            VStack(alignment:.leading,spacing:13) {
                Label("Deadzone und Anschlag",systemImage:"circle.dashed").font(.title3.bold())
                Text("Minimum blendet kleine Bewegungen aus. Maximum bestimmt, ab wann voller Ausschlag angenommen wird.")
                    .foregroundStyle(Color.sub).fixedSize(horizontal:false,vertical:true)
                zone(true)
                zone(false)
                Divider()
                if let run = measurement, let r = run.full,
                   let l = r.left.stats.candidatePercent, let right = r.right.stats.candidatePercent {
                    Text((settings.demo ? "Beispiel" : "Kompletttest · " + run.profile) + "   ·   Min. links \(l) % / rechts \(right) %")
                        .foregroundStyle(color).fontWeight(.semibold)
                    Text("Kleinster gemessener Anschlag je Stick")
                        .foregroundStyle(Color.sub)
                    HStack {
                        Text("Links  " + percentage(r.left.cardinalReach.min() ?? 0))
                        Spacer()
                        Text("Rechts  " + percentage(r.right.cardinalReach.min() ?? 0))
                    }.monospacedDigit()
                    Button("Minima als Testwerte verwenden") { settings.useMeasured(run) }.buttonStyle(ActionButton())
                } else {
                    Text("Für beide Mindestwerte einen vollständigen, gültigen Kompletttest unter derselben Quelle auswählen.")
                        .foregroundStyle(Color.sub).fixedSize(horizontal:false,vertical:true)
                    if model.demo {
                        Text("Unter Stickmonitor → USB kannst du deinen Edge messen.").foregroundStyle(Color.gold)
                    } else {
                        Button("Kompletttest starten") { model.start() }.buttonStyle(ActionButton()).disabled(!model.canStart)
                    }
                }
                Text("Nur auf vergleichbaren Prozentskalen testen. Bei knappem Anschlag zuerst erneut bis zum Rand messen.")
                    .font(.callout).foregroundStyle(Color.sub).fixedSize(horizontal:false,vertical:true)
            }.frame(maxWidth:.infinity,alignment:.leading).plate()
        }
    }

    private func zone(_ left:Bool) -> some View {
        VStack(alignment:.leading,spacing:8) {
            Text(left ? "Links · Bewegung" : "Rechts · Zielen").foregroundStyle(left ? Color.signal : Color.sky).fontWeight(.semibold)
            HStack(spacing:20) {
                MenuNumber(title:"Min.",value:left ? $settings.profile.leftMin : $settings.profile.rightMin,
                           range:0...40,step:0.5,digits:1,suffix:"%")
                MenuNumber(title:"Max.",value:left ? $settings.profile.leftMax : $settings.profile.rightMax,
                           range:41...100,step:1,digits:1,suffix:"%")
            }
        }
    }

    private var zoom: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                VStack(alignment:.leading,spacing:5) {
                    Text("Empfindlichkeit pro Zoom").font(.title3.bold())
                    Text("Aktive Stufe wählen und genau diese Optik im Zieltest oder im Spiel vergleichen.").foregroundStyle(Color.sub)
                }
                Spacer()
                Button("Clip auswerten") { settings.section = .clip }.buttonStyle(ActionButton())
            }
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:9) {
                ForEach(1..<GameProfile.modes.count,id:\.self) { index in
                    HStack {
                        let selected = settings.mode == index
                        Button {
                            settings.mode = index
                        } label: {
                            Label(GameProfile.modes[index], systemImage:selected ? "checkmark.circle.fill" : "circle")
                                .font(.headline).foregroundStyle(selected ? Color.signal : .white)
                                .frame(width:134,alignment:.leading)
                        }.buttonStyle(.plain).accessibilityAddTraits(selected ? [.isSelected] : [])
                        Slider(value:$settings.profile.factors[index-1],in:0.05...5,step:0.01)
                        MenuNumber(title:"",value:$settings.profile.factors[index-1],range:0.05...5,step:0.01,suffix:"×")
                            .accessibilityLabel("Multiplikator " + GameProfile.modes[index])
                    }.padding(13).background(Color.panel,in:RoundedRectangle(cornerRadius:13))
                        .overlay(RoundedRectangle(cornerRadius:13).stroke(settings.mode == index ? Color.signal : Color.hairline))
                }
            }
            HStack {
                Label("Aktiv  ·  " + settings.aimMode,systemImage:"scope").foregroundStyle(Color.signal).font(.headline)
                Spacer()
                Text("Im Modell  ·  H \(numeric(settings.horizontal * settings.aimFactor,digits:2))    V \(numeric(settings.vertical * settings.aimFactor,digits:2))")
                    .monospacedDigit()
                Button("Hüftfeuer") { settings.mode = 0 }.buttonStyle(ActionButton())
            }.plate(inset:12)
            Text("Nutze nur die Stufen, die dein Spiel anbietet. Jeder Faktor wird separat relativ zu H und V getestet. ADS gesamt und einzelne Zoomfaktoren werden hier nicht multipliziert.")
                .font(.callout).foregroundStyle(Color.sub).fixedSize(horizontal:false,vertical:true)
        }
    }

    private var sheet: some View {
        HStack(alignment:.top,spacing:14) {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text("Fürs Spielmenü").font(.title3.bold())
                    Spacer()
                    Button("Kopieren",systemImage:"doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        settings.feedback = NSPasteboard.general.setString(settings.sheetText,forType:.string) ? "Werteblatt kopiert" : "Kopieren fehlgeschlagen"
                    }.buttonStyle(ActionButton(featured:true))
                }
                Text(settings.sheetText).font(.system(size:13,design:.monospaced)).textSelection(.enabled).lineSpacing(4)
                    .fixedSize(horizontal:false,vertical:true)
            }.frame(maxWidth:.infinity,alignment:.leading).plate()
            VStack(alignment:.leading,spacing:14) {
                Label("Im Training prüfen",systemImage:"checklist").font(.title3.bold())
                Text("1   Bisherige Werte sichern. Das gleiche Profil, Sichtfeld und die gleiche Optik verwenden.")
                Text("2   Pro Versuch nur einen Bereich ändern. Erst Drift und kleine Korrekturen prüfen, dann das Tempo.")
                Text("3   Den Zieltest mit der gewählten Stufe wiederholen und die Änderung im Spiel gegenprüfen.")
                Divider()
                Text("Die gespeicherten Werte sind deine Eingaben. Testwerte aus Clip, Stoppuhr und Zieltest sind separate Vorschläge.")
                    .foregroundStyle(Color.sub)
                Text("Lokales Sichern behält das eigene Spielprofil auf diesem Mac. Messreihen und Vorschläge gelten für diese Sitzung.")
                    .foregroundStyle(Color.sub)
            }.frame(width:315,alignment:.leading).plate()
        }
    }
}

private struct GameCurve: View {
    let profile: GameProfile
    var body: some View {
        Canvas { ctx,size in
            let w = size.width, h = size.height
            let lo = profile.rightMin / 100, hi = profile.rightMax / 100
            ctx.fill(Path(CGRect(x:0,y:0,width:lo*w,height:h)),with:.color(.gold.opacity(0.18)))
            for i in 0...4 {
                let t = Double(i)/4
                var grid = Path()
                grid.move(to:CGPoint(x:w*t,y:0)); grid.addLine(to:CGPoint(x:w*t,y:h))
                grid.move(to:CGPoint(x:0,y:h*t)); grid.addLine(to:CGPoint(x:w,y:h*t))
                ctx.stroke(grid,with:.color(Color.hairline))
            }
            var reference = Path()
            reference.move(to:CGPoint(x:0,y:h)); reference.addLine(to:CGPoint(x:w,y:0))
            ctx.stroke(reference,with:.color(.sub),style:StrokeStyle(lineWidth:1,dash:[4,4]))
            var curve = Path()
            for i in 0...160 {
                let u = Double(i)/160
                let v = AimCurve.value((u-lo)/(hi-lo),curve:profile.curve)
                let p = CGPoint(x:w*u,y:h*(1-v))
                if i == 0 { curve.move(to:p) } else { curve.addLine(to:p) }
            }
            ctx.stroke(curve,with:.color(.sky),lineWidth:2.5)
        }.padding(10).background(Color.ink,in:RoundedRectangle(cornerRadius:10))
        .accessibilityLabel("Rechter Stick, lokale Kennlinie " + profile.curve)
    }
}
