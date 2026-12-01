#!/usr/bin/env bash
# Usage: scripts/verify-icon.sh <path/to/Sudoku.app> [<project.pbxproj>] [<build.log>]
# Positive checks that the layered Icon Composer icon (App/AppIcon.icon) really made it into the built app.
# A .icon that is ignored or copied as a plain folder still builds, so every check asserts presence:
#   1. project: exactly one PBXFileReference to AppIcon.icon with lastKnownFileType wrapper.icon, built in the
#      Resources phase; no reference to icon.json or the layer SVGs (XcodeGen did not walk into the bundle);
#   2. build log (optional): an asset-catalog task names AppIcon.icon;
#   3. bundle: Sudoku.app/Assets.car exists and is not empty; no icon.json, *.icon or layer SVG was copied;
#   4. Info.plist: CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName == AppIcon;
#   5. Assets.car (xcrun assetutil --info): Name AppIcon has AssetType IconImageStack, and AssetType
#      "Icon Image" renditions for the default (UIAppearanceAny), UIAppearanceDark and ISAppearanceTintable
#      appearances.
# Writes the assetutil dump to $ICON_LOG_DIR (default: logs) as assetutil-app.json. Exits 1 if any check fails.
# macOS /bin/bash 3.2 compatible.
set -uo pipefail

APP="${1:-}"
PBXPROJ="${2:-Sudoku.xcodeproj/project.pbxproj}"
BUILD_LOG="${3:-}"
LOG_DIR="${ICON_LOG_DIR:-logs}"

if [ -z "$APP" ]; then
  echo "usage: $0 <path/to/Sudoku.app> [<project.pbxproj>] [<build.log>]" >&2
  exit 2
fi
mkdir -p "$LOG_DIR"

PASS=0
FAIL=0
REPORT=""
ok()   { PASS=$((PASS + 1)); REPORT="${REPORT}  PASS  $1"$'\n'; }
bad()  { FAIL=$((FAIL + 1)); REPORT="${REPORT}  FAIL  $1"$'\n'; echo "::error::verify-icon: $1"; }
warn() { REPORT="${REPORT}  WARN  $1"$'\n'; echo "::warning::verify-icon: $1"; }

# 1. Project file.
if [ -f "$PBXPROJ" ]; then
  REFS=$(grep -c 'isa = PBXFileReference;.*path = AppIcon\.icon;' "$PBXPROJ" || true)
  WRAPPER_REFS=$(grep 'isa = PBXFileReference;.*path = AppIcon\.icon;' "$PBXPROJ" | grep -c 'lastKnownFileType = wrapper\.icon;' || true)
  IN_RESOURCES=$(grep -c '/\* AppIcon\.icon in Resources \*/ = {isa = PBXBuildFile;' "$PBXPROJ" || true)
  IN_SOURCES=$(grep -c '/\* AppIcon\.icon in Sources \*/' "$PBXPROJ" || true)
  JSON_REFS=$(grep -c 'icon\.json' "$PBXPROJ" || true)
  SVG_REFS=$(grep -cE '(fg1|fg2)\.svg' "$PBXPROJ" || true)
  if [ "$REFS" = "1" ] && [ "$WRAPPER_REFS" = "1" ]; then
    ok "pbxproj: exactly one AppIcon.icon file reference, type wrapper.icon"
  else
    bad "pbxproj: AppIcon.icon file references=$REFS (of type wrapper.icon: $WRAPPER_REFS); expected exactly 1"
  fi
  if [ "$IN_RESOURCES" = "1" ] && [ "$IN_SOURCES" = "0" ]; then
    ok "pbxproj: AppIcon.icon is in the Resources build phase"
  else
    bad "pbxproj: AppIcon.icon build files in Resources=$IN_RESOURCES, in Sources=$IN_SOURCES; expected 1 and 0"
  fi
  if [ "$JSON_REFS" = "0" ] && [ "$SVG_REFS" = "0" ]; then
    ok "pbxproj: no icon.json or layer SVG references (bundle not walked into)"
  else
    bad "pbxproj: icon.json mentions=$JSON_REFS, fg1/fg2.svg mentions=$SVG_REFS; expected 0"
  fi
else
  bad "pbxproj not found: $PBXPROJ"
fi

# 2. Build log (optional).
if [ -n "$BUILD_LOG" ]; then
  if [ -f "$BUILD_LOG" ]; then
    # grep -c reads all its input (grep -q could exit early and make the pipe fail with SIGPIPE under pipefail).
    CATALOG_TASKS=$(grep -E '^(CompileAssetCatalog|CompileAssetCatalogVariant|LinkAssetCatalog)' "$BUILD_LOG" | grep -c 'AppIcon\.icon' || true)
    if [ "${CATALOG_TASKS:-0}" -gt 0 ] 2>/dev/null; then
      ok "build log: an asset-catalog task compiled AppIcon.icon"
    else
      bad "build log: no CompileAssetCatalog/LinkAssetCatalog task names AppIcon.icon ($BUILD_LOG)"
    fi
    ICON_WARNINGS=$(grep -iE '(warning|error):' "$BUILD_LOG" | grep -ciE 'AppIcon|\.icon|icon\.json' || true)
    if [ "$ICON_WARNINGS" != "0" ]; then
      warn "build log: $ICON_WARNINGS warning/error line(s) mention the icon:"
      grep -iE '(warning|error):' "$BUILD_LOG" | grep -iE 'AppIcon|\.icon|icon\.json' | head -10
    fi
  else
    warn "build log not found: $BUILD_LOG (check skipped)"
  fi
