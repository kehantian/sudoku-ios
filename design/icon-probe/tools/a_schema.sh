#!/usr/bin/env bash
# Probe a: sample .icon bundles inside Xcode, and the icon.json key vocabulary from Icon Composer / actool binaries.
. "$(dirname "$0")/common.sh"
L="$P/logs/a-schema.log"
: > "$L"
echo "Xcode: $XC" | tee -a "$L"
rec XCODE "$XC"
rec XCODE_VERSION "$(xcodebuild -version 2>/dev/null | tr '\n' ' ')"

# 1. Icon Composer.app
IC_APP=""
for c in "$XC/Contents/Applications/Icon Composer.app" "/Applications/Icon Composer.app"; do
  [ -d "$c" ] && { IC_APP="$c"; break; }
done
if [ -z "$IC_APP" ]; then
  IC_APP="$(with_timeout 30 find "$XC/Contents/Applications" /Applications -maxdepth 3 -type d -name 'Icon Composer*.app' 2>/dev/null | head -1)"
fi
rec ICON_COMPOSER_APP "${IC_APP:-not found}"
echo "== Icon Composer.app: ${IC_APP:-not found}" >> "$L"
if [ -n "$IC_APP" ]; then
  ls -la "$IC_APP/Contents" "$IC_APP/Contents/MacOS" "$IC_APP/Contents/Executables" "$IC_APP/Contents/Frameworks" >> "$L" 2>&1
  plutil -p "$IC_APP/Contents/Info.plist" 2>/dev/null | grep -E 'CFBundleShortVersionString|CFBundleVersion|CFBundleIdentifier|UTType|icon' >> "$L"
  # document types the app declares (the UTI of .icon)
  plutil -p "$IC_APP/Contents/Info.plist" > "$P/logs/a-iconcomposer-info.plist.txt" 2>&1
fi

# 2. sample bundles. Platforms/ holds SDK headers and is skipped to keep find bounded.
with_timeout 50 find "$XC/Contents" -path "$XC/Contents/Developer/Platforms" -prune -o \
  \( -type d -name '*.icon' -print \) 2>/dev/null > "$P/logs/a-icon-bundles.txt"
with_timeout 30 find "$XC/Contents" -path "$XC/Contents/Developer/Platforms" -prune -o \
  \( -type f -name 'icon.json' -print \) 2>/dev/null >> "$P/logs/a-icon-bundles.txt"
sort -u "$P/logs/a-icon-bundles.txt" -o "$P/logs/a-icon-bundles.txt"
N=$(grep -c . "$P/logs/a-icon-bundles.txt")
rec SAMPLE_ICON_COUNT "$N"
echo "== sample .icon bundles / icon.json files ($N)" >> "$L"
head -50 "$P/logs/a-icon-bundles.txt" >> "$L"
i=0
while IFS= read -r p; do
  [ "$i" -ge 2 ] && break
  j="$p"; [ -d "$p" ] && j="$p/icon.json"
  if [ -f "$j" ]; then
    i=$((i + 1))
    echo "== sample icon.json #$i: $j" >> "$L"
    cat "$j" >> "$L"
    cp "$j" "$P/logs/a-sample-icon-$i.json"
    [ -d "$p" ] && ls -laR "$p" >> "$L" 2>&1
    rec "SAMPLE_ICON_$i" "$j"
  fi
done < "$P/logs/a-icon-bundles.txt"

# 3. key vocabulary: binaries that contain "fill-specializations"
: > "$P/logs/a-schema-hits.txt"
# Bounded: Icon Composer first (most likely), then actool's own tree and the shared frameworks.
for d in "$IC_APP" "$XC/Contents/Developer/usr/bin" "$XC/Contents/SharedFrameworks"; do
  [ -n "$d" ] && [ -d "$d" ] || continue
  with_timeout 40 grep -rlF "fill-specializations" "$d" 2>/dev/null >> "$P/logs/a-schema-hits.txt"
done
sort -u "$P/logs/a-schema-hits.txt" -o "$P/logs/a-schema-hits.txt"
rec SCHEMA_HIT_FILES "$(grep -c . "$P/logs/a-schema-hits.txt")"
echo "== files containing 'fill-specializations'" >> "$L"
cat "$P/logs/a-schema-hits.txt" >> "$L"
V="$P/logs/a-schema-vocabulary.txt"
: > "$V"
n=0
while IFS= read -r f; do
  n=$((n + 1)); [ "$n" -gt 6 ] && break
  [ -f "$f" ] || continue
  echo "### $f" >> "$V"
  echo "-- kebab-case strings (candidate icon.json keys and values)" >> "$V"
  strings -a "$f" 2>/dev/null | grep -E '^[a-z][a-z0-9]*(-[a-z0-9]+)+$' | sort -u | head -400 >> "$V"
  echo "-- colour prefixes / appearances / platforms" >> "$V"
  strings -a "$f" 2>/dev/null | grep -E -i '^(srgb|extended-srgb|display-p3|extended-gray|gray|p3)(:|$)|^(dark|tinted|light|clear|mono|default|squares|circles|shared|iOS|macOS|watchOS|visionOS|neutral|layer-color|automatic|solid|glass|specular|groups|layers|fill|translucency|shadow|opacity|appearance|value|name|kind|enabled|lighting|position|scale|hidden)$' | sort -u >> "$V"
  echo "-- strings around 'fill-specializations'" >> "$V"
  strings -a "$f" 2>/dev/null | grep -n -E 'fill-specializations' | head -5 >> "$V"
  ln=$(strings -a "$f" 2>/dev/null | grep -n -E '^fill-specializations$' | head -1 | cut -d: -f1)
  if [ -n "$ln" ]; then
    s=$((ln > 60 ? ln - 60 : 1))
    strings -a "$f" 2>/dev/null | sed -n "${s},$((ln + 60))p" >> "$V"
  fi
done < "$P/logs/a-schema-hits.txt"
head -c 60000 "$V" >> "$L"
exit 0
