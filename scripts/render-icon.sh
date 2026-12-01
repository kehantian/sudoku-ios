#!/usr/bin/env bash
# Usage: scripts/render-icon.sh [<AppIcon.icon>] [<output dir>] [<built Sudoku.app>]
# Renders the Icon Composer document with Apple's ictool (inside Xcode 26's Icon Composer.app) at 1024 px for
# Default, Dark, TintedLight, TintedDark, ClearLight and ClearDark, into <output dir> (default icon-renders).
# Optionally copies the flattened icon PNGs and the Assets.car rendition list from a built app.
# Never fails: every problem is a warning, and <output dir>/README.txt lists what worked. Exits 0.
# Known from the I1 probe (Xcode 26.6): ictool exits 0 and prints "{ }" even for rendition names it may not
# know, so success means "a non-empty PNG was written", and renders identical to Default are flagged.
# macOS /bin/bash 3.2 compatible.
set -u

ICON="${1:-App/AppIcon.icon}"
OUT="${2:-icon-renders}"
APP="${3:-}"
SIZE=1024
# Up to 13 ictool calls must fit the 6-minute CI step: 13 x 20 s = 260 s.
PER_CALL_SECONDS=20
# Tint for the tinted renditions. The usage text shows a single number (--tint-color 0.25 --tint-strength 0.75);
# assumed to be a hue in 0-1, so 0.61 is about the app's accent blue (#2F6FED, hue 220 degrees).
TINT_COLOR="0.61"
TINT_STRENGTH="0.75"

mkdir -p "$OUT"
LOG="$OUT/render.log"
README="$OUT/README.txt"
: >"$LOG"
# Report lines for README.txt (not LINES: bash may reset that from the terminal size).
NOTES=""
# note <text>: records a result and rewrites README.txt at once, so a step timeout still leaves a README.
note() { NOTES="${NOTES}$1"$'\n'; echo "render-icon: $1"; write_readme; }

write_readme() {
  {
    echo "App icon renders (scripts/render-icon.sh)"
    echo "Source: $ICON"
    echo "ictool: ${ICTOOL:-not found}"
    echo "Size: ${SIZE}x${SIZE} px, scale 1, platform iOS. Tinted renditions: --tint-color $TINT_COLOR --tint-strength $TINT_STRENGTH (if accepted)."
    echo
    printf '%s' "$NOTES"
    echo
    echo "ok = ictool wrote a non-empty PNG. 'same as Default' = byte-identical to icon-Default.png, so the"
    echo "rendition name was probably not recognised. Full command output: render.log."
  } >"$README"
}

# run_bounded <seconds> <command...>: runs the command with a wall-clock limit (macOS has no timeout(1)).
run_bounded() {
  local secs="$1"
  shift
  if command -v perl >/dev/null 2>&1; then
    perl -e 'alarm shift @ARGV; exec @ARGV or exit 127' "$secs" "$@"
  else
    "$@"
  fi
}

# Locate ictool in the selected Xcode, then in any Xcode under /Applications.
ICTOOL=""
DEV_DIR=$(xcode-select -p 2>/dev/null || true)
if [ -n "$DEV_DIR" ]; then
  XCODE_APP=$(dirname "$(dirname "$DEV_DIR")")
  CANDIDATE="$XCODE_APP/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
  if [ -x "$CANDIDATE" ]; then
    ICTOOL="$CANDIDATE"
  fi
fi
if [ -z "$ICTOOL" ] && [ -d /Applications ]; then
  ICTOOL=$(find /Applications -maxdepth 7 -type f -path "*/Icon Composer.app/Contents/Executables/ictool" 2>/dev/null | head -1)
fi

if [ ! -d "$ICON" ]; then
  note "icon document not found: $ICON (no renders)"
elif [ -z "$ICTOOL" ]; then
  note "ictool not found (needs Xcode 26 with Icon Composer.app); no renders"
