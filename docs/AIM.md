# Zieltest mit dem rechten Stick

Der Zieltest vergleicht drei Geschwindigkeiten im lokalen Fenster. Wähle unter **CoD-Werte** zuerst den Modus, die Empfindlichkeit, die Kurve und die Grenzen des rechten Sticks. Die Vorschau unter **Simulation** zeigt die sechs Zielpositionen. Sie steuert kein Fadenkreuz und erzeugt keine Wertung.

## Ablauf mit USB

1. Im Reiter **Zieltest** den aktiven Modus und die angezeigten Ausgangswerte prüfen. Bei Hüftfeuer ändert sich das Verhältnis zwischen horizontaler und vertikaler Empfindlichkeit nicht. Bei ADS variiert nur der Multiplikator des gewählten Modus.
2. **Vergleich starten** anklicken und den rechten Stick loslassen. Die Aufgabe beginnt nach 360 ms mit höchstens 12 % Radius.
3. Das weiße Fadenkreuz möglichst schnell in den goldenen Zielkreis bewegen und dort mindestens 180 ms ununterbrochen halten. Der grüne Bogen zeigt die Haltezeit. Nach 2,4 Sekunden endet der Versuch auch ohne Treffer.
4. Den Stick nach jeder Aufgabe loslassen. Das Fadenkreuz startet beim nächsten Versuch wieder in der Mitte. Die 18 Aufgaben dauern bei zügigem Loslassen etwa eine Minute oder weniger.
5. Die Ergebnisse im selben Profil wiederholen. Einen plausiblen Vorschlag anschließend im Training gegen den ursprünglichen Wert prüfen. Für den Vergleich alle anderen Einstellungen beibehalten.

Ein Quellenwechsel, eine unterbrochene USB-Verbindung, Zeitlücken über 200 ms, das Verlassen der Ansicht oder ein nicht zentrierter Stick über 15 Sekunden zwischen den Aufgaben brechen den Test ab. Die App überträgt keine Eingaben ins Spiel und schreibt keine Einstellungen auf den Controller.

## Vergleich und Grenzen

Jedes Tempo erhält dieselben sechs Aufgaben in derselben Reihenfolge. Die drei Abschnitte enthalten je zwei Ziele. In jedem Abschnitt werden Basis, −10 % und +10 % einmal durchlaufen. ALFRED mischt die erste Reihenfolge zufällig und verschiebt sie anschließend pro Abschnitt um einen Platz. So beginnt und beendet jedes Tempo einmal einen Abschnitt. Während des Tests bleibt das aktuelle Tempo verborgen.

Die Zeit umfasst die Bewegung und das erfolgreiche Halten. Fehlversuche zählen mit 2,4 Sekunden. Pro Tempo zeigt ALFRED den Median aller sechs Zeiten und die Streuung als Median der absoluten Abstände von diesem Zeitwert. Überschwingen zählt einmal je Aufgabe, wenn das Fadenkreuz auf der Verbindungsachse zwischen Start und Ziel über den fernen Rand des Kreises hinausgelangt. Ein Versuch kann trotz Überschwingen erfolgreich sein.

Eine Tendenz wird nur angezeigt, wenn alle sechs Aufgaben je Tempo vorliegen. Das schnellste Tempo muss mindestens fünfmal treffen und jedes andere mindestens viermal. Gegenüber beiden Alternativen muss das führende Tempo

- mindestens gleich viele Treffer und höchstens einen zusätzlichen Versuch mit Überschwingen haben,
- bei mindestens vier gleichen Zielen treffen und mindestens 50 ms früher fertig sein,
- im Median mindestens 60 ms und mindestens die größere der beiden Streuungen vorn liegen.

Das sind vorläufige Vergleichsregeln für wenige Versuche. Tagesform, Lern- und Reihenfolgeeffekte können die Ergebnisse verändern. Das lokale Modell berücksichtigt weder das tatsächliche Sichtfeld und die Spielphysik noch die Verzögerung bis zum Spielbild.

## Lokale Steuerung

Die App skaliert den radialen Ausschlag zwischen Minimum und Maximum auf 0 bis 1. Für diesen Wert x verwendet sie drei eigene, vereinfachte Kurven. Linear entspricht x, Standard entspricht x² und Dynamisch entspricht x + 0,68 · x · (1 − x) · (1 − 2x). Alle drei Kurven sind monoton und bleiben im Bereich 0 bis 1. Die Richtung des Sticks, die beiden Achsenfaktoren und der aktive Multiplikator bestimmen die Geschwindigkeit. Eine Einheit bedeutet bei vollem Ausschlag eine Spielfeldhöhe pro Sekunde. Die Zielposition beeinflusst ausschließlich die Wertung. Nur der Benutzer bewegt das Fadenkreuz.

Die App nutzt die am Mac beobachteten Zeitabstände der Stickdaten. Diese Angaben bezeichnen keine Sensorfrequenz oder Spielverzögerung. Die Ergebnisse gelten für dieses Modell und sind keine Kalibrierung der tatsächlichen Spielgeschwindigkeit.
