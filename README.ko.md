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
- **Stage 2 — 필수 드라이버 게이트 (부하 테스트 전 자동 점검):** `baseline.ps1`과 `install-wu-drivers.ps1 -DryRun`으로 미설치·기본(inbox) GPU/보드 드라이버를 확인합니다. 누락된 경우 **부하 테스트로 넘어가지 않고** 커뮤니티 검증 WHQL GPU 드라이버를 먼저 설치한 뒤, 나머지 칩셋·네트워크·블루투스·오디오 드라이버를 Windows 내장 Update COM API(`install-wu-drivers.ps1`, 기본값으로 디스플레이 드라이버 제외)로 설치하고 클린 재부팅을 요구합니다.
- **Stage 3 — 실제 센서 활성화:** Windows 11 잠금 화면·CLI 환경에서도 서명된 커널 센서 백엔드(`PawnIO` + `LibreHardwareMonitorLib.dll`)로 CPU·VRM·칩셋 온도 및 팬 RPM을 읽고, 정상 `0`값(제로팬 등)과 누락 센서를 구분합니다.
- **Stage 4 — CPU + 메인보드 단독 검증 (GPU 유휴):** 올코어 지속 부하 + 물리 코어별 어피니티 부스트/유휴 순환(중고 CPU의 저부하 `WHEA 18` 검출)과 VRM·칩셋 쿨링을 확인합니다.
- **Stage 5 — GPU + 파워 순시 피크 검증:** 표준 GPU 부하 툴(`OCCT 3D` / `FurMark`) 연속 풀로드와 `OCCT 3D Adaptive (Switch)` 고속 전환 부하로 파워 트립 여부와 PCIe 링크 유지를 검증합니다.
- **Stage 6 — CPU + GPU 복합 부하:** `OCCT Power` (또는 `y-cruncher` + `FurMark` 동시 실행)로 동시 풀로드 상태의 케이스 쿨링·VRM/칩셋 온도·전력 안정성을 확인합니다.
- **Stage 7 — GPU 드라이버 업그레이드 및 재부팅 후 재검증:** 커뮤니티 검증 WHQL 드라이버 선택 → 공식 패키지 Authenticode 서명·게시자 확인 → 클린 재부팅 → `LastBootUpTime` 기준 재검증을 수행합니다.

## 포함된 PowerShell 5.1 스크립트

Windows 10/11을 새로 설치한 직후 Python·Node.js·별도 모듈 없이 내장 PowerShell 5.1만으로 바로 실행할 수 있는 헬퍼 스크립트가 함께 들어 있습니다:

- [`win-hardware-test/scripts/baseline.ps1`](win-hardware-test/scripts/baseline.ps1) — OS, BIOS, CPU, 메모리/ECC, GPU, PnP, 스토리지 SMART, 잠금 화면(`LogonUI`), 관리자 권한 읽기 전용 기준선 수집 (`-Json` 지원)
- [`win-hardware-test/scripts/check-events.ps1`](win-hardware-test/scripts/check-events.ps1) — 부팅 시점(`LastBootUpTime`)부터 현재까지 전체 구간 `WHEA-Logger`(전체 ID 분류), `Kernel-Power 41`, `BugCheck`, `nvlddmkm`, `amdkmdag`, `Display 4101` 감사 (`-Since`, `-Until`, `-Json`)
- [`win-hardware-test/scripts/read-sensors.ps1`](win-hardware-test/scripts/read-sensors.ps1) — `LibreHardwareMonitorLib.dll`(`PawnIO`) 및 `nvidia-smi` 기반 CPU·VRM·칩셋·팬 RPM·`+12V`·GPU 센서 조회 (`-LhmPath`, `-Json`)
- [`win-hardware-test/scripts/install-wu-drivers.ps1`](win-hardware-test/scripts/install-wu-drivers.ps1) — 외부 모듈 없이 Windows 내장 Update COM API로 누락된 WHQL 드라이버 일괄 설치 (기본값으로 디스플레이 드라이버 제외, `-ExcludeDisplay`, `-DryRun`, `-Json`)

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
- **선택 — 외부 장비(Mac 등)에서 원격 실행:**
  1. Windows에 **OpenSSH Server** 설치·자동 시작(`sshd`) 및 방화벽 22번 포트 허용
  2. **관리자 권한** SSH 접속 (관리자 공개키 인증은 `C:\ProgramData\ssh\administrators_authorized_keys` 사용)
- **공통 조건:** **관리자 권한**, **인터넷 연결**(`winget` 및 공식 드라이버 다운로드용), *(선택)* 파워 트립 복구용 **BIOS `Restore on AC Power Loss: Power On`** + 스마트 플러그

## 라이선스

[MIT](LICENSE)
