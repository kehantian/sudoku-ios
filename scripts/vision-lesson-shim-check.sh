#!/usr/bin/env bash
# Drift check of the visionOS lesson shim (learn-infinite plan v2 §3.2.2, slice S3).
#
# Vision/Learn/VisionLessonShim.swift holds byte-for-byte copies of declarations the shared, unedited
# App/Learn/LessonModel.swift needs, from iOS files the visionOS target cannot compile (they also hold views that
# reach Theme, glassEffect or UIKit). Each copy sits between its own marker lines:
#   // BEGIN COPY <block id> <source path>
#   ...the copied text...
#   // END COPY <block id>
# For every block in the table below the script
#   1. finds exactly one start line in the source (0 or >= 2 matches fail); the block ends at the first end-pattern
#      line after it (none fails). A single-line block (end pattern SINGLE) is the start line alone;
#   2. requires exactly one BEGIN and one END marker for the id in the shim, BEGIN before END, and fails on a
#      marker for an id that is not in the table;
#   3. compares the extracted source text byte for byte (cmp) with the shim text between the markers. The T.* blocks
#      (members of iOS `BoardAnimationView`, copied into `enum VisionFigureTiming`) get exactly one substitution
#      first: sed 's/BoardAnimationView\./VisionFigureTiming./g' (their calls of each other).
#
# Usage: scripts/vision-lesson-shim-check.sh <repo root>
#        scripts/vision-lesson-shim-check.sh --self-test <repo root>
# --self-test copies the three source files and the shim to a temporary directory and asserts that the check fails
# for each of: a changed line in the middle of FigureMarks, a changed line in FigureSegment, a changed line in
# T.revealed, a deleted `END COPY FigureMarks`, a duplicated `BEGIN COPY DrawnFigure`, and a second
# `struct FigureSegment` start line in the source; and that it passes on the untouched copy.
# Bash, grep, sed, cmp only (Linux and macOS); runs in well under a second.
set -euo pipefail

SHIM_REL="Vision/Learn/VisionLessonShim.swift"
ANIM="App/Learn/Figures/BoardAnimation.swift"
MATH="App/Learn/Figures/MathFigures.swift"
CAGE="App/Learn/Figures/CageExplorerView.swift"

# id|source|start pattern (grep -E)|end pattern (grep -E, or SINGLE)|substitution (none or timing)
BLOCKS=$(cat <<EOF
FigureSegment|$ANIM|^struct FigureSegment: Equatable \{\$|^}\$|none
FigureMarks|$ANIM|^struct FigureMarks: Equatable \{\$|^}\$|none
DrawnFigure|$MATH|^struct DrawnFigure: Equatable \{\$|^}\$|none
CageExplorerChange|$CAGE|^enum CageExplorerChange \{\$|^}\$|none
T.keyFrames|$ANIM|^    static func keyFrames\(|^    }\$|timing
T.revealFrom|$ANIM|^    static func revealFrom\(|^    }\$|timing
T.isRevealing|$ANIM|^    static func isRevealing\(|^    }\$|timing
T.revealed|$ANIM|^    static func revealed\(|^    }\$|timing
T.layers|$ANIM|^    static func layers\(|^    }\$|timing
T.cageOwners|$ANIM|^    static func cageOwners\(|^    }\$|timing
T.tagHeight|$ANIM|^    static let tagHeight: CGFloat = 24\$|SINGLE|timing
EOF
)

