<!-- SUMMARY: VmMaintenance: Windows PowerShell fleet console (vmm) + remote host Extractor for pre-upgrade server maintenance; hosts as tickets with counters, workflow manager (DEFAULT + own workflows), guided RDP steps, known fixes, tickets for IT, host runbook; encrypted store, no stored credentials, environment-agnostic, GitHub updates/issues/PRs; 24-column server inventory; live log pane on every screen, encrypted day logs, next SQL/Windows step per host (vmm path); repair tools for failed upgrades (VmmRepair.ps1); colour presets + RGB; maintenance tools; TL;DR at the top. SECTIONS: TLDR:6-40 | Overview:41-59 | At a glance:60-76 | Quick start:77-100 | Adding machines external dat:101-123 | Media repository:124-152 | Server inventory:153-186 | Snapshot terminal first hand:187-202 | Hands-on staging over RDP RD:203-225 | Extractor the program on the:226-287 | Last fallback no vmm no lapt:288-315 | Console UI:316-365 | CLI:366-445 | GitHub integration:446-462 | OS policy:463-500 | SQL and Windows upgrade path:501-531 | Repair tools failed upgrade:532-573 | Colours:574-601 | Workflow per host:602-624 | Directory tree:625-659 | Where your data lives never:660-679 | Testing:680-693 | Errors:694-708 | Public repository and licenc:709-722 | Future your work AI model wi:723-733 -->
# VmMaintenance

**Creator:** Kay (GitHub: Hello-My-Name-Is-Kay) &nbsp;|&nbsp; **Version:** 2.26.0 (alpha) &nbsp;|&nbsp; **This file:** 2026-12-09

## TL;DR

- **Hosts are tickets (2.19.0):** `T` in the menu is the ticket board: every host with its state (new, in progress, failed, blocked, on hold, excluded, done), workflow, progress, next step, priority, assignee and notes, plus counters (`O`: per state, per workflow, per next step, done today, failures today, daily target). `N` new, `E` edit, `D` delete (type the host name), `W` choose the workflow. Enter works on the ticket **step by step for RDP**: each step's instructions, commands to copy into the RDP session, a gate before anything that is not read-only, done / failed / skip. Details: [docs/TICKETS.md](docs/TICKETS.md).
- **Workflow manager (2.19.0):** `K` in the menu. Workflows are lists of actions: **Full maintenance** (the ten steps) is the **DEFAULT**, **Read-only snapshot** groups the non-invasive checks; create, copy, rename, delete your own, pick the default (`S`). Actions (ReadOnly / Staging / Change, in groups) are created, edited, copied, deleted in the action library; steps are added, removed and moved per workflow or per ticket.
- **When a step fails:** paste what happened; vmm shows the **known fixes** other technicians recorded for that step, best first, each as a dialogue (it fixed it / it did not). Nothing helped: record your own fix for the next person, or write a **ticket for the IT person who can fix it** (`T`, also after any failed action): a ready-to-send text with summary, what was attempted, exact error, likely cause, requested action (for Azure: the role and its scope), impact and urgency, saved under `Reports\Tickets` and on the clipboard. You send it; vmm never e-mails. Share known fixes and workflows through a sanitized library on the network share (`Workflow.LibraryPath`).
- **RDP-only hosts:** `B` on a ticket builds a **host runbook** (`.ps1` + `.cmd`): paste both on the RDP desktop, double-click the `.cmd`, and it walks the person through the same workflow on the host (PowerShell 2.0+), with the known fixes inside; it writes one `VMMW_<HOST>_<time>.txt` back (`I` imports it).
- **Goal (policy of 2026-12-09, 2.25.0):** every server on **Windows Server 2025**, one supported in-place hop at a time with **2019 as a milestone** (2008 -> 2012 -> 2016 -> 2019 -> 2025; 2012 R2 / 2016 -> 2019 -> 2025). Windows 8 / 8.1 / 10 go to **Windows 11 Enterprise** (Windows 11 Pro = edition change only). Windows 7 and older clients are skipped unless ordered (`vmm order`).
- **Warn management** about Windows Server 2008 (not R2; 2008 R2 is fine) and physical machines: `vmm policy -Notice`.
- **Business hours, Mon-Fri 08:00-17:00 Lisbon:** read-only checks and staging into `C:\Temp` only. Changes off-hours and weekends.
- **Disk expansion** (Azure) is after hours only, no override: the VM is shut down, the disk resized, the VM started.
- **Install:** `Get-ChildItem -Recurse . | Unblock-File` then `powershell -ExecutionPolicy Bypass -File .\Install.ps1`, then `vmm` or the **VM Maintenance** desktop shortcut. Runs from any folder; the installed copy does not depend on it.
- **Test first:** `.\Tools\Invoke-SmokeTest.ps1`. GitHub checks pass on Windows PowerShell 5.1 and 7 (278 smoke checks, 99 Pester tests); real hosts, Azure, VPN and the UI are not tested yet.
- **New machines:** a CSV with three columns, *hostname or FQDN, domain, IP* (`,` or `;`, header optional). `0` in the menu (drag the file, or Enter to browse; preview, then confirm) or `vmm import -Path hosts.csv`. The check then connects by FQDN, or by IP when the name does not resolve.
- **Media repository** (`Staging.SourceShare`): Windows Server images at the root (`Win_Server_2019_FR_FR.iso`), one folder per host for its own files (SQL Server updates). Each host gets the image of its **next hop** (2019, 2025, Windows 11...) **in its install language** plus its folder (`Staging.OsMediaVersion = Auto`). `vmm media` shows what is there and what is missing.
- **Snapshot, terminal first:** `vmm snapshot` reads every host from the laptop (DCOM, then WinRM, then WinRM-SSL), read-only. Only hosts where every route fails need hands-on: vmm then builds the Extractor, which is snapshot-only and writes one encrypted file on the host desktop, nothing else. `vmm access` shows the route per host.
- **Terminal copy failed? Hands-on with checks:** when Stage cannot copy to a host (admin share closed, access denied), vmm offers to continue over **RDP, RDM (Devolutions Remote Desktop Manager) or RDCMan**: it opens the client you pick, puts a copy-and-check script on the clipboard, lists every file for `C:\Temp` with size and SHA256, and when you come back (`V`) **verifies the files on the host** before Stage is marked done. `T` on a host, or `vmm handoff -HostName x`; `vmm rdp -HostName x` just opens a session. No account or password is passed to the client or saved.
- **Look:** deep iceberg blue: blue-black background, ice-tinted text, deep iceberg top bar, key bar and selected row, iceberg titles; green, orange and red only for statuses (a small block in front of each row, the text stays neutral). 24-bit colour where the console takes it, 16 colours otherwise (`UI.TrueColor`), `--no-color` for none, `UI.DeepBackground = $false` for a black background.
- **One vmm at a time:** a second vmm that could change something stops and says which process is running; read-only commands (`vmm log -Follow`, `vmm status`, `vmm plan`) still work beside it.
- **Repair tools (2.24.0):** for a failed upgrade, `VmmRepair.ps1` on the host: read-only checks any time (setup logs, SetupDiag, filter drivers, AV/EDR/backup agents, DISM/sfc health) and after-hours fixes with a typed confirmation (DISM RestoreHealth, sfc, delete `$WINDOWS.~BT`/`~WS`, uninstall an agent, run setup again from the local ISO with Dynamic Update off). `R` in the menu, `F` on a host, `vmm repair`.
- **Windows error codes:** a failed in-place upgrade, setup run or update always comes back with its code (`0xC1900101-0x4000D`, `0x800F0922`), meaning, phase, source, log line and fix; the bulky setup logs are optional (`WinError.SetupLogLines`, Fallback `-SetupLogs`). `vmm winerror`, `E` on a host, daily report, tickets.
- **Agent health:** Qualys, CrowdStrike, Zabbix, Ivanti and Lansweeper agents are reported as OK / WARN / FAIL with version and reason (stopped, start type, driver, port, silent log, old version), by the fleet check and by the Extractor. `vmm agents -Problems`, `A` on a host, and the inventory columns.
- **SQL Server updates:** `vmm fetch -Preview` shows the SP/CU each SQL instance needs; `vmm fetch` (or `F` on the staging screen) downloads each one once into `<share>\_Downloads`, checks Microsoft's signature, and copies it into the host folders, so staging and RDP users find it there. Needs `Install-Module dbatools -Scope CurrentUser` once. The Windows Server ISO stays a manual download.
- **Next step per server (SQL or Windows):** `vmm path` (or `N` on a host) reads the last snapshot, Extractor results included, and shows the current Windows and SQL Server (instance, version, SP, edition, install language), the workflow position and the ordered path to 2019: SQL service pack first where the next Windows needs it, then each in-place hop with the ISO in the OS install language, then the latest SQL CU. Exact file names (`SQLServer2012SP4-KB4018073-x64-FRA.exe`, `Win_Server_2019_FR_FR.iso`); SQL that 2019 does not support is a blocker. `vmm path-report` (or `U` in Reports) writes the TXT + CSV for the manager e-mail.
- **Server inventory:** the 24-column team sheet per host. Read automatically where possible (check, Extractor), worked out from the workflow, else typed by you with a help window per column. `N` in the menu, `I` on a host, `vmm inventory -Export`. Help text unclear? `T` opens a GitHub issue.
- **Live log on every screen:** the bottom rows show what vmm is doing right now; long operations (fleet check, staging copies, Azure jobs) print each host's step, each finished host with its time, and every 5 s who is still running. `F2` hides/shows it on any screen, `F3` opens the full log. Everything also goes to an encrypted day log: `vmm log`, `vmm log -Follow` in a second window.
- **Maintenance:** `M` in the menu or `vmm maint`: diagnose vmm, check / back up / restore the fleet store (one backup a day is automatic), clean old logs and temp files.
- **Day:** `V` VPN, `6` credentials, `3` check fleet, `4` staging gate, `1` plan. Target 10 machines per day, shown in the header.
- **Two programs:** the **Manager** (`vmm`, your laptop) and the **Extractor** (a .ps1 you run on a remote host in RDP/RDM). Hosts the Manager cannot reach: copy the Extractor to the host's desktop, right-click > Run with PowerShell, copy the `VMM_<HOST>_<time>.vmm` file it leaves on the desktop back to your laptop's Desktop or Downloads. The Manager imports it by itself.
- **Blocked by access:** `B` writes the manager report (clipboard); answer Sent / Later / Bypass; the queue moves on.
- **Never stored:** usernames, passwords, tokens. Fleet data is encrypted on this laptop for your Windows account only.
- **Never in this repo:** hosts, IPs, tenant/subscription IDs, company names. Run `.\Tools\Test-Sanitized.ps1` before every push.
- **Updates:** `U` in the console (or `vmm update`): fetch, show changes, check GitHub results, smoke test, reinstall. GitHub CLI sign-in only; no token stored.
- **Help:** `vmm help`, `Get-Help <Function> -Full`, [docs/USAGE.md](docs/USAGE.md), [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).
- **Status: alpha.** Tested offline only; nothing has run on a real host, Azure, VPN or SQL yet. For management: [docs/MANAGER-GUIDE.md](docs/MANAGER-GUIDE.md). Release checklist and known limitations: [docs/RELEASE.md](docs/RELEASE.md).

