#!/usr/bin/env bash
# No-edit invariant of the visionOS work (PLAN-visionos §3.2, acceptance S2): the branch only adds files, and none of
# them inside the iOS app's tree. Fails if the diff against the base
#   - touches, with any status (an addition too), a path under App/, Sources/, Tests/, AppTests/ or UITests/, or one
#     of project.yml, Package.swift, .github/workflows/ci.yml;
#   - has any status other than A (added) on any other path of the repository: no existing file may be modified,
#     deleted, renamed or retyped. A line the script cannot read fails as well.
#
# Usage: scripts/vision-no-edit-check.sh [<base ref>]     base defaults to origin/main; diff = <base>...HEAD
#        scripts/vision-no-edit-check.sh --stdin          classify `git diff --name-status --no-renames` lines
#                                                         read from stdin (used to test the rules)
# The diff is taken with --no-renames, so a rename shows as a deletion plus an addition.
set -euo pipefail

if [ "${1:-}" = "--stdin" ]; then
  LIST=$(cat)
else
  BASE="${1:-origin/main}"
  echo "Merge base of $BASE and HEAD: $(git merge-base "$BASE" HEAD)"
  LIST=$(git -c core.quotePath=false diff --name-status --no-renames "$BASE...HEAD")
fi

echo "Changed paths (status, path):"
if [ -n "$LIST" ]; then
  printf '%s\n' "$LIST"
else
  echo "(none)"
fi

FAIL=0
TAB=$(printf '\t')
while IFS="$TAB" read -r STATUS FILE; do
  [ -n "$STATUS" ] || continue
  # git quotes a path with special characters; the rules below go by its first characters.
  FILE="${FILE#\"}"
  case "$FILE" in
    App/*|Sources/*|Tests/*|AppTests/*|UITests/*|project.yml|Package.swift|.github/workflows/ci.yml)
      echo "::error::no-edit invariant: $STATUS $FILE (this path must not change at all)"
      FAIL=1
      ;;
    *)
      if [ "$STATUS" != "A" ]; then
        echo "::error::no-edit invariant: $STATUS $FILE (only additions are allowed; existing files must not change)"
        FAIL=1
      fi
      ;;
  esac
done <<EOF
$LIST
EOF

if [ "$FAIL" -ne 0 ]; then
  echo "no-edit check: FAILED"
  exit 1
fi
echo "no-edit check: passed"
