import SwiftUI
import UniformTypeIdentifiers

struct ClipView: View {
    @ObservedObject var settings: GameSettings
    @State private var analysis: Task<Void,Never>?
    @State private var ticket: UUID?
    @State private var issue: String?
    @State private var dragging = false
    private var busy: Bool { analysis != nil }
    private var result: ClipMeasurement? { settings.clips[settings.mode] }

    var body: some View {
        VStack(spacing:12) {
            HStack(spacing:12) {
                Image(systemName:"film.stack").font(.title2).foregroundStyle(Color.signal)
                VStack(alignment:.leading,spacing:4) {
                    Text("Drehtempo automatisch ermitteln").font(.title3.bold())
                    Text("Der Controller bleibt an der Konsole. Ein Clip pro Optik.").foregroundStyle(Color.sub)
                }
                Spacer()
                Picker("Im Clip", selection:$settings.mode) {
                    ForEach(GameProfile.modes.indices,id:\.self) { i in Text(GameProfile.modes[i]).tag(i) }
                }.frame(width:216).disabled(busy)
            }.plate(inset:14)
            HStack(alignment:.top,spacing:14) {
                VStack(alignment:.leading,spacing:14) {
                    Text("So nimmst du den Clip auf").font(.headline)
                    step(1,"Im Training stehen bleiben. Wähle eine Umgebung mit gut unterscheidbaren Gebäuden oder Objekten.")
                    step(2,"Rechten Stick ganz nach links oder rechts halten. Etwa 15 s gleichmäßig drehen, mindestens vier volle Runden. Zoom beibehalten.")
                    step(3,"Mit Create die letzten Spielhandlungen speichern. Den Clip über die Mediengalerie auf einen USB-Stick kopieren und am Mac öffnen.")
                    VStack(spacing:9) {
                        if busy {
                            ProgressView().controlSize(.small)
                            Text("Suche wiederkehrende Bildausschnitte …")
                            Button("Abbrechen") { cancel() }.buttonStyle(ActionButton())
                        } else {
                            Button("PS5-Clip auswählen",systemImage:"film",action:choose).buttonStyle(ActionButton(featured:true))
                            Text("Oder Video hier ablegen · MP4 oder MOV empfohlen").foregroundStyle(Color.sub).font(.callout)
                        }
                    }.frame(maxWidth:.infinity).padding(.vertical,17)
                        .background(Color.signal.opacity(dragging ? 0.18 : 0.045),in:RoundedRectangle(cornerRadius:12))
                        .overlay(RoundedRectangle(cornerRadius:12).stroke(Color.signal.opacity(0.55),style:StrokeStyle(lineWidth:1,dash:[5,5])))
                        .dropDestination(for:URL.self) { urls,_ in
                            guard !busy, urls.count == 1, let url = urls.first, url.isFileURL else { return false }
                            start(url)
                            return true
                        } isTargeted: { dragging = $0 }
                    Label("Lokale Analyse · kein Upload · kein Ton",systemImage:"lock").font(.callout).foregroundStyle(Color.sub)
                }.frame(maxWidth:.infinity,alignment:.leading).plate()
                VStack(alignment:.leading,spacing:13) {
                    if let issue {
                        Label("Keine verlässliche Schätzung",systemImage:"exclamationmark.triangle").foregroundStyle(Color.gold).font(.headline)
                        Text(issue).fixedSize(horizontal:false,vertical:true)
                        if result != nil { Button("Vorheriges Ergebnis zeigen") { self.issue = nil }.buttonStyle(ActionButton()) }
                    } else if let clip = result, !busy {
                        numbers(clip)
                    } else {
                        Label(settings.aimMode,systemImage:"scope").font(.headline).foregroundStyle(Color.sky)
                        Text("— °/s").font(.system(size:36,weight:.semibold,design:.rounded)).foregroundStyle(Color.sky)
                        Text("Du musst keine Zeit stoppen oder Winkel ausrechnen. Die App sucht drei wiederkehrende Abschnitte und zeigt die geschätzte Zeit für 180° und 360°.")
                        Divider()
                        Text("Nach der Auswertung").font(.headline)
                        Text("Sag, ob dir das Tempo passt. Für einen konkreten Testwert brauchst du nur die Einstellung aus dem Spielmenü, die beim Aufnehmen aktiv war.")
                        Text("Bei gleichem Bild auf mehreren Seiten kann die Analyse eine halbe Drehung für eine volle halten. Ein zweiter Clip in anderer Umgebung hilft beim Prüfen.").foregroundStyle(Color.sub).font(.callout)
                    }
                }.fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading).plate()
            }
        }
        .onChange(of:settings.mode) { _,_ in cancel(); issue = nil }
        .onDisappear { cancel() }
    }

    private func step(_ n:Int,_ title:String) -> some View {
        HStack(alignment:.top,spacing:10) {
            Text(String(n)).font(.callout.bold()).foregroundStyle(Color.signal)
                .frame(width:22,height:22).background(Color.signal.opacity(0.12),in:Circle())
            Text(title).fixedSize(horizontal:false,vertical:true)
        }
    }

    private func field<T>(_ key:WritableKeyPath<ClipMeasurement,T>, _ clip:ClipMeasurement) -> Binding<T> {
        Binding(get:{ settings.clips[clip.mode]?[keyPath:key] ?? clip[keyPath:key] },
                set:{ settings.clips[clip.mode]?[keyPath:key] = $0 })
    }

    @ViewBuilder private func numbers(_ clip:ClipMeasurement) -> some View {
        HStack {
            Text("Video · " + settings.aimMode).font(.headline)
            Spacer()
            Button("Entfernen",systemImage:"trash") { settings.clips.removeValue(forKey:clip.mode) }.buttonStyle(.plain)
        }
        Text(numeric(clip.median) + " °/s").font(.system(size:34,weight:.semibold,design:.rounded)).foregroundStyle(Color.signal)
        HStack {
            Text("180°   " + numeric(180/clip.median,digits:2) + " s")
            Spacer()
            Text("360°   " + numeric(360/clip.median,digits:2) + " s")
        }.monospacedDigit().font(.headline)
        Text("Schätzung aus drei Abschnitten · \(clip.frameCount) Bilder · \(numeric(clip.duration)) s")
            .font(.callout).foregroundStyle(Color.sub)
        Divider()
        Text("Wie möchtest du dich drehen?").fontWeight(.semibold)
        Segments(values:TempoPreference.allCases,selected:field(\.preference,clip)) { $0.rawValue }
        MenuNumber(title:clip.mode == 0 ? "Horizontal im Clip" : "ADS-Faktor im Clip",
                   value:field(\.reference,clip),range:settings.settingRange,step:0.01)
        Toggle("Der Wert entspricht meinem Spielmenü",isOn:field(\.referenceConfirmed,clip))
        if let plan = clip.proposal {
            if let value = plan.suggestion {
                Text((clip.mode == 0 ? "Horizontal" : settings.aimMode) + " testen  ·  " + numeric(value,digits:2))
                    .font(.title3.bold()).foregroundStyle(Color.signal)
            }
            Text(plan.note).font(.callout).foregroundStyle(plan.suggestion == nil ? Color.gold : Color.sub)
        } else {
            Text("Die schnellere und langsamere Variante ändern das Zieltempo um 10 %. Die App ändert nichts im Spiel.")
                .font(.callout).foregroundStyle(Color.sub)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie,.mpeg4Movie,.quickTimeMovie] + ["webm","m4v"].compactMap { UTType(filenameExtension:$0) }
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Auswerten"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        start(url)
    }

    private func cancel() {
        ticket = nil
        analysis?.cancel()
        analysis = nil
    }

    private func start(_ url:URL) {
        guard url.isFileURL, !busy else { return }
        let mode = settings.mode, profile = settings.profile, token = UUID()
        guard profile.valid else { issue = "Bitte den Spielnamen und die Menüwerte prüfen."; return }
        ticket = token
        issue = nil
        analysis = Task {
            defer { if token == ticket { analysis = nil; ticket = nil } }
            do {
                let frames = try await RotationVideoReader.read(url)
                try Task.checkCancellation()
                let work = Task.detached(priority:.userInitiated) { try RotationEstimator.estimate(frames) }
                let periods = try await withTaskCancellationHandler(operation:{ try await work.value },onCancel:{ work.cancel() })
                guard !Task.isCancelled, token == ticket, settings.mode == mode, settings.profile == profile else { return }
                let duration = (frames.last?.time ?? 0) - (frames.first?.time ?? 0)
                guard let summary = ClipMeasurement(periods:periods,frameCount:frames.count,duration:duration,profile:profile,mode:mode)
                else { issue = "Die Umlaufzeiten liegen außerhalb des Prüfbereichs. Bitte einen anderen Clip wählen."; return }
                settings.clips[mode] = summary
            } catch {
                if !Task.isCancelled && ticket == token { issue = error.localizedDescription }
            }
        }
    }
}