## Overview

Terminal fleet console for Windows server maintenance ahead of in-place OS upgrades.
Two PowerShell programs:

| Program | Runs on | Role |
|---|---|---|
| **Manager**: `vmm` (module VmMaintenance) | your laptop | All hosts, encrypted store, keyboard-and-mouse text UI + CLI, parallel checks over the network, staging, Azure disk/snapshot work, VPN, inventory, reports for your manager. Builds the Extractor and reads what it brings back |
| **Extractor**: `VmmExtractor.ps1` (any host) or `VmmExtractor_<HOST>_<time>.ps1` (with that host's plan) | one remote host, inside RDP/RDM | For hosts the Manager cannot reach. Extracts the host's facts and inventory at once and leaves an encrypted `VMM_<HOST>_<time>.vmm` file on the host's desktop; shows current and future steps and *why*; runs the steps that must happen inside the host; sanitized log; removes itself at the end |

Rule: everything the Manager can do over the network it does by itself. When you have to be hands-on
(RDP/RDM), the Extractor reduces it to copy a file in, right-click, copy a file out.

- Windows PowerShell 5.1 and PowerShell 7, Windows only.
- Environment-agnostic: no host, IP, tenant, subscription or company value is in this repository.
- No usernames or passwords are stored, ever. Each session asks again.
- Machine records are encrypted on disk (AES-256 + HMAC-SHA256, key protected by Windows DPAPI).
- Host-to-laptop results are encrypted to a key only your laptop holds (RSA-3072 OAEP + AES-256 + HMAC).

## At a glance

| Need | How the tool handles it |
|---|---|
| 10+ machines per 9-hour day | Header shows the Lisbon clock, `done/target`, expected-by-now and hours left; the Plan screen lists the next step for every host |
| Business hours rule | Mon-Fri 08:00-17:00 Lisbon: read-only checks and staging into `C:\Temp` only. Off-hours and weekends: all steps. Override needs typing `OVERRIDE` plus a reason, and is logged |
| Many hosts at once | Parallel checks (ping, ports, CIM, SQL version, C: space, pending reboot, software) in a runspace pool |
| Missing install files | Staging gate lists exactly which file is missing (e.g. the 2019 image in a host's language), the exact name and path to save it under, and which hosts need it |
| Access denied / blocked | Ready-to-send manager report (copied to clipboard). You must answer "contacted manager?" - Sent / Later / Bypass. The tool never sends email |
| No remote access | RDP/RDM guide: numbered steps, confirm each, paste the collector line back |
| Azure sign-in stuck on "Select a tenant and subscription" | Picker turned off for the process, tenant + subscription passed explicitly; device-code sign-in available |
| Rollback | Four Azure snapshot points per host, every disk: start (unless one from the last hour; you may decline), before and after the SQL-invasive steps, and a final one after your manual check; prune expired ones at the end, preview first |
| Work inside a host | Extractor: extracts at once to an encrypted file on the desktop; status, steps with reasons, run, history, Finish removes every trace |
| VPN | Cisco Secure Client (vpncli), Windows VPN profiles, or any client via a probe host; host work stops with a clear error when the VPN is down |
| First run | Setup wizard: warnings you confirm, every option explained and validated (`vmm setup`) |
| AI help (optional, off) | Microsoft Foundry Local / Ollama on the laptop, or your organisation's Azure OpenAI with your work account; sanitized, confirm-before-send, advisory only |

## Quick start

```powershell
# From the unzipped folder, in Windows PowerShell or pwsh (no admin needed)
Get-ChildItem -Recurse . | Unblock-File
powershell -ExecutionPolicy Bypass -File .\Install.ps1

# New terminal window, then:
vmm                 # opens the console UI
vmm help            # CLI commands
```

The installer asks for the settings it needs (network share, time zone, daily target,
Azure tenant/subscription, credential mode), shows the important warnings and makes you
type `YES` to each, then offers the smoke test. Every answer can be changed later in
Settings (key `9`) or with `vmm set -Name <Key> -Value <value>`.

Install location: run `Install.ps1` from any folder. It copies the module to your Documents module folders and
`vmm` to `%LOCALAPPDATA%\VmMaintenance\bin` (on PATH), and creates **VM Maintenance** shortcuts on the desktop and
in the Start menu that point at that installed copy. The source folder can be moved or deleted afterwards;
only `vmm update` uses a git clone (`GitHub.SourcePath`).

To remove: `.\Uninstall.ps1` (removes the shortcuts; asks separately before deleting config, encrypted data and reports).

## Adding machines (external data)

New machines usually arrive as a CSV with three columns:

```
Hostname,Domain,IP                <- header optional; any column order when there is one
srv01.corp.example,corp.example,<IP>
SRV02,corp.example,<IP>
```

| Rule | Detail |
|---|---|
| Column 1 | Hostname or FQDN. The short name (first label) is the host's name in vmm |
| Column 2 | Domain. Empty: taken from the FQDN |
| Column 3 | IPv4. Invalid values are dropped with a warning; the host is still imported |
| Separator | `,` `;` or tab, detected. Blank lines and `#` comments skipped |
| New host | Added with its FQDN, domain and IP (encrypted store). The fleet check connects by FQDN and falls back to the IP when the name does not resolve from your laptop; domain and IP fill the inventory |
| Host already there | Empty values are filled in; nothing measured is overwritten (`-Update` replaces FQDN/domain/IP from the file) |

How: `0` in the menu (type or drag the path, or Enter for a file dialog; a preview table, then confirm, then
optionally delete the plaintext file), or `vmm import -Path hosts.csv -Preview` and then without `-Preview`.
A `.txt` with one name per line, or names on the command line, still work.

## Media repository

One network folder holds everything the hosts need (`Staging.SourceShare`, asked at install):

```
\\<FILESERVER>\<SHARE>\<PROJECT>\<ISO_REPOSITORY>
|   Win_Server_2016_EN_US.ISO
|   Win_Server_2019_EN_US.ISO
|   Win_Server_2019_FR_FR.ISO          <- one image per version and language
|   Win_Server_2022_ES-ES.ISO          (_ or -, any case)
|   Win_Server_2019_FR_FR.ISO.sha256   <- optional: SHA256 to verify against
+---<SERVER_01>
|       SQLServer2014SP3-KB4022619-x64-FRA.exe   <- only this host gets these
|       SQLServer2016SP3-KB5003279-x64-FRA.exe
\---<SERVER_02>
        SQLServer2014SP3-KB4022619-x64-ENU.exe
```

| Rule | Detail |
|---|---|
| Image per host | `Staging.OsMediaVersion` (default 2019) in the host's **install language** (read by Check, the collector and the Extractor). An in-place upgrade needs the same language, so there is no fallback: a missing language closes the gate and names the exact file to download |
| Host folder | `<share>\<HOST>\` (top level), matched to the fleet name, case-insensitive; different folder names go in `Staging.HostFolders` |
| SQL updates | Staged with the host; a warning when the host has no SQL Server instance of that version. Not run by vmm |
| Destination | `Staging.TargetFolder` (`C:\Temp`) on the host, verified by size and SHA256 when known |
| Extra files | `Staging.Packages` (optional), for every host or by OS wildcard |
| Check | `vmm media`, `4` > `M`; `vmm stage` for the gate |

`Staging.Layout = 'Packages'` keeps the pre-2.3 fixed list instead.

## Server inventory

The team keeps one sheet per server with 24 columns. vmm fills it **as early as possible, automatically
first, and helps you with the rest**:

1. **Automatic (from a terminal, no typing).** The fleet check (`3`, or `C` on a host) reads them over
   WMI from the laptop. When a host cannot be reached that way, the Extractor (it saves a result file on the host's desktop) or the
   RDP collector reads the same columns on the host and brings them back in the encrypted result.
2. **Worked out by vmm.** From the workflow it already tracks: what is left to do, how far the host is,
   when the upgrade happened.
3. **Typed by you, with help.** Everything only people know. `I` on a host shows every column: red =
   missing. Enter opens the column's **help window** (what it means and exactly where to find it, with the
   command to run on the host when there is one), then asks for the value. `F` walks through all missing
   columns. Values that are the same for most hosts (your name as technician, the phase) are set once in
   the setup wizard, page Inventory.
4. **Help text unclear?** `T` on the column (or `vmm helptext`) opens a GitHub issue with the current text
   and your proposal (masked, previewed, confirmed). Help texts live in one file in the repository
   (`VmMaintenance\Resources\InventoryFields.psd1`), so a fix reaches everyone with `vmm update`.

| Column | How it is filled |
|---|---|
| Hostname, OS Version, SQL Present | Automatic: fleet check / Extractor / collector |
| Domain, IPAddress, Domain controller | Automatic (DNS, `Win32_ComputerSystem`, network adapters) |
| Windows License | Automatic (activation state, as `slmgr /dli` shows it) |
| QUALYS Cloud AGENT, CrowdStrike Agent, Zabbix, IVANTI, LANSWEEPER AGENT | Automatic: service found and running / installed (stopped) / not installed. Service names per agent are in the field file |
| TLS 1.0-1.1 DISABLED | Automatic: SCHANNEL server keys; no key = Windows default = enabled |
| Actions to be executed, Actions Status, Execution Date | From the workflow steps; a typed value replaces it |
| Company, Perimeter, Localisation, Phase, Server Owner, Assigned Technician, Comments, Aplication | Typed by you (help window) or a fleet default |

Nothing about the six workflow steps changes: the inventory never blocks a step. The export
(`vmm inventory -Export`, `E` in the inventory screen, and with every daily report) writes
`Reports\Inventory\Inventory_<date>.csv` with exactly these headers in this order
(`Inventory.CsvDelimiter`: `,` or `;` for Excel with Portuguese/French settings).

## Snapshot: terminal first, hands-on last

`vmm snapshot` (menu `3`, or `S` on a host) reads every host **from this terminal**, read-only, any time:

| Order | Route | Port | Used when |
|---|---|---|---|
| 1 | DCOM (WMI over RPC) | TCP 135 | Open and it answers |
| 2 | WinRM | TCP 5985 | DCOM closed or refused |
| 3 | WinRM-SSL | TCP 5986 | The two above closed or refused |
| last | Hands-on: the Extractor in RDP/RDM | - | Every route failed. vmm says why per route, builds the Extractor and lists the steps |

`vmm access` only tests the routes (fast) and shows who needs hands-on. The order is `Fleet.Routes`.
Nothing is written, started, stopped or configured on a host, and nothing is reconfigured on the laptop
(no TrustedHosts edit, no firewall change). The Windows licence read wakes the Software Protection service
on the host for a moment; `Fleet.WindowsLicence = $false` skips it.

## Hands-on staging over RDP / RDM

When vmm cannot copy the staging files to a host from the terminal (the admin share `\\host\C$` is closed,
access is denied, the copy breaks) and the alternatives already failed, the Stage step offers to go on by hand
(`Handoff.Offer = Ask`). You can also start it yourself: `T` on a host or on the Stage guide, or
`vmm handoff -HostName x`. Policy and time rules are the same as Stage: a client OS outside the policy (Windows 7 and older) only with an order, and in
business hours only into `C:\Temp`.

| # | Who | What |
|---|---|---|
| 1 | vmm | Builds the file list (same as the terminal copy; the staging gate applies), and asks whether to copy the files to this laptop first (**outbox**, for hosts that cannot open the share: the host then takes them from `\\tsclient\C\...`) |
| 2 | vmm | Puts a short script on the clipboard and asks **RDP**, **RDM**, **RDCMan** or **none** (you open the session yourself). Missing clients are shown with the reason |
| 3 | vmm | Opens the client: RDP with a one-off `.rdp` file (clipboard on, only the outbox drive shared), RDM with a quick connect (`/Template:RDP /Host:<host>`), RDCMan with a one-off `.rdg`. You sign in: vmm passes and keeps no account |
| 4 | You, on the host | PowerShell > paste. The script writes only in `C:\Temp`: copies each missing file (from the share, else from the laptop), reads size and SHA256 on the host and puts one `VMMSTAGE1\|...` line on the clipboard. Or copy the listed files by hand (Explorer, RDM file transfer) |
| 5 | You, in vmm | `V` verifies: the `VMMSTAGE1` report (clipboard, or `P` to paste it), else WinRM (hash read on the host), the admin share, WMI (size). `C` copies the script again, `O` reopens the session, `S` shows the steps, `Q` stops |
| 6 | vmm | Every file right (size, and SHA256 when one is known) = Stage `Success` with a note saying it was done by hand and how it was verified. Anything else = nothing recorded, and it says which file is missing or wrong |

Later, without a session: `vmm handoff -HostName x -VerifyOnly` (reads the host) or `-Report "VMMSTAGE1|..."`.
Settings: `Handoff.Client` (default client), `Handoff.Outbox`, `Handoff.RdmPath` / `Handoff.RdcManPath` (when not
found by themselves), `Handoff.RdmTemplate`, `Handoff.AcceptSizeOnly` (default `$false`: a known SHA256 must be read
on the host). `vmm rdp -List` shows which clients this laptop has. Everything goes to the day log; the `.rdp` /
`.rdg` files and the host script are deleted at the end, the outbox by `vmm maint -Action CleanTemp` after a day.

## Extractor (the program on the remote host)

Only for hosts the terminal cannot read (no WMI/RPC, no WinRM, other domain, RDP-only). It is **snapshot
only**: it reads the host and writes one encrypted result file on the host's desktop. The file holds no code
that can change a host (the steps code is cut out when it is built), no host name, share path or address.

**Any host.** The same `VmmExtractor.ps1` works on every host it is pasted on, whatever its name, domain or IP,
and the host does not have to be in the fleet first. On import the laptop finds the host by name, by its full DNS
name (Windows cuts `COMPUTERNAME` at 15 characters) or by FQDN, and **adds it to the fleet** when it is not there
yet (source `extractor`, with its FQDN and IP). Everything in scope comes with it: OS, build, language, platform
(Azure, Hyper-V, VMware, physical), C: size and free space, pending reboot, SQL instances and versions, domain,
domain controller, IP, Windows licence, Qualys, CrowdStrike, Zabbix, Ivanti, Lansweeper agent health, legacy TLS,
and the OS policy (in scope, at target, newer, client OS) worked out from those facts.
`vmm set -Name Collect.AutoAddHosts -Value false` makes import refuse hosts not in the fleet (error `VmmHostUnknown`).

| # | Where | You do | The programs do |
|---|---|---|---|
| 1 | Laptop | `vmm snapshot` (or `E` > `B`, `vmm extractor`): one `VmmExtractor.ps1` for every host | Writes the file with this laptop's public key and puts it on the clipboard |
| 2 | Host (RDP/RDM) | Paste on the desktop. Right-click > **Run with PowerShell** | Reads the host (no admin needed) and saves `VMM_<HOST>_<time>.vmm` on the desktop, encrypted for your laptop only. Shows what it read and any read that failed |
| 3 | Laptop | Copy that `.vmm` file to your Desktop or Downloads | Imported when vmm starts, with `E`, `P` on the host, or `vmm inbox`; the file is deleted after import. Precheck or Verify is chosen by itself |
| 4 | Host | `F` in the Extractor | Deletes the Extractor and its result files from the desktop |

What it touches on the host: the result file on the desktop, and the clipboard (`-NoClipboard` leaves it
alone). No folder, no log, no registry change, no service change, no network connection. Each read stands
alone: one that fails is listed (`Problem=`) and shown on the laptop as a snapshot gap; the rest still go.
Staged files are checked by name only (no hashing of multi-GB images during a snapshot).

**Windows error codes (always on, from 2.21.0).** When an in-place upgrade, a setup run or an update failed, the
Extractor sends the Windows error code with what it means: `0xC1900101-0x4000D MOSETUP_E_SETUP_PLATFORM`, phase
(`OOBE boot`), operation (`Migrate data`), where it was found (upgrade summary event 1001 `WinSetupDiag02`, Windows
Update event 20, Setup event log, the error lines of `setuperr.log` / `setupact.log` / `CBS.log`, SetupDiag), the
log line and the fix. The setup logs themselves (Panther, `$WINDOWS.~BT`, CBS) are **not** carried: only the lines
that name a code, read from the end of each file. Optional: `vmm set -Name WinError.SetupLogLines -Value 20` adds
that many error lines per log (`vmm winerror -Log`). `WinError.Days` (5) is how far back it looks. The terminal
check reads the same two event summaries over WMI. On the laptop: `E` on a host, `vmm winerror` (all hosts),
`vmm winerror -Code 0x800F0922` (one code), the host turns Warn, the `WindowsError` column of the daily report,
one WARN line per code in the day log and `logs\errors.log`, and the failure ticket carries the code, phase,
source, log line and fix. Codes are from Microsoft Learn: Windows upgrade error codes, Windows 10 upgrade resolution
procedures, Windows Error Reporting (checked 2026-12-07).

Keys after the snapshot: `Enter` close, `I` inventory columns, `R` read again, `F` finish.

Run by hand instead of right-click: `powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\Desktop\VmmExtractor.ps1"`
(Bypass applies to that process only; if Group Policy enforces AllSigned, sign the file).
Without copying a file: `G` on the host shows a collector script to paste into PowerShell on the host; it
saves the same kind of file (not encrypted).

**Steps from inside the host (second priority, off by default):** `vmm set -Name Extractor.AllowSteps -Value true`
makes the per-host Extractor (`X` on a host) also carry the six workflow steps, with the same Lisbon time
rules and override rules, a sanitized log in `C:\Temp\VmmAgent` (Administrators, SYSTEM and you only) and
the menu `1` Status, `2` Steps, `3` Run, `4` History, `5` Export, `6` Finish. It refuses change steps for a
plan made for another host or older than its `ValidHours` (you type the plan's host name to confirm), never
overrides disk expansion in business hours, and reads the time window again after you confirm. The any-host
Extractor never carries steps.

The Extractor reads Windows Server 2008 R2 to 2025 and later (no version cap) and Windows 7 to 11, 32-bit or 64-bit, with
Windows PowerShell 2.0 to 5.1 (a 32-bit PowerShell on 64-bit Windows starts the 64-bit one by itself). It works on
Windows PowerShell 2.0 to 5.1 (from 2.17.1: earlier builds stopped with a parse error on
PowerShell 2.0, the default on Server 2008 R2, so build a new one with `vmm extractor`). On Server 2008 R2 the
default execution policy is Restricted and right-click > Run with PowerShell may refuse the file: use the
command line above. When it stops with an error, the window waits for Enter so the message stays readable.

## Last fallback (no vmm, no laptop, no network)

When neither the terminal nor the Extractor can be used, copy `VmMaintenance\Resources\Fallback\VmmFallback.ps1`
and its companion `VmmFallback.psd1` to the host and run `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\VmmFallback.ps1`
as administrator. It reads everything (OS, disks, patches, roles, SQL 64 and 32-bit with backups, software, agents),
then guides nine steps (Snapshot, Precheck, WindowsPatch, SqlPatch, SqlUpgrade, OsUpgrade, Disk, Postcheck,
Finish). Each step gives advice and offers **R** run (after hours, typed YES), **G** guidance only (manual
commands, nothing changes) or **T** stage media. Media from a local folder only; it never reboots; result file
`VMMF_<HOST>_...txt` (plain Key=Value, not encrypted) in `C:\Temp\VmmFallback`; exit codes 0-10.
Everything it says and every rule it applies comes from the companion file (`-Check` validates it).
Details: [docs/FALLBACK.md](docs/FALLBACK.md).

**Windows upgrade error scan (one file, read-only, for failure reports):** copy
`VmMaintenance\Resources\WinError\VmmWinErrorScan.ps1` to a host and run
`powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\VmmWinErrorScan.ps1` (as administrator to also read
`$WINDOWS.~BT`). It looks back 5 days (`-Days`) and turns every failed attempt into a numbered **case**: the root
error code, the codes that followed from it (rollback, cancel), the timeline of log lines and the probable causes,
ranked, with research notes, fix steps and Microsoft Learn links (built in, works offline). The **report is per
case** and written for a person: a **TL;DR** (what failed, when, why, what to do, the code) and then every finding
of that failure. The newest failed upgrade's report is shown and put on the **Windows clipboard** (clip.exe;
`-NoClipboard` to skip), ready to paste into Notepad, an e-mail or an Excel cell comment. At a console the scan then
lists the cases: type a case number to see and copy that case's report (`-NoInteractive` prints and ends). Files in
`C:\Temp\VmmWinError` (`-OutDir` under `C:\Temp`, `-NoFile` for none): `VMMWINERR_<HOST>_<time>_case<N>.txt` per
case, `.csv` (one row per code with its case and role) and `_cases.csv` (one row per case). Exit 0 none found,
1 codes found, 2 bad arguments, 3 scan failed. Safe in business hours: it changes nothing. Same error table and
research as the Extractor and the Fallback; on the laptop `vmm winerror -HostName <host> -Case <n>` (or `E` on
the host screen) opens the same case card.

## Console UI

Three header rows stay on screen: Lisbon clock and laptop clock; the current rule as a coloured bar
(green "CHANGE WINDOW OPEN" or orange "BUSINESS HOURS: read-only checks + staging to C:\Temp only, changes and
repairs from ..."); and today's progress bar with Azure context and credential state. Long lists have a scroll bar
on the right; on menus that have them, the status line explains the selected row.

| Key | Screen |
|---|---|
| R | Repair tools for a failed upgrade: logs, SetupDiag, filter drivers, agents, DISM, sfc, setup cleanup, retry with Dynamic Update off ([Repair tools](#repair-tools-failed-upgrade)) |
| C | Colours: presets or your own background / text colour by RGB code ([Colours](#colours)) |
| T | Tickets: every host as a ticket, grouped by state, counters, create / edit / delete, guided workflow per host ([docs/TICKETS.md](docs/TICKETS.md)) |
| K | Workflow manager: workflows (DEFAULT + your own), their steps, action library, known fixes, shared library |
| 1 | Plan today: what is allowed now and the next host for each step |
| 2 | Fleet: every host with health, stage, OS, SQL, C: free; open a host |
| 3 | Check fleet now (read-only, allowed any time) |
| 4 | Staging gate: OS images and host files on the media repository? `M` media report |
| 5 | Azure: sign in, pick tenant + subscription |
| 6 | Credentials: set or clear this session's Windows / SQL credentials |
| 7 | Reports: daily CSV + HTML, blocker reports, `U` upgrade path report (next SQL/Windows step per host) |
| 8 | Snapshots: preview and prune expired |
| 9 | Settings: every option, saved to your local config |
| 0 | Import hosts |
| E | Extractor: import `VMM_*.vmm` result files, build the Extractor |
| N | Inventory: columns filled / missing per host, export CSV |
| V | VPN status, connect, disconnect |
| A | Assistant (optional AI) |
| W | Setup wizard |
| U | GitHub / updates: status, update, sign in, clone, issue, pull request |
| L | Log: everything vmm did today (filter, another day, plaintext export) |
| M | Maintenance: diagnose, check / back up / restore the fleet store, clean logs and temp files, log options |
| H / Q | Help / Quit (clears session credentials) |

On a host screen: Enter run step, `G` RDP guide, `X` Extractor with this host's plan, `P` import result (clipboard, then Desktop/Downloads), `Y` confirm a
guided step, `B` blocker report and move on, `R` resolve, `L` remote desktop (RDP / RDM / RDCMan), `T` stage by hand over remote desktop with checks, `H` hold, `C` check, `I` inventory, `W` the ticket view (the host's workflow, guided), `N` the next SQL/Windows step with file and language (the status line shows it too), `F` repair tools for this host.

On a ticket: Enter opens the step dialogue, `W` workflow, `A` / `X` / `U` / `J` add, remove, move steps for this host only, `R` reset to the workflow, `B` host runbook, `I` import its result, `L` remote desktop, `K` known fixes, `E` edit, `V` the host screen.
In the step dialogue: Enter ticks a line, `C` copies the command, `G` gate (time window or OVERRIDE, management warnings, `SNAPSHOT TAKEN` / `BACKUP CONFIRMED`, `YES`), `D` done, `F` failed (known fixes, then record a fix / ticket for IT / blocked), `S` skip with a reason, `K` known fixes, `T` ticket for IT. After any failed action: `T` writes advice and a ticket for IT.

Arrows, PgUp/PgDn, Home/End move; Enter opens; Esc goes back; letters run the actions shown
in the footer. Mouse: click selects, double-click opens, wheel scrolls (classic console and
Windows Terminal; QuickEdit is turned off while the UI runs and restored on exit).

**Live log (every screen).** The bottom `Log.PaneLines` rows (default 6) show the newest log lines as they
happen. `F2` shows or hides the pane on any screen (remembered as `Log.Live`; `--no-log` for one run), `F3` opens
the full log. While an action runs, its window is the live log: time-stamped progress lines say which host is at
which step (DNS, ping, ports, WMI, licence query...), when each host finished and how long it took, and every
`Log.HeartbeatSeconds` (5) how many are done and which hosts have been running longest, so a stuck host is obvious.
Staging copies report MB done, speed and time left; Azure jobs say what they are waiting on.

## CLI

Every UI action has a command. `vmm help` prints this list.

| Command | Does |
|---|---|
| `vmm status [-Filter srv*]` | Fleet table |
| `vmm snapshot [-Name a,b]` | Read-only snapshot, terminal first; Extractor built only for hosts with no route |
| `vmm access [-Name a,b]` | Which terminal route works per host; who needs hands-on |
| `vmm check [-Name a,b] [-Azure] [-AccessOnly]` | Parallel read-only check (what snapshot runs) |
| `vmm import -Path hosts.csv [-Preview] [-Update] [-RemoveSource]` | Add/update hosts from a CSV (hostname or FQDN, domain, IP), a .txt list, or `-Name a,b` |
| `vmm remove -Name a,b` | Remove hosts |
| `vmm tickets [-State Failed] [-Filter srv*]` / `vmm tickets -Summary` | Hosts as tickets: state, workflow, progress, next step / all counters |
| `vmm ticket -HostName x [-New] [-Workflow "Read-only snapshot"\|default] [-Priority High] [-Assignee ..] [-Notes ..] [-ResetSteps]` | Create or edit a ticket |
| `vmm workflows [-Name x]` / `-Actions` / `-Knowledge [-Find "error"]` | Workflows and steps / action library / known fixes |
| `vmm runbook -HostName x` / `vmm runbook-import [-Path VMMW_x.txt]` | Host runbook (.ps1 + .cmd) for RDP / record what it wrote (default: clipboard) |
| `vmm repair -HostName x -Tool Check\|Logs\|SetupDiag\|Filters\|Agents\|Health\|All\|Dism\|Sfc\|Cleanup\|SetupClean\|Uninstall\|Upgrade [-DryRun] [-ScanOnly] [-Source ..] [-Product ..]` | Run a repair tool on a host over WinRM (change tools after hours only, typed confirmation) |
| `vmm repair-tools` / `vmm repair-plan -HostName x` / `vmm repair-coverage` | Repair tools and what may run now / ordered plan for a failed upgrade / checklist coverage |
| `vmm repair-script [-HostName x] [-Path dir]` | Copy VmmRepair.ps1 + VmmWinErrorScan.ps1 for a host (into its share folder: staging puts them in C:\Temp\VmmRepair) |
| `vmm colors -List` / `-Preset x` / `-Background #RRGGBB -Text R,G,B` / `-Reset` | UI colours |
| `vmm library-export [-Path ..]` / `vmm library-import [-Path ..]` | Shared, sanitized library of workflows, actions and known fixes |
| `vmm ticket-it -Message ".." [-Activity ..] [-HostName x] [-Step y]` / `-FromErrorLog` | Advice + a ready-to-send ticket for the IT person who can fix a failure |
| `vmm plan` | Work queue: next step per host and whether it is allowed now |
| `vmm next [-HostName x] [-All]` | Run the next automatic step |
| `vmm step -HostName x -Step Upgrade` | Run one step (`-Override -OverrideReason ".."` in business hours) |
| `vmm guide -HostName x -Step Upgrade` | RDP/RDM checklist |
| `vmm handoff -HostName x [-Client Rdp\|Rdm\|RdcMan\|None] [-Outbox Always]` | Stage by hand over remote desktop, then verify size and SHA256 on the host; `-VerifyOnly` or `-Report "VMMSTAGE1\|.."` to check later |
| `vmm rdp -HostName x [-Client Ask\|Rdp\|Rdm\|RdcMan]` / `vmm rdp -List` | Open RDP / RDM / RDCMan for a host (no account passed) / which clients are installed |
| `vmm collect [-Path VMM_x.vmm \| -Line "VMM2..."]` | Record one result (file, pasted line, or clipboard) |
| `vmm inbox` | Import every `VMM_*.vmm` result file from Desktop/Downloads (also at start and with `E`) |
| `vmm stage` | Staging gate: share reachable, files present, hashes |
| `vmm agents [-HostName a,b] [-Problems]` | Agent health and version per host (Qualys, CrowdStrike, Zabbix, Ivanti, Lansweeper) |
| `vmm winerror [-HostName a,b] [-Log]` / `vmm winerror -Code 0xC1900101-0x4000D` | Windows error codes of failed upgrades, setup runs and updates per host: meaning, phase, operation, where found, log line, fix (read-only) |
| `vmm inventory` | Server inventory: filled/missing per host; `-HostName x` all columns with source; `-Missing`; `-Export` CSV |
| `vmm inventory-set` | Set a column by hand: `-HostName x[,y] -Field "Server Owner" -Value ".."` or `-Clear` |
| `vmm helptext` | Ask for a help text change on GitHub: `-Field "<column>"` or `-Screen "<name>"` |
| `vmm fetch [-Preview] [-HostName a,b]` | SQL Server SP/CU per host: download once into the share cache, copy into host folders (never installs) |
| `vmm path [-HostName a,b] [-NoBuildList]` | Next step per host for SQL or Windows: current state, workflow position, ordered path with file and language (read-only) |
| `vmm path-report [-HostName a,b] [-Open] [-Clipboard]` | The same as TXT (paste into the manager e-mail) + CSV in `Reports\UpgradePath` |
| `vmm media` | Media repository: images by version and language, host folders, what the fleet still needs |
| `vmm blocker -HostName x -Step y -Message ".."` | Manager report for an access problem |
| `vmm resolve -HostName x` | Access granted, unblock |
| `vmm report [-Open]` | Daily CSV + HTML + JSON |
| `vmm progress` / `vmm time` | Today vs target / clock and window |
| `vmm prune [-Apply]` | Expired snapshots, preview unless `-Apply` |
| `vmm azure [-Save] [-DeviceCode]` | Sign in and pick the subscription |
| `vmm set -Name Key -Value v` | Change a setting |
| `vmm config` | Show / reload the config |
| `vmm extractor` / `vmm extractor -HostName x` | Build the Extractor: for any host, or with that host's plan (`vmm agent` = same) |
| `vmm vpn` / `vmm connect` / `vmm disconnect` | VPN |
| `vmm ai -Prompt ".." [-IncludeFleet]` | Optional assistant |
| `vmm setup [-Page Vpn]` | Setup wizard |
| `vmm github` / `vmm update [-CheckOnly]` / `vmm clone` | GitHub status, update vmm, clone the repo |
| `vmm issue [-FromErrorLog]` / `vmm pr [-NewBranch x -Message ..] [-Draft]` | Report an issue, open a pull request |
| `vmm policy [-Notice]` | OS policy per host, management note |
| `vmm order -HostName x -Reason ".."` / `-Clear` | Work on a client-OS host by order |
| `vmm log [-Follow] [-Level Error] [-Find x] [-Date yyyy-MM-dd] [-List] [-Export]` | The log: last lines, live in a second window, filters, plaintext copy for a ticket |
| `vmm maint -Action Diagnose` | Maintenance: `Diagnose`, `CheckStore`, `Backup`, `ListBackups`, `Restore -BackupFile x`, `CleanLogs [-All]`, `CleanTemp`, `ResetUi` |

Global flags: `--no-mouse`, `--no-color`, `--no-log`, `--config <file>`, `--debug-errors`, `--version`.
Exit codes: 0 ok, 1 error, 2 usage, 3 blocked by the time window, 4 VPN down, 5 security check failed, 6 another vmm is running.
The scripts in `Scripts\` use the same codes. 0 means everything asked was done: a failed or blocked step, or a batch
with any item failed, ends with an error after the rest is finished (the error id per command is in
[docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md)).

**Logging.** Every command is written to the encrypted day log: the command line (option names, not values),
each message, the tables it printed, progress lines, then the result with its duration or `FAILED` with the
error, and the exit code; `INTERRUPTED` when Ctrl+C stopped it (a change step stopped that way is recorded as
`Failed`: check the host before running it again). Credentials typed for a command are cleared from memory when it
ends. Read the log with `vmm log`; `vmm log -Follow` in a second window shows it live.

**One vmm at a time.** The console and every command that can change something hold a lock on the data
folder. A second one stops (exit code 6) and names the process that holds it. Read-only commands run anyway:
`log`, `status`, `plan`, `time`, `progress`, `vpn`, `guide`, `agents`, `media`, `github`, `policy`,
`inventory`, `config`, `stage`, `rdp`, `path`.
Feature flags in the config (`Features.HostAgent`, `Features.Vpn`, `Features.Ai`) switch whole areas on or off.

The classic one-task scripts (`Scripts\Expand-AzOsDisk.ps1`, `CreateSnapshots.ps1`, ...) still
work and honour the same time window. See [docs/USAGE.md](docs/USAGE.md).

## GitHub integration

Needs the GitHub CLI (`winget install GitHub.cli`) and `gh auth login` once; gh keeps the login in
Windows Credential Manager and vmm never reads it. Set up during install (wizard page GitHub) or later
with `U` > `W` / `vmm setup -Page GitHub`.

| Action | Console | CLI | Safety |
|---|---|---|---|
| Status | `U` > `S` | `vmm github` | Read-only |
| Update vmm | `U` > `U` | `vmm update` | Shows new commits; needs GitHub checks passed (else type YES); smoke test must pass before install, else the clone is moved back; settings and data untouched |
| Clone | `U` > `C` | `vmm clone -Path <dir>` | Sets `GitHub.SourcePath` |
| Issue | `U` > `I` | `vmm issue -FromErrorLog` | Masked like the AI assistant, preview + confirm |
| Pull request | `U` > `P` | `vmm pr -NewBranch x -Message ".." -Title ".."` | Leak scan against your local values first; preview + confirm |

GitHub checks (`.github/workflows/ci.yml`) run the leak scan, smoke test and Pester on Windows
PowerShell 5.1 and PowerShell 7 for every push and pull request.

## OS policy

Policy of 2026-12-09 (Kay): servers 2008 and later go to **Windows Server 2025**, clients Windows 8 / 8.1 / 10 to
**Windows 11 Enterprise**. Servers move one supported in-place hop at a time and stop at the **2019 milestone**:

| From | Hops (vmm path) | Why |
|---|---|---|
| 2008 (SP2 x64) | 2012 -> 2016 -> 2019 -> 2025 | 2012 cannot go straight to 2019 (Microsoft table: 2012 -> 2012 R2 or 2016) |
| 2008 R2 (SP1) | 2012 R2 -> 2019 -> 2025 | 2008 / 2008 R2 hops are the older guidance: warn management, a rebuild can be better |
| 2012 R2, 2016 | 2019 -> 2025 | Microsoft allows 2012 R2 / 2016 -> 2025 directly; the roadmap keeps 2019 as a stop |
| 2019, 2022 | 2025 | |
| Windows 8 / 8.1 | 8.1 -> 10 -> 11 | No direct path to Windows 11 |
| Windows 10 | 11 | Needs Windows 10 2004 (build 19041) or later, TPM 2.0, UEFI + Secure Boot, a CPU on Microsoft's list |

| Host OS / platform | Scope | What the tool does |
|---|---|---|
| Windows Server 2025 (`Policy.ServerTargetOs`) | AtTarget | Nothing to upgrade; left out of the queue |
| A later Windows Server (2028...) | NewerThanTarget | Never downgraded; left out |
| Windows 11 Enterprise (`Policy.ClientTargetOs` + `Policy.ClientEdition`) | AtTarget | Nothing to upgrade |
| Windows 11 Pro / Education | InScope | Edition change to Enterprise (key or subscription activation, no reinstall) |
| Windows 8, 8.1, 10 (`Policy.ClientUpgradeOs`) | InScope | Upgrade to Windows 11 Enterprise; `vmm path` checks the build, the hardware (Extractor column *Windows 11 ready*) and, on Azure, Trusted Launch |
| Windows 7, Vista, XP (`Policy.ClientExcludedOs`) | ClientOs | Not touched: change steps refused, left out of the queue. `vmm order -HostName x -Reason "..."` puts it in scope (logged) |
| Windows Server 2008 (not R2) | InScope + warning | Management warning: no path in Microsoft's current tables |
| Windows Server 2008 R2, 2012 (R2), 2016, 2019, 2022 | InScope | Normal workflow, hop by hop |
| Physical machine | InScope + warning | Management warning: no Azure snapshot or disk resize |

Settings (2.25.0 renamed them so an old config cannot keep the 2019 goal by accident; `vmm policy` names old keys
still in your config): `Policy.ServerTargetOs` (`*Server 2025*`), `Policy.ServerMilestones` (`@('2019')`, empty =
the shortest supported path), `Policy.ClientTargetOs` (`*Windows 11*`), `Policy.ClientEdition` (`Enterprise`),
`Policy.ClientUpgradeOs`, `Policy.ClientExcludedOs`. `Staging.OsMediaVersion = Auto` stages the image of each host's
**next** hop (`Win_Server_2019_FR_FR.iso`, `Win_Server_2025_FR_FR.iso`, `Win_11_FR_FR.iso`); Verify expects that hop
(`Upgrade.ExpectedOs` empty). SQL Server on Windows Server 2025: 2019, 2022 and 2025 only (not 2017 or older), so
`vmm path` puts the SQL upgrade right before the hop to 2025 and lets the hops up to 2019 go ahead.

`vmm policy` lists the scope of every host; `vmm policy -Notice` writes the management note, copies it
and records your Sent / Later / Bypass answer. The daily report has Policy, ManagementWarning and
ManagementNotified columns.

## SQL and Windows upgrade path

`vmm path` answers "what is next on this server, SQL or Windows, and with which file?" from the last snapshot
(terminal check, Extractor result or RDP collector). Nothing on the host is read or changed.

**What the Extractor gives:** per SQL instance the name, version (`PatchLevel`), edition, `(32-bit)` tag and, since
2.20.0, the install language (`Setup\Language`, `SqlLang=`). The service pack is worked out from the build number
offline; the CU level and the latest CU KB are added when dbatools is installed.

**Order of the steps** (no step leaves SQL on a Windows it is not supported on):

| # | Step | When |
|---|---|---|
| 1 | Snapshot | Nothing read yet |
| 2 | Warn management | Server 2008 (not R2) or physical, until `vmm policy -Notice` recorded it |
| 3 | SQL blocker | The SQL version is not supported on a Windows hop (e.g. SQL 2008 R2 on 2019): SQL upgrade/migration first; the report says how far Windows can go with it |
| 4 | Restart | Pending reboot |
| 5 | SQL service pack | Before the first Windows hop, up to the level every hop needs (the last SP: 2012 SP4, 2014 SP3, 2016 SP3). File in the SQL install language and architecture: `SQLServer2016SP3-KB5003279-x64-ENU.exe` |
| 6 | Windows in-place hop(s) | 2008 -> 2008 R2 -> 2012 R2 -> 2019, 2012 -> 2016 -> 2019, 2012 R2 / 2016 -> 2019. ISO in the OS install language: `Win_Server_2019_FR_FR.iso` (same language and edition; no language change in place) |
| 7 | SQL latest CU/GDR | After the last hop (language-neutral; `vmm fetch` downloads it) |

Language: the Windows ISO follows the OS install language; a SQL service pack follows the SQL instance's install
language (normally the same; the report says when they differ). The data is `Private\Get-VmmSqlOsMatrix.ps1`, taken from
Microsoft's [SQL Server on Windows support table](https://learn.microsoft.com/en-us/troubleshoot/sql/database-engine/install/windows/use-sql-server-in-windows)
and [in-place upgrade paths](https://learn.microsoft.com/en-us/windows-server/get-started/install-upgrade-migrate);
2008 / 2008 R2 hops follow Microsoft's older guidance and are marked so. Stage still copies `Staging.OsMediaVersion`
(2019): for an intermediate hop the report says to copy that ISO by hand.

`vmm path-report` writes `UpgradePath_<date>.txt` (subject line, summary, one block per server, references; paste
it into the e-mail) and `.csv` (one row per step) to `Reports\UpgradePath`. You send it; vmm never e-mails.

## Repair tools (failed upgrade)

For a failed in-place upgrade (for example `0x8007001F - 0x20006`, SAFE_OS / REPLICATE_OC). The host program is
`Resources\Repair\VmmRepair.ps1` (single file, PowerShell 2.0 to 7, ASCII); `R` in the main menu or `F` on a host
opens the menu on the laptop. The script enforces the rules itself: Lisbon business hours (Mon-Fri 08:00-17:00)
allow only the read-only tools; change tools need a typed confirmation, are refused on a client OS outside the policy (Windows 7 and older) without orders,
without administrator rights, while setup runs or a restart is pending. Take a snapshot before a change tool.
Messages show the time in Lisbon, France (one hour ahead) and on the host.

**Business-hours override (machine nobody is using): off by default.** Only when `Repair.AllowHoursOverride` is
`$true` (Settings, or `vmm set -Name Repair.AllowHoursOverride -Value true`): `vmm repair -HostName x -Tool Sfc
-Override -OverrideReason 'not in use, owner confirmed'` (or `O` on the repair screen) asks you to type
`OVERRIDE <HOST>` (also with `-Confirmed`), records the override with the others (daily report) and on the host run
and passes it to the script, which writes it into its report. On the host directly: `-Override -OverrideReason '..'`
and a typed `OVERRIDE <HOST>` (without a console also `-Yes`). It never lifts the client-OS rule.

| Tool | Kind | What it does |
|---|---|---|
| Check | read-only | OS, edition, admin, free space on C: (50 GB policy minimum, `-MinFreeGB`), pending restart, `$WINDOWS.~BT` / `~WS` / `Windows.old` sizes, Dynamic Update policy, local ISO or mounted media |
| Logs | read-only | Panther, Rollback, SafeOS, NewOs logs with age; last errors of setuperr.log; drivers (.sys, oemNN.inf), services and files named in error lines, most frequent first; CompatData BlockMigration; setupmem.dmp; `-CopyLogs` |
| SetupDiag | read-only | Runs Microsoft SetupDiag (stage `SetupDiag.exe` into C:\Temp) and shows the matching rule |
| Filters | read-only | `fltmc filters` with the kind from the altitude (antivirus, continuous backup, encryption...) and vendor; third-party boot drivers |
| Agents | read-only | Antivirus / EDR, backup, encryption, VDI agents: services, state, uninstall command |
| Health | read-only | `DISM /CheckHealth` (`-Deep`: `/ScanHealth`) and `sfc /verifyonly` |
| All | read-only | Check + Logs + Filters + Agents + Health in one report |
| Dism | after hours | `DISM /Online /Cleanup-Image /RestoreHealth` (`-Source WIM:...:n` adds `/LimitAccess`; the source must be the host's own build) |
| Sfc | after hours | `sfc /scannow`, then a CBS.log [SR] summary |
| Cleanup | after hours | `DISM /StartComponentCleanup` (no `/ResetBase`) |
| SetupClean | after hours | Deletes `C:\$WINDOWS.~BT` and `C:\$WINDOWS.~WS` |
| Uninstall | after hours | Runs the uninstall command of one agent (`-Product`); EDR tamper protection needs its maintenance token |
| Upgrade | after hours | `setup.exe /auto upgrade /dynamicupdate disable /quiet /eula accept /imageindex n` from the ISO in C:\Temp (mounted for you; image matched to edition and Desktop Experience / Core); `-ScanOnly` = `/compat scanonly` (0xC1900210 = no issues) |

Every run writes `C:\Temp\VmmRepair\VMMREPAIR_<HOST>_<time>.txt` (summary first) and copies it to the clipboard.
`-DryRun` shows the commands and runs nothing, any time. Exit codes: 0 nothing to act on, 1 findings, 2 usage,
3 refused, 4 a tool failed.

On the laptop: `vmm repair-script [-HostName x]` copies the script (and `VmmWinErrorScan.ps1`, `Run-VmmRepair.cmd`)
into the host's share folder so staging puts it in `C:\Temp\VmmRepair`; `vmm repair -HostName x -Tool All` runs
a tool over WinRM (same rules, checked here first; the last 30 runs are kept on the host record);
`vmm repair-plan -HostName x` orders the tools for that host's failed case; `vmm repair-tools` says what may run
now; `vmm repair-coverage` compares the usual upgrade-failure checklist with what vmm covers.

## Colours

`C` in the main menu (or `C` in Settings, or `vmm colors`): seven presets (Iceberg = default, Midnight, Graphite,
Forest, Amber, HighContrast, Light) or your own background and text colour as `#RRGGBB`, `RRGGBB`, `R,G,B` or
`rgb(R,G,B)`. Hints and the key bar are mixed from your colours so they stay readable; a text/background contrast
below 4.5:1 gets a warning and below 2:1 is refused (`-Force` to insist). Saved as `UI.Theme`, `UI.BackgroundRgb`,
`UI.TextRgb` and applied at once. Green / orange / red stay for statuses. Without 24-bit colour the nearest of the
16 console colours is used.

    vmm colors -List
    vmm colors -Preset Graphite
    vmm colors -Background '#101820' -Text '230,230,230'
    vmm colors -Reset

**Host scripts (2.26.0):** the Extractor, `VmmFallback.ps1`, `VmmRepair.ps1` and `VmmWinErrorScan.ps1` have the
same look on the host: a title bar, sections, `[key]` menu lines with a state column, a key bar at the bottom.
At a console they ask once after loading **"Clear the screen first?"** (`-ClearScreen Ask`, the default; `Yes` / `No`
skip the question; the Extractor keeps clearing as before and with `Ask` asks only after its result file is saved).
In every menu: **`C` = copy the screen to the clipboard** (clip.exe; nothing is copied unless you press it, and the
reports still go to the clipboard as before unless `-NoClipboard`), **`K` = colours**: the presets above plus
**Console** (the window's own colours, the default) and a background / text colour by RGB (contrast below 2 refused).
`-Theme`, `-BackgroundRgb`, `-TextRgb` set them per run; `S` in the colour menu keeps them in `C:\Temp\VmmUi.txt` for
every host script on that host (the Extractor reads it but never writes it). PowerShell 2.0 safe, nothing compiled:
24-bit colour on Windows 10 / Server 2016 and later or Windows Terminal, the nearest console colour elsewhere.

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\VmmRepair.ps1 -Theme Graphite -ClearScreen Yes
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\VmmWinErrorScan.ps1 -BackgroundRgb '#101820' -TextRgb '230,230,230'

## Workflow per host

| # | Step | Class | Business hours | Off-hours / weekend | Azure snapshot |
|---|---|---|---|---|---|
| 1 | Precheck | Read-only | Yes | Yes | - |
| 2 | SnapStart | Staging | Yes (no downtime; `Policy.SnapStartInBusinessHours`) | Yes | Point 1, unless every disk has one from the last hour; can be declined |
| 3 | Stage | Staging | Yes (into `C:\Temp`) | Yes | - |
| 4 | SnapPreSql | Change | Override only | Yes | Point 2, before the SQL-invasive steps (skipped when a set is under an hour old) |
| 5 | ExpandDisk | Change | No (VM is shut down) | Yes | - (SQL-invasive) |
| 6 | Upgrade | Change | Override only | Yes | - (SQL-invasive) |
| 7 | SnapPostSql | Change | Override only | Yes | Point 3, always |
| 8 | Verify | Read-only | Yes | Yes | - |
| 9 | ManualCheck | Read-only | Yes | Yes | - (confirm, or bypass with a reason) |
| 10 | SnapFinal | Change | Override only | Yes | Point 4, always, the last step |
| - | Prune | Change | Override only | Yes | - |

Details: [docs/WORKFLOW.md](docs/WORKFLOW.md).

This is the built-in **Full maintenance** workflow, the DEFAULT for every ticket. Other workflows (built-in
**Read-only snapshot**, or your own from the workflow manager) are chosen per ticket; the steps above keep their own
checks and gates in every workflow, and guided actions that are not read-only pass the gate in the step dialogue.
See [docs/TICKETS.md](docs/TICKETS.md).

## Directory tree

```
VmMaintenance\
  .github\workflows\ci.yml       GitHub checks (Windows, PS 5.1 + 7)
  Install.ps1 / Uninstall.ps1       per-user install, no admin
  README.md  CHANGELOG.md  LICENSE  llms.txt  PROJECT.json
  docs\
    ARCHITECTURE.md                 modules, data flow, store format
    USAGE.md                        daily runbook
    SECURITY.md                     what is protected, how, honest limits, untested list
    WORKFLOW.md                     steps, time rules, checkpoints, prune
    AI.md                           optional AI providers, access request text, future MCP
    MANAGER-GUIDE.md                for management: what it does, rules, credentials, data, limits
    TROUBLESHOOTING.md              exit codes, common errors, recovery, where to look
    RELEASE.md                      readiness checklist, known limitations, release steps
    TICKETS.md                      hosts as tickets, workflow manager, known fixes, host runbook, tickets for IT
  VmMaintenance\                    the module
    VmMaintenance.psd1 / .psm1      manifest / loader
    Public\                         exported functions, one per file
    Private\                        helpers and TUI screens, one per file
    Resources\                      VmmHostAgent.ps1 (program 2, the template: `vmm extractor` builds the host copy), VmmRunbook.ps1 (host runbook template: `vmm runbook` builds it), Repair\VmmRepair.ps1 (repair tools on the host), VmmConsoleInput.cs, LansweeperDiskSpace.sql
  Scripts\
    vmm.ps1                         CLI/UI entry point
    _Bootstrap.ps1 + 10 classic task scripts
  config\
    config.example.psd1             settings template, placeholders only
    servers.example.txt             list format
  Tools\
    Invoke-SmokeTest.ps1            offline smoke test
    Test-Sanitized.ps1              leak check: files, -History for the whole git history
  tests\
    VmMaintenance.Tests.ps1         Pester 5
```

## Where your data lives (never in this folder)

| What | Location | Protection |
|---|---|---|
| Settings | `%APPDATA%\VmMaintenance\config.psd1` | Plaintext, no secrets (Set-VmmSetting refuses credential-like keys) |
| Host lists | `%APPDATA%\VmMaintenance\lists\*.txt` | Plaintext; use `import -RemoveSource` to delete after import |
| Fleet store | `%LOCALAPPDATA%\VmMaintenance\data\fleet.vmm` | AES-256-CBC + HMAC-SHA256 |
| Store key | `%LOCALAPPDATA%\VmMaintenance\data\store.key` | DPAPI, your Windows user on this laptop only |
| Reports | `%LOCALAPPDATA%\VmMaintenance\Reports\` | Plaintext by design (they are for your manager) |
| Inventory values | Inside the fleet store | Encrypted like the rest of the store; the export `Reports\Inventory\*.csv` is plaintext |
| Agent key | `%LOCALAPPDATA%\VmMaintenance\data\agent.key` | RSA private key, DPAPI |
| Built agents | `%LOCALAPPDATA%\VmMaintenance\agents\` | Plaintext plan for one host; older copies deleted on export |
| Day logs | `%LOCALAPPDATA%\VmMaintenance\logs\vmm_<yyyyMMdd>.log` | Every line masked for secrets, then encrypted per line (store key); kept `Log.KeepDays` (30). `vmm log -Export` writes a plaintext copy to `Reports\Logs` |
| Workflows, actions, known fixes | `%LOCALAPPDATA%\VmMaintenance\data\workflows.vmm` | AES-256-CBC + HMAC-SHA256 (same key); built-ins live in code. The shared library (`Workflow.LibraryPath`) is plaintext JSON, sanitized |
| Tickets for IT | `%LOCALAPPDATA%\VmMaintenance\Reports\Tickets\` | Plaintext, sanitized (`<HOST>`, `<IP>`, `<ID>`) unless `-IncludeTarget` |
| Host runbooks | the outbox (`Handoff.OutboxFolder`) | Plaintext plan for one host (steps, known fixes); no credentials |
| Store backups | `%LOCALAPPDATA%\VmMaintenance\data\backups\fleet_<time>.vmm` | Encrypted copies of the store, one a day at start, 14 kept |
| Error log | `%LOCALAPPDATA%\VmMaintenance\logs\errors.log` | Sanitized, 1 MB cap |
| Credentials | Process memory only, as `PSCredential` | Never written; cleared on quit. VPN credentials go only to the VPN client |

## Testing

```powershell
.\Tools\Invoke-SmokeTest.ps1                                       # offline, no Pester needed
Install-Module Pester -MinimumVersion 5.5 -Scope CurrentUser -Force -SkipPublisherCheck
Invoke-Pester -Path .\tests -Output Detailed
.\Tools\Test-Sanitized.ps1                                         # before every commit/push
.\Tools\Test-Sanitized.ps1 -History                                # before a release: whole git history
```

Status (2.20.0, alpha): the offline smoke test (section 12 covers tickets, workflows, known fixes, the host runbook and tickets for IT; 354 checks on PowerShell 7 for Linux, DPAPI section skipped) and Pester pass on GitHub's Windows runners in
PowerShell 5.1 and 7. Everything that needs real hosts, Azure, SQL, a VPN or an interactive console is
still untested: see [docs/SECURITY.md](docs/SECURITY.md).

## Errors

Every error says what failed, on which object, the raw error, the likely cause and the fix:

```
ERROR: Could not copy the staging package.
  Target : <host> C:\Temp\<file>
  Error  : Access is denied.
  Cause  : Your account is not a local administrator on the host (C$ needs admin).
  Fix    : Use a Windows credential with local admin (Credentials screen), or raise a blocker report.
```

Colours: cyan info, green success, yellow warning, red error, dark grey skipped.
Exit codes, common errors and recovery: [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).

## Public repository and licence

This repository holds **no environment data**: no host names, IP addresses, tenant or subscription IDs, share
paths, user names or passwords. Every real value lives only on the user's own machine
(`%APPDATA%\VmMaintenance\config.psd1` and the server lists), and credentials are asked for each session and never
stored. CI runs a leak scan over every file and the full git history on each push.

VmMaintenance is **alpha** software for Windows Server maintenance (target Windows Server 2025 through 2019, Windows 11 Enterprise for clients, Azure VMs, SQL
Server). It changes servers only inside the rules described above and only after a person confirms; read
[docs/SECURITY.md](docs/SECURITY.md) and [docs/RELEASE.md](docs/RELEASE.md) before using it on real hosts. Use it at
your own risk.

Licensed under the [MIT License](LICENSE).

## Future: your work AI model with tools (MCP)

Planned, not built. An MCP server inside the module would expose a small, allow-listed set of
`vmm` functions (read fleet status, explain a host, draft a report, propose a config change) to an
AI model your organisation approves (Copilot Studio agent, Azure AI Foundry agent, or a local
model), signed in with your work account. Every change would come back as a diff that you approve
in the console; no credentials, and no write access outside the vmm config and reports folders.
Details and the access request text: [docs/AI.md](docs/AI.md).

_Last updated: 2026-12-09 13:55 UTC_
