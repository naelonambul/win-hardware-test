---
name: win-hardware-test
description: Hardware-agnostic Windows PC bring-up, stability, thermal, PSU transient, and GPU driver verification workflow for newly assembled, upgraded, or used-parts desktop and workstation builds with a discrete GPU. Use when checking a new or rebuilt Windows PC, validating used CPUs/motherboards/GPUs, testing PSU transient-spike stability, auditing Windows hardware error logs, or upgrading and re-verifying GPU drivers.
---

# Windows PC & GPU Bring-Up Verification

Use this workflow to verify any newly assembled, upgraded, or used-parts Windows PC with a discrete GPU—without assuming specific vendors, models, or hostnames.

## Execution Modes & Prerequisites

Designed to run immediately on a **freshly installed Windows 10/11 PC** as soon as internet is connected—no pre-installed Python, Node.js, or extra PowerShell modules are required. Built-in Windows PowerShell 5.1 helper scripts are bundled in `scripts/`:
- `scripts/baseline.ps1` (`-Json`): read-only platform, BIOS, CPU, RAM/ECC, GPU, PnP, storage SMART, lock-state (`LogonUI`), and admin check.
- `scripts/check-events.ps1` (`-Since`, `-Until`, `-Json`): full-window Windows System Event Log audit (all `WHEA-Logger` IDs, `Kernel-Power 41`, `BugCheck`, `nvlddmkm`, `amdkmdag`, `Display 4101`), defaulting to `LastBootUpTime` through now.
- `scripts/read-sensors.ps1` (`-LhmPath`, `-Json`): recursive CPU/VRM/chipset/fan/`+12V`/GPU telemetry via `LibreHardwareMonitorLib.dll` (`PawnIO`) and `nvidia-smi`.
- `scripts/install-wu-drivers.ps1` (`-ExcludeDisplay`, `-DryRun`, `-Json`): installs missing WHQL drivers via Windows' built-in Update COM API (`Microsoft.Update.Session`) with zero external modules; excludes Display/GPU drivers by default so a vetted GPU driver is not overwritten.

Execution modes:
1. **Primary — Local Windows session (Recommended):** Once Windows is installed and internet is connected, run the agent directly on the Windows PC in an elevated Administrator terminal (for example, `codex --yolo`). No SSH setup is needed, and an unlocked desktop also allows optional GUI tools (`OCCT`, `HWiNFO64`).
2. **Optional — Remote over OpenSSH:** If driving the PC from another machine (e.g., macOS/Linux), install and start **OpenSSH Server** (`sshd` set to automatic startup, firewall TCP 22 allowed) with Administrator access (Windows OpenSSH Administrator public-key logins use `C:\ProgramData\ssh\administrators_authorized_keys` with restricted ACLs).

Common prerequisites:
- **Administrator privileges:** Required for kernel sensor drivers, full Event Log queries, and silent driver installation; Administrators also hold the `Shut down the system` right needed for clean reboots by default.
- **Internet access:** Required for `winget` / PowerShell downloads of sensors (`namazso.PawnIO`, `LibreHardwareMonitor`), portable stress tools (`y-cruncher`, `FurMark` / `OCCT`, or a portable GPU compute runtime if none is installed), and official GPU drivers.
- *(Optional, for PSU-trip recovery)* **BIOS `Restore on AC Power Loss: Power On`** paired with a remotely controllable smart plug.

## Core Principles

