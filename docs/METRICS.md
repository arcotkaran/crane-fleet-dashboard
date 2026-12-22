# Metrics

These figures come from the code in this repository. They describe the design, not measured results from a live site.

## Coverage

| Metric | Value | Breakdown |
|---|---|---|
| Readings per controller PC | 12 | Ping, CPU, memory, disk, 5 services, 3 software versions |
| Containers per vision PC | 2 | State, CPU and memory for each |
| Sample fleet | 14 machines | 10 controllers and 4 vision PCs |
| Readings for one pass of the sample fleet | 128 | 10 × 12, plus 4 × 2 containers |
| Possible actions per crane | 5, or 6 with a vision PC | Start and stop for 2 applications, telemetry restart, vision restart |

## Speed

| Metric | Value | Basis |
|---|---|---|
| Pinging 10 responding cranes one after another | About 30 s | Calculated: 4 pings, one second apart, take about 3 s per crane |
| Pinging them in parallel | About 3 to 5 s | Calculated: one crane's ping time, plus up to about 1 s of polling |
| Growth as the fleet grows | Ping time stays roughly flat | Every ping runs at the same time |

## Time limits

| Operation | Limit |
|---|---|
| Fleet ping | 30 s |
| Check during the opening pass | 15 s per machine |
| Full check after a click | 90 s |
| Start or stop an application | 90 s |
| Vision restart | 5 min |
| Telemetry restart | 10 min |

When the fleet ping succeeds, the opening pass for the sample fleet takes at most about 4 minutes: 30 s for ping plus 14 machines at 15 s each. If the ping step returns nothing, the page falls back to full checks, which have the 90 s limit.

## Footprint

| Metric | Value |
|---|---|
| Software installed on each crane | None |
| Software required on the monitoring host | PuTTY's `plink` and a browser |
| Third-party libraries | 0 |
| Application code | About 1,500 lines in 21 files |
| Passwords written to disk | 0 |
| Automated tests | 5 |

## Worth measuring in use

To show operational impact, record these before and after rollout:

- **Time to check the whole fleet**, by hand and with the dashboard.
- **Time to detect** a stopped service, from failure to someone noticing.
- **Time to recover**, from noticing to the service running again.
- **Share of problems found by the dashboard** rather than reported by operators.
- **Actions per week and success rate**, which `actions.log` already records.
