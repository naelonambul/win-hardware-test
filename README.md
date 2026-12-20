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
- **Stage 2 — Mandatory Driver Gate (Before Stress Testing):** Checks `baseline.ps1` (`Motherboard`, `CPU`, `GPU`, `PresentDeviceIssues`) for missing motherboard/chipset drivers and outdated/regressed GPU drivers. Skips directly to Stage 3 only when the GPU driver already matches the vetted release (or is kept by request), official motherboard/chipset drivers are installed, and `PresentDeviceIssues` is empty; otherwise installs the vetted WHQL GPU driver (via a two-step community regression check) and official motherboard drivers (chipset, LAN/Wi-Fi/BT/audio), leaves all other devices on stock Windows inbox drivers (using `install-wu-drivers.ps1` only as fallback for unresolved `PresentDeviceIssues`), requires a clean reboot, and re-verifies `PresentDeviceIssues` before stressing.
- **Stage 3 — Install OCCT & Verify Sensors:** Installs `OCCT Personal` (free for personal/non-commercial use; use a licensed edition for commercial workstations) via `winget` for built-in HWiNFO-based CPU/VRM/chipset/`+12V`/GPU monitoring (plus optional `PawnIO` + `read-sensors.ps1` for CLI/JSON logging).
- **Stage 4 — CPU & Motherboard Standalone (OCCT `CPU`):** Runs all-core load and per-core cycling (catching low-load `WHEA 18` errors on used CPUs) while checking VRM and chipset cooling.
- **Stage 5 — GPU & PSU Transient Verification (OCCT `3D Adaptive`):** Runs `3D Adaptive: Switch` (sub-second PSU transient screening), `Steady` (sustained load) / `Variable` (ramped load), and optional `VRAM` test.
- **Stage 6 — Combined CPU + GPU Power Load (OCCT `Power`):** Validates combined thermal headroom, case airflow, validated `+12V` readings (if exposed), and power delivery.
- **Stage 7 — GPU Driver Upgrade & Post-Reboot Verification:** Selects community-vetted WHQL-certified releases, verifies Authenticode signatures and publisher, performs a clean reboot, and re-runs stress and `LastBootUpTime`-window event audits.

## Bundled PowerShell 5.1 Scripts

Works immediately on a freshly installed Windows 10/11 PC with zero pre-installed Python, Node.js, or external PowerShell modules:

