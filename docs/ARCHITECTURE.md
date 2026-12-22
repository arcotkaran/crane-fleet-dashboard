# Architecture

## Components

| Component | File | Responsibility |
|---|---|---|
| Page | `app/dashboard.html` | All display logic, in one file with no framework or external assets. Decides what counts as healthy. |
| Service | `app/server.ps1` | Small HTTP server on the loopback address. Validates requests, runs batch files, writes the action log. |
| Transport | `app/*.bat` | Runs `ping` and `plink`, sorts failures into types, and writes one JSON result. |
| Controller check | `app/remote-check.sh` | Runs on the crane. Reads CPU, memory, disk, versions and service status. |
| Vision check | `app/vision-check.sh` | Runs on the vision PC. Reads Docker container state and usage. |
| Actions | `app/actions/*.sh` | The only scripts that change anything. |
| Inventory | `app/cranes.csv` | Machine names, groups and addresses. |
| Demo | `demo/demo_server.py` | Simulated backend with the same API. |

## Opening the dashboard

```mermaid
sequenceDiagram
    participant P as Page
    participant S as server.ps1
    participant B as Batch files
    participant C as Crane

    P->>S: GET /api/cranes
    S-->>P: Fleet list
    P->>S: GET /api/ping-all
    S->>B: ping-all.bat
    par every crane at once
        B->>C: 4 pings
    end
    S-->>P: Ping results for the whole fleet
    loop each crane that replied
        P->>S: GET /api/cranes/NAME/check?sweep=1
        S->>B: crane-check.bat (15 s limit)
        B->>C: remote-check.sh over SSH
        C-->>B: One line of JSON
        S-->>P: Result, card updates
    end
```

A crane that does not answer ping is marked down without trying SSH, which would only wait for a timeout. Its vision PC is a separate machine, so that is still checked.

The page sends one request at a time during this pass. If you click a crane while it runs, your request goes next.

## HTTP API

| Method and path | Effect |
|---|---|
| `GET /` | The page, with a session token inserted |
| `GET /api/cranes` | Fleet list |
| `GET /api/ping-all` | Pings every crane in parallel |
| `GET /api/cranes/{name}/check` | Ping plus SSH check. `?sweep=1` skips the ping and uses the short limit |
| `GET /api/cranes/{name}/vision` | Vision PC check. `?sweep=1` uses the short limit |
| `POST /api/cranes/{name}/{plcd or daqd}/{start or stop}` | Starts or stops an application |
| `POST /api/cranes/{name}/telemetry/restart` | Restarts the telemetry stack |
| `POST /api/cranes/{name}/vision/restart` | Restarts the vision containers |

A wrong `Host` header or token returns 403. Any other path or action returns 404. The browser never sends a command, only a name that must match a fixed list.

## Deciding a crane's status

For the controller PC, the first match wins:

| Order | Condition | Card |
|---|---|---|
| 1 | No ping reply | Down |
| 2 | SSH failed | Down |
| 3 | An application or telemetry service is stopped, failed or missing | Down |
| 4 | A service's state is unclear | Attention |
| 5 | CPU, memory or disk at 75% or more | Attention |
| 6 | Some pings lost | Attention |
| 7 | None of the above | Healthy |

If the check itself times out or returns nothing, the card shows Attention, because the crane's real state is unknown.

For the vision PC, an SSH failure or a container that is not running counts as Down. A missing password, a Docker error or a timed-out check counts as Attention. The card shows whichever PC is worse.

Service status text varies between init systems. The page first looks for refused `sudo` and missing-service messages. It then uses systemd's `Active:` line, then older wording, then the exit code. If none of those settle it, the state is shown as unknown rather than guessed.

## Restarting the telemetry stack

The three services depend on each other, so order matters. The script stops the gateway, then the database, then its API, and starts them again as database, API, gateway. It checks each step and stops at the first failure. The page then reports a partial restart and shows the output.

## Security model

| Risk | How it is handled |
|---|---|
| Other machines reaching the service | It listens on the local machine only |
| Another website calling the service from the user's browser | `Host` header check, plus a random token created at each start |
| Running arbitrary commands | Fixed list of actions. Names and addresses in the inventory are validated at startup |
| Passwords on disk | Typed at startup, held in memory, never written to a file |
| `sudo` password in the crane's process list | Sent through standard input, not as an argument |
| A machine impersonating a crane | A changed SSH host key is always an error |
| Accidental clicks | Every action asks for confirmation |
| Knowing who did what | Requests and results are logged with the Windows user name |

### Known limits

- `plink` receives the SSH password as a command-line argument, so it can be visible in the monitoring host's process list while a check runs. Newer versions of `plink` can read it from a file instead, but that conflicts with keeping passwords off disk. SSH keys would solve both.
- A host key seen for the first time is accepted automatically. Loading known keys beforehand would close that gap.
- Other users logged in to the same monitoring host can open a running dashboard. Anything they do is logged under the name of the person who started it.
- The service handles one request at a time. While a restart runs, other checks from that dashboard window wait.
- There is no history or alerting. It shows the state at the time of the check.

## Design decisions

**PowerShell and batch files instead of Python.** An earlier Python version could not be used on the monitoring host. The HTTP server was rebuilt on .NET's `TcpListener`, which comes with Windows.

**Scripts sent on each check instead of an agent.** Nothing has to be deployed to the cranes or kept in step with the dashboard. The cost is a new SSH connection per check.

**Results passed through files.** Each batch file writes JSON to a temporary file and the service forwards those bytes unchanged. This avoids Windows console encoding problems.

**Action output captured in a file on the crane.** A service that keeps running can hold a pipe open after `start` returns, which would make the SSH session hang.

**One dashboard per user.** Each copy takes the first free port from 8765 up, so several engineers can use the same host with their own logins.
