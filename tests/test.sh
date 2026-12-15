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

# Export neben das Original, nichts überschreiben
mkdir -p "$T/stapel"; cp "$T/foto.jpg" "$T/stapel/a.jpg"; cp "$T/foto.jpg" "$T/stapel/b.jpg"
defaults write io.github.cheesycakeindustries.streifen presets -data "$(printf '%s' '[{"id":"6F3C2B8E-1D2A-4E5B-9C7D-0A1B2C3D4E5F","name":"Test","e":{"projektion":"panini","staerke":1,"bildwinkel":110,"format":2,"verschieben":0,"neigung":0,"drehen":0,"brennweite":16,"modell":"flaechentreu","sensorbreite":36,"qualitaet":0.9}}]' | xxd -p | tr -d '\n')" 2>/dev/null || true
"$BIN" --preset Test "$T/stapel/a.jpg" "$T/stapel/b.jpg"
"$BIN" --preset Test "$T/stapel/a.jpg"
ls "$T/stapel"
[ -f "$T/stapel/a Streifen.jpg" ] && [ -f "$T/stapel/a Streifen 2.jpg" ] && [ -f "$T/stapel/b Streifen.jpg" ] || { echo "❌ Stapel-Export"; fehler=1; }

[ $fehler = 0 ] && echo "✅ Alle Tests bestanden" || { echo "❌ Tests fehlgeschlagen"; exit 1; }