1. **Research before stressing.** Search recent community reports (vendor forums, hardware subreddits, release notes) for known failure modes of the target CPU, motherboard, memory (XMP/EXPO/ECC), GPU, PSU, and current GPU driver release before stressing or updating drivers.
2. **Isolate subsystems before combining.** Run read-only baseline checks first, then CPU + motherboard alone (GPU idle), then GPU + PSU (sustained and rapid step loads), and finally combined CPU + GPU load.
3. **Validate sensors before trusting readings.** Confirm sensor identity, units, plausibility, and response under load. Distinguish a valid `0` (such as GPU fan-stop at idle) from blocked or missing telemetry, and mark any unavailable metric (such as `+12V` rail droop or sub-millisecond transients) as explicitly unverified.
4. **Reboot after driver changes (with checkpoint & resume).** After installing or changing GPU or chipset drivers, perform a clean Windows reboot before running final stress tests, and audit the System Event Log across the entire post-reboot window (`LastBootUpTime` through teardown). Before rebooting in a **local** session, save a checkpoint file (`C:\Tools\hwcheck\state.json` with completed stages, installed driver versions, and pre-reboot timestamp) and tell the user to reboot and resume via `codex resume --last --yolo` (or a new elevated session pointing to `C:\Tools\hwcheck\state.json`); never silently kill your own local session without saving state. On startup, if `C:\Tools\hwcheck\state.json` already exists and `LastBootUpTime` is newer than the checkpoint timestamp, verify the active drivers and resume directly from the next stage.
5. **Make remote execution safely bounded.** Never bypass the Windows lock screen (`LogonUI`). Give every load test a **host-local deadline** that terminates its entire worker tree and persists telemetry locally on the Windows host. If SSH drops during load, stop immediately—do not retry-loop—and treat the outcome as **unknown** until boot history or out-of-band telemetry confirms whether a reset, PSU trip, or network drop occurred. (Note: Wake-on-LAN alone cannot reset a hung host.)
6. **Keep inventory and verification separate.** Maintain static system/hardware inventory separately from dated verification logs and open test items. Keep temporary test tools and logs inside one dedicated scratch folder (for example, `C:\Tools\hwcheck`).

## Workflow

### Stage 0: Scope & Community Triage
- Identify which parts are new, used, or already verified (for example, skip long memory burn-in if RAM already passed integrity testing, and prioritize newly swapped components).
- Search community cases for the exact hardware pairing:
  - **Used CPUs:** low-load / single-core boost / C-state transition crashes (`WHEA-Logger` Event ID 18) that often pass flat all-core tests.
  - **Used motherboards:** chipset fan seizure or overheating, VRM thermals, ECC/dual-channel training, PCIe link downgrades, NIC/USB dropouts, and leftover BIOS overclocking/undervolting settings.
  - **Discrete GPUs + PSUs:** microsecond transient power spikes triggering PSU shutdowns during `0% ↔ 100%` load jumps, cable topology requirements, and power-limit/undervolt mitigations.
  - **GPU drivers:** known regressions in the latest release (stuttering, black screens, display wake issues, background disk writes) versus community-vetted stable releases for the GPU vendor's appropriate driver track (e.g., Studio vs. Game Ready for NVIDIA, PRO Edition vs. Adrenalin for AMD, or Intel Arc Graphics, preferring WHQL-certified releases).
- Stop non-essential workloads (VMs, local AI servers, heavy background sync) before starting tests.

### Optional: Clean OS Reinstall (Pre-Format Backup & Post-Format Restore)
When the user plans to format and clean-install Windows on the OS drive before or as part of bring-up:
1. **Inventory OS-drive-only items:** List top-level OS-drive folders, installed applications (`winget list --disable-interactivity`), SSH keys and authorized keys (`C:\ProgramData\ssh\administrators_authorized_keys`, `%USERPROFILE%\.ssh`), custom launcher/automation scripts, project configs/workflows, and VM/lab definitions. Distinguish what lives only on the OS drive from data already stored on secondary drives or a NAS.
2. **Confirm with the user before copying:** Present the inventory and explicitly ask the user:
   - Which items to back up (and which large, already-archived weights or caches can be skipped).
   - Where to place the backup (e.g., a secondary internal drive, external USB drive, or network share/NAS).
