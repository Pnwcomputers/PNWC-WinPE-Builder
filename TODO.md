# To-do

The next steps for this project, in order. The bigger picture is in [ROADMAP.md](ROADMAP.md).

**Picking up work (people and AI sessions)**

1. Take the first open item that needs nothing and whose issue has the label `agent-ready`. Only Jon adds that label.
2. Check the item against the current code first. If it's wrong or already done, correct this file instead.
3. One item, one branch, one draft pull request. Put `Closes #<issue>` in it, and move the item to Done here in the same pull request.
4. If an earlier automated pull request is still waiting in this repository, stop. Don't start another.
5. Never merge, release, change secrets or settings, or call something tested that wasn't run. Say what was not tested.
6. Items that need Jon, hardware, Windows, a server, a live deploy or a decision wait for him. Prepare what you can and say so in the issue.

New ideas go in as proposals, at the end, marked "proposal" under From.

## Open

### WINPE-01: README links and the builder's help point to the right place

- **Milestone:** M1
- **Needs:** nothing
- **From:** review of Dec 29
- **Why:** The two README links named "USB & VHD Output" jump to the technician toolkit section, because their anchor sits above the wrong heading. The examples in `Get-Help .\build-pnwc-winpe.ps1`, which the README tells people to run first, call a script named `Build-PNWC-PE.ps1` that doesn't exist. The README and CONTRIBUTING.md name two local test scripts, but CI also runs `tests/BenchPrep.Tests.ps1`.
- **Where:** `README.md`, `build-pnwc-winpe.ps1` (help text only), `CONTRIBUTING.md`
- **Done when:** the anchor stands above "USB & VHD Output", the help examples use the real file name, both pages list the third script, and `tests/Invoke-RepositoryChecks.ps1` passes.
- **Issue:** none yet

### WINPE-02: Launcher warnings stay on screen until a key is pressed

- **Milestone:** M1
- **Needs:** nothing
- **From:** review of Dec 29
- **Why:** The menu clears the screen each time it is drawn. Some warnings go straight back to the menu, so they are wiped before anyone can read them: menu I and O when the included script is too old for case mode, menu I when the script isn't in the image, and a refused tool path.
- **Where:** the launcher text inside `build-pnwc-winpe.ps1`, `tests/LauncherIntegration.Tests.ps1`
- **Done when:** each of those warnings is followed by "Enter to continue", and a test that reads the launcher source fails if one of them loses its pause.
- **Issue:** none yet

### WINPE-03: There is a form for recording a boot test

- **Milestone:** M2
- **Needs:** nothing
- **From:** issue #10 (its first two acceptance criteria; issue #10 itself stays open for the real test)
- **Why:** Results have no fixed place. A form makes a VM run and a physical run comparable, and keeps "not run" and "blocked" visible.
- **Where:** a new `docs/validation-records/TEMPLATE.md`, linked from `docs/VALIDATION.md`
- **Done when:** the form has a field for the commit, ADK and add-on versions, firmware mode, Secure Boot, target hardware, manifest and ISO hashes and media type, a pass, fail or blocked rule for each check named in issue #10, and nothing filled in. `tests/Invoke-RepositoryChecks.ps1` passes.
- **Issue:** none yet

### WINPE-04: The single-script download helper has tests

- **Milestone:** M1
- **Needs:** nothing
- **From:** review of Dec 29
- **Why:** No test runs `Get-PnwcUtility.ps1`. The README's validation gate asks for a check of its refusals.
- **Where:** a new `tests/GetUtility.Tests.ps1`, `.github/workflows/validate.yml`
- **Done when:** tests that never use the network show that a wrong hash, an existing file and a missing folder are refused with no file left behind, and that a matching file is kept. CI runs them in both PowerShell versions.
- **Issue:** none yet

### WINPE-05: The pinned scripts are the ones to test

- **Milestone:** M2
- **Needs:** Jon, decision
- **From:** review of Dec 29
- **Why:** The VM test counts only for exact commits, so the pins should be settled first. On Dec 29 the pins were behind each project's `main`: SystemTester `c68406e` (6 commits), Fix-DriveAccess `edc0ddb` (3) and DeployWorkstation `88b1dd9` (9). `SystemTester.ps1` and `DeployWorkstation.ps1` changed since then. The recovery scripts used inside WinPE did not, and in `Fix-DriveAccess.ps1` only the line endings did.
- **Where:** `data/pnwc-release-lock.json`, `.github/workflows/ecosystem.yml`, commit names in `docs/VMWARE-VM-TEST.md`
- **Done when:** Jon has said which commits to use, the lock and the workflow name the same ones, and the ecosystem workflow passes. If he keeps the current pins, move this item to Done with the date.
- **Issue:** none yet

### WINPE-06: One ISO is built from recorded inputs

- **Milestone:** M2
- **Needs:** Jon, Windows
- **From:** docs/VMWARE-VM-TEST.md
- **Why:** No complete ADK build is recorded. It needs an elevated Windows PowerShell 5.1 session with the ADK and its WinPE add-on.
- **Where:** `Initialize-PnwcVmBench.ps1`, then `Build-PnwcVmIso.ps1`
- **Done when:** the ISO's SHA-256, the builder commit, the ADK versions and the `.prep.json` record are written into a record made from the WINPE-03 form, or the exact step that failed is.
- **Issue:** none yet

### WINPE-07: The ISO boots in a VM and the launcher works

- **Milestone:** M2
- **Needs:** Jon, Windows
- **From:** docs/VMWARE-VM-TEST.md
- **Why:** This is the first proof that the image starts. The guest gets virtual disks only.
- **Where:** `docs/VMWARE-VM-TEST.md`, acceptance checklist
- **Done when:** every row has PASS, FAIL or UNAVAILABLE with evidence for the ISO from WINPE-06, and no row says NOT RUN.
- **Issue:** none yet

### WINPE-08: File recovery is tried in the VM with made-up files

- **Milestone:** M2
- **Needs:** Jon, Windows
- **From:** docs/VMWARE-VM-TEST.md
- **Why:** Copying, resuming and refusing changed files are tested only in full Windows with test files. WinPE may behave differently.
- **Where:** `New-PnwcBenchFixture.ps1`, `docs/VMWARE-VM-TEST.md` (Verified recovery and conflicts)
- **Done when:** the copy, resume, interruption, changed file, record mode and locked file tests each have the exit code that was seen, and the hashes were compared with `fixture-hashes.csv`.
- **Issue:** none yet

### WINPE-09: One boot on a physical PC is recorded

- **Milestone:** M3
- **Needs:** Jon, hardware, Windows
- **From:** issue #10
- **Why:** The README can't claim more than "source alpha" until a real PC has started from the ISO and from one writable USB stick or VHD.
- **Where:** `docs/validation-records/`, `docs/VALIDATION.md`, status text in `README.md`
- **Done when:** the acceptance criteria in issue #10 are met, on a PC and media with nothing important on them.
- **Issue:** #10

### WINPE-10: The next alpha release is cut or put off

- **Milestone:** M4
- **Needs:** Jon, decision
- **From:** review of Dec 29
- **Why:** Everything since Nov 23, 2026 is under Unreleased: the case workflow, the pinned bundle, the bench preparation and the ISO fix for ADK progress output. The release people find first has none of it.
- **Where:** `CHANGELOG.md`, the release page
- **Done when:** Jon has published a tag whose notes match the test record, or the reason to wait is written here with a date.
- **Issue:** none yet

## Done

- WINPE-00: Roadmap and to-do list in one place, and a check that the tool list matches the builder (Dec 29, 2026)
