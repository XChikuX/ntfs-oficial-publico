#!/bin/bash
# Builds the app (app/) and assembles build/out/NTFS Oficial.app with an ad-hoc signature.
# Does not copy to /Applications or install anything (the installer takes care of that later).
set -euo pipefail
source "$(dirname "$0")/config.sh"

NOME_APP="NTFS Oficial"
APP="${SAIDA}/${NOME_APP}.app"
ID_APP="${IDENTIFICADOR}.app"

echo "==> Compilando o app (release, universal: ${ARQUITETURAS_USUARIO})"
ARGS_ARQ=(); for ARQ in ${ARQUITETURAS_USUARIO}; do ARGS_ARQ+=(--arch "${ARQ}"); done
( cd "${RAIZ}/app" && swift build -c release "${ARGS_ARQ[@]}" )
# With several --arch the executable comes out in .build/apple/Products/Release, not in .build/release
BIN="$(cd "${RAIZ}/app" && swift build -c release "${ARGS_ARQ[@]}" --show-bin-path)/NTFSOficial"
[ -x "${BIN}" ] || { echo "ERROR: executable not found in ${BIN}"; exit 1; }

echo "==> Montando ${APP}"
rm -rf "${APP}"
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
cp "${BIN}" "${APP}/Contents/MacOS/NTFSOficial"

# Identity resources (app icon, menu bar symbol and the colored sidebar symbol).
# They go in Contents/Resources and the app loads them from Bundle.main (no SwiftPM resources).
for arquivo in AppIcon.icns BarraTemplate.png BarraTemplate@2x.png simbolo-colorido.png; do
  [ -f "${RAIZ}/identidade/${arquivo}" ] || { echo "ERROR: missing identidade/${arquivo}"; exit 1; }
  cp "${RAIZ}/identidade/${arquivo}" "${APP}/Contents/Resources/${arquivo}"
done

cat > "${APP}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key><string>${ID_APP}</string>
	<key>CFBundleName</key><string>${NOME_APP}</string>
	<key>CFBundleDisplayName</key><string>${NOME_APP}</string>
	<key>CFBundleExecutable</key><string>NTFSOficial</string>
	<key>CFBundleIconFile</key><string>AppIcon</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>${VERSAO}</string>
	<key>CFBundleVersion</key><string>${VERSAO}</string>
	<key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
	<key>CFBundleLocalizations</key><array><string>pt-BR</string><string>en</string></array>
	<key>LSUIElement</key><true/>
	<key>NSSupportsAutomaticTermination</key><false/>
	<key>NSSupportsSuddenTermination</key><false/>
	<key>LSMinimumSystemVersion</key><string>14.0</string>
	<key>NSHumanReadableCopyright</key><string>Daniel Manske</string>
	<key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

plutil -lint "${APP}/Contents/Info.plist"
codesign -f -s "${ASSINATURA}" --deep "${APP}"
echo "==> Pronto: ${APP}"