3. **Copy and verify (non-destructive):** Copy the approved items into a timestamped backup folder without deleting originals, then verify the copied directory listing and file sizes before the user starts formatting.
4. **Post-format SSH bring-up & clean-OS verification:** After the clean Windows install, enable OpenSSH Server (`sshd`). If using remote SSH, ask for explicit user approval before restoring `C:\ProgramData\ssh\administrators_authorized_keys`, then disable ACL inheritance on that file, grant Full Control to `BUILTIN\Administrators` and `SYSTEM` only, and verify the resulting ACL (`icacls`). Run **Stage 1–6** (including the mandatory **Stage 2** driver gate, and **Stage 7** only when a later driver upgrade is requested) on the clean OS before reinstalling heavy third-party apps so hardware and driver stability are validated without software clutter.
5. **Restore after verification passes:** With user confirmation, restore the backed-up scripts, workflows, and configs, and re-link any VMs or large data archives kept on secondary drives.

### Stage 1: Read-Only Baseline & Event Log Audit
Copy and run `scripts/baseline.ps1` and `scripts/check-events.ps1` (or collect the equivalent fields directly) to capture a strictly read-only snapshot and record the exact start timestamp and `LastBootUpTime` before loading the system. **Fail fast on elevation:** if `IsAdministrator` is `false`, stop before Stage 2 and instruct the user to restart the agent in an **elevated Administrator terminal** (for example, Run as Administrator → `codex --yolo`):
- **Platform & BIOS:** Windows edition/build, `LastBootUpTime`, motherboard model (`Win32_BaseBoard`), BIOS version/date (`Win32_BIOS`), CPU model/physical cores/logical threads (`Win32_Processor`).
- **Memory & ECC:** DIMM slots, capacity, configured speed, and data/total width (`Win32_PhysicalMemory`). Report **firmware-advertised ECC capability** (`Win32_PhysicalMemoryArray.MemoryErrorCorrection`) separately from **verified runtime ECC operation** (such as Windows WHEA corrected-memory reporting).
- **GPU & PCIe:** GPU model, driver version/date (`Win32_VideoController` + vendor CLI such as `nvidia-smi`), idle power/P-state, default/min/max power limits, and current vs. max PCIe generation and lane width.
- **Devices & Storage:** Any non-OK present PnP devices (`Get-PnpDevice`); disk health, temperature, wear, and uncorrected errors (`Get-PhysicalDisk`, `Get-StorageReliabilityCounter`).
- **Full-Window Event Logs:** Query **all** `WHEA-Logger` events in the System log (do not filter out corrected PCIe events such as ID 17) and classify them afterward, alongside `Kernel-Power` (ID 41), `BugCheck`, and GPU driver resets (`nvlddmkm`, `amdkmdag`, `Display` 4101).

### Stage 2: Mandatory Driver Gate (Before Any Stress Test)
**Hard rule: Do NOT proceed to stress tests (Stages 4–6) while the GPU is on `Microsoft Basic Display Adapter` or an older Windows-Update driver than the current community-vetted stable WHQL release, or while motherboard/chipset/device drivers are missing.**
1. Inspect `scripts/baseline.ps1` output (`GPU`, `Nvidia`/vendor CLI, `PresentDeviceIssues`) and run `scripts/install-wu-drivers.ps1 -DryRun` to check for missing drivers.
2. **Step A — Autonomously vet & install the stable GPU driver first:** Do **not** assume an existing vendor GPU driver is current—fresh Windows 11 installs automatically pull an older driver via Windows Update. Also do **not** blindly pick the newest release. Run a **two-step community check** for the detected GPU architecture before choosing a version:
   - **Check 1 (Candidate & rollback consensus):** Search community threads (e.g., `r/nvidia`, `r/AMDHelp`, `r/IntelArc`, vendor forums) for the best stable WHQL driver and common rollback targets for the detected GPU family.
   - **Check 2 (Mandatory regression check on the candidate):** Explicitly search for `"<candidate_version>" issues OR "black screen" OR stutter OR TDR OR rollback` on community forums. If the newest release or branch has widespread unresolved regressions (black screens, TDR resets, video freezes, stuttering, display-wake failures, or voltage/curve bugs), **reject it automatically** and step back to the newest WHQL-certified release that passes the regression check and is cited as a stable fallback.
   - Unless the currently installed GPU driver **already matches** that vetted stable WHQL release (or the user explicitly asks to keep the current version), install the vetted WHQL release first (preferring a verified local backup installer if the exact vetted version is already staged, otherwise downloading from the official vendor domain; verify Authenticode status `Valid` and expected publisher, run `Unblock-File` on downloaded `.exe` installers if needed, then install silently).