# check <root>: 0 when every block matches, 1 otherwise (messages on stderr).
check() {
  local root="$1"
  local shim="$root/$SHIM_REL"
  local work
  work=$(mktemp -d)
  local fail=0
  if [ ! -f "$shim" ]; then
    echo "shim-check: $SHIM_REL is missing" >&2
    rm -rf "$work"
    return 1
  fi
  local ids=""
  while IFS='|' read -r id src start end sub; do
    [ -n "$id" ] || continue
    ids="$ids $id"
    local file="$root/$src"
    if [ ! -f "$file" ]; then
      echo "shim-check: $id: source $src is missing" >&2
      fail=1
      continue
    fi
    # 1. The source block.
    local starts
    starts=$(grep -nE -- "$start" "$file" | cut -d: -f1 || true)
    local nstart
    nstart=$(printf '%s' "$starts" | grep -c . || true)
    if [ "$nstart" -ne 1 ]; then
      echo "shim-check: $id: $nstart start lines in $src (expected exactly 1)" >&2
      fail=1
      continue
    fi
    local s="$starts" e
    if [ "$end" = "SINGLE" ]; then
      e="$s"
    else
      local rel
      rel=$(tail -n +"$((s + 1))" "$file" | grep -nE -- "$end" | head -1 | cut -d: -f1 || true)
      if [ -z "$rel" ]; then
        echo "shim-check: $id: no end line after line $s in $src" >&2
        fail=1
        continue
      fi
      e=$((s + rel))
    fi
    sed -n "${s},${e}p" "$file" > "$work/source"
    if [ "$sub" = "timing" ]; then
      # The one documented substitution of the T.* blocks.
      sed 's/BoardAnimationView\./VisionFigureTiming./g' "$work/source" > "$work/source.sub"
      mv "$work/source.sub" "$work/source"
    fi
    # 2. The markers in the shim.
    local begins ends
    begins=$(grep -nE -- "^// BEGIN COPY $(printf '%s' "$id" | sed 's/\./\\./g')( |\$)" "$shim" | cut -d: -f1 || true)
    ends=$(grep -nE -- "^// END COPY $(printf '%s' "$id" | sed 's/\./\\./g')\$" "$shim" | cut -d: -f1 || true)
    local nb ne
    nb=$(printf '%s' "$begins" | grep -c . || true)
    ne=$(printf '%s' "$ends" | grep -c . || true)
    if [ "$nb" -ne 1 ] || [ "$ne" -ne 1 ]; then
      echo "shim-check: $id: $nb BEGIN and $ne END markers in the shim (expected 1 and 1)" >&2
      fail=1
      continue
    fi
    if ! grep -qxF -- "// BEGIN COPY $id $src" "$shim"; then
      echo "shim-check: $id: the BEGIN marker does not name $src" >&2
      fail=1
      continue
    fi
    if [ "$begins" -ge "$ends" ]; then
      echo "shim-check: $id: END marker (line $ends) is not after BEGIN (line $begins)" >&2
      fail=1
      continue
    fi
    if [ "$((begins + 1))" -le "$((ends - 1))" ]; then
      sed -n "$((begins + 1)),$((ends - 1))p" "$shim" > "$work/copy"
    else
      : > "$work/copy"
    fi
    # 3. Byte for byte.
    if ! cmp -s "$work/source" "$work/copy"; then
      echo "shim-check: $id: the shim copy differs from $src lines $s-$e" >&2
      diff "$work/source" "$work/copy" >&2 || true
      fail=1
    fi
  done <<EOF
$BLOCKS
EOF
  # No marker for an id outside the table.
  local marked
  marked=$(grep -E '^// (BEGIN|END) COPY ' "$shim" | sed -E 's#^// (BEGIN|END) COPY ([^ ]+).*#\2#' | sort -u || true)
  local m
  for m in $marked; do
    case " $ids " in
      *" $m "*) ;;
      *)
        echo "shim-check: marker for unknown block id '$m' in the shim" >&2
        fail=1
        ;;
    esac
  done
  rm -rf "$work"
  return "$fail"
}

# A fresh copy of the four files under a new temporary root.
copy_tree() {
  local from="$1" to="$2"
  local f
  for f in "$SHIM_REL" "$ANIM" "$MATH" "$CAGE"; do
    mkdir -p "$to/$(dirname "$f")"
    cp "$from/$f" "$to/$f"
  done
}

# Replace line <n> of <file> by <text> (portable: no sed -i).
set_line() {
  local file="$1" n="$2" text="$3"
  awk -v n="$n" -v t="$text" 'NR == n { print t; next } { print }' "$file" > "$file.tmp"
  mv "$file.tmp" "$file"
}

