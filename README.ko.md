# win-hardware-test

[English README](README.md)

새로 조립하거나 업그레이드한 PC, 또는 중고 부품(CPU·메인보드·GPU)을 넣은 **Windows + 외장 GPU PC**의 초기 안정성·발열·파워 순시 피크·드라이버 검증을 특정 하드웨어에 종속되지 않게 수행하는 에이전트 스킬입니다.

## AI 에이전트 바로 실행 (설치 없이 원샷 부트스트랩)

새로 설치한 Windows PC에서 `git`이나 `node` 없이 `codex --yolo` 등에 **`naelonambul/win-hardware-test` 여기 들어가서 그대로 해줘**라고 지시하면, 에이전트가 내장 PowerShell 5.1로 바로 레포를 받아 [`win-hardware-test/SKILL.md`](win-hardware-test/SKILL.md)와 번들 스크립트를 실행할 수 있습니다:

```powershell
$dst = "C:\Tools\hwcheck\win-hardware-test"
New-Item -ItemType Directory -Force "C:\Tools\hwcheck" | Out-Null
curl.exe -fSL -o "$env:TEMP\win-hardware-test.zip" https://github.com/naelonambul/win-hardware-test/archive/refs/heads/main.zip
Expand-Archive "$env:TEMP\win-hardware-test.zip" "$env:TEMP\wht" -Force
Copy-Item "$env:TEMP\wht\win-hardware-test-main\win-hardware-test" $dst -Recurse -Force
```