3. **Step B — Install remaining drivers via Windows Update COM API:** If `PresentDeviceIssues` is non-empty or `install-wu-drivers.ps1 -DryRun` finds missing chipset, LAN/Wi-Fi, Bluetooth, audio, or peripheral WHQL drivers, run `scripts/install-wu-drivers.ps1` (which keeps `-ExcludeDisplay:$true` by default so Windows Update does not downgrade or overwrite the vetted GPU driver just installed).
4. **Step C — Clean reboot & resume handoff before stress testing:** If Step A or Step B installed any driver:
   - Write `C:\Tools\hwcheck\state.json` recording the pre-reboot timestamp, installed driver version(s), and `next_stage: "Stage 3"`.
   - **Local session:** Do not silently terminate your own terminal. Instruct the user to reboot Windows now, then reopen an elevated Administrator terminal and run `codex resume --last --yolo` (or start `codex --yolo` and say "continue `win-hardware-test`") so the workflow automatically resumes at Stage 3 after verifying the new `LastBootUpTime`.
   - **Remote SSH session:** Reboot cleanly (`shutdown /r /t 5`), wait for SSH to return, confirm the new `LastBootUpTime` and active drivers via `scripts/baseline.ps1`, and continue directly to Stage 3.
5. **Only skip to Stage 3** when the GPU driver already matches the vetted stable WHQL release and no motherboard/device drivers are missing.

### Stage 3: Enable Real Hardware Sensors
- Confirm the session has Administrator privileges (`[Security.Principal.WindowsPrincipal]`).
- **Headless/CLI (works even when the desktop is locked):** Standard WMI rarely exposes CPU/VRM/chipset sensors, and depending on driver version and Windows 11 security settings (such as HVCI / Memory Integrity), legacy `WinRing0` drivers may be blocked and return blank/zero readings. Install a signed kernel sensor backend (such as `namazso.PawnIO` via `winget`) paired with a compatible `LibreHardwareMonitorLib.dll` build, then run `scripts/read-sensors.ps1 -LhmPath <dir>` to read CPU package/die temp, package power, core clocks, VRM temp, chipset temp, chipset fan RPM, and `+12V` voltage.
- **Interactive GUI (unlocked desktop only):** When the desktop is unlocked (`LogonUI` not active), `HWiNFO64` or `OCCT` (which bundles monitoring) can expose additional channels (`+12V`, hotspots) and interactive 3D tests. If `LogonUI` is active, stay in CLI mode.
- Record the idle baseline for all validated sensors before applying any load.

### Stage 4: CPU & Motherboard Standalone (GPU Idle)
Keep the GPU idle to isolate CPU, cooler, VRM, and chipset behavior. Abort immediately on any computation/verification error, cooling/fan failure, or sustained temperature exceeding the CPU/board safe limit.
1. **All-core sustained load (5–10 min):** Run a heavy multi-threaded compute test (`y-cruncher`, `Prime95`, or deterministic multi-thread compute) with a host-local timeout. Sample CPU temp, package power, clocks, VRM temp, chipset temp, and chipset fan RPM every 20–30 s. Check for thermal throttling or fan stagnation.
2. **Per-core boost & idle-entry cycle:** Map affinity to each **physical core** (accounting for SMT siblings) and run a short compute burst followed by a brief idle pause (for example, 20 s load + 3 s idle) across all physical cores. Verify deterministic output accuracy. Note that brief pauses create an opportunity for idle-state entry; only residency counters confirm which C-states were reached.
3. **Checkpoint Event Log:** Query all `WHEA-Logger` and `Kernel-Power 41` events immediately after Stage 4 before moving to the GPU.

