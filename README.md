# Streifen

Kleine Mac-App, die Fotos vom Fisheye (gebaut für das **Zenitar 16 mm f/2.8** an der Sony a7) entzerrt und als Panoramastreifen speichert – zum Beispiel im XPan-Format 65:24.

## Was sie kann

- **Projektion wählen:** Zylindrisch (Senkrechte gerade, klassischer Panoramalook), Normal (alle Linien gerade, Ränder stark gezogen), Panini (Mittelweg für Straßen und Architektur) oder Fisheye lassen und nur zuschneiden
- **Stärke:** stufenlos zwischen Fisheye und ganz entzerrt
- **Bildwinkel, Format** (65:24, 3:1, 2:1, 16:9, 3:2 oder eigenes), **Ausschnitt höher/tiefer, Neigung ausgleichen, Horizont drehen**
- **Vorschau** ändert sich sofort beim Schieben der Regler
- **Presets** speichern, z. B. „Straße“ oder „Landschaft“
- **Stapel-Export:** Fotos ins Fenster ziehen, „Alle exportieren“. Die Bilder landen als `… Streifen.jpg` neben dem Original. Nichts wird überschrieben, EXIF und GPS bleiben erhalten.
- **Fotos-App:** Auf Wunsch landet jeder Streifen zusätzlich in der Fotos-App, mit Datum und Ort des Originals.

## Arbeitsablauf

1. In RAW Power die RAWs entwickeln und als JPEG exportieren.
2. JPEGs in Streifen ziehen, Preset wählen oder Regler einstellen.
3. Exportieren.

Unter „Objektiv und Export“ lassen sich Brennweite, Abbildung (flächentreu/winkeltreu) und Sensor einstellen. Für das Zenitar an Kleinbild passt die Voreinstellung (16 mm, flächentreu, 36 mm). Sind Senkrechte am Rand nach dem Entzerren noch leicht gebogen, die Brennweite in kleinen Schritten verstellen.

## Installation

Unter [Releases](../../releases/latest) `Streifen.zip` laden, entpacken, `Streifen.app` in den Programme-Ordner ziehen. Beim ersten Start Rechtsklick → Öffnen (die App ist nicht bei Apple notarisiert).

## Befehlszeile

```
Streifen.app/Contents/MacOS/Streifen --preset "Straße" Foto1.jpg Foto2.jpg
Streifen.app/Contents/MacOS/Streifen --render ein.jpg aus.jpg proj=panini hfov=110 aspect=2
```

## Bauen und Tests

`./build.sh` baut die App (Universal Binary, macOS 14+). `tests/test.sh` vergleicht die Umrechnung der App mit der Python-Referenz `tests/proto.py` an einem künstlichen Fisheye-Bild und prüft, dass EXIF, GPS und Ausrichtung beim Export stimmen. GitHub Actions führt beides bei jedem Push aus.

Neuer Release: `release-notes/<Version>.md` anlegen und in `main` pushen.

MIT-Lizenz · Cheesycake Industries
