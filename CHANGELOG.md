<!-- SUMMARY: VmMaintenance release history. SECTIONS: 2.26.0 - 2026-12-09:4-30 | 2.25.0 - 2026-12-09:31-75 | 2.24.0 - 2026-12-09:76-111 | 2.23.0 - 2026-12-07:112-136 | 2.22.1 - 2026-12-07:137-156 | 2.22.0 - 2026-12-07:157-180 | 2.21.1 - 2026-12-07:181-202 | 2.21.0 - 2026-12-07:203-243 | 2.20.0 - 2026-11-18:244-269 | 2.19.0 - 2026-11-18:270-333 | 2.18.1 - 2026-11-18:334-349 | 2.18.0 - 2026-11-18:350-370 | 2.17.1 - 2026-11-17:371-401 | 2.17.0 - 2026-11-16:402-432 | 2.16.0 - 2026-11-16:433-460 | 2.15.2 - 2026-11-16:461-475 | 2.15.1 - 2026-11-16:476-496 | 2.15.0 - 2026-11-16:497-554 | 2.14.0 - 2026-11-15:555-575 | 2.13.0 - 2026-11-15:576-605 | 2.12.0 - 2026-11-14:606-628 | 2.11.0 - 2026-11-14:629-647 | 2.10.0 - 2026-11-14:648-666 | 2.9.0 - 2026-11-14:667-679 | 2.8.0 - 2026-11-14:680-693 | 2.7.0 - 2026-11-14:694-711 | 2.6.0 - 2026-11-14:712-719 | 2.5.0 - 2026-11-14:720-732 | 2.4.0 - 2026-11-14:733-743 | 2.3.0 - 2026-11-14:744-758 | 2.2.1 - 2026-11-14:759-765 | 2.2.0 - 2026-11-14:766-773 | 2.1.0 - 2026-11-14:774-791 | 2.0.0 - 2026-11-14:792-797 | 1.0.0 - 2026-11-14:798-803 -->
# Changelog

## 2.26.0 - 2026-12-09

Host scripts get the laptop's look (Kay, 2026-12-09). Still **alpha**. Rebuild the Extractor (`vmm extractor`), copy
the new `VmmFallback.ps1`, `VmmRepair.ps1` and `VmmWinErrorScan.ps1`.

- **Same UI block in all four host scripts** (VMM-UI, a test checks the copies match): title bar with host, OS and
  time; sections; `[key]` menu lines with a state column (done / FAILED / ...); locked change tools in grey; key bar.
- **Colours:** `K` in every menu: the seven laptop presets plus **Console** (the window's own colours, the default,
  nothing changes), background and text colour by RGB (`#RRGGBB` or `R,G,B`, contrast below 2 refused). `-Theme`,
  `-BackgroundRgb`, `-TextRgb` per run; `S` keeps the choice in `C:\Temp\VmmUi.txt` (Extractor: read only, never saved).
  24-bit colour where the console supports escape sequences, else the nearest of the 16 console colours; the
  console's own colours come back at exit.
- **Clear the screen:** at a console, asked once after loading (`-ClearScreen Ask|Yes|No`). The Extractor keeps
  clearing (default `Yes`); with `Ask` it asks after the result file is saved, so the snapshot still needs no key.
- **Copy:** `C` in every menu copies the screen text to the clipboard (clip.exe, PowerShell 2.0 safe). Optional:
  nothing is copied unless you press it. Reports still go to the clipboard as before (`-NoClipboard` to skip).
- No question, no colour codes and no clipboard change in runs without a console (`-NonInteractive`, `-Tool`,
  `-Snapshot`, `-Step`, `-Extract`).
- **Free space before an upgrade: at least 50 GB on C:** (Kay, 2026-12-09). New `Policy.MinFreeGB` (default 50) is
  the floor of `Lansweeper.CriticalGB` / `OkGB` (defaults now 50 / 50; a config with the old 32 / 40 still gets 50):
  host health Critical, Lansweeper disk report, the Extractor's upgrade gate, the ExpandDisk step, `vmm repair-plan`,
  `VmmRepair.ps1 -Tool Check` (new `-MinFreeGB`, default 50, vmm passes the setting) and the Fallback
  (`MinFreeGBOsUpgrade = 50`). Microsoft's own floor (about 20 GB on 64-bit) stays in the error-code notes.
- Tests: VMM-UI block identical in the four scripts and outside the Extractor steps block, PowerShell 2.0 syntax,
  presets match the laptop presets, RGB parsing, contrast refusal, saved-choice file, colour-name mapping, C / K in
  every menu.

## 2.25.0 - 2026-12-09

New OS policy (Kay, 2026-12-09): servers go to **Windows Server 2025** through the **2019 milestone**, clients Windows
8 / 8.1 / 10 to **Windows 11 Enterprise**. Still **alpha**. Rebuild the Extractor (`vmm extractor`), copy the new
`VmmFallback.ps1` + `.psd1` and `VmmRepair.ps1`. **Check your config:** the policy keys were renamed (below); the old
`Policy.TargetOs` / `ClientOs` / `NewerOs` are no longer read and `vmm policy` lists them if they are still there.

- **Policy:** `Policy.ServerTargetOs` (`*Server 2025*`), `Policy.ServerMilestones` (`@('2019')`),
  `Policy.ClientTargetOs` (`*Windows 11*`), `Policy.ClientEdition` (`Enterprise`), `Policy.ClientUpgradeOs`
  (Windows 8 / 8.1 / 10 / 11 in scope), `Policy.ClientExcludedOs` (Windows 7, Vista, XP: still only with an order).
  Server 2019 and 2022 are now in scope (no longer at target / newer); Windows 11 Pro is in scope for the edition
  change. `vmm policy` shows each host's goal; the management note names both goals.
- **Roadmap hops** (`Get-VmmOsHops`): only in-place upgrades Microsoft supports (Windows Server upgrade overview,
  read 2026-12-09: 2012 R2 and later reach 2025 directly, 2012 only 2012 R2 / 2016), one at a time, stopping at each
  milestone: 2008 -> 2012 -> 2016 -> 2019 -> 2025, 2008 R2 -> 2012 R2 -> 2019 -> 2025, 2012 R2 / 2016 -> 2019 -> 2025.
  Windows 8 -> 8.1 -> 10 -> 11.
- **`vmm path`:** client paths (`Win_11_<LANG>.iso`), Windows 10 older than 2004 = update to 22H2 first, Windows 11
  hardware result, Azure Trusted Launch / licence note, edition change step. A SQL version that only blocks a later
  hop (SQL 2012 to 2017 are not supported on Server 2025) becomes a **SqlUpgrade** step right before that hop; the
  hops before it go ahead (before 2.25.0 one blocker held every hop). The service pack is worked out for the hops SQL
  can follow.
- **SQL support table** (Microsoft "SQL Server in Windows", read 2026-12-09): SQL Server 2017 is **not** supported on
  Windows Server 2025 (it was wrongly listed); client columns added (Windows 8 to 11; SQL 2016 is not supported on
  Windows 11).
- **Windows 11 readiness** in the Extractor and RDP collector: inventory column **Windows 11 ready** (client OS only):
  Yes / No (what fails) / Check (what could not be read): 64-bit, 2+ cores, 4 GB RAM, 64 GB disk, TPM 2.0, UEFI with
  Secure Boot, CPU from the Windows compatibility appraiser's result. Servers: n/a.
- **Staging and Verify follow the next hop:** `Staging.OsMediaVersion = Auto` (new default) stages each host's next
  hop image; `vmm media` marks every roadmap version; client images `Win_11_<LANG>.iso` / `Win_10_<LANG>.iso` are
  recognised (`Staging.OsMediaPattern`). Verify expects the next hop (`Upgrade.ExpectedOs` empty by default; the
  Extractor card carries it per host).
- **Fallback** (`VmmFallback.psd1`): OsPath for the new roadmap and clients (Windows 7 still needs `-Order`),
  `MilestoneOs`, SQL `OnMilestone` column: SQL is judged against the coming hop (2019 for the hops up to it, 2025 for
  the last), and the OS-upgrade gate checks SQL before the milestone hop too.
- **Repair** (`VmmRepair.ps1`): Windows 8 / 8.1 / 10 / 11 are in the policy, so change tools run there without
  `-AllowClientOs` (still needed for Windows 7 and older); the Upgrade tool picks the client image of the same
  edition (Pro / Enterprise / Education), the move to Enterprise is the edition change afterwards.
- **Unchanged:** business hours (Mon-Fri 08:00-17:00 Lisbon read-only + staging; repair override off by default),
  the Server 2008 (not R2) and physical-machine warnings, snapshot first.
- **Not automatic yet:** the Azure upgrade-media disk (`vmm` Mount-VmmUpgradeMedia) still uses one SKU per run:
  `UpgradeMedia.Sku` (default `server2019Upgrade`) or `-Sku server2025Upgrade -DiskSuffix Upgrade2025` for a batch
  of hosts going 2019 -> 2025. Group the hosts by their next hop (`vmm path`).
