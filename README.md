# agentmon

Tiny always-on-top Electron panel for **CPU**, **memory**, **GPU**, and **disk** across your local machine and SSH-reachable LAN hosts.

![agentmon floating panel](docs/panel.png)

A personal ops utility: low chrome, fast glanceability, resizable layout, in-app host inventory, and optional sleep / restart controls for lab machines.

## Why this exists

I wanted a floating strip on a secondary display while coding. Browser tabs and heavy dashboards were too noisy, so this app is:

- Frameless and lightweight
- Persistent window size and position
- Polled over SSH multiplexing wrappers you already trust
- Safe by default for public sharing: host inventory and secrets stay outside the repo

## Features

### Monitoring

- Local + remote host metrics (CPU / memory / GPU / disk)
- Toggle **percent** vs **units** (used GB, effective GHz) from the app menu
- Fleet summary row (average of online hosts + availability), hidden until toggled
- Light / dark theme
- Compact multi-column layout when the window is short and wide
- TCP reachability probe (IPv4-first for `.local`) before SSH sampling
- Poll watchdog so a wedged remote sample cannot freeze the panel forever

### Host inventory UI

- Top-bar **hosts** opens a full settings view (list + form)
- Edit label, kind, SSH host, port, user, and password
- Enable / disable hosts without deleting them
- **Add host** and **Duplicate** (clone creds, clear hostname for another machine)
- Saves to gitignored `config/hosts.json` and syncs each wrapper `.env`
- New remotes without a wrapper get `config/wrappers/<id>/ssh.sh` auto-created

### Power and schedules

- Per-host power modal: sleep or restart that machine
- Global modal: restart all, sleep all, timer all, enable / disable auto sleep
  - Restart all forces remote reboots first; this Mac restarts only if every remote confirms
  - Timer all arms a 24h `HH:MM` sleep-all countdown
  - Auto sleep toggles overnight schedules on managed LAN hosts

### Window UX

- App modal: restart app, always on top, percent / units display
- Hover auto-pin with idle countdown chip; click to send behind for 5s
- macOS LaunchAgent install for login auto-start via `agentmon login`

## Architecture

```text
renderer (UI + hosts settings)
    ^ metrics / settings IPC
main process
    |- local samplers (os / vm_stat / ioreg / df)
    |- remote samplers (SSH wrapper scripts)
    |- TCP reachability probe before SSH
    |- host settings read/write (gitignored inventory)
    '- window state + pin preference (Electron userData)
```

| Layer | Role |
| --- | --- |
| `src/main` | Electron main, polling, sleep / restart, GPU, host settings |
| `src/renderer` | Floating panel UI + hosts settings view |
| `src/shared` | Host config types + fleet aggregation |
| `bin/agentmon` | Global CLI wrapper around `serve.sh` |
| `config/hosts.json` | Private inventory (gitignored) |
| `config/hosts.example.json` | Public sample inventory |
| `config/wrappers/` | Auto-generated SSH wrappers (gitignored) |

Polling defaults to **2.5s**. Remote Linux CPU uses a short `/proc/stat` delta; Darwin remotes approximate CPU from load average; GPU uses `ioreg` on macOS and i915 engine runtime on Linux when available; disk comes from `df` (macOS prefers `/System/Volumes/Data` so APFS system snapshots do not under-report usage).

## Quick start

```bash
git clone https://github.com/torrefrancae/agentmon.git
cd agentmon
npm install
cp config/hosts.example.json config/hosts.json
# edit config/hosts.json, or launch and use the hosts settings UI
npm start
```

### CLI

```bash
ln -sf "$(pwd)/bin/agentmon" ~/bin/agentmon   # once

agentmon            # start (also: start | open | run)
agentmon stop
agentmon restart
agentmon status
agentmon login      # macOS login auto-start
agentmon logout
```

Or:

```bash
./serve.sh --headless
./serve.sh --stop
./serve.sh --install-login
./serve.sh --uninstall-login
```

## Configure hosts

**Preferred:** open the panel, click **hosts**, edit the form, then **save**.

Or edit `config/hosts.json` by hand:

```json
{
  "id": "linux-lab",
  "label": "linux-lab",
  "kind": "linux",
  "source": "ssh",
  "enabled": true,
  "sshScript": "~/path/to/ssh-linux-lab.sh",
  "sshHost": "linux-lab.local",
  "sshPort": 22,
  "sshUser": "your-user",
  "sshPassword": ""
}
```

See `examples/ssh-wrapper.example.sh` and `examples/env.example`.

Notes:

- Prefer SSH keys. Keep any sudo password in local config / wrapper `.env` (`SSH_PASSWORD`), never in git.
- Disabled hosts are skipped for polling, sleep, and restart.
- `.local` hostnames follow machines across DHCP better than hard-coded LAN IPs.
- Online means TCP port 22 succeeded (IPv4 preferred), then samples run over your wrapper.

## Security posture

- No credentials are stored in this repository
- Private host names, IPs, passwords, and SSH wrapper paths belong in gitignored `config/hosts.json` / `config/wrappers/` / `.env` files
- Remote sudo passwords (if used) are passed on stdin and scrubbed from error strings
- Renderer runs with `contextIsolation`, no Node integration, and a tight CSP

If you fork this for a portfolio demo, keep your real inventory private and ship only the example config.

## Stack

- Electron 35
- TypeScript (separate main / renderer compiles)
- Plain CSS with fluid `clamp()` sizing
- Node `child_process` + `net` for SSH and reachability

## License

MIT
