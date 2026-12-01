#!/usr/bin/env bash
# Writes probe-out/summary.md from results.env and the logs; answers PLAN-icon §4 unknowns 1-6.
. "$(dirname "$0")/common.sh"
S="$P/summary.md"
get() { grep "^$1=" "$RES" | tail -1 | cut -d= -f2-; }
ex() { # ex FILE N: fenced excerpt
  echo '```'
  if [ -f "$1" ]; then head -n "$2" "$1" | cut -c1-400; else echo "(missing: $(basename "$1"))"; fi
  echo '```'
}
L="$P/logs"
{
echo "# Icon probe (I1) summary"
echo
echo "- Xcode: \`$(get XCODE)\` — $(get XCODE_VERSION)"
echo "- actool: \`$(get ACTOOL_PATH)\` — $(get ACTOOL_VERSION)"
echo "- **Key probe (actool compiles design/icon-probe/AppIcon.icon to an Assets.car with an AppIcon entry): $(get KEY_ACTOOL)**"
echo
echo "## Unknown 1 — icon.json key names and value forms"
echo "actool on the committed full icon, and on the variant ladder (each alone; \`appicon\` = assetutil lists an AppIcon entry):"
echo '```'
grep -E '^ACTOOL_(full|min|ladder)' "$RES" | sed 's/^ACTOOL_//'
echo '```'
echo "Sample .icon bundles found inside Xcode: $(get SAMPLE_ICON_COUNT). First sample icon.json ($(get SAMPLE_ICON_1)):"
ex "$L/a-sample-icon-1.json" 120
echo "Binaries containing \`fill-specializations\`: $(get SCHEMA_HIT_FILES) (list in logs/a-schema-hits.txt). Vocabulary excerpt (logs/a-schema-vocabulary.txt):"
ex "$L/a-schema-vocabulary.txt" 150
KC="$(get KEY_CASE)"; KC="${KC:-full-alone}"
echo "Diagnostics for the committed full icon, case $KC (logs/c-$KC.log):"
ex "$L/c-$KC.log" 60
echo "Renders of each ladder variant are in renders/ladder-*-{light,dark}.png; compare them to see which keys took effect."
echo
echo "## Unknown 2 — group order; SVG features"
echo "- Order test (AppIconOrder.icon: group 1 red square, group 2 green circle, both centred): $(get ORDER_RESULT)"
echo "- Layer fill vs SVG colour: fg1.svg is grey #808080 and icon.json sets white (light) / #3B73E6 (dark). Pixel at a large bead (512,282) and medium bead (282,282) in each render (logs/b-pixels.txt):"
ex "$L/b-pixels.txt" 80
echo "- ladder v11-svg-colours drops the layer fills and uses a two-tone fg1.svg with fill-opacity 0.9 on the medium beads: compare renders/ladder-v11-svg-colours-light.png with renders/full-light.png."
echo
echo "## Unknown 3 — XcodeGen reference and the built app"
echo "- XcodeGen $(get XCODEGEN_VERSION), generate exit $(get XCODEGEN_EXIT)"
echo "- Default (\`sources: [App]\`): $(get PBX_default)"
echo "- Explicit (\`excludes\` + \`- path: App/AppIcon.icon, type: file, buildPhase: resources\`), exit $(get XCODEGEN_EXPLICIT_EXIT): $(get PBX_explicit)"
echo "- Build with AppIcon.appiconset and AppIcon.icon both present: $(get BUILD_coexist)"
echo "- Build after renaming the appiconset to AppIconFlat.appiconset: $(get BUILD_renamed)"
echo "pbxproj lines and build excerpts (logs/d-xcodegen.log):"
ex "$L/d-xcodegen.log" 60
echo "Asset-catalog task lines from the coexist build (logs/d-build-coexist-actool.txt):"
ex "$L/d-build-coexist-actool.txt" 25
echo "Built app inspection (renamed build, logs/d-build-renamed-app.txt):"
ex "$L/d-build-renamed-app.txt" 70
echo
echo "## Unknown 4 — .icon and same-named .appiconset"
echo '```'
grep -E '^ACTOOL_(appiconset-only|both-same-name|renamed-flat-plus-icon|full-alone)=' "$RES" | sed 's/^ACTOOL_//'
echo '```'
echo "Compare logs/c-appiconset-only.assetutil.json, c-full-alone.assetutil.json and c-both-same-name.assetutil.json: the AssetType of the AppIcon entries in the \"both\" car shows which source won. carinfo of the \"both\" case:"
ex "$L/c-both-same-name.log" 50
echo
echo "## Unknown 5 — ictool"
echo "- Path: \`$(get ICTOOL)\`"
echo "- Working syntax: $(get ICTOOL_SYNTAX); appearance names that rendered: $(get ICTOOL_APPEARANCES)"
echo "- Command: \`$(get ICTOOL_CMD)\`"
echo "- PNGs written: $(get RENDER_COUNT) (renders/)"
echo "Usage output (logs/b-ictool.log):"
ex "$L/b-ictool.log" 80
echo
echo "## Unknown 6 — rendition names in assetutil --info"
echo "From the committed icon, case $KC (logs/c-$KC.assetutil.json):"
echo '```'
python3 -I "$TOOLS/carinfo.py" "$L/c-$KC.assetutil.json" AppIcon 2>&1 | head -40 | cut -c1-600
echo '```'
echo "Baselines from Apple's own apps: $(get BASELINE_Calculator) / $(get BASELINE_Notes) (logs/c-actool.log, c-baseline-*.assetutil.json)."
echo
echo "## Command lines"
echo "- actool (direct, case $KC; it worked if the key probe is ok):"
echo '```'
grep -m1 '^\$ ' "$L/c-$KC.log"
echo '```'
echo "- actool as invoked by Xcode in the coexist build (logs/d-build-coexist-actool-cmd.txt, uncut):"
echo '```'
cat "$L/d-build-coexist-actool-cmd.txt" 2>/dev/null || echo "(missing)"
echo '```'
echo "- ictool: \`$(get ICTOOL_CMD)\`"
echo
echo "## All results"
echo '```'
cat "$RES"
echo '```'
} > "$S" 2>&1
cat "$S"
[ -n "$GITHUB_STEP_SUMMARY" ] && head -c 900000 "$S" >> "$GITHUB_STEP_SUMMARY"
exit 0
