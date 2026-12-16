#!/bin/zsh
# Vergleicht die App mit der Python-Referenz und prüft den JPEG-Export (EXIF, GPS, Ausrichtung).
set -e
cd "$(dirname "$0")/.."
BIN="Streifen.app/Contents/MacOS/Streifen"
PY="${PYTHON:-python3}"
T=$(mktemp -d)
$PY tests/proto.py fish "$T/fish.png"
fehler=0
pruefe() {
  local name="$1"; shift
  $PY tests/proto.py ref "$T/fish.png" "$T/ref_$name.png" "$@" >/dev/null
  "$BIN" --render "$T/fish.png" "$T/app_$name.png" "$@"
  echo -n "$name: "
  $PY tests/proto.py compare "$T/ref_$name.png" "$T/app_$name.png" || fehler=1
}
pruefe zyl proj=zyl
pruefe rect proj=rect
pruefe panini proj=panini
pruefe fish proj=fish
pruefe mix proj=panini strength=0.5 pitch=5 roll=2 shift=0.1 aspect=2
pruefe equidistant proj=zyl model=equidistant f=15 hfov=100 aspect=3
echo -n "Senkrechte gerade (App, zylindrisch): "
$PY tests/proto.py check "$T/app_zyl.png" || fehler=1

# JPEG mit EXIF/GPS und gedrehter Ausrichtung
sips -s format jpeg "$T/fish.png" --out "$T/foto.jpg" >/dev/null
exiftool -q -overwrite_original -Make=SONY -Model=ILCE-7 -DateTimeOriginal="2026:12:16 10:00:00" \
  -GPSLatitude=51.2277 -GPSLatitudeRef=N -GPSLongitude=6.7735 -GPSLongitudeRef=E -Orientation#=6 "$T/foto.jpg"
"$BIN" --render "$T/foto.jpg" "$T/foto-out.jpg" proj=zyl
exiftool -s -s -s -Model -DateTimeOriginal -GPSLatitude#  -GPSLongitude# -Orientation# -ImageWidth -ImageHeight "$T/foto-out.jpg" | tee "$T/meta.txt"
grep -q "ILCE-7" "$T/meta.txt" || { echo "❌ Kamera fehlt"; fehler=1; }
grep -q "2026:12:16 10:00:00" "$T/meta.txt" || { echo "❌ Datum fehlt"; fehler=1; }
grep -q "^51.2277" "$T/meta.txt" || { echo "❌ GPS fehlt"; fehler=1; }
[ "$(sed -n 5p "$T/meta.txt")" = "1" ] || { echo "❌ Ausrichtung nicht 1"; fehler=1; }
W=$(sed -n 6p "$T/meta.txt"); H=$(sed -n 7p "$T/meta.txt")
[ "$W" -gt "$H" ] || { echo "❌ Streifen ist nicht quer ($W x $H)"; fehler=1; }

# Export neben das Original, nichts überschreiben (Ordner unter $HOME, kein Temp-Ordner)
S="$HOME/streifen-test-stapel"; rm -rf "$S"; mkdir -p "$S"
cp "$T/foto.jpg" "$S/a.jpg"; cp "$T/foto.jpg" "$S/b.jpg"
defaults write io.github.cheesycakeindustries.streifen presets -data "$(printf '%s' '[{"id":"6F3C2B8E-1D2A-4E5B-9C7D-0A1B2C3D4E5F","name":"Test","e":{"projektion":"panini","staerke":1,"bildwinkel":110,"format":2,"verschieben":0,"neigung":0,"drehen":0,"brennweite":16,"modell":"flaechentreu","sensorbreite":36,"qualitaet":0.9}}]' | xxd -p | tr -d '\n')"
defaults delete io.github.cheesycakeindustries.streifen exportZiel 2>/dev/null || true
"$BIN" --preset Test "$S/a.jpg" "$S/b.jpg"
"$BIN" --preset Test "$S/a.jpg"
ls "$S"
[ -f "$S/a Streifen.jpg" ] && [ -f "$S/a Streifen 2.jpg" ] && [ -f "$S/b Streifen.jpg" ] || { echo "❌ Stapel-Export"; fehler=1; }

# Original in einem versteckten Zwischenordner (wie beim Ziehen aus Fotos) -> Bilder/Streifen
P="$HOME/Pictures/Streifen"; find "$P" -name "temp-test Streifen*.jpg" -delete 2>/dev/null || true
cp "$T/foto.jpg" "$T/temp-test.jpg"
"$BIN" --preset Test "$T/temp-test.jpg"
[ -f "$P/temp-test Streifen.jpg" ] && [ ! -f "$T/temp-test Streifen.jpg" ] || { echo "❌ Export aus Temp-Ordner landet nicht in Bilder/Streifen"; fehler=1; }

# Fester Ordner gewählt
defaults write io.github.cheesycakeindustries.streifen exportZiel eigener
defaults write io.github.cheesycakeindustries.streifen exportOrdner "$S/ziel"
"$BIN" --preset Test "$S/b.jpg"
[ -f "$S/ziel/b Streifen.jpg" ] || { echo "❌ Export in eigenen Ordner"; fehler=1; }
defaults delete io.github.cheesycakeindustries.streifen exportZiel
rm -rf "$S"

[ $fehler = 0 ] && echo "✅ Alle Tests bestanden" || { echo "❌ Tests fehlgeschlagen"; exit 1; }
