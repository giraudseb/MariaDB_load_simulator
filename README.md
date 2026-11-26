# MariaDB Load Simulator

A native macOS app (Swift / SwiftUI) that simulates a light, multi-site workload on a single MariaDB database. Each site writes to its own set of tables, which makes it easy to demo a geo-replicated MariaDB 11.8 Enterprise infrastructure: switch a site on and watch its writes show up on the other sites.

## Sites

| Site | Role | Default MaxScale port | Tables |
|------|------|-----------------------|--------|
| DC1 | Main site, replicates with DC2 | 4000 | `dc1_data` |
| DC2 | Main site, replicates with DC1 | 4001 | `dc2_data` |
| DC3 | Hosts DB3 + CLIENTS | 4010 | `dc3_data` |
| DC4 | Hosts DB4 + CLIENTS | 4011 | `dc4_data` |

There is also one shared table, `central_catalog`, expected on every site. All tables live in the same database, whose name you choose in the app. Tables from earlier versions (`dcN_orders`, `dcN_events`, `dcN_clients`) are ignored and never dropped.

## Features

- Per-site switch to start or stop the workload, plus "Start all" / "Stop all".
- Per-site request rate from 0 to 20 requests per second.
- Adjustable mix of SELECT, INSERT and UPDATE per site (values are normalized to 100 %).
- Live counters per site: requests per second, error count, state.
- Chart of the last 60 seconds of throughput per site.
- Live replication view: lag, IO and SQL thread state, full GTID position (domain-server-sequence) per site, and the GTID gap between DC1 and DC2.
- Event log with sampled operations and errors.
- Traceable data: every inserted row carries `origin_site` (DC1 to DC4), `origin_server` (`@@server_id` of the server that executed the write), `run_id` (one per app connection) and `seq` (per-site counter). These columns are part of the `CREATE TABLE` statements.
- Shared central table `central_catalog`: written by all four sites (about one insert in ten) and expected on all four sites. It has no auto-increment id, its primary key is (`origin_site`, `run_id`, `seq`), so concurrent writers never collide. "Prepare tables" creates it on DC1 only and relies on replication to deliver it elsewhere.
- Correlation window (button "Correlation"): a presence matrix (each table read on each datacenter, with row counts per origin), an editable table of expected destinations (default: DC1 and DC2 are central, so their data is expected on DC1 and DC2 only; DC3 data on DC3, DC1 and DC2; DC4 data on DC4, DC1 and DC2), and a viewer of the last 100 rows of any table on any site, filterable by origin. Cells turn red when data shows up where it should not, orange when expected data is missing.
- Host, ports and database name are editable in the Connection window.

## Requirements

- macOS 14 or later
- Swift 5.9 or later (built with Swift 6.3)
- A reachable MariaDB / MaxScale setup, for example the Docker demo with MaxScale readwritesplit listeners on ports 4000, 4001, 4010 and 4011
- An existing database, and a user allowed to create tables in it

For replication monitoring, the user also needs the privilege to run `SHOW ALL SLAVES STATUS` (`REPLICA MONITOR` or `REPLICATION SLAVE ADMIN`, depending on the server).

## Build and run

```bash
swift build
swift run LoadSimulator
```

## Packaged app

`scripts/build-app.sh [version]` builds a release binary, assembles `dist/LoadSimulator.app` (with an `AppIcon.icns` made from the official MariaDB vertical logo, unmodified, centered on a white tile), signs it ad hoc and writes `dist/LoadSimulator.app.zip`. The zip is also committed in `dist/` and attached to GitHub releases.

The app is not notarized. On another Mac, macOS Gatekeeper will warn the first time: right-click the app and choose Open, or run:

```bash
xattr -dr com.apple.quarantine LoadSimulator.app
```

## Usage

1. Open the Connection window (shown at launch).
2. Enter the host, the database name and the port of each site. Defaults are `127.0.0.1` and the ports listed above.
3. Enter the user name and password.
4. Click **Prepare tables** once. It runs `CREATE TABLE IF NOT EXISTS` for each site. The database itself must already exist.
5. Click **Connect**, then switch sites on from the sidebar and adjust rate and mix.

## Credentials

Credentials are typed in the app and kept in memory. They are never written to the code, to logs or to project files. If you tick **Remember credentials**, they are stored in the macOS Keychain (service `MariaDBLoadSimulator`); **Forget credentials** removes them. Host, ports and database name are saved in the app preferences.

## Logo

The MariaDB logos in `Assets/Logos/` come from the official MariaDB logo page (<https://mariadb.com/about-us/logos/>), unmodified. Copies used by the app are in `Sources/LoadSimulator/Resources/Logos/`. Follow the MariaDB trademark guidelines when using them: do not rotate or recolor the logo, resize it proportionally and keep clear space around it.

## Project layout

```
Package.swift
Sources/LoadSimulator/
  LoadSimulatorApp.swift   app entry point
  AppModel.swift           state, connection, polling loop
  Models.swift             sites, configuration, mix, GTID parsing
  Database.swift           MySQL connection and table creation
  LoadEngine.swift         per-site workload workers
  ReplicationMonitor.swift GTID and replication status probes
  KeychainStore.swift      optional credential storage
  ContentView.swift        main window, sidebar, dashboard
  ConnectionView.swift     connection settings window
  CorrelationView.swift    data origin correlation window
  LogoView.swift           logo display
  Resources/Logos/         official MariaDB SVG logos
scripts/
  build-app.sh             builds the .app bundle and zip
  make-icon.swift          renders the app icon from the official logo
Assets/Logos/              official MariaDB logos (unmodified)
dist/LoadSimulator.app.zip packaged app
```

## Notes

- The workload is intentionally light: simple INSERT, UPDATE and SELECT statements on per-site tables.
- DC3 and DC4 are not part of the DC1/DC2 mutual replication, so the GTID gap is only computed between DC1 and DC2.
- This project is independent from the `MariaDB_geocluster_docker_demo` repository and never modifies it.
