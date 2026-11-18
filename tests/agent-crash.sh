#!/bin/sh
# agent-crash.sh — does a queued job survive a power cut?
#
# The boot loop (issue #3): agent.sh runs a job and deletes it only after it
# returns. A job that reboots (or otherwise kills the agent) never returns, so
# the job stays in cmd/in and runs again on every boot.
#
# This test simulates that power cut without a TV: the job kills its own
# process group, then the test checks whether the job file is still queued.
#
# On agent.sh v3 this test FAILS. That failure is the bug. It passes once the
# agent claims the job (moves it out of cmd/in) before executing it.
#
# Requires Linux (setsid). Run directly or in a container:
#   docker run --rm -v "$PWD:/repo" -w /repo debian:bookworm sh tests/agent-crash.sh
#
# Optional argument: path to a candidate agent.sh (default: persistent-hook/agent.sh).
#   sh tests/agent-crash.sh /tmp/agent-fixed.sh

set -eu

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
agent=${1:-$repo/persistent-hook/agent.sh}

[ -f "$agent" ] || { echo "agent not found: $agent" >&2; exit 2; }
[ "$(uname -s)" = "Linux" ] || {
  echo "run this on Linux, or in the container shown in tests/README.md" >&2
  exit 2
}
command -v setsid >/dev/null 2>&1 || { echo "setsid is required" >&2; exit 2; }

work=$(mktemp -d)
agent_pid=
cleanup() {
  if [ -n "${agent_pid:-}" ]; then
    kill -KILL "$agent_pid" 2>/dev/null || true
  fi
  rm -rf "$work"
}
trap cleanup EXIT INT TERM

mkdir -p "$work/cmd/in" "$work/cmd/out" "$work/cmd/archive" "$work/bin"

# Point the agent at the temporary command directory.
sed "s|^D=.*|D=$work/cmd|" "$agent" > "$work/agent.sh"
chmod +x "$work/agent.sh"

# A fake reboot: kill the agent's whole process group, as a power cut would.
cat > "$work/bin/reboot" <<'EOF'
#!/bin/sh
kill -KILL 0
EOF
chmod +x "$work/bin/reboot"

uid=$(id -u)

PATH="$work/bin:$PATH" TVROOT_AGENT_UID="$uid" \
  setsid sh "$work/agent.sh" >/dev/null 2>&1 &
agent_pid=$!

# Queue the job after the agent is polling.
sleep 1
printf 'echo ran >> %s/runs\nreboot\n' "$work" > "$work/cmd/in/power.sh"

# Wait up to 10 s for the job to run.
i=0
while [ ! -s "$work/runs" ] && [ "$i" -lt 100 ]; do
  sleep 0.1
  i=$((i + 1))
done
if [ ! -s "$work/runs" ]; then
  echo "INCONCLUSIVE: the agent never ran the job" >&2
  exit 2
fi

# Give the killed process group a moment to be reaped.
sleep 1

if [ -e "$work/cmd/in/power.sh" ]; then
  echo "FAIL: the job survived a simulated power cut and is still in cmd/in."
  echo "      On a real boot it runs again and reboots again: a loop."
  echo "      This is the v3 bug in issue #3. Move the job to a run"
  echo "      directory before executing it, then re-run this test."
  exit 1
fi

echo "PASS: the job left cmd/in before it ran; a power cut cannot replay it."
