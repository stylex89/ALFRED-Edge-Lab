# Stickanalyse auf dem Mac

Der **Ruhetest** zeigt, wie stabil die Sticks liegen. Nur der **Kompletttest** liefert bei ausreichender Datenqualität einen Deadzone-Startwert je Stick. USB erfasst die Eingänge am Mac mit dem aktiven Profil. Die Simulation nutzt künstliche Daten. Die App schreibt keine Einstellungen auf den Controller.

## Messwerte

Pro Achse gilt `(Byte − 127,5) / 127,5`. Rechts und unten sind positiv. Der Radius ist der Abstand zum Nullpunkt. Die Auflösung bedingt bereits rund 0,55 % Mindestradius. Diagonal sind über 100 % möglich. P99 ist der sortierte Wert auf Rang `ceil(0,99 × Anzahl)`, gezählt ab 1.

| Größe | Bedeutung |
| --- | --- |
| Mitte X/Y | Median je Achse in Ruhe |
| Ruheradius P99 | P99 der Abstände zum Nullpunkt einschließlich eines festen Versatzes |
| Rauschen P99 | P99 der Abstände zur gemessenen Mitte |
| Rückstellung P99 | P99 der Endradien nach dem Loslassen, bei acht Endpunkten der größte |
| Streuung der Rückstellung | P99 der Abstände zur gemeinsamen Mitte der Endpunkte aus beiden Achsenmedianen |
| Berichtsabstand | Median der Eingangsabstände am Mac in Ruhe. Sensorfrequenz und Spiellatenz bleiben unbekannt. |

## Ruhetest

Beide Sticks 10 oder 30 Sekunden unberührt lassen. Die Kurve zeigt Spitzenradien je Zeitabschnitt. Die Verschiebung misst den Abstand zwischen den Mittelpunkten aus den ersten und letzten 20 % der Messzeit.

Bewegungen verlängern den Test nicht. Hinweise gelten je Stick bei weniger als 100 Punkten, über 25 % Radius, über 5 % Verschiebung oder über 5 % Abweichung von der Mitte. Auch einzelne Spitzen zählen, selbst wenn P99 sie ausblendet.

## Kompletttest

1. **Ruhelage.** 4 oder 30 Sekunden warten. Überschreitet ein Stick 25 % Radius, beginnt die Ruhezeit für beide neu.
2. **Loslassen.** Je acht Richtungen ab 72 % Radius mindestens 75 ms halten. Frei zurückfedern lassen. Vom letzten Wert ab 72 % bis höchstens 32 % Radius dürfen maximal 150 ms vergehen. Dort mindestens 430 ms warten. Nach den ersten 160 ms müssen mindestens zwölf Punkte jeweils weniger als 4 % von ihrem Mittelwert entfernt liegen. Dieser Mittelwert ist der Endpunkt. Bei instabiler Rückkehr oder Datenlücken über 50 ms die Richtung wiederholen. Überschwingen über die Endlage zählt separat.
3. **Achsen.** Aus höchstens 14 % Radius langsam in jede Hauptrichtung bis zum Anschlag und zurück zur Mitte bewegen. Bis erstmals 82 % erreicht sind, müssen mindestens 280 ms und sechs verschiedene Zehntelbereiche erfasst sein. Nur gültige Durchgänge zählen für den jeweiligen Achsenhöchstwert.
4. **Kreise.** Alle 16 Sektoren zweimal ab 75 % Radius erreichen. Erneuter Eintritt zählt nach Verlassen und über 250 ms seit dem letzten gezählten Besuch. Die Phase endet bei vollständiger Abdeckung beider Sticks frühestens nach 4 Sekunden, spätestens nach 30 Sekunden. Die Kreisabweichung mittelt die absoluten Abweichungen der erreichten Sektorspitzen von 100 %.

## Datenqualität und Abbruch

Die Analyse verlangt je mindestens 100 Punkte in Ruhe (mindestens 3 s) und beim Kreisen (mindestens 2 s), acht Rückstellungen mit mindestens 100 ms Abstand und die doppelte Sektorabdeckung. Bei fehlenden Daten, Rauschen P99 über 5 % oder einer Ruheabweichung über 25 % von der gemessenen Mitte entfällt der Vorschlag für diesen Stick.

USB-Unterbrechung, ungültige oder nicht streng steigende Zeitstempel, Lücken über 200 ms oder mehr als 350.000 Eingänge verwerfen den laufenden Test. Im Kompletttest gilt zusätzlich eine Grenze von 120 Sekunden je Phase einschließlich Wiederholungen. Die Schwellen sind vorläufige Prüfwerte der App.

## Deadzone im Spiel prüfen

Die [Swift-Analyse](../Sources/EdgeMetrics/EdgeMetrics.swift) addiert die Reserve zum größeren P99-Wert aus Ruheradius und Rückstellung und rundet auf ganze Prozent auf. Aus 1,2 % und 2,7 % mit 0,5 Prozentpunkten Reserve werden **4 %**. Über 20 % entfällt der Vorschlag. Änderungen der Reserve verwenden dieselben geprüften Messwerte.

Mit demselben Profil wiederholen. Ein Profil kann kleine Bewegungen bereits filtern. Controller- und Spielwerte nicht addieren. Im Spiel bei vergleichbarer Prozentskala jeweils einen Stick testen, loslassen und kleine Bewegungen prüfen.

Für den Vergleich mit dem [JS-Modul](../core/deadzone.mjs) nutzt `swift test --filter EdgeMetricsTests` synthetische Daten und Node.js ab Version 18.
