# DS Factory — Windows 사용 가이드 (PowerShell)

`run-factory/windows/` 는 Windows 환경에서 `factory.ps1` 하나로 DS 공장 시스템 전체를 제어하기 위한 PowerShell 스크립트입니다.  
[../factory.sh](../factory.sh)와 기능이 동일하며, `/dev/tcp` 같은 Linux 전용 구문 없이 Windows 네이티브로 동작합니다.

---

## 사전 조건

| 도구 | 최소 버전 | 확인 명령어 |
|------|-----------|------------|
| Docker Desktop for Windows | 4.x 이상 | `docker --version` |
| Docker Compose (플러그인) | v2 | `docker compose version` |
| PowerShell | 5.1 이상 (Windows 기본 내장) | `$PSVersionTable.PSVersion` |

> **PowerShell 7** (pwsh)을 사용하면 성능과 색상 출력이 더 좋습니다.  
> Microsoft Store 또는 [github.com/PowerShell/PowerShell](https://github.com/PowerShell/PowerShell)에서 무료 설치.

---

## 최초 1회 설정

### 1. 스크립트 실행 정책 허용

Windows는 기본적으로 외부 스크립트 실행을 차단합니다.  
**PowerShell을 관리자 권한으로 열고** 아래 명령을 실행하세요.

```powershell
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser
```

> `RemoteSigned` 는 로컬에서 만든 스크립트는 허용하고, 인터넷에서 다운로드한 스크립트는 서명이 있어야 실행되는 정책입니다.

### 2. Git 줄바꿈 설정 확인 (선택)

`.sh` 파일이 CRLF로 변환되지 않도록 프로젝트 루트에서 확인합니다.

```powershell
git config core.autocrlf
# "true" 이면 .sh 파일에서 문제가 생길 수 있습니다.
# PowerShell 버전(factory.ps1)만 사용하는 경우 영향 없음.
```

---

## 빠른 시작

```powershell
# PowerShell에서 windows 디렉터리로 이동
cd run-factory\windows

# 1. 공장 전체 시작 (첫 실행 시 이미지 빌드 포함, 수 분 소요)
.\factory.ps1 up

# 2. 연결 상태 확인
.\factory.ps1 smoke

# 3. 전체 서비스 상태 확인
.\factory.ps1 status
```

---

## 명령어 레퍼런스

### 공장 전체 제어

| 명령어 | 설명 |
|--------|------|
| `.\factory.ps1 up` | 공장 전체 시작 |
| `.\factory.ps1 down` | 공장 전체 중지 (데이터 보존) |
| `.\factory.ps1 reset` | 데이터 볼륨 초기화 후 재시작 (확인 프롬프트) |
| `.\factory.ps1 reset -Force` | 확인 없이 강제 초기화 |

#### 서비스 시작 순서 (`up`)

```
mqtt-passwd-init  →  mqtt (healthcheck 통과)
                  →  historian-db (healthcheck 통과)
                  →  oracle-db    (healthcheck 통과)
                  →  historian    (mqtt + historian-db 대기)
                  →  oracle       (mqtt + historian-db + oracle-db 대기)
                  →  eap-vis-001 ~ 004 (mqtt 대기)
                  →  mes          (mqtt 대기)
                  →  dispatcher   (historian-db 대기)
```

---

### EAP 개별 제어

| 명령어 | 설명 |
|--------|------|
| `.\factory.ps1 eap start <id>` | 특정 EAP 시작 |
| `.\factory.ps1 eap stop <id>` | 특정 EAP 중지 |
| `.\factory.ps1 eap restart <id>` | 특정 EAP 재시작 |
| `.\factory.ps1 eap status` | EAP 4대 상태 일괄 확인 |

```powershell
# 예시
.\factory.ps1 eap stop DS-VIS-003      # DS-VIS-003 (IDLE) 중지
.\factory.ps1 eap stop 4               # DS-VIS-004 (STOP_CRITICAL) 중지
.\factory.ps1 eap start 003            # DS-VIS-003 재시작
.\factory.ps1 eap status               # 전체 EAP 상태 확인
```

#### EAP ID 입력 형식

아래 형식을 모두 지원합니다.

| 장비 | 지원 형식 |
|------|-----------|
| DS-VIS-001 | `DS-VIS-001` `vis-001` `eap-vis-001` `001` `1` |
| DS-VIS-002 | `DS-VIS-002` `vis-002` `eap-vis-002` `002` `2` |
| DS-VIS-003 | `DS-VIS-003` `vis-003` `eap-vis-003` `003` `3` |
| DS-VIS-004 | `DS-VIS-004` `vis-004` `eap-vis-004` `004` `4` |

#### EAP 시나리오 매핑

| 컨테이너 | 장비 ID | 시나리오 | 설명 |
|----------|---------|---------|------|
| `eap-vis-001` | DS-VIS-001 | `RUN_NORMAL` | 정상 양산 (96.2% 수율) |
| `eap-vis-002` | DS-VIS-002 | `RUN_DEGRADED` | Teaching 미완성, WARNING 알람 |
| `eap-vis-003` | DS-VIS-003 | `IDLE` | LOT 대기 상태 |
| `eap-vis-004` | DS-VIS-004 | `STOP_CRITICAL` | 카메라 타임아웃 STOP + CRITICAL 알람 |

---

### 상태 및 로그

```powershell
# 전체 서비스 상태 표
.\factory.ps1 status

# 포트 연결 확인 (MQTT:1883, historian-db:5434, oracle-db:5435)
.\factory.ps1 smoke

# 특정 서비스 로그 스트리밍 (Ctrl+C로 종료)
.\factory.ps1 logs eap-vis-001
.\factory.ps1 logs historian
.\factory.ps1 logs oracle
.\factory.ps1 logs dispatcher
.\factory.ps1 logs mqtt
.\factory.ps1 logs historian-db
.\factory.ps1 logs oracle-db
.\factory.ps1 logs mes
```

---

### 빌드

```powershell
# 캐시 사용 빌드 (코드 변경 후)
.\factory.ps1 build

# 강제 전체 재빌드 (Dockerfile 또는 기반 이미지 변경 시)
.\factory.ps1 rebuild
```

---

## 포트 매핑

| 서비스 | 호스트 포트 | 프로토콜 |
|--------|------------|---------|
| MQTT | 1883 | TCP |
| Historian DB | 5434 | PostgreSQL |
| Oracle DB | 5435 | PostgreSQL |

---

## 데이터 초기화

`.\factory.ps1 reset` 은 다음 Docker 볼륨을 삭제합니다.

| 볼륨 | 내용 |
|------|------|
| `ds-factory_mqtt_auth` | MQTT passwd / ACL |
| `ds-factory_mqtt_data` | MQTT persistence 데이터 |
| `ds-factory_historian_db_data` | Historian TimescaleDB 전체 |
| `ds-factory_oracle_db_data` | Oracle DB 전체 |
| `ds-factory_dispatcher_state` | dispatcher dead_letter / sent_lots |

> DB 스키마는 컨테이너 재시작 시 자동으로 다시 생성됩니다.  
> 단, 적재된 데이터(heartbeat, inspection, lot 이력 등)는 영구 삭제됩니다.

---

## 환경변수 오버라이드

PowerShell에서는 `$env:` 접두어로 환경변수를 설정합니다.

```powershell
# 예시: AI 서버 주소 변경 후 시작
$env:AI_SERVER_URL = "http://192.168.1.10:8000/api/ingest"
.\factory.ps1 up
```

| 환경변수 | 기본값 | 설명 |
|----------|--------|------|
| `DS_PROJECT_NAME` | `ds-factory` | Docker Compose 프로젝트명 |
| `HISTORIAN_TSDB_PASSWORD` | `historian_dev` | Historian DB 비밀번호 |
| `ORACLE_DB_PASSWORD` | `oracle_secret` | Oracle DB 비밀번호 |
| `AI_SERVER_URL` | `http://host.docker.internal:8000/api/ingest` | dispatcher push 대상 |
| `AI_SERVER_API_KEY` | `CHANGE_ME_DISPATCHER_KEY` | AI 서버 API 키 |

---

## 자주 묻는 문제

### Q. `이 시스템에서 스크립트를 실행할 수 없습니다` 오류가 납니다.

실행 정책이 차단하고 있습니다. PowerShell을 **관리자 권한**으로 열고 실행하세요.

```powershell
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser
```

### Q. `docker : 'compose'은(는) ... 인식되지 않습니다` 오류가 납니다.

Docker Desktop이 설치되어 있지 않거나 실행 중이지 않습니다.  
Docker Desktop을 설치하고 시작한 후 다시 시도하세요.

### Q. `up` 실행 후 oracle 컨테이너가 재시작을 반복합니다.

`.\factory.ps1 logs oracle` 로 오류 내용을 확인하세요.  
`httpx` 모듈 오류라면 Oracle 이미지를 재빌드해야 합니다.

```powershell
.\factory.ps1 rebuild
.\factory.ps1 up
```

### Q. 포트 충돌 오류가 발생합니다.

루트의 `docker-compose.local.yml` 스택이 이미 실행 중일 수 있습니다.  
Docker Desktop 또는 아래 명령으로 먼저 중지하세요.

```powershell
docker compose -p ds-local-stack down
```

### Q. `smoke` 결과가 FAIL로 나옵니다.

서비스가 아직 시작 중일 수 있습니다. `up` 직후 30초 정도 대기 후 다시 확인하세요.  
계속 FAIL이면 `.\factory.ps1 logs <service>` 로 해당 서비스 로그를 확인하세요.

### Q. EAP를 껐다 다시 켜도 데이터가 이어지지 않습니다.

각 EAP는 stateless 시뮬레이터이므로 재시작 시 시나리오를 처음부터 다시 실행합니다. 의도된 동작입니다.

---

## factory.sh (Linux/macOS) vs factory.ps1 (Windows) 비교

| 기능 | factory.sh | factory.ps1 |
|------|-----------|-------------|
| 실행 환경 | bash (Linux / macOS / WSL2) | PowerShell 5.1+ (Windows) |
| 포트 확인 | `/dev/tcp` | `System.Net.Sockets.TcpClient` |
| 강제 초기화 | `reset -y` | `reset -Force` |
| 색상 출력 | ANSI escape | `-ForegroundColor` |
| 동작 파일 | `../docker-compose.factory.yml` | `..\docker-compose.factory.yml` (동일) |
| 동작 시나리오 | `../scenarios/` | `..\scenarios\` (동일) |

> 두 스크립트는 동일한 `docker-compose.factory.yml`과 `scenarios/` 를 공유합니다.
