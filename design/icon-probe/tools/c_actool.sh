#!/usr/bin/env bash
# Probe c: actool directly on scratch inputs; assetutil on each Assets.car.
. "$(dirname "$0")/common.sh"
L="$P/logs/c-actool.log"
: > "$L"
W="$P/work/actool"
rm -rf "$W"; mkdir -p "$W"
xcrun --find actool >> "$L" 2>&1
xcrun actool --version >> "$L" 2>&1
rec ACTOOL_PATH "$(xcrun --find actool 2>/dev/null)"
rec ACTOOL_VERSION "$(xcrun actool --version 2>/dev/null | tr -s ' \n\t' ' ' | head -c 300)"

BASE_FLAGS="--output-format human-readable-text --notices --warnings --errors --platform iphoneos --minimum-deployment-target 26.0 --target-device iphone --target-device ipad"

empty_xcassets() { mkdir -p "$1"; printf '{\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n' > "$1/Contents.json"; }

# compile CASE ICONNAME EXTRA_FLAGS INPUT...: runs actool into $W/CASE/out, assetutil into logs, records results.
compile() {
  c="$1"; name="$2"; extra="$3"; shift 3
  out="$W/$c/out"; mkdir -p "$out"
  cl="$P/logs/c-$c.log"; : > "$cl"
  # shellcheck disable=SC2086
  logrun "$cl" 120 xcrun actool $BASE_FLAGS $extra --app-icon "$name" \
    --output-partial-info-plist "$out/partial.plist" --compile "$out" "$@"
  rc=$?
  echo "== ls -laR out" >> "$cl"; ls -laR "$out" >> "$cl" 2>&1
  echo "== partial.plist" >> "$cl"; plutil -p "$out/partial.plist" >> "$cl" 2>&1
  found=no; types=none
  if [ -f "$out/Assets.car" ]; then
    xcrun assetutil --info "$out/Assets.car" > "$P/logs/c-$c.assetutil.json" 2>&1
    echo "== carinfo $name" >> "$cl"
    python3 -I "$TOOLS/carinfo.py" "$P/logs/c-$c.assetutil.json" "$name" > "$W/carinfo.txt" 2>&1 && found=yes
    cat "$W/carinfo.txt" >> "$cl"
    types=$(grep '^MATCHED_TYPES: ' "$W/carinfo.txt" | cut -d' ' -f2-)
  fi
  nerr=$(grep -v '^\$' "$cl" | grep -c -i 'error'); nwarn=$(grep -v '^\$' "$cl" | grep -c -i 'warning')
  icon_png=$(ls "$out" 2>/dev/null | grep -c -i '\.png$')
  plist_name=$(plutil -extract CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName raw "$out/partial.plist" 2>/dev/null)
  rec "ACTOOL_${c}" "exit=$rc car=$([ -f "$out/Assets.car" ] && echo yes || echo no) appicon=$found types=${types:-none} errors~$nerr warnings~$nwarn pngs=$icon_png plistIconName=${plist_name:-none}"
  printf '%-34s exit=%s appicon=%s errors~%s warnings~%s pngs=%s plistIconName=%s\n' "$c" "$rc" "$found" "$nerr" "$nwarn" "$icon_png" "${plist_name:-none}" >> "$L"
  [ "$found" = yes ]
}

ICON="$PROBE_SRC/AppIcon.icon"

# 1. committed full icon, three input forms (the gate uses these: no appiconset present, so no false pass)
mkdir -p "$W/in-alone"; cp -R "$ICON" "$W/in-alone/"
compile full-alone AppIcon "" "$W/in-alone/AppIcon.icon" && rec KEY_CASE full-alone
mkdir -p "$W/in-empty"; cp -R "$ICON" "$W/in-empty/"; empty_xcassets "$W/in-empty/Empty.xcassets"
compile full-with-empty-xcassets AppIcon "" "$W/in-empty/Empty.xcassets" "$W/in-empty/AppIcon.icon" \
  && ! grep -q '^KEY_CASE=' "$RES" && rec KEY_CASE full-with-empty-xcassets
mkdir -p "$W/in-nested"; empty_xcassets "$W/in-nested/Nested.xcassets"; cp -R "$ICON" "$W/in-nested/Nested.xcassets/"
compile full-nested-in-xcassets AppIcon "" "$W/in-nested/Nested.xcassets"
# same, with Xcode 26 flags that may be needed for icon stacks
compile full-alone-include-all AppIcon "--include-all-app-icons" "$W/in-alone/AppIcon.icon" \
  && ! grep -q '^KEY_CASE=' "$RES" && rec KEY_CASE full-alone-include-all

if grep -q '^ACTOOL_full-alone=.*appicon=yes' "$RES" || grep -q '^ACTOOL_full-with-empty-xcassets=.*appicon=yes' "$RES" \
   || grep -q '^ACTOOL_full-alone-include-all=.*appicon=yes' "$RES"; then
  rec KEY_ACTOOL ok
else
  rec KEY_ACTOOL fail
fi

# 2. minimal icon
mkdir -p "$W/in-min"; cp -R "$PROBE_SRC/AppIconMin.icon" "$W/in-min/"
compile min-alone AppIconMin "" "$W/in-min/AppIconMin.icon"

# 3. coexistence: appiconset only / icon only (above) / both / appiconset renamed AppIconFlat + icon
cp -R "$REPO/App/Assets.xcassets" "$W/repo.xcassets"
mkdir -p "$W/in-set"; cp -R "$W/repo.xcassets" "$W/in-set/Assets.xcassets"
compile appiconset-only AppIcon "" "$W/in-set/Assets.xcassets"
mkdir -p "$W/in-both"; cp -R "$W/repo.xcassets" "$W/in-both/Assets.xcassets"; cp -R "$ICON" "$W/in-both/"
compile both-same-name AppIcon "" "$W/in-both/Assets.xcassets" "$W/in-both/AppIcon.icon"
mkdir -p "$W/in-renamed"; cp -R "$W/repo.xcassets" "$W/in-renamed/Assets.xcassets"; cp -R "$ICON" "$W/in-renamed/"
mv "$W/in-renamed/Assets.xcassets/AppIcon.appiconset" "$W/in-renamed/Assets.xcassets/AppIconFlat.appiconset"
compile renamed-flat-plus-icon AppIcon "" "$W/in-renamed/Assets.xcassets" "$W/in-renamed/AppIcon.icon"

# 4. variant ladder (each alone)
VD="$P/work/variants"
for v in $(ls "$VD" 2>/dev/null); do
  compile "ladder-$v" AppIcon "" "$VD/$v/AppIcon.icon"
done

# 5. baseline: how Apple's own (layered) app icons look in assetutil
for app in /System/Applications/Calculator.app /System/Applications/Notes.app; do
  car="$app/Contents/Resources/Assets.car"
  [ -f "$car" ] || continue
  b=$(basename "$app" .app)
  xcrun assetutil --info "$car" > "$P/logs/c-baseline-$b.assetutil.json" 2>&1
  iname=$(plutil -extract CFBundleIconName raw "$app/Contents/Info.plist" 2>/dev/null)
  echo "== baseline $b (CFBundleIconName=${iname:-?})" >> "$L"
  python3 -I "$TOOLS/carinfo.py" "$P/logs/c-baseline-$b.assetutil.json" "${iname:-AppIcon}" 2>&1 | head -60 >> "$L"
  rec "BASELINE_$b" "CFBundleIconName=${iname:-?}"
done
cat "$L"
exit 0
