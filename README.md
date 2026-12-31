# ALFRED Edge Lab

**macOS 14+ · Apple Silicon · SwiftUI · v0.2.0**

[English quick start](docs/README.en.md) · [MIT-Lizenz](LICENSE)

Wie weit federn deine Sticks nach dem Loslassen zurück? Wie schnell drehst du dich im Spiel? ALFRED Edge Lab misst beide Größen getrennt. Du kannst einen Spielclip direkt auf dem Mac auswerten, einen DualSense Edge per USB prüfen oder die Oberfläche mit einer Simulation ausprobieren.

## Schnellstart

Für den Bau der App werden Xcode mit Swift 5.9 oder neuer und die macOS-Entwicklerwerkzeuge benötigt. Node.js ab Version 18 wird für die Referenztests gebraucht. Die App hat keine externen Paketabhängigkeiten.

```sh
git clone https://github.com/stylex89/ALFRED-Edge-Lab.git
cd ALFRED-Edge-Lab
Tools/BuildMac.sh
open "dist/ALFRED Edge Lab.app"
```

Alternativ den Quellcode als ZIP entpacken und im Projektordner die letzten beiden Befehle ausführen. Das Skript erzeugt die App und ein ZIP unter `dist/`. Die App wird lokal ad hoc signiert und ist nicht von Apple notarisiert. Die Oberfläche ist deutschsprachig.

## Direkt mit der PS5 starten

1. Im Training an einer Stelle stehen bleiben. Den rechten Stick ganz nach links oder rechts drücken und in einer markanten Umgebung mindestens vier volle Drehungen mit gleichbleibendem Tempo aufnehmen.
2. Einen kurzen Clip ohne Schnitte, Pausen oder Zoomwechsel auf den Mac kopieren. Für den ersten Versuch eignet sich ein 15-Sekunden-Clip im MP4-Format.
3. **PS5-Clip** wählen, die verwendete Optik angeben und das Video öffnen. Die App schätzt die Geschwindigkeit aus Bildwiederholungen. Der Controller bleibt an der Konsole.
4. Für einen Versuchswert die bisherige Einstellung aus dem Spielmenü bestätigen. Dann **Langsamer**, **Passt** oder **Schneller** wählen und den Vorschlag im Training prüfen.

Die [Anleitung zur Clipanalyse](docs/GAME.md) erklärt die Übertragung, unterstützte Formate und Grenzen. Symmetrische Umgebungen können das Ergebnis verfälschen.

## Was du messen kannst

| Bereich | Ergebnis |
| --- | --- |
| [Stickmonitor](docs/METRICS.md) | Beide Sticks mit 1× bis 20× Zoom, getrennten Deadzone-Ringen, Standbild, 3-Sekunden-Verlauf, Ruhetest und geführtem Kompletttest |
| [Kalibrierung](docs/CALIBRATION.md) | Lokale Vorher-Nachher-Vorschau für Mitte, vier Anschläge und eine einstellbare Kennlinie je Stick |
| [Sticktempo](docs/SPEED.md) | Zeit und mittlere Geschwindigkeit von 10 bis 80 % Auslenkung und beim Zurückfedern |
| [CoD-Werte](docs/GAME.md) | Freie Spielwahl mit PS5 als Vorgabe, horizontale und vertikale Empfindlichkeit, Zielkurve, ADS-Faktoren pro Zoom, Videoanalyse und kopierbares Werteblatt |
| [Zieltest](docs/AIM.md) | 18 manuelle Versuche mit drei Geschwindigkeiten, Trefferquote, Zielzeit, Streuung und Überschwingen |

## DualSense Edge per USB

**Simulation** startet mit künstlichen Stickdaten. Für eigene Messungen einen DualSense Edge über ein Datenkabel verbinden, **USB** wählen und auf aktuelle Achsenwerte warten. Der [USB-Leitfaden](docs/USB.md) beschreibt Erkennung, Protokoll und Fehlerbehandlung.

Im Optionsmenü das tatsächlich aktive Controller-Profil notieren. Es wird nicht automatisch ausgelesen. Anschließend den Controller für den **Ruhetest** 10 oder 30 Sekunden ablegen. Der **Kompletttest** erfasst zusätzlich das Loslassen aus acht Richtungen, die vier Achsenanschläge und die Kreisbewegung. Die Anzeige führt durch jeden Schritt. Wiederholungen mit identischem Profil helfen, die Ergebnisse einzuordnen. Der Testwert zur Deadzone berücksichtigt Ruhelage, stabile Endpunkte und die im Bericht gewählte Reserve.

## Grenzen und Datenschutz

- Die App liest die vom Controller gemeldeten Achsen. Sie ändert keine Kalibrierung, Firmware oder Profile. Das Kalibrierungsmodell wirkt ausschließlich in der Vorschau.
- Die Messung der USB-Intervalle zeigt die Zustellung am Mac. Sensorfrequenz und Eingabeverzögerung im Spiel bleiben unbekannt. Die lokalen Modelle bilden Spielkurven näherungsweise ab.
- Die App enthält keinen Netzwerkdienst. Clips werden lokal ausgewertet. Messungen bleiben bis zum Beenden in der Sitzung oder können ausdrücklich als JSON gesichert werden. Der Verlauf hält bis zu sechs Ruhe- oder Kompletttests je Quelle. Sticktempo-Ergebnisse vor dem Verlassen des Bereichs separat sichern.
- **Lokal sichern** speichert das eingegebene Spielprofil auf dem Mac. Prüfe den Inhalt des Werteblatts und eigener Berichte vor dem Teilen. Bitte keine privaten Aufnahmen, Gerätekennungen oder Profildaten in Issues hochladen.
- Unabhängiges Projekt ohne Verbindung zu Sony Interactive Entertainment oder Activision. Die Produktnamen dienen der Beschreibung der unterstützten Geräte und Anwendungsfälle.

## Entwickeln und testen

```sh
node --test
swift test
```

Die Tests verwenden synthetische HID-Pakete, Stickbewegungen, Zielfolgen und lokal erzeugte Videoclips. Die Statistik wird zusätzlich gegen die JavaScript-Referenz geprüft. Der USB-Empfang wurde an einem realen DualSense Edge beobachtet. Dies bestätigt weder jedes Controller-Modell noch ein bestimmtes Spielverhalten. Beiträge mit reproduzierbaren, anonymen Testfällen sind willkommen.
