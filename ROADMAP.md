# Roadmap

A PowerShell builder that makes a Windows PE recovery ISO with PNWC's recovery scripts and optional portable tools, for technicians who need to look into a PC that won't boot.

Last checked against the code: Dec 29, 2026. The next steps, in order, are in [TODO.md](TODO.md).

## Where it stands

**Works, with proof:**

- The source checks, safety helper tests and bench preparation tests pass in Windows PowerShell 5.1 and PowerShell 7: [Repository checks](https://github.com/Pnwcomputers/PNWC-WinPE-Builder/actions/workflows/validate.yml?query=branch%3Amain) on `main`, last run Dec 10, 2026 at commit `dd9353f`.
- The pinned SystemTester, Fix-DriveAccess and DeployWorkstation files match the release lock, and ten test suites across the four projects pass in both PowerShell versions: [Pinned ecosystem regression](https://github.com/Pnwcomputers/PNWC-WinPE-Builder/actions/workflows/ecosystem.yml?query=branch%3Amain), same date and commit.

These tests use made-up files and stand-ins. They never run the ADK, build an image or write to a disk.

**Not proven yet:**

- No complete ISO build is recorded. Every row of the [VMware acceptance table](docs/VMWARE-VM-TEST.md#acceptance-checklist) reads NOT RUN.
- No boot is recorded, in a VM or on a real PC, with or without Secure Boot.
- USB and VHD output, and every third-party tool in WinPE. All 19 tools in the [catalog](data/tools.json) are marked unverified.

## Milestones

### M1: The source, the help and the checks agree

Someone who follows the README and `Get-Help` lands in the right place, and the launcher's messages can be read before they disappear.

- **Status:** in progress
- **Done when:** the README links and help examples are right, launcher warnings wait for a key, and both workflows pass.

### M2: One ISO built and booted in a VM

There is a dated record of one ISO, made from exact inputs, that starts and shows the launcher.

- **Status:** not started (the preparation script and test files exist)
- **Done when:** the acceptance table in `docs/VMWARE-VM-TEST.md` has a result in every row for one ISO, with its SHA-256 and builder commit.

### M3: One boot on a real PC

The same for a physical x64 UEFI PC, from the ISO and from one writable USB stick or VHD. This is [issue #10](https://github.com/Pnwcomputers/PNWC-WinPE-Builder/issues/10).

- **Status:** not started
- **Done when:** a completed record is linked from `docs/VALIDATION.md`, with failures and unavailable parts left in.

### M4: A second release that says what was proven

The first release, `v0.1.0-alpha.1`, came before the case workflow, the pinned bundle and the bench preparation. A new one carries them with the test record.

- **Status:** not started
- **Done when:** a new tag is published by Jon, and its notes name the ISO record from M2.

## Later

Ideas with no order yet. Nobody starts these until they move into a milestone.

- Boot with `-BootEx` on firmware that trusts the Windows UEFI CA 2023, as its own test (docs/VALIDATION.md)
- Fixed VHD booted from a real IODD, then rebuilt with its data partition kept (docs/VALIDATION.md)
- Each portable tool tried in WinPE and marked as working or not in the catalog. The catalog check accepts only "unverified" today, so it needs a new field first (docs/VALIDATION.md)
- A scheduled check that the 19 download recipes still find a file, without running anything it downloads (proposal)
- A pinned lock for third-party downloads (docs/VALIDATION.md, known constraints)
