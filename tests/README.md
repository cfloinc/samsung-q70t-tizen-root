# tests

## agent-crash.sh

Regression test for the boot loop in
[issue #3](https://github.com/cfloinc/samsung-q70t-tizen-root/issues/3).

`agent.sh` used to run a job and delete it only after it returned. A job that
rebooted (or killed the agent) never returned, so the job stayed in `cmd/in`
and ran again on every boot. This test simulates the power cut with a fake
`reboot` that kills the agent's process group, then checks whether the job is
still queued.

- **On `persistent-hook/agent.sh` v3 it fails.** That failure is the bug.
- It passes against an agent that claims the job (moves it to `cmd/run`) before
  executing it. Pass the candidate as the first argument.

Run on Linux:

```sh
sh tests/agent-crash.sh
sh tests/agent-crash.sh /path/to/candidate-agent.sh
```

Or in a container, no TV and no root needed:

```sh
docker run --rm -v "$PWD:/repo" -w /repo debian:bookworm \
  sh tests/agent-crash.sh
```

The test uses a temporary command directory, a fake `reboot`, and the current
UID for the job ownership check, so it never touches `/opt` or a TV.

## Why this exists

The failure was not timing-dependent or hardware-specific. It was a job
lifecycle bug: the job was removed after execution instead of being claimed
before it. A crash-restart test at this layer would have caught it before the
agent went into the boot path. Test any boot-time job runner the same way: kill
the process in the middle of a job, restart it, and assert the job does not
replay.
