#!/usr/bin/env bash
# Probe b: find ictool (Icon Composer's CLI), print its usage, render our .icon bundles to PNG.
. "$(dirname "$0")/common.sh"
L="$P/logs/b-ictool.log"
: > "$L"
R="$P/renders"
IC_APP=""
for c in "$XC/Contents/Applications/Icon Composer.app" "/Applications/Icon Composer.app"; do
  [ -d "$c" ] && { IC_APP="$c"; break; }
done

ICT=""
for c in "$IC_APP/Contents/Executables/ictool" "$(xcrun --find ictool 2>/dev/null)"; do
  [ -n "$c" ] && [ -x "$c" ] && [ -f "$c" ] && { ICT="$c"; break; }
done
if [ -z "$ICT" ] && [ -n "$IC_APP" ]; then
  ICT="$(with_timeout 30 find "$IC_APP" -maxdepth 4 -type f -iname '*ictool*' 2>/dev/null | head -1)"
fi
if [ -z "$ICT" ]; then
  ICT="$(with_timeout 60 find "$XC/Contents" -path "$XC/Contents/Developer/Platforms" -prune -o \( -type f -name ictool -print \) 2>/dev/null | head -1)"
fi
echo "ictool: ${ICT:-not found}" | tee -a "$L"
rec ICTOOL "${ICT:-not found}"
echo "== all ictool-like files" >> "$L"
[ -n "$IC_APP" ] && with_timeout 30 find "$IC_APP" -maxdepth 4 -type f \( -iname '*ictool*' -o -perm -u+x \) 2>/dev/null | head -40 >> "$L"
[ -n "$ICT" ] || { rec ICTOOL_SYNTAX none; rec RENDER_COUNT 0; exit 0; }

for a in --help -h help ""; do
  if [ -n "$a" ]; then logrun "$L" 20 "$ICT" "$a"; else logrun "$L" 20 "$ICT"; fi
done
echo "== flag-like strings in the binary" >> "$L"
strings -a "$ICT" 2>/dev/null | grep -E '^--?[a-zA-Z][a-zA-Z0-9-]+' | sort -u | head -200 >> "$L"
echo "== appearance / rendition / platform words in the binary" >> "$L"
strings -a "$ICT" 2>/dev/null | grep -E -i '^(default|light|dark|tinted|tintedlight|tinteddark|clear|clearlight|cleardark|mono|ios|macos|watchos|visionos|rendition|appearance)' | sort -u | head -80 >> "$L"

TIMEOUTS=0
# render SYNTAX ICON APPEARANCE OUT -> 0 if a PNG was written
render() {
  s="$1"; icon="$2"; app="$3"; out="$4"
  rm -f "$out"
  [ "$TIMEOUTS" -ge 2 ] && return 3
  case "$s" in
    image) logrun "$L" 40 "$ICT" "$icon" --export-image --output-file "$out" --platform iOS --rendition "$app" --width 1024 --height 1024 --scale 1 ;;
    preview) logrun "$L" 40 "$ICT" "$icon" --export-preview iOS "$app" 1024 1024 1 -45 "$out" ;;
    preview-noangle) logrun "$L" 40 "$ICT" "$icon" --export-preview iOS "$app" 1024 1024 1 "$out" ;;
  esac
  rc=$?
  if [ "$rc" -eq 142 ]; then TIMEOUTS=$((TIMEOUTS + 1)); else TIMEOUTS=0; fi
  [ -s "$out" ] && head -c 8 "$out" | grep -q PNG
}

ICON="$PROBE_SRC/AppIcon.icon"
SYN=""; DEFNAME=""
for pair in image:Default image:Light preview:Light preview:Default preview-noangle:Light; do
  s="${pair%%:*}"; a="${pair#*:}"
  if render "$s" "$ICON" "$a" "$R/full-light.png"; then SYN="$s"; DEFNAME="$a"; break; fi
