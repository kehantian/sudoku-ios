# Sourced by the icon probe scripts. bash 3.2 compatible (macOS /bin/bash), no `set -e` on purpose:
# every probe must run to the end and record what it saw.
set +e
REPO="${GITHUB_WORKSPACE:-$(pwd)}"
PROBE_SRC="$REPO/design/icon-probe"
TOOLS="$PROBE_SRC/tools"
P="${PROBE_OUT:-$REPO/probe-out}"
mkdir -p "$P/logs" "$P/renders" "$P/work"
RES="$P/results.env"
touch "$RES"
XC="$(xcode-select -p 2>/dev/null)"
XC="${XC%/Contents/Developer}"

# rec KEY VALUE: one line per result; the last value of a key wins (see get in summary.sh).
rec() { printf '%s=%s\n' "$1" "$(printf '%s' "$2" | tr '\n' ' ')" >> "$RES"; }

# with_timeout SECS cmd args...: macOS has no timeout(1); SIGALRM ends the command (exit 142).
with_timeout() { _s="$1"; shift; perl -e 'alarm shift @ARGV; exec @ARGV or die "exec failed: $!\n"' "$_s" "$@"; }

# logrun LOGFILE SECS cmd args...: appends the command line, its output and its exit code to LOGFILE;
# returns the exit code.
logrun() {
  _log="$1"; _secs="$2"; shift 2
  { printf '\n$'; printf ' %q' "$@"; printf '\n'; } >> "$_log"
  with_timeout "$_secs" "$@" >> "$_log" 2>&1
  _rc=$?
  printf '[exit %s]\n' "$_rc" >> "$_log"
  return $_rc
}
