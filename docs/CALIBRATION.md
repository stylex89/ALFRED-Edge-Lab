# Kalibrierung · Lokale Vorschau auf dem Mac

Die Ansicht zeigt, wie eine andere Mitte, Reichweite und Kennlinie den aktuellen Stickpunkt verändern würden. Die Berechnung bleibt in der Anzeige. Controller, Profile, Eingaben für Spiele und Messberichte bleiben unverändert.

## So funktioniert der Vergleich

1. Einen [Kompletttest](METRICS.md) durchführen oder im Verlauf der aktuellen Quelle auswählen. Ein Ruhetest enthält keine Anschläge.
2. Unter „Kalibrierung“ den linken oder rechten Stick auswählen. Bei USB denselben Controller und dasselbe Profil wie bei der Messung verwenden. Die App kann das aktive Profil und die Geräteidentität nicht bestätigen. Bei bekannter abweichender Firmware bleibt der Livevergleich leer.
3. Den Stick loslassen, leicht bewegen und langsam zum Anschlag führen. „Eingang“ und „Vorschau“ zeigen denselben Zeitpunkt und dieselbe Vergrößerung. Die Simulation verwendet Beispieldaten.
4. Den Regler „Bei halbem Weg“ verstellen. Bei 40 % ergeben 50 % Weg nach dem Achsenabgleich einen Radius von 40 %. „Linear“ setzt den Regler auf 50 % zurück. Die Einstellung gilt je Stick für die aktuelle Vorschau.

## Messqualität

Die [Qualitätsprüfungen](METRICS.md) des Kompletttests gelten je Stick mit null Reserve. Die selbst gewählte Deadzone-Reserve beeinflusst die Vorschau dadurch nicht. Zusätzlich gelten vorläufige Prüfwerte der App.

- Die gemessene Mitte darf höchstens 10 % vom Nullpunkt entfernt sein.
- Jeder der vier gültigen Achsenanschläge muss entlang seiner Achse mindestens 96,5 % erreichen. Das begrenzt den Einfluss eines zu früh abgebrochenen Wegs.
- Ab der gemessenen Mitte müssen in jeder Richtung mindestens 90 % Weg verbleiben.

Bei einer Warnung den Test mit frei liegenden Sticks beginnen und bei der Achsenmessung bis an jeden Anschlag führen. Diese Prüfungen können den mechanischen Anschlag nicht bestätigen.

## Berechnung

Für X und Y wird der Median der Ruhephase abgezogen. Jede Differenz wird durch den Abstand der gemessenen Mitte zum jeweiligen negativen oder positiven Anschlag geteilt. Die Achsenwerte werden auf −1 bis +1 begrenzt.

Die Kennlinie ändert anschließend den Radius bei gleichbleibender Richtung. Für den normierten Radius `r` zwischen 0 und 1 und die Reglerstellung `m` von 30 bis 70 gilt

```
f(r) = r + ((m − 50) / 25) × r × (1 − r)
```

Der Verlauf steigt streng monoton. Nullpunkt und 100 % bleiben erhalten. Größere Radien bei diagonaler Auslenkung bleiben nach dem Achsenabgleich unverändert. Die Vorschau bildet keine bestimmte Spiel- oder PS5-Kennlinie nach.
