#!/bin/bash
# Finder'dan çift tıklayarak kurulu GlassDo'yu aç; mevcut oturumu kapatma.
set -euo pipefail
cd "$(dirname "$0")"

MODE="${1:-}"
if [ -n "$MODE" ] && [ "$MODE" != "--check" ]; then
  echo "Kullanım: GlassDo.command [--check]"
  exit 2
fi

for app in "/Applications/GlassDo.app" \
           "app/build-release/Build/Products/Release/GlassDo-macOS.app" \
           "app/build-debug/Build/Products/Debug/GlassDo-macOS.app"; do
  if [ -d "$app" ]; then
    bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist" 2>/dev/null || true)
    [ "$bundle_id" = "com.dadebay.GlassDo-macOS" ] || continue
    echo "GlassDo: $app"
    if [ "$MODE" != "--check" ]; then /usr/bin/open "$app"; fi
    exit 0
  fi
done

echo "GlassDo henüz kurulu veya derlenmiş değil."
echo "Xcode ile çalıştırmak için: cd \"$(pwd)/app\" && scripts/run.sh"
if [ -t 0 ] && [ "$MODE" != "--check" ]; then
  read -r -p "Kapatmak için Enter'a bas…" _reply
fi
exit 1
