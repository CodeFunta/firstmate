#!/usr/bin/env bash
set -u
calls=/tmp/fm-windows-herdr-calls.$$.log
details=/tmp/fm-windows-herdr-details.$$.log
: > "$calls"
: > "$details"
record() { last_result="$1|$2"; printf "RESULT|%s|%s\\n" "$1" "$2"; }
limit() { :; }
herdr_call() {
  if [ "${2:-}" = send-text ]; then
    printf 'SEND_TEXT|%s\n' "${4:-}" >> "$calls"
  elif [ "${2:-}" = read ]; then
    printf '%s\n%s\n' "$primitive_marker" "$e2e_marker"
  fi
  return 0
}
run_delivery_blocks() {
  pane_id=pane-1
  primitive_marker=primitive-marker
  e2e_marker=e2e-marker
if herdr_call pane send-text "$pane_id" "Write-Output \$env:FM_WINDOWS_PRIMITIVE_MARKER" >>"$details" 2>&1 &&
herdr_call pane send-keys "$pane_id" enter >>"$details" 2>&1 &&
herdr_call pane wait-output "$pane_id" --match "$primitive_marker" --timeout 10000 >>"$details" 2>&1; then
capture=$(herdr_call pane read "$pane_id" --source recent --lines 200 2>>"$details" || true)
if printf '%s' "$capture" | grep -Fq "$primitive_marker"; then
record 'Text send, key send, and capture' PASS 'pane send-text plus pane send-keys enter was observable through pane read'
else
record 'Text send, key send, and capture' FAIL 'send operations returned success, but pane read did not contain the marker'
limit 'Sent text could not be verified through pane capture.'
fi
else
record 'Text send, key send, and capture' FAIL 'send-text, send-keys, or wait-output failed'
limit 'Text delivery or capture could not complete headlessly.'
fi
if herdr_call pane send-text "$pane_id" "Write-Output \$env:FM_WINDOWS_E2E_MARKER" >>"$details" 2>&1 &&
herdr_call pane send-keys "$pane_id" enter >>"$details" 2>&1 &&
herdr_call pane wait-output "$pane_id" --match "$e2e_marker" --timeout 10000 >>"$details" 2>&1; then
e2e_capture=$(herdr_call pane read "$pane_id" --source recent --lines 200 2>>"$details" || true)
if printf '%s' "$e2e_capture" | grep -Fq "$e2e_marker"; then
record 'End-to-end shell stand-in' PASS 'stubbed worktree, pane shell stand-in, steer, capture, and named-session teardown completed'
else
record 'End-to-end shell stand-in' FAIL 'the e2e steer was not found in the final capture'
limit 'The end-to-end steer could not be verified through capture.'
fi
else
record 'End-to-end shell stand-in' FAIL 'the shell stand-in could not receive or acknowledge the steer'
limit 'The end-to-end steer did not complete headlessly.'
fi
}
run_delivery_blocks
primitive_expected='Write-Output $env:FM_WINDOWS_PRIMITIVE_MARKER'
e2e_expected='Write-Output $env:FM_WINDOWS_E2E_MARKER'
primitive_actual=$(sed -n '1p' "$calls" | sed 's/^SEND_TEXT|//')
e2e_actual=$(sed -n '2p' "$calls" | sed 's/^SEND_TEXT|//')
[ "$primitive_actual" = "$primitive_expected" ] || { printf 'literal primitive PowerShell mismatch: <%s>\n' "$primitive_actual"; exit 1; }
[ "$e2e_actual" = "$e2e_expected" ] || { printf 'literal e2e PowerShell mismatch: <%s>\n' "$e2e_actual"; exit 1; }
[ "${last_result%%|*}" = 'End-to-end shell stand-in' ] && [ "${last_result#*|}" = PASS ] || { printf 'delivery block did not pass: %s\n' "$last_result"; exit 1; }
run_cwd_case() {
  stub_cwd=$1
  observed_cwd=$2
  last_result=unset
if expected_normalized=$(printf '%s' "$stub_cwd" | tr '\134' '/' | tr '[:upper:]' '[:lower:]') &&
observed_normalized=$(printf '%s' "$observed_cwd" | tr '\134' '/' | tr '[:upper:]' '[:lower:]') &&
[ -n "$observed_cwd" ] && [ -n "$expected_normalized" ] && [ -n "$observed_normalized" ] &&
printf '%s' "$observed_normalized" | grep -Fq "$expected_normalized"; then
record 'Live cwd tracking' PASS "pane get reported the changed worktree stub cwd: $observed_cwd"
else
record 'Live cwd tracking' DEGRADED "pane launch cwd worked, but changed foreground_cwd was unavailable or mismatched: ${observed_cwd:-empty}"
fi
  printf 'CWD_RESULT|%s|%s\n' "$stub_cwd" "$last_result"
}
run_cwd_case 'C:\Work\Repo' 'c:/work/repo'
[ "${last_result#*|}" = PASS ] || { printf 'mixed-case slash-normalized cwd was not accepted: %s\n' "$last_result"; exit 1; }
run_cwd_case 'C:\Work\Repo' ''
[ "${last_result#*|}" = DEGRADED ] || { printf 'empty cwd was not rejected: %s\n' "$last_result"; exit 1; }
run_cwd_case 'C:\Work\Repo' 'D:/Other/Repo'
[ "${last_result#*|}" = DEGRADED ] || { printf 'unrelated cwd was not rejected: %s\n' "$last_result"; exit 1; }
PATH=/nonexistent run_cwd_case 'C:\Work\Repo' 'c:/work/repo'
[ "${last_result#*|}" = DEGRADED ] || { printf 'failed translation was not rejected: %s\n' "$last_result"; exit 1; }
printf 'WINDOWS_HERDR_HARNESS_PASS\n'
