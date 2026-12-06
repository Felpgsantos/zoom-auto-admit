#!/bin/bash
# Compila o Zoom Auto Admit e gera build/ZoomAutoAdmit.app
# Requer as Command Line Tools da Apple:  xcode-select --install
set -euo pipefail
cd "$(dirname "$0")"

APP="build/ZoomAutoAdmit.app"
BIN="$APP/Contents/MacOS/ZoomAutoAdmit"

if ! command -v swiftc >/dev/null 2>&1; then
  echo "Faltam as Command Line Tools. Rode:  xcode-select --install" >&2
  exit 1
fi

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

echo "Compilando…"
ARCHS=()
for arch in arm64 x86_64; do
  if swiftc -O -target "$arch-apple-macos12.0" Sources/main.swift -o "build/ZoomAutoAdmit-$arch" 2>"build/$arch.log"; then
    ARCHS+=("build/ZoomAutoAdmit-$arch")
  else
    echo "  (sem suporte a $arch neste Mac — normal; o app sai só para a arquitetura desta máquina)"
  fi
done
if [ ${#ARCHS[@]} -eq 0 ]; then
  echo "Falha na compilação:" >&2
  cat build/*.log >&2
  exit 1
fi
lipo -create "${ARCHS[@]}" -output "$BIN"
rm -f build/ZoomAutoAdmit-arm64 build/ZoomAutoAdmit-x86_64

# Assinatura local (ad-hoc): suficiente para rodar na própria máquina.
codesign --force --sign - "$APP"

echo "Pronto: $APP ($(lipo -archs "$BIN"))"
