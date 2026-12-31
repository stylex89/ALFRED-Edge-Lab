# USB-Leseweg auf dem Mac

## Prüfstand

Die USB-Erkennung und der passive Empfang von Stickdaten wurden auf einem Mac mit einem DualSense Edge geprüft. Das aktuell aktive Profil und die Firmware-Serie werden nicht separat ausgelesen. Eine vollständige Messreihe mit gezielten Stickbewegungen, ein Test nach dem Anschluss mehrerer Edge-Controller und die Prüfung der Spielwirkung auf einer PS5 stehen aus.

Die automatisierten USB-Tests prüfen die Geräteauswahl, die Zeitstempel, die Behandlung verzögerter Daten und das Verhalten bei Verbindungsabbrüchen. Sie verwenden ausschließlich künstliche Daten und öffnen keinen HID-Manager.

## Verbinden und erneut suchen

1. Einen DualSense Edge mit einem USB-Datenkabel verbinden und in der App **USB** wählen. Die Simulation startet keine Gerätesuche.
2. Auf **DualSense Edge verbunden** warten. Die App zeigt diesen Status erst nach dem ersten gültigen Eingabepaket. Erst dann lässt sich ein Ruhe- oder Kompletttest starten.
3. Bei mehreren erkannten USB-Edges nur den gewünschten Controller angeschlossen lassen. Die App beendet den bisherigen Lesevorgang, solange die Auswahl mehrdeutig ist. Sobald ein einzelner Edge übrig bleibt, versucht sie, ihn über ein neues HID-Geräteobjekt zu öffnen, und prüft die Kennungen erneut.
4. Bei fehlendem Signal das Kabel prüfen, gegebenenfalls andere Controller-Apps schließen und **Erneut suchen** wählen. Damit startet eine neue USB-Sitzung. Fertige Ergebnisse bleiben im Verlauf der laufenden App erhalten. Einen unterbrochenen Test bitte neu starten.

## Was die App liest

Die App startet den Leseweg erst mit `EdgeUSBMonitor.start()`. Der IOHID-Manager beobachtet Sony-Gamepads mit der Option `independentDevices`. Der Monitor öffnet eine Schnittstelle ohne Exklusivzugriff, wenn genau ein erkanntes Gamepad zu VID `054C`, PID `0DF2` und Transport `USB` passt. Andere Sony-Modelle und ein Edge über Bluetooth können Hinweise auslösen. Sie werden dabei nicht geöffnet. Die Kennungen allein belegen keine Originalität des Geräts. [Sony-Kennungen im Linux-Kernel](https://github.com/torvalds/linux/blob/master/drivers/hid/hid-ids.h) und [Unterscheidung des Edge im PlayStation-Treiber](https://github.com/torvalds/linux/blob/master/drivers/hid/hid-playstation.c).

| Quelle | Prüfung | Übernommene Daten |
|---|---|---|
| USB-Eingabepaket | 64 Byte, Callback-ID und erstes Byte jeweils `01` | Bytes 1–4 als LX, LY, RX, RY, je 0 bis 255. Zeitpunkt am Mac in monotonen Sekunden beim Empfang im Callback. |
| Einmaliger Feature-Lesezugriff beim Öffnen | `IOHIDDeviceGetReport` für ID `20` hex, 64 Byte, erstes Byte `20` hex | Firmware als UInt32 ab Byte 28 und separate Update-Version als UInt16 ab Byte 44, jeweils Little Endian. Ungültige oder unbekannte Werte werden ausgelassen. |

Bytezählung ab 0 einschließlich Report-ID. Die vier Achsen liegen in der Eingabeansicht des WebHID-Tools ab Offset 0, da dort die Report-ID separat vorliegt. Für die Mac-Version wurden die Protokollfelder mit [hid-playstation.c](https://github.com/torvalds/linux/blob/master/drivers/hid/hid-playstation.c) abgeglichen, insbesondere mit `dualsense_input_report`, `dualsense_parse_report` und `dualsense_get_firmware_info`. Der [macOS-Code von HIDAPI](https://github.com/libusb/hidapi/blob/master/mac/hid.c) dokumentiert die Behandlung nummerierter Reports beim Lesen. Zur Gerätelebensdauer und den Callback-Puffern dienten die installierten Apple-SDK-Header `IOHIDManager.h` und `IOHIDDevice.h` sowie Apples [Geräteschnittstelle](https://github.com/apple-oss-distributions/IOKitUser/blob/main/hid.subproj/IOHIDDevice.h) und [Implementierung des HID-Managers](https://github.com/apple-oss-distributions/IOKitUser/blob/main/hid.subproj/IOHIDManager.c).

Es gibt keinen Geräte-Schreibpfad. Die Messung kann ohne bekannte Firmware fortgesetzt werden. Die App verwendet keine voreingestellte Zielversion als Messergebnis. Zeiten beschreiben die vom Mac beobachtete Zustellung. Sie geben weder die physische Abtastrate im Stick noch die Reaktionszeit im Spiel an.

## Zustände und Abbruch

- **Ungültige Eingaben.** Pakete mit falscher ID oder Länge sowie nicht endliche, negative, doppelte oder rückläufige Zeitstempel liefern keine Probe. Die letzte gültige Zeit bleibt auch bei einer Störung die Untergrenze für den nächsten Eingang desselben Lesers.
- **Verzögerte Zustellung.** Die App bündelt Ereignisse für die Oberfläche. Wenn beim Eintreffen einer Probe bereits 256 Ereignisse warten oder die älteste Probe bei Übergabe mehr als 200 ms alt ist, verwirft sie den Rückstau und meldet die Unterbrechung. Die 200 ms beziehen sich hier auf die Wartezeit im Mac.
- **Ausbleibende Meldungen.** Nach einer Sekunde ohne Daten meldet der Monitor die Verbindung als inaktiv. Die Prüfung läuft alle 250 ms und zusätzlich beim nächsten gültigen Paket. Frische Daten können die Liveanzeige wieder aktivieren. Der Monitor öffnet das Gerät dabei nicht in einer Wiederholungsschleife.
- **Abziehen und Wechsel.** Beim Entfernen oder Wechseln des Geräts beendet die App den alten Lesevorgang. Die Kennung des Lesers und die Sitzung des Monitors verhindern, dass verspätete Pakete der nächsten Verbindung zugerechnet werden. Ein explizites `stop()` beendet die Zustellung ohne zusätzlichen Callback.
- **Laufende Messung.** Bei `searching` oder `unavailable` verwirft die App den laufenden Test und löscht die Liveanzeige. Daten vor und nach einer Unterbrechung fließen damit in getrennte Messungen ein.