### Stage 5: GPU & PSU Transient Verification
Keep the GPU at its default power limit unless the user explicitly requests a reduced limit first. Abort immediately on compute errors, driver resets, fan failure, or unsafe GPU temperatures.
1. **Sustained full GPU load (3–5 min):** Run continuous heavy GPU compute or 3D load targeting the card's default power limit (for example, CUDA/DirectML/OpenCL FP16/FP32 GEMM or `OCCT 3D`) with a host-local timeout. Sample GPU temp, power draw, fan %, clocks, throttle reasons, and PCIe link gen/width every 15 s.
2. **Rapid step / transient-spike load (3–5 min):**
   - **CLI (headless):** Alternate ~150–250 ms of 100% GPU compute bursts with ~150–250 ms of idle (`0% ↔ 100%`) for 400+ cycles. Always synchronize/drain queued GPU work **before** timing the idle interval, and report the **achieved burst/idle cadence**.
   - **GUI (unlocked desktop):** `OCCT 3D Adaptive` in `Switch` mode (and optionally `Variable` mode and `VRAM` test) provides sub-second 3D pipeline transitions.
   - Note that multi-second software telemetry (15 s intervals) is a short stability screen; it cannot resolve sub-millisecond rail droop or definitively diagnose a PSU protection trip.
3. **If a shutdown or trip occurs:** Follow the PSU and GPU manuals to verify the recommended power connector and cable topology, then re-test with a stepped power limit (e.g., 85–90% TDP) or undervolt to establish the stable operating boundary.

### Stage 6: Combined CPU + GPU Power Load (5 min)
- Run full multi-thread CPU load and continuous full GPU load simultaneously for 5 minutes with host-local deadlines and the same abort criteria (compute error, cooling failure, unsafe temperature).
- Sample CPU temp/power/clocks, VRM temp, chipset temp/fan RPM, `+12V` (if available), and GPU temp/power/fan/clocks/PCIe every 20 s.
- Confirm case airflow handles combined heat (especially chipset and VRM temps under GPU exhaust) without thermal throttling, PCIe link downgrade, or instability.

### Stage 7: GPU Driver Upgrade & Post-Reboot Verification (When Requested)
1. Run the same **two-step community check** from Stage 2 Step A (find candidate + mandatory regression/rollback check on that exact version) to pick a vetted WHQL-certified driver release for the GPU vendor's appropriate track (for example, Studio or proven Game Ready on NVIDIA, PRO Edition or Adrenalin on AMD, or Intel Arc Graphics), automatically rejecting brand-new releases with active widespread regressions.
2. Download only from the official vendor domain and verify both `Get-AuthenticodeSignature` status (`Valid`) **and** the expected publisher. Confirm exact silent switches and success/reboot exit codes against the specific installer package before running it.
3. **Reboot cleanly** after installation completes.
4. Once back online, confirm the active driver version, idle state, and GPU compute runtime (CUDA/DirectML/OpenCL), then re-run **Stage 5 (rapid switch)** and **Stage 6 (combined load)** and audit the Windows System Event Log from **`LastBootUpTime`** through teardown.

## Teardown & Reporting

Always verify before finishing:
- All stress worker processes have exited, CPU utilization is back to idle, and GPU has returned to its idle P-state (`P8` / low power).
- Event logs are queried with explicit start/end timestamps and `LastBootUpTime`.

Deliver a concise report containing:
1. **Stage-by-stage Pass / Partial / Fail / Unknown table** with exact durations, achieved switch cadence, and cycle counts.
2. **Idle vs. Loaded metrics table** (CPU temp/power/clocks, VRM, chipset temp & fan RPM, `+12V` if available, GPU temp/power/fan/clocks/PCIe).
3. **Full Event Log counts and classifications** (all `WHEA-Logger` IDs, `Kernel-Power 41`, `BugCheck`, GPU resets).
4. **Explicit open / unverified items** (for example, long-term multi-day idle stability, unexposed `+12V` voltage droop, sub-millisecond oscilloscope transients, runtime ECC verification vs. firmware advertisement, or untested remote power-cycle recovery).
