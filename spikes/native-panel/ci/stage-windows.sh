#!/usr/bin/env bash
# Collects what the panel needs to run on a machine without Swift (Git Bash): the exe, SwiftPM resource bundles
# (swift-winui's copy of the Windows App Runtime bootstrapper), and every DLL it loads that Windows doesn't ship.
# Same walk as scripts/package-windows.sh, for another binary.
#   ci/stage-windows.sh BUILD-DIR OUT-DIR
set -euo pipefail
BUILD="$1"; STAGE="$2"
SYSTEM=/c/Windows/System32
rm -rf "$STAGE"; mkdir -p "$STAGE"
cp "$BUILD/mopsy-panel-native.exe" "$STAGE/"
for r in "$BUILD"/*.resources; do [ -d "$r" ] && cp -r "$r" "$STAGE/"; done

IFS=: read -ra DIRS <<< "$PATH"
find_on_path() { for d in "${DIRS[@]}"; do [ -f "$d/$1" ] && { echo "$d/$1"; return 0; }; done; return 1; }

queue=("$STAGE/mopsy-panel-native.exe")
while [ ${#queue[@]} -gt 0 ]; do
  file="${queue[0]}"; queue=("${queue[@]:1}")
  for dll in $(llvm-objdump -p "$file" | awk '/DLL Name/ {print $3}'); do
    [ -f "$STAGE/$dll" ] && continue
    lower=$(echo "$dll" | tr '[:upper:]' '[:lower:]')
    case "$lower" in
      api-ms-win-*|ext-ms-*) continue ;;
      vcruntime*|msvcp*) src="$SYSTEM/$dll" ;;
      *)
        [ -f "$SYSTEM/$dll" ] && continue
        src=$(find_on_path "$dll") || { echo "not found: $dll (needed by $(basename "$file"))"; continue; }
        ;;
    esac
    cp "$src" "$STAGE/"; queue+=("$STAGE/$dll")
  done
done
echo "== staged files"; (cd "$STAGE" && find . -type f -exec ls -l {} + | awk '{printf "%10d  %s\n", $5, $9}' | sort -k2)
echo "== total"; du -sh "$STAGE"
echo "== exe imports"; llvm-objdump -p "$STAGE/mopsy-panel-native.exe" | awk '/DLL Name/ {print $3}' | sort