압축 해제 후 `C:\Tools\hwcheck\win-hardware-test\SKILL.md`를 읽고 `scripts\` 폴더의 PowerShell 스크립트로 절차를 진행합니다.

## 주요 검증 단계

- **Stage 0 — 사전 범위 정리 및 커뮤니티 사례 조사:** 부하를 걸기 전에 대상 CPU·메인보드·메모리(XMP/EXPO/ECC)·GPU·파워·드라이버의 알려진 이슈를 먼저 확인합니다.
- **선택 — 클린 설치(포맷) 전 백업 및 사후 복원:** OS 드라이브에만 있는 설정·스크립트·워크플로·SSH 키를 조사해 사용자에게 백업 항목과 저장 위치(보조 드라이브·USB·NAS 등)를 확인한 뒤 원본 유지 복사·검증 → 클린 OS에서 하드웨어 검증 → 검증 통과 후 복원까지 안내합니다.
- **Stage 1 — 읽기 전용 기준선 및 이벤트 로그 감사:** BIOS, CPU, 메모리/ECC, GPU/PCIe 링크, 스토리지 상태와 전체 구간 Windows 하드웨어 오류 로그(`WHEA-Logger` 전체 ID, `Kernel-Power 41`, `BugCheck`, GPU 리셋)를 점검합니다.
- **Stage 2 — 필수 드라이버 게이트 (부하 테스트 전 자동 점검):** `baseline.ps1`(`Motherboard`, `CPU`, `GPU`, `PresentDeviceIssues`)으로 메인보드·칩셋 드라이버 누락 여부와 구버전·이슈 GPU 드라이버를 점검합니다. GPU 드라이버가 이미 검증 버전과 일치(또는 유지 요청)하고 공식 메인보드·칩셋 드라이버가 설치되어 있으며 `PresentDeviceIssues`가 비어 있을 때만 바로 Stage 3로 넘어갑니다. 그 외에는 2단계 커뮤니티 회귀 검증으로 **안정 WHQL GPU 드라이버**와 **공식 메인보드 드라이버(칩셋·LAN/Wi-Fi/BT/오디오)**를 설치하고 나머지는 **Windows 순정 드라이버**를 유지합니다 (`install-wu-drivers.ps1`은 이후에도 `PresentDeviceIssues`에 오류·미해결 장치가 남을 때만 `-IncludePattern`으로 해당 드라이버만 폴백 설치). 설치 후 클린 재부팅 및 `PresentDeviceIssues` 재확인 후 다음 단계로 넘어갑니다.
- **Stage 3 — OCCT 설치 및 센서 확인:** `winget`으로 `OCCT Personal`(개인·비상업 용도 무료, 상업용 워크스테이션은 라이선스 버전 사용)을 설치해 내장 모니터링(CPU·VRM·칩셋·`+12V`·GPU) 기준선을 확인합니다 (CLI/JSON 로깅 필요 시 `PawnIO` + `read-sensors.ps1` 병행).
- **Stage 4 — CPU + 메인보드 단독 검증 (OCCT `CPU`):** 올코어 부하 및 코어 순환(중고 CPU의 저부하 `WHEA 18` 검출)과 VRM·칩셋 쿨링을 확인합니다.
- **Stage 5 — GPU + 파워 순시 피크 검증 (OCCT `3D Adaptive`):** `3D Adaptive (Switch)` 고속 전환 부하로 파워 트립 여부를 검증하고, `Steady`(고정 연속 부하) / `Variable`(가변 부하) 및 선택 `VRAM` 테스트를 수행합니다.
- **Stage 6 — CPU + GPU 복합 부하 (OCCT `Power`):** 동시 풀로드 상태의 케이스 쿨링·VRM/칩셋 온도·`+12V`(센서 노출 시)·전력 안정성을 확인합니다.
- **Stage 7 — GPU 드라이버 업그레이드 및 재부팅 후 재검증:** 커뮤니티 검증 WHQL 드라이버 선택 → 공식 패키지 Authenticode 서명·게시자 확인 → 클린 재부팅 → `LastBootUpTime` 기준 재검증을 수행합니다.

## 포함된 PowerShell 5.1 스크립트

Windows 10/11을 새로 설치한 직후 Python·Node.js·별도 모듈 없이 내장 PowerShell 5.1만으로 바로 실행할 수 있는 헬퍼 스크립트가 함께 들어 있습니다:

- [`win-hardware-test/scripts/baseline.ps1`](win-hardware-test/scripts/baseline.ps1) — OS, BIOS, CPU, 메모리/ECC, GPU, PnP, 스토리지 SMART, 잠금 화면(`LogonUI`), 관리자 권한 읽기 전용 기준선 수집 (`-Json` 지원)
- [`win-hardware-test/scripts/check-events.ps1`](win-hardware-test/scripts/check-events.ps1) — 부팅 시점(`LastBootUpTime`)부터 현재까지 전체 구간 `WHEA-Logger`(전체 ID 분류), `Kernel-Power 41`, `BugCheck`, `nvlddmkm`, `amdkmdag`, `Display 4101` 감사 (`-Since`, `-Until`, `-Json`)
- [`win-hardware-test/scripts/read-sensors.ps1`](win-hardware-test/scripts/read-sensors.ps1) — `LibreHardwareMonitorLib.dll`(`PawnIO`) 및 `nvidia-smi` 기반 CPU·VRM·칩셋·팬 RPM·`+12V`·GPU 센서 조회 (`-LhmPath`, `-Json`)
- [`win-hardware-test/scripts/install-wu-drivers.ps1`](win-hardware-test/scripts/install-wu-drivers.ps1) — 선택 폴백용 Windows 내장 Update COM API 드라이버 설치 스크립트 (GPU + 메인보드 드라이버 설치 후에도 `PresentDeviceIssues`에 오류·미해결 장치가 남을 때 `-IncludePattern`으로 해당 장치만 선택 설치; 기본값 `-ExcludeDisplay:$true`, `-DryRun`·`-Json` 지원)
- [`win-hardware-test/scripts/setup-remote-access.cmd`](win-hardware-test/scripts/setup-remote-access.cmd) + [`setup-remote-access.ps1`](win-hardware-test/scripts/setup-remote-access.ps1) — 클린 설치 직후 원격 접속 원클릭 세팅 스크립트 (Rufus 등으로 만든 Windows 설치 USB의 같은 폴더에 SSH 공개키 `.pub` 또는 `administrators_authorized_keys`와 함께 넣어두고 `.cmd`를 더블클릭하면 UAC 승격 후 부팅 시 `sshd` 자동 기동, TCP 22 방화벽, 관리자 키 ACL, PowerShell 5.1 기본 셸, AC 절전 해제·WoL, Pro 이상 RDP+NLA까지 자동 구성)

## 설치

### `skills` CLI 사용

```bash
npx skills add naelonambul/win-hardware-test
```

### 수동 심볼릭 링크

```bash
git clone https://github.com/naelonambul/win-hardware-test.git
ln -s "$(pwd)/win-hardware-test/win-hardware-test" ~/.agents/skills/win-hardware-test
```

## 사전 준비

- **기본(권장) — Windows PC 내부 로컬 실행:** Windows 설치 직후 인터넷만 연결되면 해당 PC에 Codex를 바로 설치해 관리자 터미널에서 `codex --yolo`로 실행합니다. 별도 OpenSSH 설정이 필요 없고, 데스크톱 잠금 없이 `OCCT`·`HWiNFO64` GUI도 함께 쓸 수 있습니다.
- **선택 — 외부 장비(Windows·macOS·Linux — 제어 PC OS별 자동 분기)에서 원격 실행:**
  - *제어 PC OS별 설치 USB 원스톱 준비:* USB를 꽂아 대상 외부 드라이브를 확인하고 사용자에게 원하는 로컬 계정명·호스트명(`WIN-<아이디>`)·로캘(번호 선택 목록, 기본 `en-US`)·비밀번호 방식을 입력받은 뒤, 공식 또는 사용자 보유 Windows 10/11 ISO를 제어 PC OS에 맞는 방식으로 굽습니다(**Windows**: **Rufus** — `GPT` / `UEFI (비 CSM)` / `NTFS`, Windows 사용자 환경 팝업에서 표시되는 경우 *온라인 Microsoft 계정 요구 제거*·*로컬 계정 만들기*·*지역 옵션 동일 설정*·*데이터 수집 비활성화*·*BitLocker 자동 암호화 비활성화* 체크, 최신 TPM/UEFI 보드는 표시 시 *TPM·보안 부팅 우회* 해제 / **macOS**: `diskutil` + `rsync` + `wimlib-imagex split` + `sources/$OEM$/$$/Panther/unattend.xml` 또는 **WinDiskWriter** / **Linux**: `WoeUSB-ng`·`wimsplit` + `unattend.xml`). 외부 PC에 SSH 키가 없으면 `ssh-keygen -t ed25519`로 생성한 다음, USB의 **메인 설치 볼륨**(`sources\`와 `setup.exe`가 있는 파티션 — Rufus의 작은 `UEFI_NTFS` 부트 파티션 제외)에 `remote-setup\` 폴더를 만들어 `scripts/setup-remote-access.cmd`, `scripts/setup-remote-access.ps1`, **공개키** 파일(`id_ed25519.pub` 또는 `administrators_authorized_keys` — 개인키 제외)을 함께 넣고 안전하게 추출합니다. 대상 PC에 Windows 설치가 끝나면 `setup-remote-access.cmd`를 **딱 1번** 더블클릭하는 것만으로 빈 비밀번호 터미널 설정, 방화벽·키 ACL·RDP·WoL·`WIN-<아이디>` 호스트명 변경, OpenSSH 설치(`InstallPending` 시 나머지를 모두 마친 뒤 부팅 시 1회성 `SYSTEM` 작업으로 `sshd`를 자동 기동하도록 예약하고 맨 마지막에 `Y/N` 재부팅 안내 — 재부팅 직후 두 번째 실행이나 로그인 없이 즉시 SSH 접속 가능)까지 한 번에 완료됩니다.
  - 수동 설정 시:
  1. Windows에 **OpenSSH Server** 설치 및 **부팅 시 자동 시작**(`sshd` `Automatic` — 로그인 전 접속 가능), `OpenSSH-Server-In-TCP` 인바운드 TCP/22 규칙 활성화(없으면 생성), `HKLM:\SOFTWARE\OpenSSH`의 `DefaultShell`(`REG_SZ`)을 PowerShell 5.1 전체 경로로 설정, AC 절전/최대절전 해제
  2. **관리자 권한** SSH 접속 (`C:\ProgramData\ssh\administrators_authorized_keys` 상속 해제 후 `BUILTIN\Administrators`·`SYSTEM`만 Full Control 부여) — *클린 설치 팁:* Rufus 등으로 만든 Windows 설치 USB에 공개키 파일(`.pub` 또는 `administrators_authorized_keys`)을 미리 넣어두면 포맷 직후 바로 복사해 적용할 수 있습니다.
  3. 대상 PC에 로컬 에이전트 없이 OCCT GUI(Stage 3~6)를 제어하려면: **Windows Pro/Enterprise/Education**(Home 에디션은 내장 RDP 호스트 미지원)에서 **원격 데스크톱(RDP, TCP 3389)** 을 켜고, 외부 PC에서 RDP 클라이언트(Windows 기본 **원격 데스크톱 연결 `mstsc.exe`**·**Windows App**, macOS **Windows App** + 화면 기록·손쉬운 사용 권한, Linux **Remmina**·**`xfreerdp`**)를 열어 사용자가 로그인한 뒤 **컴퓨터 유즈**로 OCCT를 조작하면서 OpenSSH로 센서·로그를 병행 수집
  4. 원격 기동/복구(보드·펌웨어 지원 시): 빠른 시작 해제(`HiberbootEnabled=0`), 유선 NIC 제조사별 S5 WoL 속성 적용(Intel: `EnablePME=1`·`EEELinkAdvertisement=0`/`*EEE=0`, Realtek: `S5WakeOnLan=1`·`*EEE=0`/`PowerSavingMode=0`, 공통 `-WakeOnMagicPacket` 및 매직 패킷 전용 깨우기), 그리고 BIOS에서 PCIe/LAN 깨우기 활성화(ASUS 기준 `Advanced → APM Configuration → Power On By PCI-E: Enabled` 등 보드별 동등 항목) 및 `ErP Ready: Disabled` 설정(비상 복구용으로 스마트 플러그 + BIOS AC 전원 복구 옵션 병행)
- **공통 조건:** **관리자 권한**, **인터넷 연결**(`winget` 및 공식 드라이버 다운로드용), *(선택)* 파워 트립 복구용 **BIOS `Restore on AC Power Loss: Power On`** + 스마트 플러그

## 라이선스

[MIT](LICENSE)