- Tests: policy, hops, client keys, SQL table, Windows 11 probe, fallback verdicts, repair client rules; smoke test
  has the roadmap, the Windows 10 path and Verify's expected OS. Not run on a real host yet.

## 2.24.0 - 2026-12-09

Repair tools for a failed Windows upgrade, a stronger console UI and colour settings. Still **alpha**. Copy the new
`VmmWinErrorScan.ps1`, rebuild the Extractor with `vmm extractor`, copy the new `VmmFallback.ps1`; copy
`VmmRepair.ps1` to hosts with `vmm repair-script`.

- **Gap check** of the usual upgrade-failure checklist (Panther/Rollback logs, SetupDiag, upgrade path, AV/EDR/backup
  and filter drivers, disk space, DISM, sfc, `$WINDOWS.~BT`/`~WS`, local ISO, Dynamic Update, setupact/setuperr
  analysis): before 2.24.0 3 covered, 6 partial, 3 missing; now every item has a tool. `vmm repair-coverage`.
- **Repair tools on the host:** `Resources\Repair\VmmRepair.ps1` (PowerShell 2.0 to 7). Read-only any time: Check,
  Logs (drivers, services and files named in error lines, CompatData blocks, `-CopyLogs`), SetupDiag, Filters
  (`fltmc`, kind from the altitude, vendor), Agents (AV/EDR, backup, encryption, VDI, uninstall command), Health
  (`DISM /CheckHealth`, `/ScanHealth` with `-Deep`, `sfc /verifyonly`). After hours only, typed confirmation, never
  on a client OS without orders: Dism (RestoreHealth), Sfc, Cleanup (StartComponentCleanup), SetupClean (delete
  `$WINDOWS.~BT` / `$WINDOWS.~WS`), Uninstall (one agent), Upgrade (local ISO, `/DynamicUpdate Disable`, matching
  image index; `-ScanOnly` = compatibility scan). The script checks the Lisbon window itself, refuses while setup
  runs or a restart is pending, `-DryRun` shows the commands. Report in `C:\Temp\VmmRepair` + clipboard.
