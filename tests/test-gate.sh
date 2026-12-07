#!/bin/sh
. "$(dirname "$0")/lib.sh"

set_budget() { jq -c "$1" "$F/budgets.json" > "$F/b.tmp" && mv "$F/b.tmp" "$F/budgets.json"; }
done_as() { OPENCODE_SESSION_ID=$1 "$SEND" --feature "$F" --to ses_main --type STATUS --status DONE --body d; }

test_done_without_gate_is_sent() {
  assert_exit 0 done_as ses_a || return 1
  [ "$(ledger_last "$F" | jq -r .result)" = sent ]
}

test_passing_gate_sends_and_records() {
  set_budget '.api.gate = "true"'
  assert_exit 0 done_as ses_a || return 1
  [ "$(ledger_last "$F" | jq -r .result)" = sent ] || return 1
  last_data "$T" | jq -r .text | grep -q 'gate passed: true'
}

test_failing_gate_exits_3_and_does_not_send() {
  set_budget '.api.gate = "echo lint: banned float money >&2; exit 1"'
  done_as ses_a >/dev/null 2>"$T/err"; rc=$?
  [ "$rc" = 3 ] || { echo "  exit $rc, want 3"; return 1; }
  assert_grep 'banned float money' "$T/err" || return 1
  [ "$(ledger_last "$F" | jq -r .result)" = gated ] || return 1
  [ ! -f "$T/calls.log" ] || { echo "  session.prompt was called"; return 1; }
}

test_gated_attempts_do_not_use_budget() {
  set_budget '.api.messages = 1 | .api.gate = "exit 1"'
  done_as ses_a >/dev/null 2>&1
  done_as ses_a >/dev/null 2>&1
  set_budget '.api.gate = "true"'
  assert_exit 0 done_as ses_a
}

test_gate_runs_in_gate_dir() {
  mkdir -p "$T/repo" && : > "$T/repo/marker"
  set_budget ".api.gate = \"test -f marker\" | .api.gate_dir = \"$T/repo\""
  assert_exit 0 done_as ses_a
}

test_gate_only_applies_to_done() {
  set_budget '.api.gate = "exit 1"'
  assert_exit 0 env OPENCODE_SESSION_ID=ses_a "$SEND" --feature "$F" --to ses_main --type STATUS --status INFO --body i
}

test_gate_not_run_when_already_refused() {
  set_budget ".api.messages = 0 | .api.gate = \"touch $T/ran\""
  assert_exit 2 done_as ses_a || return 1
  [ ! -f "$T/ran" ] || { echo "  gate ran before refusal"; return 1; }
}

run_test test_done_without_gate_is_sent
run_test test_passing_gate_sends_and_records
run_test test_failing_gate_exits_3_and_does_not_send
run_test test_gated_attempts_do_not_use_budget
run_test test_gate_runs_in_gate_dir
run_test test_gate_only_applies_to_done
run_test test_gate_not_run_when_already_refused
summary
