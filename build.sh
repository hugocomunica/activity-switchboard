#!/bin/zsh
# Compila la app y crea "Centralita de Actividad.app" en esta carpeta.
set -e
cd "$(dirname "$0")"
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)"
APP="Centralita de Actividad.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/CentralitaActividad" "$APP/Contents/MacOS/"
cp -R Recursos/*.lproj "$APP/Contents/Resources/"     # idiomas: macOS elige el del sistema
# Icono: se genera en todos los tamaños a partir de un PNG de 1024x1024.
if [ -f Recursos/icono.png ]; then
  SET="$(mktemp -d)/icono.iconset"; mkdir -p "$SET"
  for s in 16 32 128 256 512; do
    sips -z $s $s Recursos/icono.png --out "$SET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) Recursos/icono.png --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$SET" -o "$APP/Contents/Resources/icono.icns"
  rm -rf "$(dirname "$SET")"
fi
strip -x "$APP/Contents/MacOS/CentralitaActividad" 2>/dev/null || true
# Componente del ventilador: la app lo instala solo si se elige el modo Manual.
cp "$BIN/CentralitaVentilador" Recursos/ventilador.sh "$APP/Contents/Resources/"
strip -x "$APP/Contents/Resources/CentralitaVentilador" 2>/dev/null || true
codesign --force --sign - -i app.centralita.ventilador "$APP/Contents/Resources/CentralitaVentilador"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleName</key><string>Centralita de Actividad</string>
  <key>CFBundleDisplayName</key><string>Centralita de Actividad</string>
  <key>CFBundleIdentifier</key><string>app.centralita.actividad</string>
  <key>CFBundleExecutable</key><string>CentralitaActividad</string>
  <key>CFBundleIconFile</key><string>icono</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.4</string>
  <key>CFBundleVersion</key><string>4</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP"
echo "Lista: $(pwd)/$APP ($(du -sh "$APP" | cut -f1))"