- **Repair tools on the laptop:** `R` in the main menu, `F` on a host: run a tool over WinRM (`vmm repair`, same
  rules checked first, last 30 runs kept on the host), the command for RDP when there is no host or route,
  `P` plan (`vmm repair-plan`: the tools in order for the host's failed case), `C` coverage, `X` copy the script
  into the host's share folder (`vmm repair-script`; staging puts it in `C:\Temp\VmmRepair`), `D` dry run.
- **0x8007001F-0x20006 (SAFE_OS / REPLICATE_OC)** has its own research entry in the case report (Extractor,
  Fallback, `VmmWinErrorScan.ps1`): filter/storage drivers, incomplete `$WINDOWS.~BT`, damaged component store,
  Dynamic Update; steps = the checklist above.
- **Colours:** `C` in the main menu or Settings, `vmm colors`: presets Iceberg (default, unchanged), Midnight,
  Graphite, Forest, Amber, HighContrast, Light, or your own background and text colour as `#RRGGBB` / `R,G,B`.
  Contrast checked (warning below 4.5:1, refused below 2:1). Saved as `UI.Theme`, `UI.BackgroundRgb`, `UI.TextRgb`.
  The console's default text colour follows the theme too (light themes work for plain output).
- **Business-hours override for repairs (off by default):** for a machine nobody is using, only when
  `Repair.AllowHoursOverride` is `$true`: `-Override -OverrideReason '..'` (10+ characters), a typed
  `OVERRIDE <HOST>` that `-Confirmed` / `-Yes` at a console do not skip, recorded with the other overrides (daily
  report) and in the host report; `O` on the repair screen. Refusals show Lisbon, France and host time.
- **Console UI:** the time rule is a coloured bar (green change window / orange business hours); long lists have a
  scroll bar; the status line explains the selected row where a screen has details; main menu section "Fix a
  failed upgrade"; Settings list the colour keys; `Upgrade.CommandLine` example includes `/dynamicupdate disable`.

## 2.23.0 - 2026-12-07

Driver and file deep-dive, after the second real-host run (root `0x80070002` "Unable to determine inbox status of
driver 'oem9...'" with only a generic fix). Still **alpha**. Copy the new `VmmWinErrorScan.ps1`, rebuild the
Extractor with `vmm extractor`, copy the new `VmmFallback.ps1`.

- **Driver named by setup (oemNN.inf, any .inf, device ID): checked on the host, read-only.** INF present in
  `C:\Windows\INF` (provider, class, version, catalog), driver store copy (`DriverDatabase` record + FileRepository
  folder), devices that use it (`Win32_PnPSignedDriver`) and their state (present / problem code / hidden device
  still remembered; `ROOT\...` = a software device made by a program), its install results in `setupapi.dev.log`.
- **Verdict with specific steps:** orphaned package (INF gone), damaged package (store copy gone), driver of a
  device no longer connected, device with a problem code, or an intact third-party driver that setup could not
  process. Steps name the driver and device: find the program, hidden device in Device Manager,
  `pnputil /delete-driver oemNN.inf /uninstall /force` after hours, restart, run setup again.
- **File named by setup:** exists, size, version, company, signature, readable; a missing file says who owns it
  (driver, setup media, program) and what to do.
- The host check is the first probable cause, in the TL;DR ("Checked on this host: ...") and on the card
  ("Checked on this host (read-only)"); the laptop case line carries it too.
- `oem9.---` (a name masked before it reached the log or the paste) is read as `oem9.inf`.
- **Setup step in plain words:** "Collecting the drivers, data and settings to carry over, in the old Windows,
  before the first restart" instead of "Downlevel (from the log); Migrate data".
- The same code again in an earlier run of the same log is kept (it was dropped as a duplicate), so every run
  is its own case.
- Scan: WMI through `Get-Wmi` (Get-WmiObject, Get-CimInstance only where it is missing).

## 2.22.1 - 2026-12-07

Case reports pruned after the first real-host run of 2.22.0. Still **alpha**. Copy the new `VmmWinErrorScan.ps1`,
rebuild the Extractor with `vmm extractor`, copy the new `VmmFallback.ps1`.

- **TL;DR is one short plain paragraph** (when, what failed, how and why, the error code) plus up to 3 fix steps.
- **Attempts split correctly:** codes more than 45 minutes apart are separate runs (a cancelled run and the later
  failed run are two cases; a run with only cancel codes says so). SetupDiag registry results join the run with
  the same code. Lines setup ignored on purpose (`swallowing`, hwreqchk) are skipped.
- **One entry per line:** the same line in setuperr.log and setupact.log is shown once ("also setupact.log"); bare
  Win32 codes are read as their HRESULT (`0x0000001F` = `0x8007001F`), so one root code.
- **Short case card (one screen):** root code and why, "How it happened" (the root and up to 4 lines within 3
  minutes of it), side effects in one line (rollback, access denied, telemetry, timeouts), earlier codes counted;
  every line stays in the CSV. C++ signatures and template noise are cut from log lines.
- **Causes only with evidence:** research matches the root code and the lines right around it, never the rollback
  side effects; the generic "consequence" entry is gone.
- **Plain labels** for codes in the timeline and TL;DR (`setup ended (cancelled)`, `device or user profile not
  working`...); `0x80070004` in setup apply lines is "error passed on", not "too many open files"; `0xC180010A`
  and `0x800704C7` added.

## 2.22.0 - 2026-12-07

Every failed Windows upgrade (or update) is a **case** with its own human-readable report. Still **alpha**. Copy
the new `VmmWinErrorScan.ps1`, rebuild the Extractor with `vmm extractor`, copy the new `VmmFallback.ps1` + `.psd1`.

- **Cases:** codes of one attempt (less than 6 h apart) are one case, numbered 1 = newest; setup and Windows Update /
  servicing codes are separate cases. Each case has a root code (the probable cause), the codes that followed from
  it, a timeline of log lines and the probable causes ranked.
- **Research built in** (`Get-WinCaseKb`, offline): about 20 causes compiled from Microsoft Learn (Windows upgrade
  resolution procedures, upgrade error codes, log files, Windows Update fixes): broken user profile, second-boot
  migration, display driver, device driver timeout, SafeOS image apply / driver / encryption, recovery environment,
  filter drivers, pre-OOBE, named .sys drivers, disk space, compatibility blocks, pending cleanup, access denied,
  file in use, several system partitions, CBS installers, component store, .NET/WinRE, WSUS, and the consequence
  codes. Each with research notes, numbered fix steps and a link.
- **Scan report per case, for a person:** a TL;DR (when, what failed, why, 3 fix steps, the code) and then every
  finding of that case. The newest failed upgrade's report goes to the Windows clipboard (clip.exe, PS 2.0 safe;
  `-NoClipboard`). At a console a case menu opens any other case's report and copies it (`-NoInteractive` to skip).
  Files: `_case<N>.txt` per case, `.csv` (adds `Case`), `_cases.csv` (one row per case).
- **Look back 5 days by default** (scan `-Days`, `WinError.Days`, Fallback `WinErrorDays`), was 90.
- **Host and laptop:** Extractor / Fallback send `WinErrorCase=` lines and list the cases on screen; the laptop
  imports them (`check.WinErrorCases`), `vmm winerror` lists them, `vmm winerror -HostName <h> -Case <n>` shows
  the case card, `-Interactive` (and `E` on the host screen) opens cards by number.
- **Tests:** case grouping, research table, per-case reports and CSVs, OK report, case menu, laptop import and card.

## 2.21.1 - 2026-12-07

Fixes to the Windows error scan after the first real-host run (Windows 10 22H2). Still **alpha**. Copy the new
`VmmWinErrorScan.ps1`, rebuild the Extractor with `vmm extractor`, copy the new `VmmFallback.ps1`.

- **Only real errors:** `CBS.log` and `setupact.log` lines count only at the `Error`/`Fatal` level; CBS `Info` lines
  that say "Failed" (`TiAttemptedInitialization 0x80070002`, `OpenPackage 0x800F0805`) are no longer listed.
- **Probable cause:** `Get-WinRootCause` picks the first real error of the last setup attempt (MigApply / user
  context, drivers, disk space, then extend codes; rollback, cancel, telemetry and CBS/Windows Update codes are
  skipped as consequences). "Can't switch to requested user context: <SID>" = broken or orphaned profile, with the
  ProfileList / backup / `$WINDOWS.~BT` fix. Shown first on screen, at the top of the TXT, CSV columns `Role`
  (Probable cause / Consequence / Earlier attempt / Other) and `ProbableCause`, result line `WinErrorCause=`
  (imported by the laptop, shown by `vmm winerror`).
- **Phase without event 1001:** taken from the log place and text (Rollback, NewOs, SafeOS, pre-OOBEBoot, MigApply,
  CDlpTask), marked `(from the log)`.
- **More codes:** bare Win32 codes (`0x0000001F`, `0x00000005`) decoded as their `0x8007xxxx` HRESULT and
  deduplicated with it; `gle=` values decoded (CSV column `Gle`); about 45 more `0xC19001xx`/`0xC19002xx` MOSETUP
  codes, `0xC1800104`, `0x80070004`, `0x8007007F`, `0x80070032`.
- **Long log lines** keep their start and the code (the 200-character cut lost the code); up to 6 lines per log.
- **Tests:** decoding, phase from the log, gle, root cause (sanitized sample, no real host or SID), CBS Info lines,
  dedupe, TXT/CSV probable cause.

## 2.21.0 - 2026-12-07

The Windows error code of a failed upgrade, setup run or update is always captured, with its details; the bulky
setup logs are optional. Still **alpha**. Rebuild the Extractor with `vmm extractor` and copy the new
`VmmFallback.ps1` + `.psd1` to hosts that use it.

- **Always read (Extractor, Fallback, terminal check):** the code (`0xC1900101-0x4000D`, `0x800F0922`,
  `0xC1900208`...) with name (`MOSETUP_E_SETUP_PLATFORM`, `CBS_E_INSTALLERS_FAILED`), meaning, setup phase and
  operation (from the extend code: `OOBE boot`, `Migrate data`), where it was found, the time, the log line and the
  fix. Sources: Application event 1001 `WinSetupDiag02` (P4 result, P5 code, P6 extend), Windows Update System
  event 20 (with the update title), Setup event log errors, the error lines of `setuperr.log` (Panther, Rollback,
  Windows\Panther, NewOs), `setupact.log` and `CBS.log`, and SetupDiag results in the registry. Newest first, one
  per code (other places named as "also ..."), at most 10, last 90 days (`WinError.Days`). The terminal check reads
  the two event summaries over WMI (no file access).
- **Logs optional, off by default:** only lines that name a code are read, from the end of each log (256-512 KB),
  never the whole file, and nothing is copied. `WinError.SetupLogLines` (0) makes the Extractor add that many error
  lines per log (`WinErrorLog=`, `vmm winerror -Log`). Fallback: `SetupLogLines` (0), `CopySetupLogs` (`$false`),
  and `-SetupLogs` (copies setuperr/setupact/CompatData/CBS.log into `<WorkDir>\SetupLogs_<time>` and adds 20 lines
  per log). A setup folder that needs administrator rights is a `WinErrorNote=`, not a failed read.
- **One table:** `Get-WinErrorInfo` (MOSETUP setup codes, CBS servicing, Windows Update, common Win32 codes, the
  documented `0xC1900101-0x2000C/0x20017/0x30018/0x3000D/0x4000D/0x40017/0x4001E` combinations, phase and operation
  names) is the same text in the Extractor and the Fallback (`VMM-WINERROR-BEGIN/END`, a test checks it); the laptop
  loads it from the Extractor. Unknown `0x8007xxxx` codes get the Win32 text from Windows.
- **Laptop:** `WinError=` lines imported (validated, capped, decoded); host health Warn; host screen status line and
  `E` (detail); `vmm winerror` (all hosts, `-HostName`, `-Log`, `-Code 0x...` for one code); daily report column
  `WindowsError`; one WARN line per code in the day log and in `logs\errors.log`; failure tickets get a
  "Windows error" section (code, phase, where found, log line, suggested fix) and use it as likely cause and
  requested action; `Get-VmmErrorHint` knows the codes, so every error message with one is explained.
- **Fallback:** a failed OS upgrade or compatibility scan names the code behind the exit code
  (`exit code -1047526904 (0xC1900208) MOSETUP_E_COMPAT_INSTALLREQ_BLOCK: ...`), reads the codes at once, shows
  them and logs them; the snapshot shows and saves them. Companion file checks the three new settings.
- **New standalone host scan `Resources\WinError\VmmWinErrorScan.ps1`** (read-only, one file, PS 2.0 to 7): the latest
  Windows upgrade/setup/update errors of the host on screen (code, name, meaning, phase, operation, source, time,
  log line, fix) and in `C:\Temp\VmmWinError\VMMWINERR_<HOST>_<time>.txt` + `.csv` for the failure report.
  `-Days` (90), `-LogLines` (0), `-OutDir` (under `C:\Temp`), `-NoFile`, `-NoColor`; exit 0 none, 1 found, 2 usage,
  3 failed.
- **Tests:** `tests/WinError.Tests.ps1` (table same in all three scripts, the scan script's syntax, read-only rule,
  exit codes and report files, decoding, mocked event logs and sample setup
  logs, Fallback settings and exit codes, import, health, `vmm winerror`, error hint, ticket, daily report column,
  extractor card).

## 2.20.0 - 2026-11-18

Next step per server for SQL Server or Windows, from the Extractor output. Still **alpha**. Rebuild the Extractor
with `vmm extractor` (it now sends the SQL install language). Builds on 2.19.0 (tickets and
workflow manager).

- **`vmm path` / `N` on a host / status line:** current Windows (version, install language) and every SQL instance
  (version, SP, CU with dbatools, edition, x64/x86, install language), the workflow position, and the ordered path to
  Windows Server 2019 with the exact file and language per step: warn management (2008 non-R2, physical) -> SQL
  blocker (SQL not supported on a hop) -> restart (pending reboot) -> SQL service pack before the first hop
  (`SQLServer2012SP4-KB4018073-x64-FRA.exe`) -> Windows in-place hop(s) (`Win_Server_2012R2_FR_FR.iso`,
  `Win_Server_2019_FR_FR.iso`) -> latest SQL CU/GDR after the last hop.
- **Cross-reference data** (`Private/Get-VmmSqlOsMatrix.ps1`): minimum SQL service pack per Windows Server from
  Microsoft's support table (2012 SP4, 2014 SP3, 2016 SP3 on 2016/2019; 2008 / 2008 R2 not on 2016+; 2019/2022 not on
  2012 R2), in-place hops (2012 R2 and 2016 straight to 2019, 2012 via 2016, 2008 R2 via 2012 R2), last-SP KBs and
  Microsoft file names. Works offline; `SqlMatrix.Sql.<ver>` settings can override a row.
