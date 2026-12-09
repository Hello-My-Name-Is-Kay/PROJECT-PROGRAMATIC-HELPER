<!-- SUMMARY: VmMaintenance handoff for the next maintainers (2.26.0, alpha): what it is, parts, install/first run, work rules, security, config keys, exit codes, tests/CI, verified vs untested, open items, Kay's pending to-dos, where things live. SECTIONS: What the toolkit is:12-26 | The parts:27-46 | Install and first run:47-71 | Work rules (enforced by the tool):72-87 | Security rules:88-105 | Config keys worth knowing:106-132 | Exit codes:133-144 | Tests and CI:145-164 | Verified vs never run for real:165-180 | Open items:181-197 | Kay's pending to-dos (pick these up):198-209 | Where things live:210-223 -->
# VmMaintenance: project handoff

- **Version on `main`:** 2.26.0, **alpha**, untagged, no GitHub release.
- **Repository:** `Hello-My-Name-Is-Kay/PROJECT-PROGRAMATIC-HELPER` (public, MIT licence). Default branch `main`.
- **Handed over by:** Kay (creator).
- **State of `main`:** GitHub checks green on Windows PowerShell 5.1 and 7 at the 2.26.0 merge (PR #23). No other
  open pull requests at handoff.

This page is the starting point. Details live in the other docs; each section links to them.

## 1. What the toolkit is

A PowerShell toolkit for preparing and running in-place upgrades of Windows servers (often Azure VMs, often with
SQL Server) and Windows clients. It reads the fleet, works out each machine's next step, stages install media,
takes Azure snapshots, expands disks, guides the upgrade, captures Windows error codes when an upgrade fails, and
writes reports for management. It changes a machine only inside the work rules below and only after a person
confirms.

Two ideas shape everything:

- **Terminal first, hands-on last.** The laptop does everything it can over the network, read-only first. Only
  hosts that no route reaches get a person over RDP, and then a single script does the work on the host.
- **Nothing environment-specific in the repo.** Host names, IPs, tenant and subscription IDs, share paths and
  credentials exist only on the operator's own laptop.

## 2. The parts

| Part | File in the repo | Runs on | Role |
|---|---|---|---|
| **Manager `vmm`** | module `VmMaintenance/` + `Scripts/vmm.ps1` | operator's Windows laptop (PS 5.1 and 7) | Console UI and CLI: fleet store (encrypted), parallel read-only checks, tickets and workflows, staging, Azure snapshots and disk expansion, upgrade path, inventory, reports, logs. Builds the host scripts and imports their results |
| **Extractor** | `VmMaintenance/Resources/VmmHostAgent.ps1` (template) | one host, inside RDP/RDM (PS 2.0 to 7) | For hosts the laptop cannot reach. Build it with `vmm extractor` (any host) or `vmm extractor -HostName x` (with that host's plan). Snapshot-only by default: writes one encrypted `VMM_<HOST>_<time>.vmm` on the host desktop; the Manager imports it from Desktop/Downloads. Unknown hosts are added to the fleet (`Collect.AutoAddHosts`). Steps only with `Extractor.AllowSteps` |
| **Fallback** | `VmMaintenance/Resources/Fallback/VmmFallback.ps1` + `VmmFallback.psd1` | one host, standalone | Last resort: no vmm, no laptop key, no network. Read-only snapshot to `C:\Temp\VmmFallback` (plain `Key=Value`, not encrypted), then guided steps (Precheck, WindowsPatch, SqlPatch, SqlUpgrade, OsUpgrade, Disk, Postcheck, Finish), each with run / guidance-only / stage. Media from a local folder only. Never reboots. See [FALLBACK.md](FALLBACK.md) |
| **Repair** | `VmMaintenance/Resources/Repair/VmmRepair.ps1` | one host (PS 2.0 to 7) | For a failed Windows upgrade. Read-only tools any time (Check, Logs, SetupDiag, Filters, Agents, Health, All); change tools after hours with a typed confirmation (Dism, Sfc, Cleanup, SetupClean, Uninstall, Upgrade with Dynamic Update off). Laptop side: `R` menu, `F` on a host, `vmm repair`, `vmm repair-plan`, `vmm repair-script` |
| **WinError scan** | `VmMaintenance/Resources/WinError/VmmWinErrorScan.ps1` | one host (PS 2.0 to 7) | Read-only. Finds failed upgrades/updates in the last N days (`-Days`, default 5), groups them into numbered cases, writes a plain-language report per case (TL;DR, cause, fix steps) to `C:\Temp\VmmWinError` and the clipboard. Same error table as the Extractor and Fallback (`VMM-WINERROR` block, a test keeps the three copies identical) |
| Host runbook | `VmMaintenance/Resources/VmmRunbook.ps1` | one host | `vmm runbook -HostName x`: `.ps1` + `.cmd` that walk a person through one ticket's workflow over RDP; result imported with `vmm runbook-import` |
| Classic scripts | `Scripts/*.ps1` | laptop | One-task scripts (snapshots, disk expansion, ISO mount, prune). Same time window and exit codes |

All four host scripts share one UI block (`VMM-UI`: menus, `K` colours, `C` copy screen, clear-screen question).
Copies of the current `VmmRepair.ps1` and `VmmWinErrorScan.ps1` (2.26.0) are in the project files under
`VmMaintenance-tools/`.

Architecture and the ten-step workflow (Precheck, SnapStart, Stage, SnapPreSql, ExpandDisk, Upgrade, SnapPostSql,
Verify, ManualCheck, SnapFinal): [ARCHITECTURE.md](ARCHITECTURE.md), [WORKFLOW.md](WORKFLOW.md),
[TICKETS.md](TICKETS.md).

## 3. Install and first run

On the operator's Windows laptop, from a clone or the zip of `main`:

```powershell
Get-ChildItem -Recurse . | Unblock-File
powershell -ExecutionPolicy Bypass -File .\Install.ps1     # no admin needed
# new terminal window
.\Tools\Invoke-SmokeTest.ps1      # offline self-test (from the source folder)
vmm setup                         # wizard: share, time zone, daily target, Azure tenant/subscription, VPN, credential mode
vmm import -Path hosts.csv -Preview   # CSV: hostname or FQDN, domain, IP
vmm import -Path hosts.csv
vmm snapshot                      # read-only, terminal first (DCOM > WinRM > WinRM-SSL)
vmm access; vmm plan; vmm policy; vmm path; vmm media
vmm                               # console UI
```

Settings go to `%APPDATA%\VmMaintenance\config.psd1`; the encrypted store, keys, logs and reports to
`%LOCALAPPDATA%\VmMaintenance\`. The store opens only for the Windows account that created it on that laptop:
**each new operator starts with their own store** (re-import the host CSV, re-run the snapshot). Optional:
`Install-Module dbatools -Scope CurrentUser` for `vmm fetch`, Az modules for Azure work, GitHub CLI for `vmm update`.

Uninstall: `.\Uninstall.ps1` (asks separately before deleting config and data).
Day-to-day guide: [USAGE.md](USAGE.md), [MANAGER-GUIDE.md](MANAGER-GUIDE.md).

## 4. Work rules (enforced by the tool)

| Rule | Detail |
|---|---|
| **Server goal** | Every server (2008 and later) to **Windows Server 2025**, one supported in-place hop at a time, **2019 is a milestone**. 2008 -> 2012 -> 2016 -> 2019 -> 2025. 2008 R2 -> 2012 R2 -> 2019 -> 2025. 2012 R2 / 2016 -> 2019 -> 2025. (2012 cannot go straight to 2019.) |
| **Client goal** | Windows 8 / 8.1 / 10 to **Windows 11 Enterprise** (8 -> 8.1 -> 10 -> 11; Windows 11 Pro = edition change). Windows 7 / Vista / XP only with an order (`vmm order`) |
| **SQL** | SQL Server must be supported on the next hop; SQL 2012 to 2017 are not supported on Server 2025, so `vmm path` puts a SqlUpgrade step before that hop. SP before the first OS hop, latest CU after |
| **Business hours** | Mon-Fri 08:00-17:00 Lisbon (`GMT Standard Time`; = 09:00-18:00 France): read-only checks and staging into `C:\Temp` only, plus the Azure start snapshot. Changes after hours and at weekends |
| **Overrides** | Workflow steps: typed `OVERRIDE` + reason, logged. Repair change tools: **off by default** (`Repair.AllowHoursOverride = $false`); when on, only for idle machines, typed `OVERRIDE <HOST>` + reason. Disk expansion: no override |
| **Disk expansion** | Azure only, after hours: snapshot first, VM deallocated, OS disk resized, VM started, C: extended. Prune expired snapshots later (`vmm prune`, preview first) |
| **Free space** | At least **50 GB free on C:** before an upgrade (`Policy.MinFreeGB`) |
| **Snapshots** | Four Azure snapshot points per host: SnapStart, SnapPreSql, SnapPostSql, SnapFinal (tag `SnapPoint`). Non-Azure: confirm a backup |
| **Warn management** | Windows Server **2008 (non-R2)** and **physical machines**: `vmm policy -Notice` writes the note. 2008 R2 is fine |
| **Throughput** | Target about **10 machines per 9-hour day** (header counter). Never trade safety, honesty or quality for speed |
| **Reports** | Go to the manager by e-mail, **sent by a person**. The tool never sends e-mail |

## 5. Security rules

- **No hostnames, IPs, SIDs, tenant/subscription IDs, resource names, share paths, company names, e-mail
  addresses or credentials in the repo**, in issues, PRs, commit messages or shared docs. Real values live only in
  the operator's `config.psd1` and `lists\*.txt`.
- **Credentials are asked every session and never stored** (process memory only, cleared per command). VPN
  credentials go only to the VPN client. `Set-VmmSetting` refuses credential-like keys.
- **Run `.\Tools\Test-Sanitized.ps1` before every push** and `-History` before any release. On the laptop it also
  checks every value from the local config and server lists. CI runs the generic scan (files + full history) on
  every push and PR.
- Code stays ASCII-only; host scripts stay PowerShell 2.0 compatible (tests enforce both).
- Store: AES-256-CBC + HMAC-SHA256, key under DPAPI. Extractor results: RSA-3072 OAEP + AES-256 + HMAC to the
  laptop key. Fallback, Repair and WinError results are plaintext under `C:\Temp` (sanitized, but treat as
  internal).
- Only import Extractor result files you produced yourself (they are encrypted, not signed by the host).

Details: [SECURITY.md](SECURITY.md).

## 6. Config keys worth knowing

All in `%APPDATA%\VmMaintenance\config.psd1`; template `config/config.example.psd1`; change with
`vmm set -Name <Section.Key> -Value <v>` or Settings (`9`).

| Key | Default | Meaning |
|---|---|---|
| `Policy.ServerTargetOs` | `*Server 2025*` | Server goal |
| `Policy.ServerMilestones` | `@('2019')` | Hops that must be reached on the way |
| `Policy.ClientTargetOs` / `ClientEdition` | `*Windows 11*` / `Enterprise` | Client goal |
| `Policy.ClientUpgradeOs` / `ClientExcludedOs` | 8 / 8.1 / 10 / 11 ; 7 / Vista / XP | Clients in scope / only by order |
| `Policy.MinFreeGB` | `50` | Free GB on C: before an upgrade; floor of `Lansweeper.CriticalGB` / `OkGB` |
| `Policy.SnapStartInBusinessHours` | `$true` | Start snapshot allowed 08-17 |
| `Repair.AllowHoursOverride` | `$false` | Repair change tools in business hours on idle machines |
| `Staging.SourceShare` | (your share) | Media repository root: ISOs at the root, one folder per host |
| `Staging.OsMediaVersion` | `Auto` | Stage the image of each host's next hop |
| `Collect.AutoAddHosts` | `$true` | Extractor result from an unknown host adds it |
| `Extractor.AllowSteps` | `$false` | Per-host Extractor also carries workflow steps |
| `UpgradeMedia.Sku` | `server2019Upgrade` | Azure upgrade-media disk; one SKU per run (group hosts by next hop) |
| `WinError.Days` | `5` | Look-back for error capture |
| `Workflow.LibraryPath` | empty | Shared sanitized library of workflows and known fixes |
| `Log.KeepDays` | `30` | Day logs kept |
| `UI.Theme`, `UI.BackgroundRgb`, `UI.TextRgb` | Iceberg | Colours (`vmm colors`) |

Renamed in 2.25.0: old `Policy.TargetOs`, `Policy.ClientOs`, `Policy.NewerOs` are **no longer read**;
`vmm policy` lists them if they are still in a config.

## 7. Exit codes

| Program | Codes |
|---|---|
| `vmm` and `Scripts\*.ps1` | 0 ok, 1 error, 2 usage, 3 time window, 4 VPN down, 5 security check failed, 6 another vmm running |
| Extractor (`-Extract`) | 0 saved, 1 nothing saved, 2 saved with failed reads (`Problem=` lines) |
| `VmmFallback.ps1` | 0 ok, 1 error/step failed, 2 usage/companion invalid, 3 time window, 5 policy refusal, 6 another copy, 7 saved with failed reads, 8 cancelled, 9 reboot needed, 10 needs admin |
| `VmmRepair.ps1` | 0 nothing to act on, 1 findings, 2 usage, 3 refused (hours, client OS, not admin, setup running, restart pending), 4 a tool failed |
| `VmmWinErrorScan.ps1` | 0 no error code found, 1 error codes found, 2 usage, 3 scan failed |

Error ids per command: [TROUBLESHOOTING.md](TROUBLESHOOTING.md).

## 8. Tests and CI

**CI is the test path.** `.github/workflows/ci.yml` runs on every push to `main` and every PR, on
`windows-latest` with Windows PowerShell 5.1 and PowerShell 7: leak scan (files + full history), offline smoke
test (`Tools/Invoke-SmokeTest.ps1`), Pester (`tests/*.Tests.ps1`), script analyzer (errors, report only).
Nothing in CI touches a host, Azure, SQL or a VPN.

Locally: `.\Tools\Invoke-SmokeTest.ps1` needs no Pester; `Invoke-Pester -Path .\tests` needs Pester 5.5+.
On Linux pwsh the smoke test runs without the DPAPI section, and a few time-zone Pester tests fail only there.

Gotchas for maintainers:
- Extractor and smoke tests load Extractor functions by AST; a new helper used by `Protect-Result` must be added
  to those lists.
- Host scripts: no `-shr`/`-shl`, `-in`, `.TryParse()`, `Set-Clipboard` (PowerShell 2.0). The Extractor test bans
  UNC-like text and `-notlike 'PS*'`.
- `.ps1` files are CRLF; keep CRLF when editing.
- Versions must agree in the manifest, Extractor, README, `PROJECT.json` and CHANGELOG (a test checks).
- PRs: the owner account cannot be added as reviewer on its own PR; other logins must be collaborators to be
  assigned.

## 9. Verified vs never run for real

| Verified (CI, offline, mocked) | Never run on a real system |
|---|---|
| Syntax of every script, module import/exports, C# console helper | Fleet check, snapshot routes, staging copy against real hosts |
| Time rules, OS policy, hops, SQL support table, Windows 11 readiness logic | Azure: snapshots, deallocate, resize, Run Command, upgrade-media disk, prune |
| Encrypted store, tamper detection, Extractor encryption to the laptop key | VPN client (Cisco Secure Client output parsing, Windows VPN) |
| Built Extractor end to end for 13 Windows versions (mocked reads) into the fleet table | Extractor, Fallback, Repair, runbook and handoff on real PowerShell 2.0 (Server 2008 R2) |
| Fallback, Repair, WinError rules and PS 2.0 static checks | Lansweeper database query |
| Exit codes per command, logging, Ctrl+C handling | Interactive console: mouse in Windows Terminal, colours, `K` colour menu, `C` copy screen, clear-screen question, true-colour detection |
| | RDP / RDM / RDCMan launch under company policy |
| | `vmm fetch` downloads with dbatools; optional AI assistant |

Partial real-host evidence: `VmmWinErrorScan.ps1` 2.21.0 and 2.22.0 were run by Kay on one Windows 10 host and the
findings were fixed (2.21.1, 2.22.1). 2.23.0 and later were not run on a real host.

## 10. Open items

| Item | State / next action |
|---|---|
| Licence wording | MIT, "Copyright (c) 2026 Kay". Confirm the employer agrees with the licence and the public repo |
| Domain controller warning | Open question: should domain controllers get a management warning like 2008 / physical? Not answered |
| Entry-script lock | `vmm` takes a single-instance lock; the classic `Scripts\*.ps1` do not |
| Laptop leak scan | `.\Tools\Test-Sanitized.ps1 -History` on the laptop with the real config, never done (CI cannot see local values) |
| First read-only real-host run | Not done. Plan in [RELEASE.md](RELEASE.md) "First run on real hosts" |
| Release zip | `/release/VmMaintenance-2.14.0-alpha.zip` in the project files is 2.14.0, and the `VmMaintenance/` folder + `VmMaintenance.zip` there are 2.12.0. Rebuild with `git archive` from the release commit |
| Ending alpha | Only on the project owner's go, after the real-host run: steps in [RELEASE.md](RELEASE.md) |
| Upgrade-path reference links | Kay referred to reference links for cross-checking the SQL/Windows matrix; never found in the repo or project. `vmm path` uses the Microsoft Learn tables named in `Private/Get-VmmSqlOsMatrix.ps1` |
| Screen copy / colours | `C` copy screen, `K` colours, RGB, clear-screen question: untested on a real console |
| Azure upgrade-media SKU | Not automatic: one `UpgradeMedia.Sku` per run |
| Result token binding | Noted as open in the 2.11 review (Extractor results not bound to a single-use token); not confirmed fixed since |
| Separate pre-flight script | `Windows-PreFlightChecks.ps1` in the project files (not in the repo) got SQL/.NET/Lansweeper sections; its SQL rules assume a 2016/2019 target, so they predate the 2025 policy. Run once on one host before use |

## 11. Kay's pending to-dos (pick these up)

1. **Rename config keys** in the laptop's `config.psd1`: replace `Policy.TargetOs` / `ClientOs` / `NewerOs` with
   the 2.25.0 keys (section 6). `vmm policy` lists leftovers. Check `Lansweeper.CriticalGB` / `OkGB` (now floored
   at 50).
2. **Rebuild the Extractor** with `vmm extractor` (and per-host copies with `-HostName`); old copies on hosts and
   shares predate 2.25/2.26.
3. **Copy the new Fallback** (`VmmFallback.ps1` + `VmmFallback.psd1`, together) and the new `VmmRepair.ps1` /
   `VmmWinErrorScan.ps1` (`vmm repair-script`) to wherever hosts pick them up.
4. **Run `VmmWinErrorScan.ps1 -Days 10`** (or more) on the host whose upgrade failed on 2026-12-03. The default 5
   days no longer reaches that failure. Keep the host name out of anything shared.

## 12. Where things live

| What | Where |
|---|---|
| Code, docs, CHANGELOG | the repository, branch `main` |
| History of every change | [CHANGELOG.md](../CHANGELOG.md) (newest first) |
| Release checklist | [RELEASE.md](RELEASE.md) |
| Host tool copies (2.26.0) | project files `VmMaintenance-tools/` |
| Old builds (stale) | project files `release/`, `VmMaintenance/`, `VmMaintenance.zip` |
| Real environment values | operator laptop only: `%APPDATA%\VmMaintenance\` and `%LOCALAPPDATA%\VmMaintenance\` |
| Updates on the laptop | `vmm update` (GitHub CLI sign-in; fetch, smoke test, reinstall) |

_Last updated: 2026-12-09 16:45 UTC_
