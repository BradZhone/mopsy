#!/usr/bin/env bash
# Packages the Windows CLI (Git Bash, after `swift build -c release --product mopsy`): mopsy.exe and every DLL it
# loads that Windows doesn't ship, found on PATH (the Swift runtime and Foundation) or in System32 (the Visual C++
# runtime), in one folder that runs on a machine without Swift. Swift 6.1 can't link its runtime statically on
# Windows, so the DLLs travel next to the exe.
#
#   scripts/package-windows.sh VERSION [OUT-DIR]   → OUT-DIR/mopsy-VERSION-windows-x86_64.zip and .zip.sha256
set -euo pipefail

VERSION="$1"
OUT="${2:-dist}"
NAME="mopsy-$VERSION-windows-x86_64"
STAGE="$OUT/$NAME"
SYSTEM=/c/Windows/System32

rm -rf "$STAGE" "$OUT/$NAME.zip" "$OUT/$NAME.zip.sha256"
mkdir -p "$STAGE"
cp .build/release/mopsy.exe "$STAGE/"

IFS=: read -ra DIRS <<< "$PATH"
find_on_path() {
  for d in "${DIRS[@]}"; do
    if [ -f "$d/$1" ]; then echo "$d/$1"; return 0; fi
  done
  return 1
}

queue=("$STAGE/mopsy.exe")
while [ ${#queue[@]} -gt 0 ]; do
  file="${queue[0]}"
  queue=("${queue[@]:1}")
  for dll in $(llvm-objdump -p "$file" | awk '/DLL Name/ {print $3}'); do
    [ -f "$STAGE/$dll" ] && continue
    lower=$(echo "$dll" | tr '[:upper:]' '[:lower:]')
    case "$lower" in
      api-ms-win-*|ext-ms-*) continue ;;
      vcruntime*|msvcp*) src="$SYSTEM/$dll" ;;
      *)
        if [ -f "$SYSTEM/$dll" ]; then continue; fi
        src=$(find_on_path "$dll") || { echo "can't find $dll (needed by $(basename "$file"))" >&2; exit 1; }
        ;;
    esac
    cp "$src" "$STAGE/"
    queue+=("$STAGE/$dll")
  done
done

ls "$STAGE"
(cd "$OUT" && 7z a -tzip "$NAME.zip" "$NAME" > /dev/null && sha256sum "$NAME.zip" > "$NAME.zip.sha256")
echo "$OUT/$NAME.zip"
