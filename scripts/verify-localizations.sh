#!/usr/bin/env bash
# Usage: scripts/verify-localizations.sh <path/to/Sudoku.app> [<project.pbxproj>]
# Positive checks that the String Catalogs (APP-7, PLAN-app7 §7.3) made it into the project and the built app:
#   1. project: knownRegions lists every language; developmentRegion is en (KT Q5); both catalogs are in the
#      Resources phase;
#   2. bundle: CFBundleDevelopmentRegion is en; every language has <lang>.lproj/Localizable.strings and an
#      InfoPlist.strings with the approved CFBundleDisplayName (`display_name` below) and a photo prompt; a
#      .stringsdict is reported when present.
# "Every language" is scripts/l10n-languages.txt. Exits 1 if any check fails. macOS /bin/bash 3.2 compatible.
set -uo pipefail

APP="${1:-}"
PBXPROJ="${2:-Sudoku.xcodeproj/project.pbxproj}"
if [ -z "$APP" ]; then
  echo "usage: $0 <path/to/Sudoku.app> [<project.pbxproj>]" >&2
  exit 2
fi
HERE="$(cd "$(dirname "$0")" && pwd)"

PASS=0
FAIL=0
REPORT=""
ok()  { PASS=$((PASS + 1)); REPORT="${REPORT}  PASS  $1"$'\n'; }
bad() { FAIL=$((FAIL + 1)); REPORT="${REPORT}  FAIL  $1"$'\n'; echo "::error::verify-localizations: $1"; }

LANGS=$(sed -e 's/#.*//' "$HERE/l10n-languages.txt" | tr -s ' \t\n' ' ')
if [ -z "${LANGS// /}" ]; then bad "scripts/l10n-languages.txt lists no language"; fi

# App name under the icon, as approved by KT (Q1; ナンプレ: docs/l10n-glossary.md). Prints nothing for a language
# without an approved name, which fails the check below.
display_name() {
  case "$1" in
    zh-Hans) echo "数独" ;;
    zh-Hant) echo "數獨" ;;
    ja) echo "ナンプレ" ;;
    ko) echo "스도쿠" ;;
    en | de | es | fr) echo "Sudoku" ;;
  esac
}

# 1. Project file.
if [ -f "$PBXPROJ" ]; then
  REGIONS=$(awk '/knownRegions = \(/,/\);/' "$PBXPROJ" | tr -d ' \t\n"')
  for LANG in $LANGS; do
    case "$REGIONS" in
      *"($LANG,"*|*",$LANG,"*|*",$LANG)"*|*"($LANG)"*) ok "knownRegions has $LANG" ;;
      *) bad "knownRegions lacks $LANG ($REGIONS)" ;;
    esac
  done
  if grep -q 'developmentRegion = en;' "$PBXPROJ"; then ok "developmentRegion en"; else bad "developmentRegion is not en"; fi
  for CAT in Localizable InfoPlist; do
    if grep -q "/\* $CAT\.xcstrings in Resources \*/ = {isa = PBXBuildFile;" "$PBXPROJ"; then
      ok "$CAT.xcstrings in Resources"
    else
      bad "$CAT.xcstrings not in the Resources phase"
    fi
  done
else
  bad "project file $PBXPROJ not found"
fi

# 2. Built bundle.
if [ -d "$APP" ]; then
  REGION=$(plutil -extract CFBundleDevelopmentRegion raw -o - "$APP/Info.plist" 2>/dev/null || echo "?")
  if [ "$REGION" = "en" ]; then ok "CFBundleDevelopmentRegion en"; else bad "CFBundleDevelopmentRegion is $REGION"; fi
  for LANG in $LANGS; do
    if [ -f "$APP/$LANG.lproj/Localizable.strings" ]; then
      ok "$LANG.lproj/Localizable.strings"
    else
      bad "$LANG.lproj/Localizable.strings missing"
    fi
    if [ -f "$APP/$LANG.lproj/Localizable.stringsdict" ]; then
      ok "$LANG.lproj/Localizable.stringsdict (plurals)"
    fi
  done
  for LANG in $LANGS; do
    WANT=$(display_name "$LANG")
    FILE="$APP/$LANG.lproj/InfoPlist.strings"
    if [ -f "$FILE" ]; then
      GOT=$(plutil -extract CFBundleDisplayName raw -o - "$FILE" 2>/dev/null || echo "?")
      if [ -z "$WANT" ]; then
        bad "$LANG display name is $GOT, but display_name in this script has no approved name for $LANG"
      elif [ "$GOT" = "$WANT" ]; then
        ok "$LANG display name $WANT"
      else
        bad "$LANG display name is $GOT, want $WANT"
      fi
    else
      bad "$LANG.lproj/InfoPlist.strings missing"
    fi
  done
  # Share page 「存储图像」 (improvement plan C, K8): the add-only Photos prompt is localized in every language.
  for LANG in $LANGS; do
    FILE="$APP/$LANG.lproj/InfoPlist.strings"
    if [ -f "$FILE" ]; then
      GOT=$(plutil -extract NSPhotoLibraryAddUsageDescription raw -o - "$FILE" 2>/dev/null || echo "")
      if [ -n "$GOT" ]; then ok "$LANG photo add usage text"; else bad "$LANG NSPhotoLibraryAddUsageDescription missing"; fi
    fi
  done
  echo "lproj folders: $(cd "$APP" && ls -d *.lproj 2>/dev/null | tr '\n' ' ')"
else
  bad "app bundle $APP not found"
fi

printf '%s' "$REPORT"
echo "verify-localizations: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