done
rec ICTOOL_SYNTAX "${SYN:-none}"
rec ICTOOL_DEFAULT_NAME "${DEFNAME:-none}"
case "$SYN" in
  image) rec ICTOOL_CMD "\"$ICT\" <icon> --export-image --output-file <out.png> --platform iOS --rendition <$DEFNAME|Dark|...> --width 1024 --height 1024 --scale 1" ;;
  preview) rec ICTOOL_CMD "\"$ICT\" <icon> --export-preview iOS <$DEFNAME|Dark|...> 1024 1024 1 -45 <out.png>" ;;
  preview-noangle) rec ICTOOL_CMD "\"$ICT\" <icon> --export-preview iOS <$DEFNAME|Dark|...> 1024 1024 1 <out.png>" ;;
esac
[ -n "$SYN" ] || { rec RENDER_COUNT 0; exit 0; }

# appearance -> candidate names; the first that writes a PNG wins
WORKING=""
for spec in "dark:Dark" "tinted-light:TintedLight,Tinted Light,Tinted,Mono" "tinted-dark:TintedDark,Tinted Dark" \
            "clear-light:ClearLight,Clear Light,Clear" "clear-dark:ClearDark,Clear Dark"; do
  key="${spec%%:*}"; names="${spec#*:}"
  ok=""
  IFS=','; set -- $names; unset IFS
  for n in "$@"; do
    if render "$SYN" "$ICON" "$n" "$R/full-$key.png"; then ok="$n"; break; fi
  done
  rec "ICTOOL_NAME_$key" "${ok:-none}"
  [ -n "$ok" ] && WORKING="$WORKING $key=$ok"
done
rec ICTOOL_APPEARANCES "default=$DEFNAME$WORKING"

DARKNAME=$(grep '^ICTOOL_NAME_dark=' "$RES" | tail -1 | cut -d= -f2-)
render "$SYN" "$PROBE_SRC/AppIconOrder.icon" "$DEFNAME" "$R/order-light.png"
if [ -f "$R/order-light.png" ]; then
  c=$(python3 -I "$TOOLS/pngpix.py" "$R/order-light.png" 512,512 2>/dev/null | grep 'rgba' | head -1)
  r=$(echo "$c" | awk '{print $3}'); g=$(echo "$c" | awk '{print $4}')
  if [ -n "$r" ] && [ -n "$g" ]; then
    if [ "$r" -gt $((g + 60)) ]; then rec ORDER_RESULT "centre red ($c): FIRST group in icon.json is frontmost"
    elif [ "$g" -gt $((r + 60)) ]; then rec ORDER_RESULT "centre green ($c): LAST group in icon.json is frontmost"
    else rec ORDER_RESULT "inconclusive ($c)"; fi
  fi
fi

# pixel samples (1024 space) of the full icon: large bead, medium bead, small bead, gap, top edge, centre
PX="$P/logs/b-pixels.txt"
: > "$PX"
for f in "$R"/full-*.png "$R"/order-light.png; do
  [ -f "$f" ] || continue
  sips -g pixelWidth -g pixelHeight -g hasAlpha "$f" 2>/dev/null | tail -3 | tr -s ' \n' ' ' >> "$PX"; echo >> "$PX"
  python3 -I "$TOOLS/pngpix.py" "$f" 512,282 282,282 742,282 397,397 512,40 512,512 >> "$PX" 2>&1
done
cat "$PX" >> "$L"

# lower priority, last: min icon and the ladder (PNGs only, compare by eye)
render "$SYN" "$PROBE_SRC/AppIconMin.icon" "$DEFNAME" "$R/min-light.png"
for v in $(ls "$P/work/variants" 2>/dev/null); do
  render "$SYN" "$P/work/variants/$v/AppIcon.icon" "$DEFNAME" "$R/ladder-$v-light.png"
  [ "$DARKNAME" != none ] && render "$SYN" "$P/work/variants/$v/AppIcon.icon" "$DARKNAME" "$R/ladder-$v-dark.png"
  rec RENDER_COUNT "$(ls "$R"/*.png 2>/dev/null | grep -c .)"
done
rec RENDER_COUNT "$(ls "$R"/*.png 2>/dev/null | grep -c .)"
exit 0
