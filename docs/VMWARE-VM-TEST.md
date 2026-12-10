# VMware build and VM acceptance handoff

This sequence is for a disposable VMware Workstation VM on a Windows host.
The ISO and the VM are test candidates. A successful source/fixture check does
not establish a successful image build or boot. Record each result rather than
marking unchecked items as passed.

## Prepare the host and reviewed inputs

Use 64-bit **Windows PowerShell 5.1 as administrator** for the image build.
PowerShell 7 is supported for source tests, not the builder. Install matching
ADK Deployment Tools and WinPE add-on and apply their applicable servicing.
Use [Microsoft's ADK guidance](https://learn.microsoft.com/en-us/windows-hardware/get-started/adk-install)
and [WinPE media instructions](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/winpe-create-usb-bootable-drive).
The preflight checks required files; it does not establish servicing compatibility.

Start from the reviewed builder commit for this handoff. The checked-in release
lock and ecosystem workflow pin the **merged** companion commits: SystemTester
`c68406e` (Recovery 1.2.0), Fix-DriveAccess `edc0ddb` (verified recovery 1.1.0)
and DeployWorkstation `88b1dd9`. CI proves those checkouts match the lock.

### One-command preparation (recommended)

From the builder checkout, in **elevated 64-bit Windows PowerShell 5.1**:

```powershell
.\Initialize-PnwcVmBench.ps1 -BuildRoot C:\PNWC-VM-Build `
  -StagingDirectory C:\Reviewed\PNWC-VM `
  -ManifestPath C:\Reviewed\pnwc-vm-inputs.json
```

It runs the manual steps below in order and stops at the first failure. It
stages the pinned bundle into a new directory and re-verifies every hash. It
creates the empty `Source` folders, captures the input manifest, runs build
readiness and writes `C:\Reviewed\pnwc-vm-inputs.prep.json`. That prep record
holds the builder commit, lock hash, pinned commits, manifest hash and the
readiness result. When readiness passes, it prints the exact
`Build-PnwcVmIso.ps1` command; otherwise it exits 1. To retry after fixing a
prerequisite, add `-UseExistingStaging` and choose a new `-ManifestPath`.
Existing manifests and prep records are never replaced. Nothing is built,
mounted or booted. Review the manifest and prep record, then run the printed
build command.

### Manual equivalent

Stage into a new directory, preserving every helper and contract file:

```powershell
.\Get-PnwcRelease.ps1 -LockPath .\data\pnwc-release-lock.json `
  -DestinationDirectory C:\Reviewed\PNWC-VM
```

Use a dedicated build root. Create these empty folders or stage your reviewed
drivers/updates before capturing the manifest:

```powershell
$root = 'C:\PNWC-VM-Build'
foreach ($relative in @('Source\Tools','Source\Drop','Source\Updates',
  'Source\Drivers\Storage','Source\Drivers\Network','Source\Drivers\GPU')) {
  [void][IO.Directory]::CreateDirectory((Join-Path $root $relative))
}
.\New-PnwcBuildInputManifest.ps1 -BuildRoot $root `
  -AdkRoot 'C:\Program Files (x86)\Windows Kits\10\Assessment and Deployment Kit' `
  -OutputPath C:\Reviewed\pnwc-vm-inputs.json
```

Review and keep that manifest. It hashes Source and the relevant ADK trees;
changing a file requires another reviewed manifest. Preserve the builder commit
and lock alongside it. Start with empty Tools/Drivers/Updates for the first
baseline test; third-party utility downloads and execution remain disabled.

```powershell
.\Test-PnwcBuildReadiness.ps1 -BuildRoot $root `
  -ToolkitSourceRoot C:\Reviewed\PNWC-VM `
  -ToolkitLockPath .\data\pnwc-release-lock.json | Format-List

.\Build-PnwcVmIso.ps1 -BuildRoot $root `
  -ToolkitSourceRoot C:\Reviewed\PNWC-VM `
  -InputManifestPath C:\Reviewed\pnwc-vm-inputs.json
```

The wrapper builds `PNWC-Toolkit-VM.iso` only. It does not accept USB or VHD
targets and does not enable downloaded helper execution. Inspect the transcript,
input and utility manifests under `Logs`, the final ISO hash and whether DISM
unmounted the image. A failed build must be investigated before using its output.
Allow at least 15 GiB free for the base build and more for additional inputs.

The first test uses the builder's default boot files. Test `-BootEx` separately
when your VM firmware trusts the Windows UEFI 2023 CA. A Secure Boot failure
must be recorded with firmware and certificate configuration, not hidden by
changing the test configuration without noting it.

## Create the disposable VMware VM

- Create a new x64 Windows 11-compatible guest, initially without installing an
  OS. A practical initial test allocation is 2 virtual CPUs and 4–8 GiB RAM.
- Use UEFI firmware, record Secure Boot state and attach the generated ISO to
  the virtual CD/DVD with connect-at-power-on enabled.
- Use **virtual disks only**. Do not attach host physical disks, client data,
  shared folders, mapped client drives or USB storage passthrough.
- Keep networking disconnected for the first boot. Enable an isolated/NAT test
  network later when checking N and available network drivers.
- Keep the ISO read-only. Add a disposable preformatted NTFS virtual data disk
  for persistent reports. Prepare it in a disposable full Windows guest using
  the guest's normal tools before this test; no formatting command is supplied
  by this handoff. A second disposable NTFS virtual disk can hold source files.
- Take a clean snapshot before the recovery tests. Record VMware version,
  virtual storage controller, firmware and virtual hardware version.

Do not assume drive letters. Identify the source and report volumes by labels,
sizes and fixture contents inside the guest. Use E: and F: below only after
confirming that E: is the disposable source and F: the disposable report disk.

## Acceptance checklist

| Test | Expected result | Result/evidence |
| --- | --- | --- |
| ISO boot | PowerShell launcher opens; keyboard/display work | NOT RUN |
| M: utility manifest | Entries match the reviewed merged bundle hashes | NOT RUN |
| I: standalone inventory | Unique JSON/CSV/HTML in selected output/RAM; provider gaps visible | NOT RUN |
| K: case selection | Select `F:\Cases`, ID `VM-001`; case structure created | NOT RUN |
| I: case inventory | Succeeds or returns documented partial observations; no conflicting output-parameter error | NOT RUN |
| O: selected offline drive | Candidate/evidence scopes and limits shown; source/report drive overlap refused | NOT RUN |
| O: crash dump headers (1.2.0) | `Offline crash dump bug check headers` present; code/parameters for a real dump, or `NoItems`/`Partial` with scope text | NOT RUN |
| O: shutdown/storage events (1.2.0) | `Offline shutdown, bug check and storage events` collected, or `Unavailable` with the provider error recorded (PE may lack the event provider) | NOT RUN |
| O: Startup Repair log (1.2.0) | `Offline Startup Repair log tail` shows recent lines or `NoItems`; truncation marked `Partial` | NOT RUN |
| O: servicing markers (1.2.0) | `Offline servicing markers` lists pending.xml/reboot.xml/CBS.log visibility | NOT RUN |
| A: Report only | Explicit confirmation; report saved; no Repair/Rescue action | NOT RUN |
| U: unified case | HTML/JSON/CSV include recorded stages; previous exports preserved | NOT RUN |
| Providers absent | Unavailable/Partial, never a clean health verdict | NOT RUN |
| RAM report export | X: logs copied to report disk before reboot | NOT RUN |
| N: network | Initialization succeeds or missing driver is recorded | NOT RUN |
| Restart and persistence | Reports on F: survive; X: volatility is confirmed | NOT RUN |

For offline Windows evidence, add a disposable installed-Windows virtual disk
or use the guest's own installed disk while booted from the PE ISO. Empty media
cannot verify real Windows/event/BitLocker evidence. Use synthetic files only
for copy semantics; do not label them as genuine crash/event evidence.

## Verified recovery and conflicts

From C in PE, the embedded bundle is under `X:\Windows\System32\PNWC`.
The new copy path remains an explicit command; it is not an automatic menu action.

Create the synthetic source trees on the disposable source disk first. Do this
in a disposable full Windows guest, or in PE with the builder checkout on the
report disk. The generator writes only to a new directory:

```powershell
.\New-PnwcBenchFixture.ps1 -Destination E:\PNWC-Bench -LargeFileMiB 512
```

`E:\PNWC-Bench\Default` contains only ordinary files (nested, empty and one
large random file). `E:\PNWC-Bench\RecordMode` adds a junction
(`link-to-nested`) and a `Report~1.txt` name. `fixture-hashes.csv` lists the
SHA-256 of every ordinary file for independent comparison.

```powershell
$recovery = 'X:\Windows\System32\PNWC\Fix-DriveAccess\Invoke-VerifiedRecovery.ps1'
& $recovery -Source E:\PNWC-Bench\Default `
  -Destination F:\Cases\VM-001\Recovery\Attempt1 `
  -CaseRoot F:\Cases -CaseId VM-001
& $recovery -Source E:\PNWC-Bench\Default `
  -Destination F:\Cases\VM-001\Recovery\Attempt1 -Resume `
  -CaseRoot F:\Cases -CaseId VM-001
```

- Compare source/destination SHA-256 independently. Resume must verify existing
  content and preserve it. Do not include `.pnwc-recovery` control files when
  comparing recovered source files.
- On a new snapshot, interrupt a transfer of a large disposable fixture file,
  resume and verify the completed content. Retained partial staging is expected.
- Change one recovered fixture's bytes, then resume. Expect failure, an intact
  conflicting file and a failed case outcome. Never remove the conflict to
  conceal the failure; preserve it and start a separate test destination.
- Change the source or add a file before resume. Expect source-inventory
  rejection. A failed run is not a current complete snapshot.
- Default mode on `RecordMode` must fail before creating a destination (the
  junction is refused). Then run record mode into a new destination:

  ```powershell
  & $recovery -Source E:\PNWC-Bench\RecordMode `
    -Destination F:\Cases\VM-001\Recovery\RecordMode1 `
    -CaseRoot F:\Cases -CaseId VM-001 -RecordUnsupported
  $LASTEXITCODE   # expect 10
  ```

  Expect exit **10**, a `Partial` case stage and a warning naming the manifest.
  `Inventory.Excluded` should list `link-to-nested` (`ReparsePoint`) and
  `Report~1.txt` (`UnsupportedName`). Neither is present in the destination;
  all other files match `fixture-hashes.csv`. A resume without
  `-RecordUnsupported` must fail with a mode-mismatch message.
- Locked file: in one PowerShell session, open a fixture without sharing and run
  record mode into another new destination while the handle is open:

  ```powershell
  $h = [IO.File]::Open('E:\PNWC-Bench\Default\nested\b.txt', 'Open', 'Read', 'None')
  & $recovery -Source E:\PNWC-Bench\Default -Destination F:\Cases\VM-001\Recovery\Locked1 `
    -CaseRoot F:\Cases -CaseId VM-001 -RecordUnsupported
  $h.Dispose()
  ```

  Expect `nested\b.txt` recorded as `Unreadable` and exit 10. After the handle
  is released, a resume of that destination must refuse (source inventory changed).
- Verify EFS items are refused (default) or recorded as `Encrypted` (record
  mode) where the disposable filesystem can supply them. Ordinary readable
  unnamed streams are the supported scope.
- Record errors from unsupported PE providers, insufficient space or missing
  helpers. Fixture tests passing on full Windows do not validate PE APIs.

Keep the manifest, stage logs and case reports. Report actual exit codes:
verified recovery uses 0 (success), 10 (partial, record mode), 20 (failure)
and 40 (declined); Recovery inventory keeps its existing 0/1/2.
Contract status/exit meanings are documented in [OPERATIONS.md](OPERATIONS.md).

## Full Windows deployment handoff

In PE, invoke the embedded `DeployWorkstation.ps1` only to confirm the MiniNT
guard rejects it **before provisioning**. No configuration option overrides
this boundary. The guard is expected to return a failure rather than run.

After recovering fixtures, boot a disposable installed Windows VM and take
another snapshot. Transfer the same case folder and use the reviewed companion
checkout/bundle for the full-Windows deployment workflow. Review deployment
options before execution; this phase intentionally changes only the disposable
guest. After deployment, run full Windows SystemTester, export the case again,
and confirm deployment and diagnostics share the same case ID.

Record the exact deployment options and native outcomes. Package installers,
network availability, reboot behavior and final configuration require real VM
verification; they are not established by the non-provisioning fixture suite.

## Evidence to return

Keep the ISO SHA-256, builder commit, `Logs` directory, release lock, reviewed
input manifest and its `.prep.json` record, `fixture-hashes.csv`, entire `VM-001` case, screenshots of any failures and the table
above with PASS/FAIL/UNAVAILABLE/NOT RUN filled in. Exclude credentials, customer
data and BitLocker recovery keys. Physical boot, elevated legacy ACL self-tests
and representative hardware remain later [bench gates](VALIDATION.md).
