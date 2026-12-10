# win-hardware-test

[English README](README.md)

새로 조립하거나 업그레이드한 PC, 또는 중고 부품(CPU·메인보드·GPU)을 넣은 **Windows + 외장 GPU PC**의 초기 안정성·발열·파워 순시 피크·드라이버 검증을 특정 하드웨어에 종속되지 않게 수행하는 에이전트 스킬입니다.

## 주요 검증 단계

- **Stage 0 — 사전 범위 정리 및 커뮤니티 사례 조사:** 부하를 걸기 전에 대상 CPU·메인보드·메모리(XMP/EXPO/ECC)·GPU·파워·드라이버의 알려진 이슈를 먼저 확인합니다.
- **Stage 1 — 읽기 전용 기준선 및 이벤트 로그 감사:** BIOS, CPU, 메모리/ECC, GPU/PCIe 링크, 스토리지 상태와 전체 구간 Windows 하드웨어 오류 로그(`WHEA-Logger` 전체 ID, `Kernel-Power 41`, `BugCheck`, GPU 리셋)를 점검합니다.
- **Stage 2 — 실제 센서 활성화:** Windows 11 잠금 화면·CLI 환경에서도 서명된 커널 센서 백엔드(`PawnIO` + `LibreHardwareMonitorLib.dll`)로 CPU·VRM·칩셋 온도 및 팬 RPM을 읽고, 정상 `0`값(제로팬 등)과 누락 센서를 구분합니다.
- **Stage 3 — CPU + 메인보드 단독 검증 (GPU 유휴):** 올코어 지속 부하 + 물리 코어별 어피니티 부스트/유휴 순환(중고 CPU의 저부하 `WHEA 18` 검출)과 VRM·칩셋 쿨링을 확인합니다.
- **Stage 4 — GPU + 파워 순시 피크 검증:** 연속 풀로드 및 동기화 기반 초고속 스위치 부하(`0% ↔ 100%`)로 파워 트립 여부와 PCIe 링크 유지를 검증합니다.
- **Stage 5 — CPU + GPU 복합 부하:** 동시 풀로드 상태에서 케이스 쿨링·VRM/칩셋 온도·전력 안정성을 확인합니다.
- **Stage 6 — GPU 드라이버 업그레이드 및 재부팅 후 재검증:** 커뮤니티 검증 WHQL 드라이버 선택 → 공식 패키지 Authenticode 서명·게시자 확인 → 클린 재부팅 → `LastBootUpTime` 기준 재검증을 수행합니다.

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

- **Windows PC 내부에서 직접 실행:** 관리자 권한 세션에서 바로 실행 (SSH 불필요).
- **외부 장비(Mac 등)에서 원격 실행:**
  1. Windows에 **OpenSSH Server** 설치·자동 시작(`sshd`) 및 방화벽 22번 포트 허용
  2. **관리자 권한** SSH 접속 (관리자 공개키 인증은 `C:\ProgramData\ssh\administrators_authorized_keys` 사용)
  3. **인터넷 연결** (`winget` 및 공식 드라이버 다운로드용)
  4. *(선택)* 원격 파워 트립 복구용 **BIOS `Restore on AC Power Loss: Power On`** + 스마트 플러그

## 라이선스

[MIT](LICENSE)
