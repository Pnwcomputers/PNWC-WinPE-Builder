# PNWC Technician Toolkit operations manual

This is the central workflow and contract reference for
[SystemTester](https://github.com/Pnwcomputers/SystemTester),
[Fix-DriveAccess](https://github.com/Pnwcomputers/Fix-DriveAccess),
[DeployWorkstation](https://github.com/Pnwcomputers/DeployWorkstation) and this
WinPE builder. These coordinated changes are experimental candidates. A passing
fixture suite does not establish production readiness or physical WinPE support.

## Case workflow

1. Establish authorization and record the source device identity before work.
   Stop and use an appropriate acquisition workflow for failing media or evidence
   that must be preserved. These scripts are not a forensic write blocker.
2. Choose a dedicated writable case parent on approved storage, outside the
   selected offline source. Use the **long local path**, without 8.3 aliases,
   reparse points, UNC paths or device namespaces. Drive-letter separation does
   not prove physical disk separation; confirm that independently.
3. Assign a stable case ID, for example `PNWC-20261210-001`. Each tool accepts the
   same opt-in `-CaseRoot F:\Cases -CaseId PNWC-20261210-001`. Neither parameter
   changes the existing command when both are omitted. IDs contain 1–64 letters,
   digits, underscores or hyphens; Windows reserved device names are refused.
4. Keep the complete utility directory, including its bundled helpers and
   `toolkit` directory. Independent use needs no other repository or network.
5. Export the consolidated report after each phase and retain the original
   per-tool reports. Move the entire case between approved environments as
   needed; absolute paths in diagnostic details are historical observations.

```text
F:\Cases\PNWC-20261210-001\
  case.json       # schema + immutable case identity/creation time
  Results\        # one uniquely named stage JSON per invocation
  Logs\           # one JSONL outcome log per stage
  Reports\        # tool reports and consolidated HTML/JSON/CSV
  Recovery\       # dedicated subdirectories for optional verified recovery
```

The WinPE launcher's **K** selects or clears a case; **U** exports it. Reports on
`X:` are volatile and disappear on reboot. Export them before shutting down.
Case selection is explicit and is not inferred from attached drives. A failed
case-selection attempt preserves the previously displayed active case.

## Read-only recovery diagnostics

With a reviewed candidate SystemTester directory, choose case mode:

```powershell
.\SystemTester-Recovery.ps1 -OfflineDrive E: `
  -CaseRoot F:\Cases -CaseId PNWC-20261210-001
```

Case mode places reports below the case; standalone `ReportDir` behavior remains.
These output selectors are mutually exclusive. Without case mode, use
`-ReportDir F:\Reports` with an existing directory.
The selected source must differ from the report drive. This records a Windows
installation candidate, BitLocker provider status, EFS attribute sample,
OEM INF metadata, event records and crash-file metadata. Recovery Edition 1.2.0
adds four observations:

- the bug check code and four parameters from the first 96 bytes of
  `MEMORY.DMP` and capped minidumps (kernel `PAGEDU64`/`PAGEDUMP` headers only)
- a fixed System-log selection of unexpected-shutdown, bug check and disk/NTFS
  error events
- the bounded tail of `SrtTrail.txt`
- the visibility of `pending.xml`, `reboot.xml` and `CBS.log`

Providers may be absent in PE. `Partial`, `Unavailable`, sampling limits and
errors must be reviewed. No hive is loaded, drive unlocked, key queried, driver
loaded, permission changed or file decrypted. Dumps are not parsed beyond that
header: a bug check code is a lead, not a root cause. An empty EFS sample, no
visible dump or no matching event does not establish absence.
Traversal counts are bounded; provider calls and storage reads do not have a
whole-run wall-clock deadline. See SystemTester's offline evidence documentation.

Full Windows SystemTester can also join the case. Its stress/benchmark workflows
remain full Windows operations, outside the WinPE recovery launcher.

## Optional verified file recovery

The existing `Fix-DriveAccess.ps1 -Mode Report|Repair|Rescue|Restore|SelfTest`
interfaces remain separate. The WinPE **A** menu invokes **Report only**.
Recovery and permission repair are not automatically authorized by selecting a
case. The new file-copy path is explicit:

```powershell
# Review Source/Destination. Use only disposable data until bench validation.
.\Invoke-VerifiedRecovery.ps1 -Source E:\Users\Client `
  -Destination F:\Cases\PNWC-20261210-001\Recovery\Client `
  -CaseRoot F:\Cases -CaseId PNWC-20261210-001

# Same source and destination; source inventory must still match exactly.
.\Invoke-VerifiedRecovery.ps1 -Source E:\Users\Client `
  -Destination F:\Cases\PNWC-20261210-001\Recovery\Client -Resume `
  -CaseRoot F:\Cases -CaseId PNWC-20261210-001
```

The first run requires a new/empty dedicated destination. Resume requires that
run's manifest and hashes source content and existing copies again. Conflicts
fail without replacement. New files use exclusive staging, content verification
and a no-overwrite rename. Incomplete files restart at byte zero; partial stages
are retained. Never edit the manifest to force a mismatch through. Keep the
failed destination and begin a new recovery when the source changed.

Only readable ordinary files' unnamed data streams are supported. No ACL bypass,
EFS decryption, alternate-stream preservation, metadata fidelity or block-level
recovery is claimed. By default links, EFS items and unreadable files stop the
run. Whole user profiles contain legacy junctions, so Fix-DriveAccess 1.1.0 adds
opt-in `-RecordUnsupported`. Those items inside the source are then recorded
in the pinned manifest instead and are never followed, decrypted or copied.
Everything else is recovered with the same verification. Any exclusion makes
the result `Partial` with CLI and contract exit **10**. Review the manifest's
`Inventory.Excluded` list with the customer before closing the case. Resume
must repeat the same switch. Recovery CLI exits are 0, 10, 20 and 40 (declined). Cooperating sessions are
locked; a live changing filesystem is not a transactional snapshot. Hashing
reads the source repeatedly and is unsuitable for failing media. See
[verified recovery limits](https://github.com/Pnwcomputers/Fix-DriveAccess/blob/main/docs/VERIFIED-RECOVERY.md).

## Deployment handoff

Preserve recovery reports, verify recovered data and obtain the required
installation approval before any separate Windows installation workflow.
Boot installed full Windows before running DeployWorkstation. Its MiniNT guard
rejects PE/RE. Pass the same `CaseRoot`/`CaseId` alongside the existing deployment
options. Case mode records actual deployment item outcomes; it does not authorize
installation by itself. Its existing 0/1/2 process exits retain their meanings.
Run full Windows SystemTester afterward and export the case again.

```powershell
.\Export-PnwcCaseReport.ps1 -CaseDirectory F:\Cases\PNWC-20261210-001
```

The exporter is in the builder checkout; alternatively import the bundled
`toolkit\PNWC.Toolkit.psm1` in any utility and call `Export-PnwcCaseReport`.
Each export uses a new name. HTML is self-contained and escapes recorded text.
JSON preserves details; CSV protects formula-leading cells with a leading quote.
Missing stages and unavailable observations are never treated as passes.

## Contracts and failures

The vendored module version is **1.0.0**, envelope schema **1.0**. Its authoritative
source is this repository's `toolkit` directory. All four copies and the schema
must change together; the ecosystem suite compares their SHA-256 values.
The new envelope wraps existing reports rather than replacing their schemas.

| Stage status | Contract exit | Meaning |
| --- | --- | --- |
| Succeeded | 0 | Requested stage completed within its stated scope |
| Partial | 10 | Completed with incomplete observations or warnings |
| Failed | 20 | Requested stage failed |
| Unavailable | 30 | Required capability unavailable |
| Cancelled | 40 | Requested stage declined/cancelled |

`nativeExitCode` preserves the utility's original process status when available;
contract exit codes do not replace legacy process exits. Details contain the
scope, observations and failures, not an implied machine-health verdict.
Tool versions identify the producer; build locks additionally identify exact
commits and file bytes. The launcher uses SHA-256 when wrapping legacy Report.

Case identity is never replaced. Stage and log files use `CreateNew`; report
names cannot overwrite earlier exports. Publication is not transactional across
the result/log pair or HTML/JSON/CSV bundle. Interrupted writes can leave an
incomplete file or bundle. Preserve it for inspection and retry with a new name;
the exporter fails closed on malformed results. Limits: 2 MiB per stage,
32 MiB total input, 1000 stages per render. Split/archive a larger case.
No protection against malicious concurrent path replacement is claimed.

## Pinned candidates and reproducible inputs

`data/pnwc-release-lock.json` pins reviewed source candidates by full Git commit,
repository path and SHA-256, including helper modules. The ecosystem workflow
also names each commit as a checkout ref. `Test-PnwcPinnedCheckouts` (run by
`tests/Invoke-EcosystemTests.ps1`) fails unless every sibling checkout's `HEAD`
equals its locked commit and every locked SHA-256 equals that commit's blob.
Blob bytes are read with `git cat-file`, so line-ending conversion in the working
tree cannot mask a mismatch. A candidate pinned from an unmerged pull request
must be re-pinned to the merged commit: a squash or merge commit has a new SHA. The channel is
`candidate`; inclusion does not confer release approval or authenticity. Review
the changes and provenance before downloading or building. `Get-PnwcRelease.ps1`
downloads only; it refuses existing output and never executes downloaded code.

```powershell
.\Get-PnwcRelease.ps1 -LockPath .\data\pnwc-release-lock.json `
  -DestinationDirectory C:\Reviewed\PNWC-Candidate
.\build-pnwc-winpe.ps1 -Root C:\PNWC-PE -SkipDownloads -SkipVentoyExtras `
  -ToolkitLockPath C:\Reviewed\PNWC-Candidate\pnwc-release-lock.json `
  -ToolkitSourceRoot C:\Reviewed\PNWC-Candidate
```

Locked bundles preserve project-relative paths inside `Windows\System32\PNWC`.
New Recovery versions require `SystemTester-Offline.psm1`; single-file staging
remains supported for old standalone editions. Do not mix bundle and individual
script inputs in one build. DeployWorkstation files may be carried for post-boot
use; the launcher never runs provisioning. Verified recovery is not exposed as
an automatic WinPE launcher action.

For reviewed-input builds, prepare Source/Tools, drivers and updates and install
the matching ADK/add-on first. Inventory every file in Source, the ADK amd64 PE
tree and amd64 Deployment Tools. Retain the builder commit too:

```powershell
.\New-PnwcBuildInputManifest.ps1 -BuildRoot C:\PNWC-PE `
  -AdkRoot 'C:\Program Files (x86)\Windows Kits\10\Assessment and Deployment Kit' `
  -OutputPath C:\Reviewed\build-inputs.json
# Review/retain the manifest, then add -InputManifestPath to the build above.
```

The builder rejects changed, missing or added files before cleaning/mounting
the build. This mode requires `SkipDownloads`, `SkipVentoyExtras`, and disabled
downloaded helper execution. It logs the checked manifest and builder source
hashes. Reuse the exact builder commit, options and bundle lock; keep inputs
quiescent while building. This pins supplied inputs; it does **not** promise a
bit-identical ISO, hermetic ADK host, signed artifact, or validated boot.
Installer prerequisites, architecture/language, servicing and tool licensing
remain separately reviewed build requirements.

## Regression and release gates

Run `tests/Invoke-RepositoryChecks.ps1`, `tests/Invoke-SafetyTests.ps1`,
`tests/ToolkitRelease.Tests.ps1`, and `toolkit/Test-PnwcToolkit.ps1` independently.
With the four candidate checkouts as siblings, run
`tests/Invoke-EcosystemTests.ps1` under **both** Windows PowerShell 5.1 and
PowerShell 7. Locally, `-AllowUnpinnedCheckouts` skips only the pin check (with
a warning) while you develop a new candidate; CI never uses it. CI checks out the exact candidate SHAs and runs that same suite.
Fixtures mock providers and deployment actions, use ordinary disposable files,
and do not mount WIMs, change ACLs, provision Windows or write disk media.

Before any field use, complete and record the [validation checklist](VALIDATION.md)
for the exact image: real ADK build, optional-component availability, ISO and
writable-media VM boots, physical firmware/storage/network support, export of
RAM reports, wrong-hash/missing-helper refusals, and disposable recovery
interruption/content-conflict tests. Elevated legacy self-tests, EFS/BitLocker
provider behavior, long-path/filesystem variations and actual provisioning
remain separate bench gates. No production-readiness claim is made.
