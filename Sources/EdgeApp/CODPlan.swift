import SwiftUI
import EdgeCapture

/// A manual experiment on comparable percent scales, never a controller command.
enum Observation: String, CaseIterable {
    case open = "Offen", drift = "Drift", stable = "Passt", sticky = "Zu träge"

    func advice(for test: Int) -> String {
        switch self {
        case .open: return "Erst loslassen, dann kleine Bewegungen prüfen."
        case .drift where test < 20: return "Zum Vergleich \(test + 1) % testen. Danach erneut loslassen."
        case .drift: return "Profil und Rückstellung prüfen, bevor du den Wert weiter erhöhst."
        case .stable: return "Diesen Wert beibehalten und einen zweiten Durchgang machen."
        case .sticky where test > 0: return "Zum Vergleich \(test - 1) % testen und auf Drift achten."
        case .sticky: return "Minimum bereits bei 0 %. Profil und Reaktionskurve separat prüfen."
        }
    }
}

struct CODPlan: View {
    let run: CompletedRun
    let update: (Observation, UUID, Bool) -> Void

    private func observation(left: Bool) -> Binding<Observation> {
        Binding(get: { left ? run.leftObservation : run.rightObservation },
                set: { update($0, run.id, left) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if run.source == .simulation {
                Label("Übung mit Beispieldaten. Diese Zahlen sind keine Empfehlung für deinen Controller.", systemImage: "info.circle")
                    .foregroundStyle(Color.gold)
            }
            if let report = run.full {
                HStack(alignment:.top,spacing:14) {
                    side(true, report.left, observation(left:true))
                    side(false, report.right, observation(left:false))
                }
            } else {
                Label("Für einen Startwert fehlt die Rückstellung. Starte dazu den Kompletttest.",systemImage:"scope")
                    .foregroundStyle(Color.gold).frame(maxWidth:.infinity,alignment:.leading).plate()
            }
            VStack(alignment:.leading,spacing:10) {
                Text("In Call of Duty vergleichen").font(.system(size:16,weight:.semibold))
                step(1,"Profil, Empfindlichkeit, ADS und Kurve unverändert lassen. Bisherige Mindestwerte im Spiel notieren.")
                step(2,"Nur bei vergleichbarer Prozentskala den Testwert für einen Stick als Minimum probieren. Bei anderer Skala vom bisherigen Wert in einzelnen Menüstufen ausgehen.")
                step(3,"Im Trainingsbereich drei Mal aus verschiedenen Richtungen loslassen. Dann kleine Bewegungen prüfen. Erst danach den zweiten Stick testen.")
                Text("Ein Controller-Profil kann kleine Bewegungen bereits filtern. Deadzones nicht addieren. Die App ermittelt keine optimale Sensitivität oder Spielkurve.")
                    .foregroundStyle(Color.sub).font(.callout).fixedSize(horizontal:false,vertical:true)
            }.frame(maxWidth:.infinity,alignment:.leading).plate()
        }
    }

    private func step(_ i: Int, _ text: String) -> some View {
        HStack(alignment:.top, spacing:10) {
            Text("\(i)").fontWeight(.semibold).foregroundStyle(Color.signal)
            Text(text).fixedSize(horizontal:false,vertical:true)
        }
    }

    private func side(_ isLeft:Bool, _ result:ResultSide, _ response:Binding<Observation>) -> some View {
        VStack(alignment:.leading, spacing:10) {
            Text(isLeft ? "Links · Bewegung" : "Rechts · Zielen").font(.headline)
            if let test = result.stats.candidatePercent {
                Text("\(test) % \(run.source == .simulation ? "· Beispiel" : "· Startversuch")")
                    .font(.system(size:25,weight:.semibold,design:.rounded))
                    .foregroundStyle(isLeft ? Color.signal : Color.sky)
                Text(isLeft ? "Bleibt die Figur in Ruhe stehen und reagiert auf kleine Bewegungen?" : "Bleibt das Fadenkreuz ruhig und reagiert auf kleine Korrekturen?")
                    .fixedSize(horizontal:false, vertical:true)
                Segments(values:Observation.allCases,selected:response) { $0.rawValue }
                Text(response.wrappedValue.advice(for:test)).foregroundStyle(Color.sub)
                    .fixedSize(horizontal:false,vertical:true)
                if result.peakOvershoot > Double(test)/100 {
                    Text("Kurzes Überschwingen über dem Testwert. Im Spiel prüfen, ob eine Gegenbewegung sichtbar ist.")
                        .font(.callout).foregroundStyle(Color.gold).fixedSize(horizontal:false,vertical:true)
                }
            } else {
                Text("Kein Testwert verfügbar. " + result.stats.issues.joined(separator:" ")).foregroundStyle(Color.gold)
            }
        }.frame(maxWidth:.infinity,alignment:.leading).plate()
    }
}
