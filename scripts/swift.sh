#!/bin/bash
# Runs `swift` with the project's settings. Usage: scripts/swift.sh build|test [args]
# Some Command Line Tools upgrades leave stale files behind that break every build.
# If they are present, this uses clean copies in .build and leaves the system alone.
set -euo pipefail
cd "$(dirname "$0")/.."
clt=/Library/Developer/CommandLineTools
flags=()
if [ "$(xcode-select -p)" = "$clt" ]; then
  fix="$PWD/.build/toolchain-fix"
  if ls "$clt"/usr/lib/swift/pm/ManifestAPI/PackageDescription.swiftmodule/*.private.swiftinterface >/dev/null 2>&1; then
    if [ ! -d "$fix/pm" ]; then
      mkdir -p "$fix"
      cp -R "$clt/usr/lib/swift/pm" "$fix/pm"
      rm -f "$fix"/pm/ManifestAPI/PackageDescription.swiftmodule/*.private.swiftinterface
    fi
    export SWIFTPM_CUSTOM_LIBS_DIR="$fix/pm"
  fi
  inc="$clt/usr/include/swift"
  if [ -f "$inc/module.modulemap" ] && [ -f "$inc/bridging.modulemap" ]; then
    mkdir -p "$fix"
    : > "$fix/empty.modulemap"
    cat > "$fix/overlay.yaml" <<Y
{ "version": 0, "case-sensitive": "false", "roots": [ { "type": "directory", "name": "$inc", "contents": [
  { "type": "file", "name": "module.modulemap", "external-contents": "$fix/empty.modulemap" } ] } ] }
Y
    flags=(-Xswiftc -vfsoverlay -Xswiftc "$fix/overlay.yaml" -Xcc -ivfsoverlay -Xcc "$fix/overlay.yaml")
  fi
fi
cmd="$1"; shift
exec swift "$cmd" ${flags[@]+"${flags[@]}"} "$@"