- **Language:** Windows ISO in the OS install language (no fallback); SQL service pack in the instance's install
  language (from the Extractor's new `SqlLang=` field, else the OS language); a difference is called out.
- **`vmm path-report` / `U` in Reports:** `Reports\UpgradePath\UpgradePath_<date>.txt` (ready to paste into the
  manager e-mail, with references) and `.csv` (one row per step). Nothing is sent by vmm.
- **Extractor:** new read-only `SqlLang=` line (`Setup\Language` per instance, both registry views); the laptop
  accepts only `name=LCID` pairs.
- **Tests:** `tests/UpgradePath.Tests.ps1` imports sample results for SQL 2012 SP2 on 2008 R2 (fr-FR), 2016 SP1 on
  2012 R2, 2019 on 2019, 2008 R2 on 2016, 2008 on 2008, Windows 10, a physical es-ES host with an English instance,
  32-bit 2014 Express and a pending reboot, and checks the report files; two smoke checks; Extractor SqlLang test.

## 2.19.0 - 2026-11-18

Hosts are tickets; workflow manager; guided steps for RDP-only work; known fixes when a step fails; tickets for the
IT person who can fix a failure. Still **alpha**. Backup of 2.17.1 before the change:
`release/VmMaintenance-backup-2.17.1-2026-11-17.zip` in the project share (not in the repository).

**Tickets (`T` in the main menu, [docs/TICKETS.md](docs/TICKETS.md))**
- Every host is a ticket: state (New, InProgress, Failed, Blocked, OnHold, Excluded, NotNeeded, Done), workflow,
  progress, next step, priority, assignee, notes. Board grouped by state, needs-help first; counters in the title.
- `N` new (adds the host), `E` edit, `W` workflow (DEFAULT or any), `D` delete (type the host name), `H` hold,
  `F` filter, `O` overview: per state, per workflow (done / open / total), per next step, per priority, tickets
  done today, steps done and failures today, daily target. Same `N` / `E` / `W` / `D` on the fleet screen (its `D`
  now asks for the host name); `W` on a host screen.
- Ticket view: the workflow's steps with state, allowed now (and why not), known-fix count. `A` / `X` / `U` / `J`
  add, remove, move steps **for this ticket only**, `R` resets to the workflow.
- Step dialogue (the manual guidance): lines to tick, `C` copies the command for the RDP session, `G` gate for
  any step that is not read-only (time window or OVERRIDE + reason, MANAGEMENT INFORMED, SNAPSHOT TAKEN /
  BACKUP CONFIRMED, YES; commands copy only after it), `D` done with what you saw, `F` failed, `S` skip with a reason,
  `K` known fixes, `T` ticket for IT. The ten maintenance steps keep their own engine (`R` runs, `D` confirms, `G` guide).
- Rules: client OS without orders = Excluded, nothing allowed; at/over the target OS = no Change step; a Change step
  only after every earlier step and outside business hours.

**Workflow manager (`K`)**
- Built-in **Full maintenance** (the ten steps) is the **DEFAULT**; built-in **Read-only snapshot** groups nine
  non-invasive checks (OS and uptime, disk space, pending reboot, server roles, SQL instances, stopped automatic
  services, recent errors, last updates, `C:\Temp`), all PowerShell 2.0 read-only commands.
- Create, copy, rename, delete workflows; `S` sets the default; Enter edits the steps (add from the library, create
  a new action, remove, move).
- Action library grouped by category (ReadOnly / Staging / Change) and group: create, edit, copy, delete.
- Known fixes: record, edit, delete; helped / did not help counters rank them.
- Shared library: `X` export / `I` import a sanitized JSON file (`Workflow.LibraryPath`, new setting, also in
  Settings and the setup wizard); export refused when a fleet host name would leak (`VmmLibraryLeak`).
- Stored encrypted in `workflows.vmm` (same key as the fleet store); built-ins live in code.

**When a step fails**
- Paste what happened (recorded as Failed); matching known fixes are shown best first, each as a dialogue
  (`Y` fixed it: step back to Pending, `N` next one). None helped: cause and fix from the error text, then record
  your fix for the next technician, a ticket for IT, or Blocked (ticket + step Blocked) and move on.
- Known-fix text is sanitized on entry: host names, FQDNs, IPs, ids, UNC servers, secrets replaced.

**Tickets for IT (Kay's request)**
- `New-VmmFailureTicket` / `vmm ticket-it`: advice for you plus a ready-to-send ticket text for the person who can fix
  the failure: subject with urgency, summary, what was attempted, exact error, likely cause, requested action (Azure:
  role and scope), impact, urgency, known fixes already tried, environment, reference. Saved in `Reports\Tickets`,
  copied to the clipboard, sanitized unless `-IncludeTarget`; `-FromErrorLog` uses the last logged error.
- After **any** failed action in the console the pause line offers `T` for it.

**Host runbook (RDP only)**
- `B` on a ticket / `vmm runbook`: `VmmRunbook_<HOST>_<time>.ps1` + `.cmd` launcher (ExecutionPolicy Bypass for that
  run), on the clipboard as files. Guides the workflow on the host (PS 2.0+): instructions, commands, `R` runs
  read-only commands marked for it, gate before other steps, known fixes on a failure, new fixes recorded.
  Writes one `VMMW_<HOST>_<time>.txt` (and clipboard); `I` on the ticket / `vmm runbook-import` records it. The ten
  maintenance steps are never set from it; a Change step reported done without its gate becomes Pending.

**Other**
- CLI: `tickets`, `ticket`, `workflows`, `runbook`, `runbook-import`, `library-export`, `library-import`, `ticket-it`.
- Public: `Get-VmmTicket`, `Set-VmmTicket`, `Get-VmmWorkflow`, `Export-/Import-VmmWorkflowLibrary`,
  `Export-VmmWorkflowRunbook`, `Import-VmmRunbookResult`, `New-VmmFailureTicket`.
- Help screen, README, USAGE, WORKFLOW, ARCHITECTURE, SECURITY, TROUBLESHOOTING, MANAGER-GUIDE, RELEASE, llms.txt,
  PROJECT.json updated; new docs/TICKETS.md with text captures of the new screens.
- Smoke test section 12 (14 checks): catalog, read-only commands, ticket states and rules, gates, counters,
  sanitizing, known-fix ranking, library round trip, runbook build (PS 2.0 scan) and import, ticket for IT.
- Version line bumped in the Extractor and the Fallback templates (no other change to them).

## 2.18.1 - 2026-11-18

The Extractor is host-agnostic. Still **alpha**. Rebuild the Extractor with `vmm extractor`.

- **Fixed: results from hosts not in the fleet were rejected.** The generic `VmmExtractor.ps1` carries no host name
  and ran on any host, but the laptop import stopped with "Host '<name>' is not in the fleet", so only hosts added
  beforehand (`vmm import`) were ever extracted. Now the import finds the host by name, by its full DNS name or by
  FQDN, and adds a host it does not know yet to the fleet (source `extractor`, FQDN and IP filled in). New setting
  `Collect.AutoAddHosts` (default `$true`; `$false` = the old behaviour, error `VmmHostUnknown`).
- **Long host names.** Windows cuts `COMPUTERNAME` at 15 characters. The Extractor now also sends the full DNS host
  name and the FQDN, and the fleet row carries the full name. A result from an older Extractor that matches several
  longer fleet names is refused (`VmmHostAmbiguous`) instead of landing on the wrong host.
- **Tests:** `tests/EndToEnd.Tests.ps1` runs the built generic Extractor under host names that are not in the fleet
  (a 15-character cut name among them), imports the results and checks the new fleet rows, FQDN, IP, policy and the
  inventory columns; unit tests for the matching and for `Collect.AutoAddHosts = $false`.

## 2.18.0 - 2026-11-18

Extractor: Windows Server 2008 R2 to 2029 and later, Windows 7 to 11, and the end-to-end test from Extractor to the
fleet table. Still **alpha**. Rebuild the Extractor with `vmm extractor`.

- **Fixed: the Extractor result was rejected by the laptop.** In a PowerShell list, `'a=' + $x, 'b=' + $y` is ONE
  string (the comma binds tighter than `+`), so the result carried the whole snapshot on the first line and the
  laptop answered "Result has no valid host name". Every field is now its own element (Extractor and RDP collector).
  Found by the new end-to-end test (`tests/EndToEnd.Tests.ps1`): it builds the Extractor, runs the built file as on a
  host for 13 Windows versions (Server 2008, 2008 R2, 2012 R2, 2016, 2019, 2022, 2025, 2029, a Semi-Annual build,
  Windows 7, 8.1, 10, 11), imports the result files and checks the fleet table, the 24 inventory columns and the policy.
- **Server 2008 (not R2) caption.** `Microsoft(R) Windows Server(R) 2008` carries (R) signs, so `*Server 2008*` never
  matched and the management warning was lost. Captions are cleaned on the host and on the laptop.
- **No version cap.** "Newer than the target, never downgraded" is decided from the year in the name (2022, 2025,
  2029...) or the build number (Semi-Annual "Windows Server Datacenter"), not from a fixed list. Client OS is detected
  by `ProductType` as well as by name.
- **TLS 1.0/1.1 column** now reads `Enabled` and `DisabledByDefault`, and knows TLS 1.1 is off by default on Windows 7 /
  Server 2008 R2. One function for the Extractor, the RDP collector and the terminal check.
- **32-bit PowerShell on 64-bit Windows** starts the 64-bit one (otherwise 64-bit SQL instances and agents are invisible).
- **FIPS policy hosts:** SHA-256, HMAC and AES use the FIPS-validated classes first (the managed ones throw there).

## 2.17.1 - 2026-11-17

Review of the two host-side programs (Extractor and Fallback): every finding fixed. Still **alpha**.

**Extractor (`Resources/VmmHostAgent.ps1`, rebuild it with `vmm extractor`)**
- **Runs on Windows PowerShell 2.0 again.** The result encryption used `-shr`, a PowerShell 3.0 operator, so every
  Extractor (snapshot ones too) stopped with a parse error on Server 2008 R2's default PowerShell 2.0. Integer maths
  now; the PS 2.0 test scans (Extractor and Fallback) flag `-shl`/`-shr`, and a test checks the length bytes.
- **Steps mode enforces the plan.** Change and staging steps are refused when the plan was built for another host
  (short name, FQDN or 15-character NetBIOS name) or is older than `ValidHours`; before only a warning was shown and the
  confirmation asked for the current host's name. You now type the plan's host name.
- **Disk expansion is never overridden in business hours**, and the time window is read again after the
  confirmation prompts (a prompt left open past 08:00 runs nothing).
- Platform: KVM, QEMU, Xen, Nutanix AHV, VirtualBox, oVirt, EC2 and GCE are `OtherVirtual`, no longer `Physical`
  (which raised a false "warn management"). Same list as the Fallback.
- `-Finish` and the steps log only touch a `-WorkDir` under `C:\Temp`.
- A fatal error waits for Enter in an interactive window (right-click > Run with PowerShell closed it at once).

**Fallback (`Resources/Fallback/VmmFallback.ps1` + `.psd1`)**
- **Windows Update / WSUS option removed** (local media only, Kay's rule). It could also install SQL Server updates
  past the SQL backup check.
- **Every change step** (WindowsPatch, SqlPatch, SqlUpgrade, OsUpgrade, Disk) asks for the rollback point
  (`SNAPSHOT TAKEN` on Azure, `BACKUP CONFIRMED` elsewhere) and, when management warnings apply,
  `MANAGEMENT INFORMED`. Before only OsUpgrade asked.
- The time window is read again after `YES` (exit 3 when it closed while waiting).
- Staging onto a client OS without `-Order` is refused (exit 5).
- The unencrypted result file no longer names databases (`SqlStaleBackup=<instance>|db<n>|<age>`); Finish points to
  `[A]` to remove results and log once copied.
- The SQL product key is typed without echo.
- Version string 2.17.1 (it still said 2.16.0). Non-zero exits wait for Enter when started by right-click.

## 2.17.0 - 2026-11-16

Four Azure snapshot points replace the per-step checkpoints (Kay's rule, design agreed in the project thread).
Still **alpha**.

- **New workflow, ten steps:** Precheck > **SnapStart** > Stage > **SnapPreSql** > ExpandDisk > Upgrade >
  **SnapPostSql** > Verify > **ManualCheck** > **SnapFinal**. Each snapshot point is a snapshot of every disk of the
  Azure VM, named `<VM>_snap-<Point>_..._snap` and tagged `SnapPoint` and `RetentionDays`, so prune keeps working.
- **SnapStart** (point 1) is taken by default unless every disk already has a snapshot from the last
  `Workflow.StartSnapshotMaxAgeMinutes` (60). Snapshots made by hand in the Azure portal count; a partial set does not.
  You may decline it (`-Decline`, console `n`): recorded as Skipped. Allowed in business hours while
  `Policy.SnapStartInBusinessHours` is on (default): it does not touch the guest and causes no downtime.
- **SnapPreSql** (point 2, was PreSnapshot) comes before the first SQL-invasive step. ExpandDisk counts as
  SQL-invasive (the VM is deallocated, SQL stops); Upgrade covers the OS in-place upgrade and SQL SP/CU. Recorded as
  NotNeeded when a full set from the last 60 minutes exists, because only Stage can have run since.
- **SnapPostSql** (point 3) after the last SQL-invasive step and **SnapFinal** (point 4) as the true last step are
  always taken.
- **ManualCheck**: your own check after Verify. `-Confirmed` (console `Y`) records it; `-Bypass -BypassReason '..'`
  (console `BYPASS`, 10+ characters) records it as Skipped with the reason.
- **Gone:** `Workflow.SnapshotAfter` and the automatic `cp-<Step>` checkpoint after each changing step.
  `Workflow.CheckpointRetentionDays` is still read when the new `Workflow.SnapshotRetentionDays` is not set.
- **Other platforms:** SnapPreSql asks you to confirm a backup (as PreSnapshot did); the other three points record
  NotNeeded with a reminder to snapshot in the platform console.
- **Launched upgrades can be finished.** An Upgrade started with `Upgrade.Mode = RunCommand` stayed `Launched` and
  blocked every later step. `vmm step -Step Upgrade -Confirmed` now records it as done (no relaunch), and the order
  error says so.
- **Stores from before 2.17.0** are read as before: PreSnapshot becomes SnapPreSql, and a SnapStart or SnapPostSql
  the host already passed is marked Skipped with a note. ManualCheck and SnapFinal stay to do.
- The Extractor (host .ps1) shows SnapPreSql instead of PreSnapshot; the other points are done from the laptop.
- Tests: smoke section 11 (10 checks) and `tests\SnapshotPoints.Tests.ps1` (12 Pester tests).

## 2.16.0 - 2026-11-16

New: the **last fallback**, a standalone script for a host that neither vmm nor the Extractor can serve. Still **alpha**.

- **`Resources\Fallback\VmmFallback.ps1`** needs no vmm, no laptop key and no network (Windows PowerShell 2.0 to 5.1,
  PowerShell 7). It reads OS, build, edition, disks, pending reboot, patches, Windows Update, roles, domain controller,
  cluster, IIS, Exchange, SQL instances (64 and 32-bit, level, CU, Always On, database backups over a local
  shared-memory login), software, agents, legacy TLS, licence, .NET and recent event log errors. Each read stands
  alone (`Problem=` lines).
- **Guide with nine steps:** Snapshot, Precheck, WindowsPatch, SqlPatch, SqlUpgrade, OsUpgrade, Disk, Postcheck,
  Finish. Each one shows its advice, then offers **R** run (automated: after hours, administrator, typed YES),
  **G** guidance only (the manual instructions and the exact commands for this host, nothing changes) or **T** stage
  media into `C:\Temp`. `-Step <Id> -Action Guide|Run|Stage` opens one step directly.
- **Companion file `VmmFallback.psd1`:** settings, the OS upgrade path (2008 > 2012 > 2016 > 2019, 2008 R2 > 2012 R2
  > 2019), the SQL support matrix for Windows Server 2019 and the in-place SQL upgrade paths (from Microsoft Learn,
  checked 2026-11-16), agent wildcards, the steps and all advice text. Read as data only; `-Check` validates it and
  every problem names its key (exit 2).
- **Same rules as vmm:** target Windows Server 2019, client OS untouched without `-Order` (and never OS-upgraded),
  warnings for 2008 non-R2, physical, DC, cluster, Exchange; Lisbon business hours = reads, guidance and staging
  only; media from a local folder only; SQL changes need a fresh full backup and refuse clusters / Always On;
  Azure OS upgrade asks for `SNAPSHOT TAKEN`; the script never reboots; the SQL product key is typed and never kept.
- **Every exit is coded:** 0 done, 1 error, 2 usage/companion, 3 time window, 5 refused, 6 another copy, 7 partial
  snapshot, 8 cancelled, 9 reboot needed, 10 needs administrator. One `exit` statement; Ctrl+C is logged.
- **Result file** `VMMF_<HOST>_<kind>_<time>.txt` (`Format=VMMF1`, Key=Value, Extractor-compatible keys plus SQL,
  disk, patch, feature, software and policy lines) and a sanitized log in `C:\Temp\VmmFallback`. Not encrypted;
  a vmm import is not built yet.
- Docs: `docs\FALLBACK.md`. Tests: `tests\Fallback.Tests.ps1` (Pester) and smoke section 10.

## 2.15.2 - 2026-11-16

The Extractor file in the repository checked and labelled as what it is: the template. Still **alpha**.

- **The repository file is the template, not the host copy.** `Resources\VmmHostAgent.ps1` holds no laptop key, so it
  cannot save a result (it says so and exits 1 with `-Extract`). `vmm extractor` builds the file to take to a host. The
  file header and TROUBLESHOOTING now say so. Nothing environment-specific is committed: the key is per laptop and
  its private half never leaves that laptop, so a committed ready-to-run build would be wrong.
- **Tests that keep the template and the generator honest** (they run in CI on Windows PowerShell 5.1 and 7):
  the template carries an empty plan card and no key, address, share, e-mail or id; the build equals the template
  minus the steps code plus the plan card, line by line; a static scan shows nothing in the snapshot code that
  Windows PowerShell 2.0 lacks (the only newer cmdlet, `Get-CimInstance`, is used only when `Get-WmiObject` is
  missing).
- Not tested: a real run on PowerShell 2.0 (Server 2008 R2) or on any real host.

## 2.15.1 - 2026-11-16

The Extractor (the .ps1 that is copied to a host and run there) reviewed end to end. Still **alpha**.

- **Runs on PowerShell 7 too.** All nine WMI reads used `Get-WmiObject`, which PowerShell 7 does not have: every
  field of the snapshot would have been empty with a Problem line each. The reads use `Get-WmiObject` where it
  exists (PowerShell 2.0 to 5.1) and `Get-CimInstance` where it does not. The last boot time handles both
  formats. The inventory probe the laptop pastes into the RDP collector got the same reader, inside itself.
- **SQL instances whose name starts with "PS" are read.** The filter `Name -notlike 'PS*'` was meant to drop
  PowerShell's own properties; an instance such as PSQL01 was skipped without any message. Only those
  properties are left out now, by exact name.
- **The last result file survives a failed write.** The older result files were deleted before the new one was
  written; a full disk or no access lost the previous snapshot. The new file is written first now.
- **`-Extract` has an exit code for failed reads:** 0 = saved and every read worked, 1 = not saved, 2 = saved but
  some reads failed (they are `Problem=` lines in the result). Before, 2 and 0 were both 0.
- **32-bit SQL instances are read.** Only the 64-bit registry view was read, so a 32-bit instance (registered under
  Wow6432Node) was missing from the snapshot. The Extractor, the RDP collector and the laptop fleet check read both
  views; a 32-bit instance is tagged `(32-bit)` after its edition, a name in both views is listed once.
- Tests: new `tests\Extractor.Tests.ps1` (13 Pester tests: both WMI branches, the probe on both, no bare
  `Get-WmiObject` left, the SQL names, both SQL registry views, the result file order and failure, the exit code).

## 2.15.0 - 2026-11-16

Exits, error handling and logging checked end to end, every test suite run again. Still **alpha**.

- **Stage copies from the terminal again.** Since 2.7.0 the copy to the host went through the temporary drive
  that maps its admin share with a .NET call that does not know PowerShell drives, so it failed on every host.
  Paths are resolved first now, and a test copies through a drive the way Stage maps it.
- **Disk expansion never leaves a VM down.** An unexpected error or Ctrl+C after the VMs were switched off left
  them deallocated. A recovery now waits for the Azure operations already sent, starts every VM that was running,
  switches off again the ones that were off, writes the results CSV and names any VM to fix in the Azure portal.
- **Exit codes tell the truth.** A failed or blocked step, and `vmm next` with failed hosts, ended with exit
  code 0. They are recorded first, then end with `VmmStepFailed`, `VmmStepBlocked` or `VmmNextStepFailed`
  (exit code 1); VPN down, the lock and security errors keep their own codes (4, 6, 5). Batch commands finish
  every item, then fail naming the ones that did not work: media mount and dismount (`VmmMediaIncomplete`),
  prune (`VmmPruneIncomplete`), disk from snapshot (`VmmRestoreDiskIncomplete`), SQL update fetch
  (`VmmFetchIncomplete`), the extractor inbox (`VmmInboxFailed`, or exit code 5 when a file failed its integrity
  check), handoff verify (`VmmHandoffNotVerified`), disk expansion (`VmmExpandIncomplete`), snapshots
  (`VmmSnapshotIncomplete`: PreSnapshot is no longer recorded as Success when a disk was missed), and
  `vmm connect` when the VPN did not come up (`VmmVpnDown`, exit code 4).
- **The entry scripts (`Scripts\*.ps1`) use the same exit codes as vmm** (one table, `Get-VmmExitCode`), log
  `done`, `FAILED, exit code N` or `INTERRUPTED` with the duration, and clear the session credentials.
- **Ctrl+C is logged.** The CLI, the console actions, the entry scripts and the workflow steps write
  `INTERRUPTED (Ctrl+C)` with the duration. A change step stopped that way is recorded as `Failed` ("check the
  host before running it again"), so the store never shows the state from before as the truth.
- **Credentials leave memory after every command,** not only when the console closes: after each vmm command,
  entry script and console session, after Ctrl+C, and when the module is unloaded.
- Stage: a file of the right size but with the wrong SHA256 on the host is copied again (before, Stage failed on
  every run); a copy that fails the SHA256 check is deleted; a broken or interrupted copy leaves no `.part` file.
- Only a real lock conflict says "vmm is already running"; any other problem with the lock file is
  `VmmInstanceLockFile` with the path.
- Text sent to the AI assistant or a GitHub issue now also masks GUIDs (tenant and subscription ids), Azure
  resource ids, the values of the settings that name your environment, domains, resource groups and VM names,
  and fails closed (`VmmAiUnsafe`, nothing sent) when the fleet store cannot be read.
- Log: a line logged while another was being written (config load, key creation) was dropped; it is written after
  it now. A log file that cannot be written is shown once as a warning, stays in the on-screen log, and
  `vmm maint -Action Diagnose` reports it.
- Backup, restore, clean temp, settings, blocker reports, the daily report and `vmm import -RemoveSource` could
  report success after a failed write or delete; they fail with the reason now (`VmmCleanIncomplete`,
  `VmmSourceNotRemoved`, ...).
- Extractor: `-Finish` said "Host clean" with files left; `-Finish` and `-Extract` exit 1 when they did not
  finish and name what is left.
- Leak scan: `-History` passed when git failed, when run outside a clone, or on a shallow clone; it fails now.
  A git warning on stderr can no longer stop it in Windows PowerShell with `$ErrorActionPreference = 'Stop'`.
- No silent `catch { }` left where an exit, the recovery or a log write can fail: the power-state recovery logs a
  wait or a power-state read that failed, a step whose `Failed` record cannot be saved says so in the day log,
  an `errors.log` write that fails is logged, the "stopped half way" line of a disk expansion no longer depends on
  the results CSV being writable, credentials that cannot be cleared give a warning, an unreadable exit-code table
  gives exit code 1, and the entry scripts print the error masked, like vmm.
- Small fixes: a relative result file path is read from the PowerShell folder, the SQL password copy is disposed
  after use, a staging setting that cannot be saved is shown, `vmm disconnect` checks the VPN client's exit code,
  a console that cannot load its config says so.
- Tests: new `tests\Exits.Tests.ps1` (29 Pester tests: exit codes from new PowerShell processes, Ctrl+C
  simulated in a separate runspace on a step, a copy and a disk expansion, failed and blocked steps, `vmm next`,
  Stage through a drive with the SHA256 re-copy, the power-state recovery, prune and inbox failures, AI masking,
  lock and log failures) and smoke test section 9 (10 checks). 28 of the 29 new tests fail on 2.14.0.
- Docs: README, TROUBLESHOOTING (exit codes and the error each command ends with), AI, WORKFLOW, SECURITY,
  MANAGER-GUIDE, RELEASE.

## 2.14.0 - 2026-11-15

Release preparation. Still **alpha**: the label is dropped only on Kay's go (see docs/RELEASE.md).

- Marked as alpha: `Prerelease = 'alpha'` in the manifest, "(alpha)" in the README header, `stage` in PROJECT.json.
- Leak scan (`Tools\Test-Sanitized.ps1`) now also finds e-mail addresses, tokens (GitHub, OpenAI, AWS, Slack,
  Google, Hugging Face, Groq, JWT), private keys, storage keys and SAS signatures, passwords in connection strings
  and Azure resource IDs, and checks the media share, VPN profile and VPN probe host from your config. Known test
  fixtures are allow-listed. New `-History` switch scans every line ever added on every branch and every commit
  message; works on Windows and other platforms.
- CI checks out the full history and runs the leak scan with `-History` on every pull request and push to main.
- Full scan of the repository and its history for this release: no host names, IPs, tenant/subscription IDs,
  e-mail addresses, tokens or passwords found.
- New docs: `docs/MANAGER-GUIDE.md` (what the tool does and the rules it enforces, for management),
  `docs/TROUBLESHOOTING.md` (exit codes, common errors, encrypted file recovery, where to look),
  `docs/RELEASE.md` (readiness checklist, known limitations, first run on real hosts, release steps).
- `LICENSE`: proprietary, internal use, all rights reserved (to confirm).
- `.gitignore`: also `.rdp`, `.rdg`, certificates, `.env`, CI test results.
- Fix: Azure sign-in errors pointed at `vmm azure pick`, which does not exist; they now say `vmm azure -Save`.
- SECURITY.md: Pester is no longer listed as untested (it runs in CI).

## 2.13.0 - 2026-11-15

- Hands-on staging over remote desktop, with checks. When the Stage step cannot copy to a host from the terminal
  (admin share closed, access denied, broken copy), it offers to go on by hand (`Handoff.Offer = Ask | Always |
  Never`). Not offered when RDP cannot help: files missing on the share, share or VPN down, credential prompt
  cancelled, or nobody at the keyboard. Also on its own: `T` on a host or on the Stage guide, `vmm handoff -HostName x`.
- The handoff asks which client to use: **RDP** (mstsc with a one-off `.rdp` file: clipboard on, only the needed
  drive shared), **RDM** (Devolutions Remote Desktop Manager quick connect, `/Template:RDP /Host:<host>`,
  `Handoff.RdmTemplate`, optional `Handoff.RdmDataSource`), **RDCMan** (a one-off `.rdg`) or none. Clients are
  found in App Paths, Program Files and PATH, or set with `Handoff.RdmPath` / `Handoff.RdcManPath`; a missing one
  is listed with the reason. No user name or password is passed to any client or saved.
- It puts a short script on the clipboard for the host (PowerShell 2.0+). The script writes only in
  `Staging.TargetFolder` (`C:\Temp`): creates it, copies each missing file from the share, else from this laptop
  over `\\tsclient` (optional outbox, `Handoff.Outbox`), reads size and SHA256 on the host and puts a one-line
  `VMMSTAGE1` report on the clipboard. It lists every file with size and SHA256 for copying by hand.
- Back in vmm, `V` verifies: the `VMMSTAGE1` report (clipboard or `P`), else WinRM (hash read on the host), the admin
  share, then WMI (size only). Stage becomes `Success` only when every file is right, with a note saying it was done
  by hand and how it was verified; otherwise it says which file is missing or wrong and nothing is recorded. A known
  SHA256 must be read on the host unless `Handoff.AcceptSizeOnly = $true`. `vmm handoff -VerifyOnly` or `-Report`
  checks later without a session.
- Same rules as Stage: client OS refused without an order, and in business hours only into `C:\Temp`. Every step,
  answer and per-file result goes to the day log.
- `vmm rdp -HostName x` opens RDP / RDM / RDCMan for a host (`L` on the host and guide screens now asks which);
  `vmm rdp -List` shows which clients this laptop has. Client OS hosts are refused without an order.
- The `.rdp` / `.rdg` files and the host script are removed when the handoff ends; `vmm maint -Action CleanTemp`
  also empties leftover handoff files and vmm's own outbox after a day.
- Settings screen and `config.example.psd1`: new `Handoff` section. README, USAGE, WORKFLOW and SECURITY updated.
- Tests: smoke section 8 (`.rdp` / `.rdg` text, client detection, `VMMSTAGE1` parsing and comparison, the host
  script run end to end on a temp folder) and Pester `RDP / RDM handoff`.

## 2.12.0 - 2026-11-14

- One vmm at a time. The console and every command that can change something take a lock on the data folder
  (`vmm.lock`, an exclusive open file; the system drops it when the process ends, so a crash leaves nothing
  stale). A second vmm stops with `VmmInstanceLocked` (exit code 6) and names the process, start time and
  command that hold it. Read-only commands still run beside a busy vmm: `log`, `status`, `plan`, `time`,
  `progress`, `vpn`, `guide`, `agents`, `media`, `github`, `policy`, `inventory`, `config`, `stage`. Saving
  the fleet store takes the same lock, so module functions called by hand are covered too.
- The CLI logs every command to the encrypted day log: the command line (option names only), the tables and
  objects it printed (level `Output`, masked), the result with its duration, or `FAILED` with the message
  and error id, and the exit code. Before, `vmm status`, `vmm plan`, `vmm agents` and other table commands
  left nothing in the log, and a failed command only reached `errors.log`.
- `Out-VmmHost` replaces `Out-Host` everywhere: what a screen or command shows as a table is also in the log.
- The one-task scripts in `Scripts\` log their name and their error to the day log.
- Trace lines for work that was silent: media inventory scan, staging hash check, Lansweeper query, Resource
  Graph query.
- A one-line footer after CLI commands that take a second or more: duration and where the log is.
- Theme: deeper iceberg blue. The background is a blue-black (4,16,27) instead of black, text and hints are
  ice-tinted, the top bar and selected row are a stronger deep iceberg (24,92,138), the key bar is deep blue,
  section titles and the log pane rule are iceberg. Green, orange and red are unchanged and still only mark
  statuses. The console's black is redefined while the UI runs and put back on exit; `UI.DeepBackground =
  $false` keeps a black background.

## 2.11.0 - 2026-11-14

- Theme: black, deep iceberg blue, and green / orange / red for statuses only. All colours are defined in one
  place (`Get-VmmTheme`); no screen sets a colour by hand. List rows show a one-cell status block and neutral
  text instead of a fully coloured row; the selected row and the top bar are deep iceberg blue; titles are
  iceberg; hints, headers and the key bar are grey. Info lines are plain text, warnings are orange.
- 24-bit colour when the console takes it (Windows Terminal, Windows 10+ console), else the 16 console
  colours; `UI.TrueColor` = `Auto` | `$true` | `$false`. `--no-color` still prints plain text.
- The Extractor uses the same palette in the 16 console colours (old servers).
- Main menu grouped in four sections (daily work, hosts in and out, access, this program); the cursor steps
  over section titles. Keys are unchanged.
- Security: a result from a host can no longer mark a change step (Stage, PreSnapshot, ExpandDisk, Upgrade) as
  done or record an override unless `Extractor.AllowSteps` is on. The result is encrypted to a public key that
  is inside every extractor file, so it is confidential but not proof of who wrote it. Such events are kept
  as `Ignored` history notes.
- The fleet check loads the store again after the parallel run, so a result imported meanwhile (or another
  vmm window) is not overwritten.
- Test: one version in the manifest, the Extractor, the README, PROJECT.json and the changelog.

## 2.10.0 - 2026-11-14

- Terminal first. `vmm snapshot` (menu `3`, `S` on a host) reads hosts from the laptop and tries, per host,
  DCOM (TCP 135), then WinRM (5985), then WinRM-SSL (5986); the route that answered is stored and shown.
  Before, a closed TCP 135 ended the check even when WinRM was open.
- Hands-on only where every route fails: the reason per route is listed, the Extractor is built and the steps
  are printed. `vmm access` tests the routes only. The guide (`G`) and `X` say when a host needs no hands-on.
- A failed terminal read no longer erases facts that an Extractor result brought in.
- Extractor is snapshot-only by default. The steps code sits between `VMM-STEPS-BEGIN` and `VMM-STEPS-END`
  and is cut out when the file is built, so a snapshot Extractor cannot change a host. It writes one file
  (the encrypted result on the desktop): no work folder, no log, no `icacls`. Its card carries no host name,
  share path or upgrade command. Steps return for the per-host Extractor with `Extractor.AllowSteps = true`.
- Extractor reads stand alone: a WMI class or key that fails becomes a `Problem=` line, the rest is still
  sent; the laptop shows it as a snapshot gap. Before, one failing read could stop the whole extraction.
- Snapshot no longer hashes staged multi-GB images (name check only). Pending reboot now also reads
  `PendingFileRenameOperations`, like the laptop check. `-NoClipboard` leaves the host clipboard alone.
- `Fleet.WindowsLicence = $false` skips the licence read (it wakes the Software Protection service).
- New settings: `Fleet.Routes`, `Fleet.AccessMaxAgeHours`, `Fleet.WindowsLicence`, `Extractor.AllowSteps`.

## 2.9.0 - 2026-11-14

- Agent health, not only "installed": for Qualys, CrowdStrike, Zabbix, Ivanti and the Lansweeper agent the
  Extractor, the RDP collector and the fleet check now report OK / WARN / FAIL with the version and the reason.
  FAIL: not installed, service not running, required kernel driver not running (CrowdStrike `CSAgent`).
  WARN: start type not Automatic, port not listening (Zabbix 10050; from the laptop: not reachable), agent log
  not written for `Agents.LogMaxAgeHours` (48; Qualys), version below `Agents.MinVersion.<Agent>`.
- Version from Programs and Features, else from the service executable.
- One set of rules (`Get-AgentVerdict` in the Extractor) used on the host and from the laptop. What is checked
  per agent is in `Resources\InventoryFields.psd1` (`Agent = @{ Products; Drivers; Ports; Log }`).
- Shown in the inventory columns (`OK - Running, v7.16...`), `vmm agents [-Problems]`, `A` on a host, the fleet
  check table; a FAIL agent makes the host health Warn (`Agents.AffectHealth`).

## 2.8.0 - 2026-11-14

- SQL Server updates fetched for you: `vmm fetch` (or `F` on the staging screen) works out, per SQL instance, the
  service pack and/or CU it needs (SP first when the target CU belongs to a newer SP) from the last check and the
  dbatools build reference; `-Preview` shows the plan only. `SqlUpdates.MaxBehind` (e.g. `1CU`) relaxes "latest".
- Downloaded once: each KB goes into a cache on the share (`<share>\_Downloads\SQL\<KB>`, setting
  `Downloads.CacheFolder`), is kept only with a valid Microsoft signature, gets a `.sha256`, and is then copied
  into every host folder that needs it. Next time it is copied over the network, not downloaded. A host folder
  that already has a file with that KB number is left alone. Folders starting with `_` are not host folders.
- Language: service packs before SQL 2017 come per language; the check now reads each instance's install
  language (falls back to the OS language). CUs are one file for all languages.
- Nothing is installed by vmm. The Windows Server ISO stays a manual download (licensed media has no API).
  Needs dbatools once: `Install-Module dbatools -Scope CurrentUser`.

## 2.7.0 - 2026-11-14

- Live log on every screen: the bottom rows of each menu show the newest log lines as they happen
  (`Log.PaneLines`, default 6). `F2` shows/hides it on any screen (remembered as `Log.Live`, `--no-log` for one
  run), `F3` opens the full log, `L` in the main menu too.
- Long operations say what they are doing: the fleet check logs each host's step (DNS, ping, ports, WMI, SQL,
  licence query, services, software), each finished host with its time, and every `Log.HeartbeatSeconds` (5)
  how many are done and which hosts have been running longest. Staging copies show MB, speed and time left;
  Azure jobs (snapshots, resize) say what they are still waiting on.
- Everything goes to a day log `logs\vmm_<date>.log` (every line, the result of each action with its duration,
  the tables an action printed, CLI commands), masked for secrets and encrypted per line with the store key.
  `vmm log` reads it (`-Follow` live in a second window, `-Level`, `-Find`, `-Date`, `-List`, `-Export` plaintext
  copy). Kept `Log.KeepDays` (30) days.
- Maintenance tools (`M`, `vmm maint`): diagnose (versions, settings, data key, store, backups, logs, leftovers,
  gh/Az, disk, console size), check the fleet store, back up / list / restore it, clean logs and temp files,
  log options, reset the UI. One encrypted store backup is made per day at start (`Maintenance.AutoBackup`,
  14 kept).

## 2.6.0 - 2026-11-14

- New machines from external data: CSV with hostname or FQDN, domain, IP (`,` `;` or tab, header optional, any
  column order with a header). Preview, add new hosts, fill empty values of existing ones (`-Update` replaces).
- Menu `0`: drag the file or Enter for a file dialog, preview, confirm, optionally delete the plaintext file.
- Fleet check connects by the imported FQDN and falls back to the imported IP when the name does not resolve;
  staging and `L` (mstsc) use the FQDN too. Domain and IP feed the inventory.

## 2.5.0 - 2026-11-14

- Two programs, named as used: the **Manager** (`vmm`) and the **Extractor** (the .ps1 run on a host in RDP/RDM).
- Extractor extracts as soon as it starts (no menu choice) and saves `VMM_<HOST>_<time>.vmm` (encrypted) on the
  host's desktop, plus the clipboard; refreshed after each step; Finish removes the result files too.
  Runs with right-click > Run with PowerShell; extraction needs no administrator rights.
- One Extractor for every host: `vmm extractor` / `E` > `B` (`VmmExtractor.ps1`, carries the laptop key, no plan).
  Per-host Extractor with its plan: `X` on the host (`VmmExtractor_<HOST>_<time>.ps1`).
- Manager imports result files from Desktop and Downloads (`Collect.InboxFolders`) at start, with `E`, with `P`
  on the host, or `vmm inbox`; imported files are deleted; Precheck or Verify chosen by itself.
  `vmm collect -Path <file>` for one file. The RDP collector also saves a result file on the desktop.
- Fix: an imported Extractor result with only an Export event now records Precheck/Verify.

## 2.4.0 - 2026-11-14

- Server inventory: the team's 24 columns per host (`Resources\InventoryFields.psd1`: order, headers, help text,
  agent service names). Automatic columns (domain, IP, licence, Qualys/CrowdStrike/Zabbix/Ivanti/Lansweeper agents,
  legacy TLS, domain controller, SQL) are read by the fleet check, the host agent and the RDP collector; workflow
  columns are derived; the rest is typed with a help window per column or set once as a fleet default.
- `I` on a host (Enter = help + edit, `F` fill missing, `T` help-text issue, `E` export), `N` in the main menu,
  `vmm inventory`, `vmm inventory-set`, `vmm helptext`; CSV export with the exact headers, also with every daily report.
- Setup wizard page Inventory (default technician, company, perimeter, phase, CSV separator).
- GitHub issue template "Help text change".

## 2.3.0 - 2026-11-14

- Media repository layout for `Staging.SourceShare`: Windows Server images at the root
  (`Win_Server_<version>_<LANG>.iso`, `_` or `-`, any case), one folder per host with files only that host needs
  (SQL Server updates). Each host gets the `Staging.OsMediaVersion` image in its install language plus its folder;
  no language fallback. Optional `<file>.sha256` sidecars are verified. `Staging.HostFolders` maps different folder
  names. `Staging.Layout = 'Packages'` keeps the old fixed list.
- Host install language collected by Check, the RDP collector and the host agent (`Lang`).
- `vmm media` / `4` > `M`: images by version and language, host folders vs fleet, what is still missing.
- Staging gate rows show which hosts need each file; SQL Server updates warn when the host has no instance of that version.
- RDP guide: Stage lists the host's own files; Upgrade shows how to mount the staged image.
- Installer: `VM Maintenance` shortcuts on the desktop and in the Start menu (installed copy; refreshed by updates
  unless declined at install); removed by the uninstaller.
- Fix: the host agent ignored the staged-file list in its plan (`Package=` lines were never read).

## 2.2.1 - 2026-11-14

- Setup wizard: time zone accepts cities, countries and IANA ids (Lisbon, London, Portugal, Europe/Lisbon),
  case-insensitive, with a numbered pick list when ambiguous; every question says what it accepts on a wrong
  answer, `?` shows help, choices ignore case, times like 8:00 are accepted, and after 3 wrong answers the
  current value is kept instead of looping. Set-VmmSetting and the time window accept the same names.

## 2.2.0 - 2026-11-14

- GitHub integration through the GitHub CLI (no token stored): `vmm github`, `vmm update` (checks + smoke test
  before install, rollback of the clone on failure), `vmm clone`, `vmm issue` (sanitized), `vmm pr` (leak scan first).
- Console: `U` GitHub / updates menu; update notice at start (`GitHub.CheckOnStart`).
- Installer: GitHub page in the setup wizard (sign-in offer, clone folder defaults to the install source), `-Update` mode.
- GitHub Actions: leak scan, smoke test, Pester on Windows PowerShell 5.1 and PowerShell 7; script analyzer report.

## 2.1.0 - 2026-11-14

- Host agent (`VmmHostAgent.ps1`): second program run inside RDP/RDM; status, steps with reasons,
  local runs with the same time rules, sanitized log in `C:\Temp\VmmAgent`, encrypted `VMM2` export,
  Finish removes all traces. Laptop: `vmm agent`, `X` on a host, `vmm collect` reads `VMM2`.
- VPN: Cisco Secure Client (vpncli), Windows VPN, generic probe; host work stops when the VPN is down.
- Optional AI assistant: Foundry Local / Ollama (loopback only) or Azure OpenAI with Entra ID; sanitized,
  confirm-before-send, advisory only. Future MCP design in docs/AI.md.
- Setup wizard (`vmm setup`, first run, installer): warnings, validated options per page.
- Global flags (`--no-mouse`, `--no-color`, `--config`, `--debug-errors`, `--version`), feature flags,
  exit codes, sanitized error log.
- OS policy: target Windows Server 2019; client OS (Windows 10/11) skipped unless ordered (`vmm order`);
  management warnings for Windows Server 2008 (not R2) and physical machines (`vmm policy -Notice`);
  disk expansion after hours only (no override). Policy columns in the daily report and the host agent.
- README: creator, version, date and TL;DR at the top.
- Security: SQL login no longer pre-filled from config (no usernames stored); prune respects the time window;
  stricter result import validation.

## 2.0.0 - 2026-11-14

- Fleet console: TUI (keyboard + mouse) and CLI, encrypted fleet store, Lisbon time rules with override,
  parallel checks, staging gate, blocker reports, RDP guides, checkpoint snapshots and prune,
  daily CSV/HTML/JSON, installer/uninstaller, smoke test, Pester tests.

## 1.0.0 - 2026-11-14

- Original ten scripts refactored into the VmMaintenance module, all environment values moved to local config.

_Last updated: 2026-12-09 13:55 UTC_