else
  echo "ictool: $ICTOOL" >>"$LOG"
  run_bounded 20 "$ICTOOL" --version >>"$LOG" 2>&1 || true

  # render <rendition> <output name> [extra args...]: one ictool call; 0 if a non-empty PNG was written.
  render() {
    local rendition="$1" name="$2"
    shift 2
    local file="$OUT/icon-$name.png"
    rm -f "$file"
    {
      echo
      echo "\$ ictool $ICON --export-image --output-file $file --platform iOS --rendition $rendition --width $SIZE --height $SIZE --scale 1 $*"
    } >>"$LOG"
    run_bounded "$PER_CALL_SECONDS" "$ICTOOL" "$ICON" --export-image --output-file "$file" --platform iOS \
      --rendition "$rendition" --width "$SIZE" --height "$SIZE" --scale 1 "$@" >>"$LOG" 2>&1
    echo "[exit $?]" >>"$LOG"
    [ -s "$file" ]
  }

  # attempt <output name> <rendition alternatives separated by |> [tint]: tries each alternative, with the tint
  # flags first when asked and then without them, until one writes a PNG that differs from Default. A PNG that is
  # identical to Default is kept aside and used only if no alternative gives a different one.
  attempt() {
    local name="$1" alternatives="$2" tint="${3:-}"
    local file="$OUT/icon-$name.png"
    local aside="$OUT/.aside-$name.png"
    local aside_how=""
    local alt how
    rm -f "$aside"
    for alt in $(echo "$alternatives" | tr '|' ' '); do
      how=""
      if [ -n "$tint" ] && render "$alt" "$name" --tint-color "$TINT_COLOR" --tint-strength "$TINT_STRENGTH"; then
        how="$alt (tint $TINT_COLOR/$TINT_STRENGTH)"
      elif render "$alt" "$name"; then
        how="$alt"
      fi
      if [ -n "$how" ]; then
        if [ "$name" != "Default" ] && [ -s "$OUT/icon-Default.png" ] && cmp -s "$file" "$OUT/icon-Default.png"; then
          if [ -z "$aside_how" ]; then
            mv -f "$file" "$aside"
            aside_how="$how"
          else
            rm -f "$file"
          fi
        else
          rm -f "$aside"
          report "$name" "$how"
          return 0
        fi
      fi
    done
    if [ -n "$aside_how" ] && [ -s "$aside" ]; then
      mv -f "$aside" "$file"
      report "$name" "$aside_how"
      return 0
    fi
    note "FAILED  $name: no PNG from rendition(s) $alternatives"
    return 0
  }

  report() {
    local name="$1" how="$2"
    local file="$OUT/icon-$name.png"
    local same=""
    if [ "$name" != "Default" ] && [ -s "$OUT/icon-Default.png" ] && cmp -s "$file" "$OUT/icon-Default.png"; then
      same=" (same as Default: rendition probably not recognised)"
    fi
    note "ok      $name: icon-$name.png from --rendition $how, $(wc -c <"$file" | tr -d ' ') bytes$same"
  }

  attempt Default "Default|Light"
  attempt Dark "Dark|DefaultDark"
  attempt TintedLight "TintedLight|Tinted" tint
  attempt TintedDark "TintedDark" tint
  attempt ClearLight "ClearLight|Clear"
  attempt ClearDark "ClearDark"
fi

# Optional: what the build actually put into the app.
if [ -n "$APP" ]; then
  if [ -d "$APP" ]; then
    mkdir -p "$OUT/built"
    COPIED=0
    for png in "$APP"/AppIcon*.png; do
      if [ -f "$png" ]; then
        cp "$png" "$OUT/built/" && COPIED=$((COPIED + 1))
      fi
    done
    note "built app: copied $COPIED flattened AppIcon*.png file(s) from $APP to built/"
    if [ -s "$APP/Assets.car" ] && command -v xcrun >/dev/null 2>&1; then
      if xcrun assetutil --info "$APP/Assets.car" >"$OUT/built/assetutil.json" 2>>"$LOG"; then
        python3 -I - "$OUT/built/assetutil.json" >"$OUT/built/renditions.txt" 2>>"$LOG" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
for e in data:
    if isinstance(e, dict) and e.get("Name") == "AppIcon" and e.get("AssetType") == "Icon Image":
        print("%s %s %sx%s %s" % (e.get("Appearance") or "UIAppearanceAny", e.get("Idiom"),
                                   e.get("PixelWidth"), e.get("PixelHeight"), e.get("RenditionName")))
PY
        RENDITIONS=$(cat "$OUT/built/renditions.txt")
        note "built app: $(echo "$RENDITIONS" | grep -c . | tr -d ' ') AppIcon 'Icon Image' rendition(s) listed in built/renditions.txt (assetutil cannot export the pixels)"
      else
        note "built app: assetutil --info failed (see render.log)"
      fi
    fi
  else
    note "built app not found: $APP"
  fi
fi

write_readme
echo "render-icon: wrote $README"
exit 0