# Line number of the first line matching <pattern> (grep -E) in <file>.
line_of() {
  grep -nE -- "$2" "$1" | head -1 | cut -d: -f1
}

self_test() {
  local root="$1"
  local base
  base=$(mktemp -d)
  local fail=0
  local t

  # The untouched copy passes.
  t="$base/clean"
  copy_tree "$root" "$t"
  if check "$t" 2>/dev/null; then
    echo "self-test: untouched copy passes (ok)"
  else
    echo "self-test: the untouched copy fails" >&2
    check "$t" || true
    fail=1
  fi

  expect_failure() {
    local name="$1" dir="$2"
    if check "$dir" 2>/dev/null; then
      echo "self-test: '$name' was not detected" >&2
      fail=1
    else
      echo "self-test: '$name' detected (ok)"
    fi
  }

  # 1. A changed line in the middle of FigureMarks (source side).
  t="$base/marks"
  copy_tree "$root" "$t"
  local ms me mid
  ms=$(line_of "$t/$ANIM" '^struct FigureMarks: Equatable \{$')
  me=$(tail -n +"$((ms + 1))" "$t/$ANIM" | grep -nE '^}$' | head -1 | cut -d: -f1)
  me=$((ms + me))
  mid=$(((ms + me) / 2))
  set_line "$t/$ANIM" "$mid" "$(sed -n "${mid}p" "$t/$ANIM") // drift"
  expect_failure "changed line $mid inside FigureMarks" "$t"

  # 2. A changed line in FigureSegment (shim side).
  t="$base/segment"
  copy_tree "$root" "$t"
  local seg
  seg=$(line_of "$t/$SHIM_REL" '^// BEGIN COPY FigureSegment ')
  set_line "$t/$SHIM_REL" "$((seg + 2))" "    let from: Int // drift"
  expect_failure "changed line in FigureSegment" "$t"

  # 3. A changed line in T.revealed (source side, inside the function).
  t="$base/revealed"
  copy_tree "$root" "$t"
  local rv
  rv=$(line_of "$t/$ANIM" '^    static func revealed\(')
  set_line "$t/$ANIM" "$((rv + 2))" "$(sed -n "$((rv + 2))p" "$t/$ANIM") // drift"
  expect_failure "changed line in T.revealed" "$t"

  # 4. A deleted END COPY FigureMarks.
  t="$base/end"
  copy_tree "$root" "$t"
  grep -vxF '// END COPY FigureMarks' "$t/$SHIM_REL" > "$t/shim.tmp" || true
  mv "$t/shim.tmp" "$t/$SHIM_REL"
  expect_failure "deleted END COPY FigureMarks" "$t"

  # 5. A duplicated BEGIN COPY DrawnFigure.
  t="$base/begin"
  copy_tree "$root" "$t"
  awk '{ print } /^\/\/ BEGIN COPY DrawnFigure / { print }' "$t/$SHIM_REL" > "$t/shim.tmp"
  mv "$t/shim.tmp" "$t/$SHIM_REL"
  expect_failure "duplicated BEGIN COPY DrawnFigure" "$t"

  # 6. A second struct FigureSegment start line in the source.
  t="$base/second"
  copy_tree "$root" "$t"
  printf '\nstruct FigureSegment: Equatable {\n    let other: Int\n}\n' >> "$t/$ANIM"
  expect_failure "second struct FigureSegment in the source" "$t"

  rm -rf "$base"
  if [ "$fail" -ne 0 ]; then
    echo "shim self-test: FAILED"
    return 1
  fi
  echo "shim self-test: passed"
  return 0
}

if [ "${1:-}" = "--self-test" ]; then
  ROOT="${2:-.}"
  self_test "$ROOT"
  exit $?
fi

ROOT="${1:-.}"
if check "$ROOT"; then
  echo "shim check: passed ($SHIM_REL matches its sources)"
  exit 0
fi
echo "shim check: FAILED"
exit 1
