#!/bin/bash
# Bolo installer. Installs for the current user only and never uses sudo.
#   install.sh              install or update
#   install.sh --check      report whether this Mac can run Bolo; changes nothing
#   install.sh --uninstall  remove the app and speech models, keep your dictionary
set -euo pipefail

# Everything is inside main, so a download cut off halfway runs nothing.
main() {

REPO="risesh/bolo"
APP="$HOME/Applications/Bolo.app"
CERT="d3ce89a61abe1efe2d06294d3d73649928b381c2"   # fingerprint of the signing certificate
ID="io.github.bolo-dictation.Bolo"
DATA="$HOME/Library/Application Support/Bolo"
MODELS="$DATA/models"
RELEASE="https://github.com/$REPO/releases/latest/download"

# Pinned to exact revisions, so a changed upload is rejected.
EN="https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1"
HI="https://huggingface.co/Marquestra/Whisper-Hindi2Hinglish-Apex-GGML/resolve/d1de3ff618856e5675c47d3158ca820506fb4d9e"

say() { printf '%s\n' "$*"; }
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
sum() { shasum -a 256 "$1" | cut -d' ' -f1; }

mem=$(( $(sysctl -n hw.memsize) / 1073741824 ))
if [ "$mem" -gt 12 ]; then
  need=3
  FILES=(
    "$EN/ggml-large-v3-turbo-q8_0.bin 317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1"
    "$HI/ggml-apex-hinglish-q8_0.bin bef6d9d571e9e7bd3cd2ebba8b2d5c9cc4731e210d6750ae6a9c621a87e60d4c"
  )
else
  need=2
  FILES=(
    "$EN/ggml-large-v3-turbo-q5_0.bin 394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2"
    "$HI/ggml-apex-hinglish-q5_0.bin 9d877151b15cec1feb9110cfbc0a3162cf377bcc0ab1935174226f461cf60f13"
  )
fi
FILES+=("$EN/ggml-base-q5_1.bin 422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898")

check() {
  ok=0
  row() { printf '  %-4s %-14s %s\n' "$1" "$2" "$3"; if [ "$1" = NO ]; then ok=1; fi; }
  if [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ]; then row ok Chip "$(sysctl -n machdep.cpu.brand_string)"
  else row NO Chip "Bolo needs Apple Silicon (M1 or newer)"; fi
  if [ "$mem" -ge 8 ]; then row ok Memory "$mem GB"; else row NO Memory "$mem GB, needs 8 GB"; fi
  v="$(sw_vers -productVersion)"; major="${v%%.*}"; rest="${v#*.}"; minor="${rest%%.*}"; [ "$rest" != "$v" ] || minor=0
  if [ "$major" -gt 13 ] || { [ "$major" -eq 13 ] && [ "$minor" -ge 3 ]; }; then row ok macOS "$v"
  else row NO macOS "$v, needs 13.3 or newer"; fi
  free=$(( $(df -k "$HOME" | awk 'END{print $4}') / 1048576 ))
  if [ "$free" -ge "$need" ]; then row ok "Disk space" "$free GB free"; else row NO "Disk space" "$free GB free, needs $need GB"; fi
  for h in github.com huggingface.co; do
    if curl -fsSIL --max-time 15 -o /dev/null "https://$h"; then row ok Network "$h"; else row NO Network "can't reach $h; it may be blocked"; fi
  done
  if profiles status -type enrollment 2>/dev/null | grep -q 'MDM enrollment: Yes'; then
    row note "Managed Mac" "Ask IT before installing. Bolo uses the microphone and Accessibility."
  fi
  return $ok
}

quit_app() {
  pgrep -f "$APP/Contents/MacOS/Bolo" >/dev/null || return 0
  pkill -TERM -f "$APP/Contents/MacOS/Bolo" || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -f "$APP/Contents/MacOS/Bolo" >/dev/null || return 0; sleep 0.5; done
  die "Bolo is still running. Quit it from the menu bar and try again."
}

case "${1:-}" in
  --check)
    say "Checking this Mac:"
    if check; then say "Ready to install."; else say "Bolo can't be installed until the items marked NO are fixed."; exit 1; fi
    exit 0 ;;
  --uninstall)
    quit_app
    rm -rf "$APP" "$DATA"
    tccutil reset All "$ID" >/dev/null 2>&1 || true
    say "Bolo is removed. Your settings and dictionary are still in ~/.config/bolo; delete that folder to remove them too."
    exit 0 ;;
  ""|--update) ;;
  *) die "Unknown option $1. Use --check, --update or --uninstall." ;;
esac

say "Checking this Mac:"
check || die "Fix the items marked NO and run this again."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

say "Downloading Bolo"
if [ -n "${BOLO_ZIP:-}" ]; then
  cp "$BOLO_ZIP" "$tmp/Bolo.zip"   # local build, for testing
else
  curl -fL --progress-bar -o "$tmp/Bolo.zip" "$RELEASE/Bolo.zip"
  curl -fsSL -o "$tmp/sum" "$RELEASE/Bolo.zip.sha256"
  [ "$(sum "$tmp/Bolo.zip")" = "$(cut -d' ' -f1 "$tmp/sum")" ] || die "The download is damaged. Run this again."
fi
ditto -x -k "$tmp/Bolo.zip" "$tmp/app"
codesign --verify --deep --strict -R "=certificate leaf = H\"$CERT\"" "$tmp/app/Bolo.app" ||
  die "This app wasn't signed by Bolo's author. Nothing was installed."

mkdir -p "$MODELS"
for f in "${FILES[@]}"; do
  url="${f% *}"; want="${f##* }"; name="${url##*/}"; out="$MODELS/$name"
  if [ -f "$out" ] && [ "$(sum "$out")" = "$want" ]; then say "Already have $name"; continue; fi
  say "Downloading $name"
  curl -fL --progress-bar -C - -o "$out.part" "$url" || die "Download failed. Run this again to resume."
  if [ "$(sum "$out.part")" != "$want" ]; then rm -f "$out.part"; die "$name doesn't match its checksum. Run this again."; fi
  mv -f "$out.part" "$out"
done

quit_app
mkdir -p "$HOME/Applications"
rm -rf "$APP"
ditto "$tmp/app/Bolo.app" "$APP"
[ -n "${BOLO_NO_OPEN:-}" ] || open "$APP"
say "Installed in ~/Applications. Look for the waveform icon in your menu bar."
}

main "$@"
