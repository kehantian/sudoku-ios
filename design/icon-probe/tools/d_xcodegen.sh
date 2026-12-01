#!/usr/bin/env bash
# Probe d: XcodeGen + xcodebuild on a throwaway copy of the repo with AppIcon.icon in App/.
#   d_xcodegen.sh gen               copy repo, add App/AppIcon.icon, xcodegen, grep project.pbxproj
#   d_xcodegen.sh build <label> [secs]  xcodebuild for the simulator, inspect the .app
#   d_xcodegen.sh rename            rename the copy's AppIcon.appiconset to AppIconFlat.appiconset (I2 layout)
#   d_xcodegen.sh explicit          xcodegen a second copy with an explicit `type: file` source (grep only)
. "$(dirname "$0")/common.sh"
C="${RUNNER_TEMP:-/tmp}/icon-probe-proj"
DD="${RUNNER_TEMP:-/tmp}/icon-probe-dd"
L="$P/logs/d-xcodegen.log"
touch "$L"

pbx_grep() { # pbx_grep PBXPROJ TAG
  pb="$1"; tag="$2"
  echo "== $tag: project.pbxproj lines mentioning the icon" >> "$L"
  grep -n -E 'AppIcon\.icon|icon\.json|fg1\.svg|fg2\.svg|iconcomposer|AppIcon\.appiconset' "$pb" >> "$L" 2>&1
  refs=$(grep -c -E 'PBXFileReference.*AppIcon\.icon' "$pb")
  jrefs=$(grep -c -E 'icon\.json' "$pb")
  svgs=$(grep -c -E 'fg[12]\.svg' "$pb")
  ftype=$(grep -E 'PBXFileReference.*AppIcon\.icon' "$pb" | grep -o -E '(lastKnownFileType|explicitFileType) = [^;]+' | head -1)
  inres=$(awk '/Begin PBXResourcesBuildPhase/,/End PBXResourcesBuildPhase/' "$pb" | grep -c 'AppIcon.icon')
  insrc=$(awk '/Begin PBXSourcesBuildPhase/,/End PBXSourcesBuildPhase/' "$pb" | grep -c 'AppIcon.icon')
  rec "PBX_$tag" "fileRefs(AppIcon.icon)=$refs fileType='${ftype:-none}' inResourcesPhase=$inres inSourcesPhase=$insrc icon.json-mentions=$jrefs svg-mentions=$svgs"
}

case "$1" in
gen)
  : > "$L"
  rm -rf "$C"; mkdir -p "$C"
  cp -R "$REPO/." "$C/"; rm -rf "$C/.git" "$C/probe-out" "$C/Sudoku.xcodeproj"
  cp -R "$PROBE_SRC/AppIcon.icon" "$C/App/AppIcon.icon"
  rec XCODEGEN_VERSION "$(xcodegen --version 2>&1 | tail -1)"
  (cd "$C" && logrun "$L" 120 xcodegen generate)
  rec XCODEGEN_EXIT "$?"
  cp "$C/Sudoku.xcodeproj/project.pbxproj" "$P/logs/d-project.pbxproj" 2>/dev/null
  pbx_grep "$C/Sudoku.xcodeproj/project.pbxproj" default
  ;;
explicit)
  C2="${RUNNER_TEMP:-/tmp}/icon-probe-proj-explicit"
  rm -rf "$C2"; mkdir -p "$C2"
  cp -R "$REPO/." "$C2/"; rm -rf "$C2/.git" "$C2/probe-out" "$C2/Sudoku.xcodeproj"
  cp -R "$PROBE_SRC/AppIcon.icon" "$C2/App/AppIcon.icon"
  python3 -I - "$C2/project.yml" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
old = "    sources: [App]\n"
new = ("    sources:\n      - path: App\n        excludes: [\"AppIcon.icon\", \"AppIcon.icon/**\"]\n"
       "      - path: App/AppIcon.icon\n        type: file\n        buildPhase: resources\n")
assert s.count(old) == 1, "pattern not unique"
open(p, "w").write(s.replace(old, new))
PY
  (cd "$C2" && logrun "$L" 120 xcodegen generate)
  rec XCODEGEN_EXPLICIT_EXIT "$?"
  cp "$C2/Sudoku.xcodeproj/project.pbxproj" "$P/logs/d-project-explicit.pbxproj" 2>/dev/null
  pbx_grep "$C2/Sudoku.xcodeproj/project.pbxproj" explicit
  ;;
