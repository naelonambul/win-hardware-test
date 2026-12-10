# win-hardware-test

[한국어 README](README.ko.md)

A hardware-agnostic agent skill for bring-up, stability, thermal, PSU transient, and GPU driver verification on newly assembled, upgraded, or used-parts Windows PCs with a discrete GPU.

## Quick Start for AI Agents (Zero-Install Bootstrap)

If the user pointed you to `naelonambul/win-hardware-test` on a freshly installed Windows PC (with no `git` or `node` installed yet), download the repo and follow [`win-hardware-test/SKILL.md`](win-hardware-test/SKILL.md) directly using built-in Windows PowerShell 5.1:

```powershell
$dst = "C:\Tools\hwcheck\win-hardware-test"
New-Item -ItemType Directory -Force "C:\Tools\hwcheck" | Out-Null
curl.exe -fSL -o "$env:TEMP\win-hardware-test.zip" https://github.com/naelonambul/win-hardware-test/archive/refs/heads/main.zip
Expand-Archive "$env:TEMP\win-hardware-test.zip" "$env:TEMP\wht" -Force
Copy-Item "$env:TEMP\wht\win-hardware-test-main\win-hardware-test" $dst -Recurse -Force
```

Then read `C:\Tools\hwcheck\win-hardware-test\SKILL.md` and execute the workflow using the bundled scripts in `C:\Tools\hwcheck\win-hardware-test\scripts\`.

## What It Covers

- **Stage 0 — Scope & Community Triage:** Checks known community failure modes for the target CPU, motherboard, memory (XMP/EXPO/ECC), GPU, PSU, and GPU driver releases before stressing.
- **Optional — Clean OS Reinstall (Backup & Restore):** Inventories OS-drive-only configs, scripts, workflows, and SSH keys, confirms backup scope and target (secondary drive, USB, or NAS) with the user, verifies a non-destructive backup before formatting, validates hardware on the clean OS first, and restores configs afterward.
- **Stage 1 — Read-Only Baseline & Event Log Audit:** Captures BIOS, CPU, RAM/ECC, GPU/PCIe link, storage health, and full-window Windows hardware error logs (`WHEA-Logger`, `Kernel-Power 41`, `BugCheck`, GPU resets).
- **Stage 2 — Mandatory Driver Gate (Before Stress Testing):** Automatically checks for missing/inbox GPU or motherboard drivers (`baseline.ps1` + `install-wu-drivers.ps1 -DryRun`). If drivers are missing, installs a community-vetted WHQL GPU driver first, installs remaining chipset/NIC/BT/audio WHQL drivers via Windows' built-in Update COM API (`install-wu-drivers.ps1`, excluding display drivers by default), and requires a clean reboot before any load test.
- **Stage 3 — Real Hardware Sensors:** Enables signed kernel sensor telemetry (`PawnIO` + `LibreHardwareMonitorLib.dll`) even in headless/locked Windows 11 sessions, and distinguishes valid `0` readings from missing sensors.
- **Stage 4 — CPU & Motherboard Standalone:** Runs all-core sustained compute load + physical-core affinity boost/idle cycles (catching low-load `WHEA 18` errors on used CPUs) while checking VRM and chipset cooling.
- **Stage 5 — GPU & PSU Transient Verification:** Runs sustained full GPU load (`OCCT 3D` / `FurMark`) and rapid transient-spike switching (`OCCT 3D Adaptive: Switch`) to screen PSU transient stability and PCIe link integrity.
- **Stage 6 — Combined CPU + GPU Power Load:** Runs `OCCT Power` (or simultaneous `y-cruncher` + `FurMark`) to validate combined thermal headroom, case airflow, and power delivery.
- **Stage 7 — GPU Driver Upgrade & Post-Reboot Verification:** Selects community-vetted WHQL-certified releases, verifies Authenticode signatures and publisher, performs a clean reboot, and re-runs stress and `LastBootUpTime`-window event audits.

## Bundled PowerShell 5.1 Scripts

Works immediately on a freshly installed Windows 10/11 PC with zero pre-installed Python, Node.js, or external PowerShell modules:

- [`win-hardware-test/scripts/baseline.ps1`](win-hardware-test/scripts/baseline.ps1) — Read-only OS, BIOS, CPU, RAM/ECC, GPU, PnP, storage SMART, lock-state (`LogonUI`), and Administrator check (`-Json` supported).
- [`win-hardware-test/scripts/check-events.ps1`](win-hardware-test/scripts/check-events.ps1) — Full-window System Event Log audit for all `WHEA-Logger` IDs, `Kernel-Power 41`, `BugCheck`, `nvlddmkm`, `amdkmdag`, and `Display 4101` (`-Since`, `-Until`, `-Json`).
- [`win-hardware-test/scripts/read-sensors.ps1`](win-hardware-test/scripts/read-sensors.ps1) — Recursive CPU, VRM, chipset, fan RPM, `+12V`, and GPU sensor reader via `LibreHardwareMonitorLib.dll` (`PawnIO`) and `nvidia-smi` (`-LhmPath`, `-Json`).
- [`win-hardware-test/scripts/install-wu-drivers.ps1`](win-hardware-test/scripts/install-wu-drivers.ps1) — Built-in Windows Update COM API driver installer with zero external modules; skips display drivers by default (`-ExcludeDisplay`, `-DryRun`, `-Json`).

## Installation

### Using `skills` CLI

```bash
npx skills add naelonambul/win-hardware-test
```

### Manual Symlink

```bash
git clone https://github.com/naelonambul/win-hardware-test.git
ln -s "$(pwd)/win-hardware-test/win-hardware-test" ~/.agents/skills/win-hardware-test
```

## Prerequisites

- **Primary — Local execution on Windows (Recommended):** As soon as Windows is installed and internet is connected, install Codex (or your coding agent) on the Windows PC and run it in an elevated Administrator terminal (for example, `codex --yolo`). No SSH setup is required.
- **Optional — Remote execution from another machine (e.g., macOS / Linux):**
  1. Enable **OpenSSH Server** (`sshd` set to automatic startup, firewall TCP 22 allowed).
  2. Connect with **Administrator** privileges (public-key auth for Administrators uses `C:\ProgramData\ssh\administrators_authorized_keys`).
- **Common requirements:** **Administrator** privileges, **internet access** (for `winget` and official vendor downloads), and optionally **BIOS `Restore on AC Power Loss: Power On`** with a smart plug for PSU-trip recovery.

## License

[MIT](LICENSE)
