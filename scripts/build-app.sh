#!/bin/bash
# Builds dist/Bolo.app and dist/Bolo.zip. Usage: scripts/build-app.sh [version]
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:-0.1.0}"
app=dist/Bolo.app

scripts/swift.sh build -c release --arch arm64
bin="$(scripts/swift.sh build -c release --arch arm64 --show-bin-path)"
rm -rf dist
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks"
cp "$bin/Bolo" "$app/Contents/MacOS/Bolo"
cp -R "$bin/whisper.framework" "$app/Contents/Frameworks/"
# Debug info holds full source paths, which include the Mac's username.
strip -S -x "$app/Contents/MacOS/Bolo"
xattr -cr "$app"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>io.github.bolo-dictation.Bolo</string>
  <key>CFBundleName</key><string>Bolo</string>
  <key>CFBundleExecutable</key><string>Bolo</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>13.3</string>
  <key>LSUIElement</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>Bolo turns your speech into text on this Mac. Audio is never saved or sent anywhere.</string>
</dict></plist>
P

# One self-signed certificate, reused for every build, lets macOS keep the app's permissions
# across updates. It lives in its own keychain on this Mac and is never committed.
dir="$HOME/.config/bolo-signing"; kc="$dir/bolo.keychain-db"
if [ ! -f "$kc" ]; then
  mkdir -p "$dir"; chmod 700 "$dir"
  (umask 077; openssl rand -hex 24 > "$dir/password")
  tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -subj "/CN=Bolo Self-Signed" \
    -keyout "$tmp/k.pem" -out "$tmp/c.pem" -addext "keyUsage=critical,digitalSignature" \
    -addext "extendedKeyUsage=critical,codeSigning" 2>/dev/null
  /usr/bin/openssl pkcs12 -export -inkey "$tmp/k.pem" -in "$tmp/c.pem" -out "$tmp/i.p12" -passout pass:tmp
  security create-keychain -p "$(cat "$dir/password")" "$kc"
  security import "$tmp/i.p12" -k "$kc" -P tmp -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple: -s -k "$(cat "$dir/password")" "$kc" >/dev/null
fi
security unlock-keychain -p "$(cat "$dir/password")" "$kc"
id="$(security find-identity -p codesigning "$kc" | awk '/Bolo Self-Signed/{print $2; exit}')"
[ -n "$id" ] || { echo "Signing certificate not found in $kc" >&2; exit 1; }
# codesign only sees keychains on the user's search list, so add this one and then put the list back.
old=()
while IFS= read -r k; do old+=("$k"); done < <(security list-keychains -d user | sed -E 's/^ *"(.*)"$/\1/' | grep -vxF "$kc")
restore() { security list-keychains -d user -s ${old[@]+"${old[@]}"}; [ -z "${tmp:-}" ] || rm -rf "$tmp"; }
trap restore EXIT
security list-keychains -d user -s ${old[@]+"${old[@]}"} "$kc"
codesign --force --keychain "$kc" --options runtime --sign "$id" "$app/Contents/Frameworks/whisper.framework"
# The hardened runtime stops other programs loading code into Bolo to borrow its permissions.
codesign --force --keychain "$kc" --options runtime --entitlements scripts/Bolo.entitlements --sign "$id" "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --norsrc --noextattr --keepParent "$app" dist/Bolo.zip
for word in "$USER" "$HOME" "$(scutil --get LocalHostName 2>/dev/null || hostname -s)"; do
  if grep -rqaiF -- "$word" "$app"; then
    rm -f dist/Bolo.zip
    echo "Stopped: the app contains this Mac's personal details ($word)." >&2; exit 1
  fi
done
(cd dist && shasum -a 256 Bolo.zip | tee Bolo.zip.sha256)