rename)
  if [ -d "$C/App/Assets.xcassets/AppIcon.appiconset" ]; then
    mv "$C/App/Assets.xcassets/AppIcon.appiconset" "$C/App/Assets.xcassets/AppIconFlat.appiconset"
    rec RENAMED yes
  fi
  ;;
build)
  tag="${2:-build}"
  BL="$P/logs/d-build-$tag.log"
  [ -f "$C/Sudoku.xcodeproj/project.pbxproj" ] || { rec "BUILD_$tag" "skipped: no project"; exit 0; }
  secs="${3:-400}"   # below the step timeout, so the inspection below still runs on whatever was built
  (cd "$C" && with_timeout "$secs" xcodebuild build -project Sudoku.xcodeproj -scheme Sudoku -sdk iphonesimulator \
      -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" \
      ARCHS=arm64 SWIFT_OPTIMIZATION_LEVEL=-Onone CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO > "$BL" 2>&1)
  brc=$?
  ok=$(grep -c '\*\* BUILD SUCCEEDED \*\*' "$BL")
  # Xcode's real actool invocation and the asset-catalog task lines
  grep -n -E '^(CompileAssetCatalog|ProcessInfoPlistFile|CopyPNGFile|CpResource|CompileIconComposer|ProcessIcon)|/actool |iconcomposer|AppIcon\.icon' "$BL" \
    | cut -c1-4000 > "$P/logs/d-build-$tag-actool.txt"
  grep -E '/actool ' "$BL" | head -2 | sed 's/^ *//' > "$P/logs/d-build-$tag-actool-cmd.txt"
  grep -n -E 'error:|warning:.*([Ii]con|actool|asset)' "$BL" | head -60 > "$P/logs/d-build-$tag-diag.txt"
  APP=$(find "$DD/Build/Products" -maxdepth 2 -type d -name 'Sudoku.app' 2>/dev/null | head -1)
  I="$P/logs/d-build-$tag-app.txt"
  : > "$I"
  echo "app: ${APP:-not found}" >> "$I"
  appicon=no; strays=0; plname=none; types=none
  if [ -n "$APP" ]; then
    ls -la "$APP" >> "$I"
    echo "== stray icon sources in the bundle" >> "$I"
    find "$APP" \( -name 'icon.json' -o -name '*.icon' -o -name '*.svg' \) >> "$I" 2>&1
    strays=$(find "$APP" \( -name 'icon.json' -o -name '*.icon' -o -name '*.svg' \) | grep -c .)
    echo "== AppIcon*.png in the bundle" >> "$I"
    ls "$APP" | grep -i 'appicon.*png' >> "$I"
    echo "== Info.plist icon keys" >> "$I"
    plutil -extract CFBundleIcons xml1 -o - "$APP/Info.plist" >> "$I" 2>&1
    plutil -extract 'CFBundleIcons~ipad' xml1 -o - "$APP/Info.plist" >> "$I" 2>&1
    plutil -p "$APP/Info.plist" | grep -i icon >> "$I" 2>&1
    plname=$(plutil -extract CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName raw "$APP/Info.plist" 2>/dev/null)
    if [ -f "$APP/Assets.car" ]; then
      xcrun assetutil --info "$APP/Assets.car" > "$P/logs/d-build-$tag.assetutil.json" 2>&1
      echo "== carinfo AppIcon" >> "$I"
      python3 -I "$TOOLS/carinfo.py" "$P/logs/d-build-$tag.assetutil.json" AppIcon > "$P/work/carinfo-$tag.txt" 2>&1 && appicon=yes
      cat "$P/work/carinfo-$tag.txt" >> "$I"
      types=$(grep '^MATCHED_TYPES: ' "$P/work/carinfo-$tag.txt" | cut -d' ' -f2-)
    fi
  fi
  usedicon=$(grep -c -E '/actool .*AppIcon\.icon' "$BL")
  rec "BUILD_$tag" "exit=$brc succeeded=$ok actoolGotAppIcon.icon=$usedicon carAppIcon=$appicon types=${types:-none} CFBundleIconName=${plname:-none} straySources=$strays"
  tail -30 "$BL" >> "$I"
  ;;
esac
exit 0
