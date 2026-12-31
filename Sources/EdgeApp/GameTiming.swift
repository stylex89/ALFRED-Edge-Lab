import SwiftUI

struct GameTiming: View {
    @ObservedObject var settings: GameSettings
    @State private var entered = ""
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var series: GameSeries { settings.currentSeries }
    private var timer: TurnTrials { series.timer }
    private var goal: Double { series.target }
    private var estimate: TurnEstimate? { settings.estimate(settings.mode) }

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:18) {
                Label("Drehtempo im Spiel",systemImage:"stopwatch").font(.title3.bold())
                Picker("Optik",selection:$settings.mode) {
                    ForEach(GameProfile.modes.indices,id:\.self) { i in Text(GameProfile.modes[i]).tag(i) }
                }.frame(width:210)
                Spacer()
                MenuNumber(title:settings.mode == 0 ? "Horizontal" : "Faktor der Optik",value:$settings.currentValue,
                           range:settings.settingRange,step:0.01).frame(width:242)
            }.disabled(timer.running).plate(inset:11)
            HStack(alignment:.top,spacing:14) {
                VStack(alignment:.leading,spacing:12) {
                    HStack {
                        Text("Volle Drehungen").fontWeight(.semibold)
                        Spacer()
                        Segments(values:[1,3,5],selected:$settings.currentSeries.timer.turns) { String($0) }
                    }.disabled(timer.running)
                    Text("Im Training konstant zur Seite drehen. An einer festen Kante starten und nach \(timer.turns) × 360° an derselben Kante stoppen. Die Leertaste startet und stoppt.")
                        .foregroundStyle(Color.sub).fixedSize(horizontal:false,vertical:true)
                    HStack {
                        if timer.running {
                            TimelineView(.periodic(from:.now,by:0.04)) { _ in
                                Text(numeric(timer.elapsed(now),digits:2) + " s")
                            }
                        } else {
                            Text(timer.trials.last.map { numeric($0.seconds,digits:2) + " s" } ?? "0,00 s")
                        }
                        Spacer()
                        if timer.running {
                            Button("Abbruch") { settings.currentSeries.timer.cancel() }.buttonStyle(ActionButton())
                        }
                        Button(timer.running ? "Stopp" : "Start") {
                            settings.currentSeries.timer.toggle(at:now)
                        }.keyboardShortcut(.space,modifiers:[]).buttonStyle(ActionButton(featured:true))
                    }.font(.system(size:26,weight:.semibold,design:.rounded)).monospacedDigit()
                    HStack {
                        TextField("Zeit in Sekunden",text:$entered).onSubmit { insertTime() }
                        Button("Zeit eintragen",action:insertTime).buttonStyle(ActionButton())
                    }.disabled(timer.running)
                    if let error = timer.error { Text(error).font(.callout).foregroundStyle(Color.gold) }
                    Divider()
                    ForEach(Array(timer.trials.enumerated()),id:\.offset) { i,item in
                        HStack {
                            Text("\(i+1)   ·   \(item.turns) × 360°")
                            Spacer()
                            Text(numeric(item.seconds,digits:2) + " s")
                            Spacer()
                            Text(numeric(item.speed) + " °/s").foregroundStyle(Color.signal)
                        }.monospacedDigit()
                    }
                    HStack {
                        Button("Letzten entfernen") { settings.currentSeries.timer.undo() }
                        Spacer()
                        Button("Neue Reihe") { settings.currentSeries.timer = TurnTrials() }
                    }.disabled(timer.running || timer.trials.isEmpty)
                }.frame(maxWidth:.infinity,alignment:.leading).plate()
                VStack(alignment:.leading,spacing:13) {
                    Text("Median  ·  \(timer.trials.count) / 3 Durchgänge").eyebrow()
                    Text(timer.median(.normal).map { numeric($0) + " °/s" } ?? "—")
                        .font(.system(size:30,weight:.semibold,design:.rounded)).foregroundStyle(Color.sky).monospacedDigit()
                    if let measured = timer.median(.normal) {
                        Text("180° in \(numeric(180/measured,digits:2)) s bei gleichbleibendem Tempo")
                            .foregroundStyle(Color.sub)
                        HStack {
                            ForEach([0.9,1,1.1],id:\.self) { factor in
                                Button(factor == 1 ? "Gleich" : (factor < 1 ? "−10 %" : "+10 %")) {
                                    settings.currentSeries.target = (measured*factor*10).rounded()/10
                                }.buttonStyle(ActionButton())
                            }
                        }
                    }
                    MenuNumber(title:"Zieltempo",value:$settings.currentSeries.target,range:0...3600,step:5,digits:1,suffix:"°/s")
                    Divider()
                    if let estimate {
                        if let proposed = estimate.suggestion {
                            Text((settings.mode == 0 ? "Horizontal" : settings.aimMode) + " testen  ·  " + numeric(proposed,digits:2))
                                .font(.title3.bold()).foregroundStyle(Color.signal)
                        }
                        Text(estimate.note).foregroundStyle(estimate.suggestion == nil ? Color.gold : Color.sub)
                    } else {
                        Text("Drei Mal stoppen und das gewünschte Tempo wählen. 0 bedeutet noch kein Ziel.").foregroundStyle(Color.sub)
                    }
                    Text("Jede Optik hat ihre eigene Reihe. Bei geänderten Spielwerten beginnt die betroffene Messung neu.").foregroundStyle(Color.sub).font(.callout)
                }.frame(maxWidth:.infinity,alignment:.leading).plate()
            }
        }
        .onChange(of:settings.mode) { _,_ in entered = "" }
        .onDisappear { if timer.running { settings.currentSeries.timer.cancel() } }
    }

    private func insertTime() {
        let n = Double(entered.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:".")) ?? 0
        settings.currentSeries.timer.manual(n)
        if settings.currentSeries.timer.error == nil { entered = "" }
    }
}
