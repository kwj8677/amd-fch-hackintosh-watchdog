# OpenCore용 AMD FCH 워치독

[![MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE) [![UEFI x64](https://img.shields.io/badge/UEFI-x64-555)](docs/architecture.md)

[English](README.md) · [v1.0.0](CHANGELOG.md) · [MIT](LICENSE) · [실측 기록](docs/evidence.md)

윈도우에서 정상 설정을 백업하고 다음 한 번만 macOS로 부팅합니다. OpenCore가 운영체제를 넘기기 전에 EFI 드라이버가 칩셋 타이머를 시작합니다. 시스템이 멈춰도 타이머가 만료되면 하드웨어가 리셋할 수 있습니다. 다음 부팅에서 같은 드라이버가 발화 여부를 기록하고 윈도우 시작 작업이 원래 설정을 복원합니다.

```text
 Windows            OpenCore          macOS
  backup + task ---> arm timer ------> trial
                                         |
  restore + log <--- sample + stop <-----+ reset / reboot
```

### 실기에서 확인한 두 번의 복귀

- **60초 자가시험** · 타이머가 만료돼 자동으로 윈도우에 복귀했고 정상 설정을 복원했습니다.
- **1200초 Tahoe 실험** · macOS에서 하드웨어 카운터에 1198초가 남은 걸 확인한 뒤 SSH 연결이 끊겼습니다. 사람의 개입 없이 윈도우로 돌아와 EFI의 정상 설정을 복원했습니다. 두 실험 모두 stage 2, 카운터 0이었습니다.

[실측 기록](docs/evidence.md)은 실험용 가드로 얻었습니다. 공개 가드는 시뮬레이션을 통과했습니다.

### 부팅 전 안전 조건

- **전원** · AC 연결과 배터리 정보를 확인합니다. 방전 중으로 표시돼도 방전율이 0이면 허용합니다.
- **파일** · 정상 설정, 후보 설정과 EFI 실행 파일의 SHA-256을 대조합니다.
- **경로** · 윈도우를 기본값으로 두고 macOS는 한 번만 선택합니다.
- **증명** · 요청과 일치하는 stage 2/3 기록과 공개 가드의 복구 검증(`chain=True`)으로 복원을 확인합니다. 실험마다 같은 설정에서 발화한 stage 2 자가시험 티켓 한 장을 씁니다.
- **시간** · 타이머 연장은 없습니다. 정상 작동 중에도 만료되면 리셋됩니다.

작업을 저장하고 별도의 복구용 EFI와 현장 콘솔을 준비하세요. 후보 설정이 드라이버 로드나 윈도우 진입을 막으면 자동 복구도 멈춥니다.

### 기기를 건드리지 않고 먼저 확인하기

저장소 최상위에서 PowerShell 7로 실행합니다. Windows PowerShell 5.1에서는 실행 파일을 `powershell.exe`로 바꾸세요.

```sh
pwsh -NoProfile -File windows/Guard-Template.ps1 -Mode Simulate
```

임시 파일과 가상 펌웨어로 전원 차단 조건, 부팅 순서, 해시, 복구 기록과 정리를 검사합니다. 마지막 줄에 `PASS`가 나오는지 확인하세요. Linux에서는 GCC와 Clang 22, lld-link로 모의 테스트와 바이너리 대조를 실행할 수 있습니다.

```sh
python3 -B tests/test_contract.py
bash efi/test.sh
bash efi/build.sh
(cd release && sha256sum -c SHA256SUMS)
```

### 실기 적용 순서

확인된 환경은 **ASUS VivoBook X512DA · Ryzen 5 3500U · BIOS 318 · OpenCore 1.0.8** 한 대입니다. 다른 보드와 FCH 리비전, 다른 macOS 버전과 부팅 구성, 절전·S3, 장기 안정성은 미검증입니다.

1. [운영 기준](policy/watchdog-policy.md)에서 하드웨어와 복구 조건을 확인합니다. OpenCore 기본값은 윈도우, macOS 대상 번호는 **0080**이어야 합니다.
2. [설치 안내](docs/install.md)에 따라 직접 검증한 파일과 부팅 항목의 해시를 등록합니다. 관리자 권한으로 `-Mode Inventory`, `-Mode Dry` 순서로 확인합니다.
3. 현장에서 60초 자가시험을 진행합니다. [프로토콜](docs/architecture.md)의 stage 2는 발화, stage 3은 발화 표시 없이 정지한 상태입니다. 자가시험에서 stage 2와 정상 설정 복원을 확인한 뒤에만 1200초 실험을 진행합니다.
4. 복구가 막히면 [수동 복구 절차](docs/recovery.md)를 따르세요. 자동 복원 대상은 활성 설정 파일 하나입니다. 드라이버와 커널 확장 파일은 별도로 보관하세요.