fi

# 3. Bundle contents.
CAR="$APP/Assets.car"
if [ ! -d "$APP" ]; then
  bad "app bundle not found: $APP"
else
  if [ -s "$CAR" ]; then
    ok "bundle: Assets.car exists ($(wc -c <"$CAR" | tr -d ' ') bytes)"
  else
    bad "bundle: $CAR missing or empty"
  fi
  STRAY=$(find "$APP" \( -name 'icon.json' -o -name '*.icon' -o -name 'fg1.svg' -o -name 'fg2.svg' \) 2>/dev/null | head -5)
  if [ -z "$STRAY" ]; then
    ok "bundle: no icon.json, *.icon or layer SVG copied into the app"
  else
    bad "bundle: stray icon sources copied into the app: $(echo "$STRAY" | tr '\n' ' ')"
  fi
fi

# 4. Info.plist.
PLIST="$APP/Info.plist"
if [ -f "$PLIST" ]; then
  ICON_NAME=$(plutil -extract CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName raw -o - "$PLIST" 2>/dev/null || true)
  if [ "$ICON_NAME" = "AppIcon" ]; then
    ok "Info.plist: CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName = AppIcon"
  else
    bad "Info.plist: CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName = '${ICON_NAME}'; expected AppIcon"
  fi
else
  bad "Info.plist not found: $PLIST"
fi

# 5. Assets.car renditions.
DUMP="$LOG_DIR/assetutil-app.json"
if [ -s "$CAR" ]; then
  if xcrun assetutil --info "$CAR" >"$DUMP" 2>"$LOG_DIR/assetutil-app.err"; then
    SUMMARY="$LOG_DIR/assetutil-app.summary.txt"
    python3 -I - "$DUMP" >"$SUMMARY" 2>&1 <<'PY'
import json, sys

try:
    with open(sys.argv[1]) as f:
        data = json.load(f)
except Exception as exc:  # noqa: BLE001
    print("PARSE_ERROR %s" % exc)
    sys.exit(0)

entries = [e for e in data if isinstance(e, dict) and e.get("Name") == "AppIcon"]
types = sorted(set(str(e.get("AssetType")) for e in entries))
images = [e for e in entries if e.get("AssetType") == "Icon Image"]

def appearance(e):
    # The default rendition has no "Appearance" key (its RenditionName carries "UIAppearanceAny").
    return e.get("Appearance") or "UIAppearanceAny"

found = {}
for e in images:
    found.setdefault(appearance(e), []).append(e)

print("ENTRIES %d" % len(entries))
print("TYPES %s" % "|".join(types))
print("STACK %s" % ("yes" if "IconImageStack" in types else "no"))
for want in ("UIAppearanceAny", "UIAppearanceDark", "ISAppearanceTintable"):
    hits = found.get(want, [])
    sizes = sorted(set("%sx%s/%s" % (e.get("PixelWidth"), e.get("PixelHeight"), e.get("Idiom")) for e in hits))
    print("IMG_%s %d %s" % (want, len(hits), ",".join(sizes) or "-"))
PY
    CAR_RESULT=$(cat "$SUMMARY")
    if echo "$CAR_RESULT" | grep -q '^PARSE_ERROR'; then
      bad "Assets.car: could not parse assetutil output ($(echo "$CAR_RESULT" | head -1))"
    else
      TYPES=$(echo "$CAR_RESULT" | sed -n 's/^TYPES //p')
      if echo "$CAR_RESULT" | grep -q '^STACK yes'; then
        ok "Assets.car: AppIcon has an IconImageStack (layered icon; types: $TYPES)"
      else
        bad "Assets.car: AppIcon has no IconImageStack (types: ${TYPES:-none}); the .icon was not compiled"
      fi
      for want in UIAppearanceAny UIAppearanceDark ISAppearanceTintable; do
        LINE=$(echo "$CAR_RESULT" | grep "^IMG_$want " || true)
        COUNT=$(echo "$LINE" | awk '{print $2}')
        SIZES=$(echo "$LINE" | awk '{print $3}')
        if [ -n "$COUNT" ] && [ "$COUNT" -gt 0 ] 2>/dev/null; then
          ok "Assets.car: AppIcon 'Icon Image' for $want ($COUNT; $SIZES)"
        else
          bad "Assets.car: no AppIcon 'Icon Image' rendition for $want"
        fi
      done
    fi
  else
    bad "Assets.car: xcrun assetutil --info failed ($(head -3 "$LOG_DIR/assetutil-app.err" 2>/dev/null | tr '\n' ' '))"
  fi
fi

# Informational: the design copies and the bundle copies of the layer SVGs should match.
for f in fg1.svg fg2.svg; do
  if [ -f "design/icon/$f" ] && [ -f "App/AppIcon.icon/Assets/$f" ]; then
    if ! cmp -s "design/icon/$f" "App/AppIcon.icon/Assets/$f"; then
      warn "design/icon/$f differs from App/AppIcon.icon/Assets/$f (copy the design source into the bundle)"
    fi
  fi
done

echo "verify-icon: $APP"
printf '%s' "$REPORT"
echo "verify-icon: $PASS passed, $FAIL failed"
if [ "$FAIL" -ne 0 ]; then
  exit 1
fi
exit 0
