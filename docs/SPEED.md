# Sticktempo auf dem Mac

Der Bereich **Sticktempo** misst, wie schnell die gemeldete Auslenkung beider Sticks steigt und wieder fällt. Die Zeitwerte beschreiben die Bewegung im Signal. Sie erlauben keine Aussage über Sensorlatenz, Eingabeverzögerung, die Drehgeschwindigkeit im Spiel oder die Wirkung auf der PS5.

## Selbst messen

1. Einen DualSense Edge per USB-Datenkabel verbinden, **USB** und dann **Sticktempo** wählen. Das aktive Profil bei Bedarf vor dem Start in den Messoptionen notieren.
2. Beide Sticks loslassen und **Messung starten** wählen. Sobald die Karte dazu auffordert, den Stick zügig gerade nach oben bis zum Anschlag drücken. Dann den Daumen abheben und den Stick frei zurückfedern lassen.
3. Vor dem nächsten Versuch kurz in der Mitte warten. Je Stick drei gültige Hinwege abschließen. Links und rechts lassen sich nacheinander oder gleichzeitig messen. Ein fertiger Stick bleibt stehen.
4. Bei Bedarf **JSON sichern** wählen. Ein neuer Durchlauf, ein Quellenwechsel oder das Verlassen des Bereichs ersetzt bzw. entfernt das Ergebnis. Der Verlauf der Ruhe- und Kompletttests enthält diese Messungen nicht.

**Abbrechen** verwirft die Teilwerte. Bei USB-Fehlern die Verbindung prüfen und bei Bedarf **Erneut suchen** wählen. Nach einem Abbruch beginnt ein neuer Test bei null.

## Werte lesen

Der **Hinweg** beginnt bei 10 % des Nennradius und endet bei 80 %. Der **Rückweg** beginnt beim Unterschreiten von 80 % und endet bei 10 %. Die Zeit am Anschlag zählt nicht mit. Die Richtung nach oben dient der Vergleichbarkeit. Der Test wertet den Radius aus und kontrolliert die Bewegungsrichtung nicht. Gleiche Richtung, gleiches Profil und gleiches Loslassen erleichtern den Vergleich.

Jeder Weg umfasst 70 Prozentpunkte. Bei einer Dauer von 70 ms ergibt sich eine mittlere Geschwindigkeit von 70 / 0,070 = 1.000 %/s. Die Karten zeigen den Median der Zeiten und den separat berechneten Median der Geschwindigkeiten. Bei zwei gültigen Werten wird jeweils deren Mittelwert angezeigt. Die Zahl der gültigen Werte steht unter jeder Kennzahl. Ein Strich bedeutet, dass dafür kein gültiger Weg vorliegt.

Die Diagramme zeigen die höchsten Radien je 50 ms für bis zu drei Sekunden. Die goldene Linie markiert 80 %. Die Zeitmessung verwendet alle eingehenden Frames und ist unabhängig von der Bildwiederholrate.

## Grenzen der Messung

- Die Achsen werden um 127,5 zentriert und durch 127,5 geteilt. Die Auslenkung entspricht der Länge des resultierenden Vektors. Ein diagonaler Ausschlag kann 100 % übersteigen. Deadzone-Ringe und Lupe ändern die Werte nicht.
- Vor dem Start jedes Versuchs und für die Wertung nach dem Loslassen muss der Radius mindestens 160 ms unter 10 % liegen. Eine dauerhaft größere Ruheabweichung verhindert die Freigabe.
- Die Zeitstempel stammen bei USB vom Mac. Zwischen den beiden Messpunkten um eine Schwelle wird linear interpoliert. Jeder gewertete Weg braucht mindestens zwei Messpunkte innerhalb des Bereichs und eine Dauer zwischen 2 und 800 ms. Eine deutliche Umkehr von mehr als acht Prozentpunkten vor Erreichen des Ziels verwirft den Weg.
- Ist ein sehr schneller Rückweg zu grob abgetastet, kann der Hinweg nach stabiler Rückkehr trotzdem zählen. Bei einer Datenlücke über 12 ms muss der laufende Versuch neu beginnen. Ungültige oder rückläufige Zeitstempel, doppelte Zeitstempel, eine Lücke über 200 ms, ein Verbindungsfehler oder mehr als 90 Sekunden Messzeit beenden den Test.

## Simulation und Export

**Simulation starten** spielt eine feste Folge künstlicher Bewegungen in Schritten von 2 ms ab. Die Vorschau gibt nur den zeitlichen Ablauf vor. Die simulierten Achsen stammen aus einer eigenen Berechnung. Die Ergebnisse enthalten weder ein USB-Profil noch eine Gerätefirmware.

Der lokale JSON-Export enthält den Testtyp `radial-10-80-v1`, die Quelle, den Startzeitpunkt, die Dauer, das Profil, die Firmware soweit bekannt und die Anzahl der Frames. Pro Stick enthält er Versuchszahl, gültige Einzelversuche und Mediane. Die Startzeiten der Wege beziehen sich auf den ersten verwendeten Frame. Ein fehlender Rückweg bleibt im Export ohne Messwert. Die App schreibt nichts auf den Controller.
