#!/bin/sh
. "$(dirname "$0")/lib.sh"

set_budget() { jq -c "$1" "$F/budgets.json" > "$F/b.tmp" && mv "$F/b.tmp" "$F/budgets.json"; }

# slow_opencode: widen the check-then-append window so concurrent sends race.
slow_opencode() {
  cat > "$T/bin/opencode" <<EOF
#!/bin/sh
sleep 0.3
printf '%s\n' "\$*" >> "$T/calls.log"
EOF
  chmod +x "$T/bin/opencode"
}

test_concurrent_sends_respect_budget() {
  slow_opencode
  set_budget '.api.messages = 3'
  for i in 1 2 3 4 5 6; do
    OPENCODE_SESSION_ID=ses_a "$SEND" --feature "$F" --to ses_b --type STATUS --status INFO --body "c$i" >/dev/null 2>&1 &
  done
  wait
  sent=$(jq -s '[.[] | select(.result == "sent")] | length' "$F/ledger.jsonl")
  [ "$sent" = 3 ] || { echo "  sent $sent, want 3"; return 1; }
  jq -e . "$F/ledger.jsonl" >/dev/null || { echo "  corrupt ledger line"; return 1; }
}

test_lock_released_after_send_and_refusal() {
  OPENCODE_SESSION_ID=ses_a "$SEND" --feature "$F" --to ses_b --type STATUS --status INFO --body i >/dev/null 2>&1
  OPENCODE_SESSION_ID=ses_a "$SEND" --feature "$F" --to ses_a --type STATUS --status INFO --body i >/dev/null 2>&1
  [ ! -e "$F/.ledger.lock" ] || { echo "  lock left behind"; return 1; }
}

test_stale_lock_from_dead_process_is_taken_over() {
  mkdir "$F/.ledger.lock" && echo 999999 > "$F/.ledger.lock/pid"
  assert_exit 0 env OPENCODE_SESSION_ID=ses_a "$SEND" --feature "$F" --to ses_b --type STATUS --status INFO --body i
}

run_test test_concurrent_sends_respect_budget
run_test test_lock_released_after_send_and_refusal
run_test test_stale_lock_from_dead_process_is_taken_over
summary
