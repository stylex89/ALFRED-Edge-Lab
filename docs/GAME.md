# Spielprofil und automatische Clipanalyse

## PS5-Clip ohne Verbindung zum Mac aufnehmen

1. Im Trainingsbereich an einer festen Stelle stehen bleiben. Eine Umgebung mit Gebäuden oder anderen klar unterscheidbaren Objekten wählen. Für die erste Aufnahme aus der Hüfte schauen.
2. Den rechten Stick ganz nach links oder rechts drücken und waagerecht halten. Nach dem Beschleunigen mindestens vier Umdrehungen mit gleichbleibendem Tempo aufnehmen. Etwa 15 Sekunden sind ein guter Anfang. Bei sehr langsamen Drehungen kann eine längere Aufnahme nötig sein.
3. Über die Create-Taste den letzten Abschnitt speichern. Im Video sollten nur die gleichmäßigen Drehungen zu sehen sein. Den Clip bei Bedarf zuschneiden. Über die Mediengalerie auf einen USB-Stick kopieren und am Mac bereitstellen. Sony erklärt [das Aufnehmen](https://www.playstation.com/de-de/support/games/capture-ps5-gameplay-screenshots/) und [den Export aus der Mediengalerie](https://www.playstation.com/de-de/support/games/ps5-media-gallery-view-screenshots/).
4. **PS5-Clip** anklicken, die im Clip verwendete Optik wählen und die Datei auf das Feld ziehen oder auswählen. Für ADS pro Optik einen eigenen Clip aufnehmen. Die Optik während der ganzen Aufnahme halten. Der Controller bleibt an der Konsole.
5. Die geschätzte Geschwindigkeit und die Zeiten für 180° und 360° ablesen. Ein Vorschlag für das Spielmenü benötigt den zur Aufnahme passenden horizontalen Wert oder ADS-Faktor. Eintragen, bestätigen und **Langsamer**, **Passt** oder **Schneller** wählen. Nur einen Wert ändern und den Versuch im Spiel wiederholen.

## Aussagekraft

Der Mac liest die Videospur einer lokalen Datei. Empfohlen sind MP4 oder MOV mit H.264 oder HEVC im Querformat, 24 bis 60 Bilder/s, bis zu 4096 × 2160 Pixel und maximal 30 Sekunden. Das tatsächlich lesbare Format hängt vom installierten macOS-Decoder ab. Das Programm überträgt keine Videos und verarbeitet keinen Ton. Die Bildmerkmale werden nach der Auswertung verworfen.

Die Analyse vergleicht Helligkeitsmuster im mittleren Bildbereich über viele Zeitabstände. Sie prüft die Richtung der horizontalen Verschiebung und die Wiederholbarkeit in drei Abschnitten. Eine Wiederkehr wird als volle Drehung interpretiert. Der Prüfbereich liegt bei 0,5 bis 6 Sekunden je Umdrehung. Aus 360° geteilt durch die jeweilige Zeit ergibt sich das Tempo. Angezeigt wird der Median der drei Schätzungen aus demselben Clip.

Gleichförmige oder symmetrische Kulissen können eine zu kurze Periode vortäuschen. Fehlende Bildstruktur, Pausen, rückwärts abgespielte oder beschleunigte Videos, Schnitte und Zoomwechsel erschweren die Messung oder verfälschen sie. Auch eine erfolgreiche Schätzung mit einer zweiten Aufnahme an einem anderen Ort prüfen. Ein Clip enthält keinen verlässlichen Beleg für den eingestellten Menüwert.

Die beiden Änderungen setzen ein zehn Prozent niedrigeres oder höheres Drehtempo als Ziel. Der Versuchswert folgt einer lokalen proportionalen Näherung. Die tatsächliche Spielkennlinie kann abweichen. Bei unklarer Bildfolge, stark schwankenden Zeiten oder einem Wert außerhalb des unterstützten Bereichs gibt es keinen neuen Versuchswert.

## Eigene Einstellungen

In **CoD-Werte → Spiel & Sticks** den Titel frei eintragen, Plattform wählen und die im Spiel verwendeten Werte eingeben. Die Vorgaben sind Beispiele. Das Sichtfeld dient zur Dokumentation. Kurven sind vereinfachte lokale Modelle. Die bisherigen Werte im Spiel sichern. Eine verlässliche Deadzone-Schätzung setzt einen gültigen USB-Kompletttest voraus. Die kleinste beobachtete Auslenkung am Anschlag hängt davon ab, wie weit der Stick tatsächlich bewegt wurde.

**ADS & Zoom** bietet einen Gesamtwert, niedrige und hohe Vergrößerung sowie 2× bis 8×. Nur die für die eigene Edition angebotenen Stufen verwenden. Jeder Faktor ist im Test eine Alternative zum Gesamtfaktor. Das Modell multipliziert die Stufen nicht miteinander. Die aktive Auswahl bestimmt auch den [Zieltest](AIM.md).

Die optionale **Stoppuhr** erlaubt getrennte manuelle Messreihen mit einer, drei oder fünf Drehungen und akzeptiert Zeiten mit Komma oder Punkt. Der Median der letzten drei Geschwindigkeiten dient als Ausgangspunkt. Eine Spannweite über 15 % des Medians oder ein gewünschter Sprung über 25 % verhindert die Schätzung.

**Lokal sichern** speichert auf diesem Mac das Spielprofil mit Eingabewerten, Optiken und Kurve. Messreihen und Vorschläge gelten für die Sitzung. Wenn du Einstellungen änderst, werden nicht mehr passende Ergebnisse verworfen. **Werteblatt → Kopieren** legt den aktuellen Plan als Text in der Zwischenablage ab. Vorschläge müssen im Spiel von Hand geprüft werden.