- [`win-hardware-test/scripts/baseline.ps1`](win-hardware-test/scripts/baseline.ps1) — Read-only OS, BIOS, CPU, RAM/ECC, GPU, PnP, storage SMART, lock-state (`LogonUI`), and Administrator check (`-Json` supported).
- [`win-hardware-test/scripts/check-events.ps1`](win-hardware-test/scripts/check-events.ps1) — Full-window System Event Log audit for all `WHEA-Logger` IDs, `Kernel-Power 41`, `BugCheck`, `nvlddmkm`, `amdkmdag`, and `Display 4101` (`-Since`, `-Until`, `-Json`).
- [`win-hardware-test/scripts/read-sensors.ps1`](win-hardware-test/scripts/read-sensors.ps1) — Recursive CPU, VRM, chipset, fan RPM, `+12V`, and GPU sensor reader via `LibreHardwareMonitorLib.dll` (`PawnIO`) and `nvidia-smi` (`-LhmPath`, `-Json`).
- [`win-hardware-test/scripts/install-wu-drivers.ps1`](win-hardware-test/scripts/install-wu-drivers.ps1) — Optional fallback Windows Update COM API driver installer (zero external modules; supports `-IncludePattern "<regex>"` to install only a specific unresolved device without touching healthy drivers, `-DryRun`, `-Json`, and `-ExcludeDisplay:$true` by default).
- [`win-hardware-test/scripts/setup-remote-access.cmd`](win-hardware-test/scripts/setup-remote-access.cmd) + [`setup-remote-access.ps1`](win-hardware-test/scripts/setup-remote-access.ps1) — Double-clickable one-shot remote-access setup for freshly installed Windows 10/11 PCs (place beside your SSH `.pub` or `administrators_authorized_keys` file on a Rufus/Windows installer USB; double-click to self-elevate and configure boot-time `sshd`, TCP 22 firewall, admin key ACL, PowerShell 5.1 `DefaultShell`, AC sleep/WoL, and RDP with NLA on Pro/Enterprise/Education).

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
- **Optional — Remote execution from another machine (Windows, macOS, or Linux — OS-aware USB & RDP flow):**
  - *End-to-end installer USB prep (adapts to the controller OS):* Confirm the exact external USB drive before erasing, ask the user for their desired local username, hostname (`WIN-<username>`), locale (numbered list, defaulting to `en-US`), and password preference, prepare an official or user-provided Windows 10/11 ISO, and flash it using the controller OS's native tool (**Rufus** on Windows — `GPT` / `UEFI (non-CSM)` / `NTFS`, with *Remove online Microsoft account* when shown, *Create local account*, *Regional options*, *Disable data collection*, and *Disable BitLocker automatic encryption* checked in the Windows User Experience popup, leaving the TPM/Secure Boot bypass unchecked when shown on modern boards; **`diskutil` + `rsync` + `wimlib-imagex split`** + `sources/$OEM$/$$/Panther/unattend.xml` or **WinDiskWriter** on macOS; **`WoeUSB-ng` / `wimsplit`** + `unattend.xml` on Linux). Generate an SSH keypair (`ssh-keygen -t ed25519`) if the controller does not have one yet, copy `scripts/setup-remote-access.cmd`, `scripts/setup-remote-access.ps1`, and the **public** key file (`id_ed25519.pub` or `administrators_authorized_keys` — never the private key) into `remote-setup\` on the **main installer volume** (the partition containing `sources\` and `setup.exe`, never a tiny `UEFI_NTFS` boot partition), and safely eject. Right after Windows finishes installing on the target PC, double-click `setup-remote-access.cmd` once to set the local password interactively in the terminal (if blank), configure firewall/ACL/RDP/WoL and `WIN-<username>` rename, install/enable OpenSSH (if FoD enters `InstallPending`, it finishes all remaining setup, schedules a one-shot boot task to start `sshd`, and prompts `Y/N` to reboot at the very end—ready for passwordless SSH immediately after that single reboot with no second run).
  - Or configure manually:
  1. Enable **OpenSSH Server** (`sshd` set to `Automatic` boot-time startup before desktop logon, `OpenSSH-Server-In-TCP` firewall rule enabled or created for inbound TCP/22, `DefaultShell` `REG_SZ` value under `HKLM:\SOFTWARE\OpenSSH` set to PowerShell 5.1, and AC sleep/hibernate timeouts disabled).
  2. Connect with **Administrator** privileges (`C:\ProgramData\ssh\administrators_authorized_keys` with inheritance disabled and Full Control granted only to `BUILTIN\Administrators` and `SYSTEM`). *Tip for clean installs:* pre-stage your SSH public key file on the Windows installation USB (e.g., created with Rufus) so you can copy it directly right after setup.
  3. For OCCT GUI stress tests (Stages 3–6) without installing an agent locally on the target PC: on **Windows Pro/Enterprise/Education** (Windows Home lacks the built-in RDP host), enable **Remote Desktop (RDP, TCP 3389)** on the target PC, open an RDP client from the controller PC (built-in **Remote Desktop Connection `mstsc.exe`** or **Windows App** on Windows; **Windows App** on macOS with Screen Recording & Accessibility permissions; **Remmina** or **`xfreerdp`** on Linux), have the user sign in, and drive OCCT via computer use while running sensor/log scripts over OpenSSH.
  4. For remote wake/recovery (where firmware supports it): disable Fast Startup (`HiberbootEnabled=0`), arm the wired NIC with vendor-aware S5 WoL settings (Intel: `EnablePME=1` and `EEELinkAdvertisement=0`/`*EEE=0`; Realtek: `S5WakeOnLan=1` and `*EEE=0`/`PowerSavingMode=0`; plus `-WakeOnMagicPacket` and magic-packet-only wake), and in BIOS enable PCIe/LAN wake (`Advanced → APM Configuration → Power On By PCI-E: Enabled` on ASUS or the board's equivalent) while setting `ErP Ready: Disabled` (keep a smart plug + BIOS AC power-loss restore as fallback).
- **Common requirements:** **Administrator** privileges, **internet access** (for `winget` and official vendor downloads), and optionally **BIOS `Restore on AC Power Loss: Power On`** with a smart plug for PSU-trip recovery.

## License

[MIT](LICENSE)
