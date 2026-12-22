# Crane Fleet Dashboard

A web dashboard that shows the health of a fleet of automated cranes on one page, and lets an engineer start, stop or restart a short, fixed list of services on them.

It was designed for a locked-down Windows host where nothing could be installed. It runs on what was already there: PowerShell, batch files and PuTTY's `plink`. Nothing is installed on the cranes either.

![Fleet overview with ten simulated cranes](docs/screenshots/fleet-light.png)

> **About this repository.** This is a sanitized version of a tool built for real equipment. Every crane name, network address, account, service and container name here is a placeholder. The screenshots show simulated data.

## The problem

Each crane carries an industrial Linux PC, and some carry a second one for camera processing. Without a shared view, checking a crane means opening an SSH session, running several commands, and repeating that for the next crane.

The tool had to work within these limits:

- **No installs on the monitoring host**, so no Python, Node or monitoring suite.
- **No agent on the cranes**, which are production machines.
- **No passwords saved in files.**
- **Hard to misuse**, because its buttons act on live equipment.

## What it does

| Area | What you see or do |
|---|---|
| Fleet view | One card per crane, colored by its worst problem, with totals for healthy, attention and down |
| Network | Reachability, average ping and packet loss |
| Controller PC | CPU, memory, disk, and application versions |
| Services | State of two applications and a three-part telemetry stack, with the raw status output |
| Vision PC | State, CPU and memory of two Docker containers |
| Actions | Start or stop an application, restart the telemetry stack in order, restart the vision containers |
| Safety | A confirmation for every action, and a log of who requested what and the result |

![Details for one crane in the dark theme](docs/screenshots/crane-detail-dark.png)

## Try the demo

The demo needs Python 3 and nothing else. It serves the real page with simulated data and contacts no other machine.

```
python demo/demo_server.py
```

It opens `http://localhost:8765/`. The sample fleet includes a stopped service, a failed container, high load, a filling disk and an unreachable crane. Start, stop and restart work, and change the simulated state.

Run the tests with:

```
python -m unittest discover tests
```

## How it works

```mermaid
flowchart LR
    B["Browser<br/>dashboard.html"] -- "HTTP on localhost<br/>with session token" --> S["server.ps1<br/>PowerShell service"]
    S -- "fixed list of<br/>batch files" --> W["Batch files"]
    W -- "ping" --> C
    W -- "plink (SSH)<br/>script sent each time" --> C["Crane controller PC<br/>Linux services"]
    W -- "plink (SSH)" --> V["Crane vision PC<br/>Docker containers"]
    S --> L[("actions.log")]
```

1. The page pings every crane at once, so unreachable cranes show up within seconds.
2. It then checks the cranes over SSH one by one, with a 15-second limit each, so a hung crane cannot block the rest.
3. Each check sends a small read-only shell script to the crane, which returns one line of JSON.
4. Clicking a crane runs a full check and shows the details.

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) covers the components, request flow, security model and design trade-offs. [docs/METRICS.md](docs/METRICS.md) has the numbers.

## Repository layout

```
app/        The dashboard: page, PowerShell service, batch files, shell scripts
  actions/  The only scripts that can change anything on a crane
demo/       Simulated backend with the same HTTP API
tests/      Tests for the demo API and the crane check script
docs/       Architecture, metrics and screenshots
```

## Using it on real machines

1. List your machines in `app/cranes.csv`: name, group, controller address, and optionally a vision PC address. The file has no header row.
2. Set the account names in `app/crane-env.bat` and `app/vision-env.bat`.
3. Replace the placeholder service names in `app/server.ps1`, `app/remote-check.sh`, `app/dashboard.html` and `app/actions/`.
4. Run `app\start-dashboard.bat` and type the passwords when asked.

Keep your own inventory out of version control.

## Possible next steps

- Alerts when a service stops or a crane becomes unreachable, so nobody has to be watching the page.
- History, to show trends and recurring faults.

## Status

The demo and tests in this repository have been run. The PowerShell service and batch files were adapted from the working tool by renaming, and this renamed version has not been run against real machines.
