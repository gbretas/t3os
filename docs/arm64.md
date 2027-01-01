# t3os on ARM

`stick/existing.sh` sets up t3os on an ARM Ubuntu 26.04 that already runs. See
[how to use it](setup-by-hand.md#use-an-ubuntu-that-already-runs). The USB stick is only for
Intel and AMD.

The downloads for ARM come from the work in discussion #357. Discussion #344 asked for an
install on a machine that already runs.

## What we tested

On 2027-01-01, in an isolated OrbStack machine with Ubuntu 26.04 on a Mac mini M4 Pro:

| Test | Result |
|---|---|
| Install from a clone, on a new machine | Ready in 2 min 38 s, no failed step |
| Tools | T3 Code 0.1.18, Claude Code 2.1.358, Codex 0.180.0, OpenCode 2.7.0 and Node 26.15.1 start. All are ARM programs |
| Two agent screens at the same time | `:101` and `:102`, each with its own Chrome 159 and its own profile. A cookie set in one is not in the other. Chrome keeps its sandbox |
| Docker 29.1.3 | Run, build and Compose work, with the setting below |
| Restart | T3 Code, the firewall and Docker come back. The screens follow after 30 seconds |
| `t3os-doctor` | No FAIL |
| Another OrbStack machine on the same Mac | Its kernel settings did not change |

## Speed

The same Mac, median of 3 runs, in seconds. The machine had no limit of its own for processors
and memory. The first two columns are from one day earlier:

| Test | macOS 27 | Debian container | t3os |
|---|---|---|---|
| Delete 373,000 files with `git clean` | 30.5 | 3.5 | 3.5 |
| `pnpm install --offline` of the same files | 24.4 | 13.8 | 12.2 |
| Add 8 Git worktrees of 20,000 files at the same time | 6.0 | 2.8 | 2.4 |
| Delete the 8 worktrees | 7.1 | 1.0 | 1.0 |
| Start 2,000 processes | 5.2 | 0.5 | 1.5 |
| A loop in Node on one core | 2.7 | 2.9 | 2.9 |

The first two tests use [this benchmark](https://github.com/NullVoxPopuli/disk-perf-git-and-pnpm)
with `--ignore-scripts`. The Mac did other work during the macOS runs, so those can be too slow.
The gain is from Linux, not from t3os.

Ubuntu 26.04 makes the process test slower: its `env` is the Rust version. With the GNU `env` and
`true` on the same t3os, 2,000 processes take 0.6 seconds.

Geekbench 6.7.1, single-core and multi-core: [3,528 and 19,218](https://browser.geekbench.com/v6/cpu/19660840)
on macOS, [3,169 and 14,444](https://browser.geekbench.com/v6/cpu/19663283) on t3os. The ARM build of
Geekbench is a preview, and OrbStack gave the machine 11 of the 12 cores.

## Limits

- **Not tested on Intel or AMD:** `existing.sh` accepts them, but it ran only on ARM. OrbStack can
  emulate Intel, but `tar` of Ubuntu 26.04 does not work there, also without t3os.
- **Not tested:** prompts to the agents (nobody signed in to them), Tailscale and a screen over
  it, `t3os update`, a cloud server, and a PC with an ARM processor.
- There is no GPU in the machine. Chrome draws with the processor.
- An OrbStack machine shares its kernel with your other OrbStack machines. So t3os does not
  set its kernel settings there, and there is no hardware watchdog.
- OrbStack mounts `/tmp` in RAM, also after t3os turns that off.
- The kernel, the boot and the clock stay as they are. t3os does not upgrade them.

## Docker in an isolated OrbStack machine

OrbStack refuses an option that the default storage of Docker uses, and `docker build` fails.
Put this in `/etc/docker/daemon.json` and restart Docker:

```json
{ "features": { "containerd-snapshotter": false } }
```
