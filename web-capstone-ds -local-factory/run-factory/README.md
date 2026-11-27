# DS Factory — 로컬 공장 제어 가이드

`run-factory/` 는 로컬 개발 환경에서 DS 공장 시스템 전체를 Docker Compose로 구동·중지·초기화하고, EAP 장비를 개별적으로 켜고 끄기 위한 스크립트 모음입니다.

---

## 디렉터리 구성

```
run-factory/
├── factory.sh                  # 메인 제어 스크립트
├── docker-compose.factory.yml  # 전체 서비스 정의 (EAP 4대 개별 컨테이너)
├── scenarios/
│   ├── eap-vis-001.json        # DS-VIS-001 단독 시나리오 (RUN_NORMAL)
│   ├── eap-vis-002.json        # DS-VIS-002 단독 시나리오 (RUN_DEGRADED)
│   ├── eap-vis-003.json        # DS-VIS-003 단독 시나리오 (IDLE)
│   └── eap-vis-004.json        # DS-VIS-004 단독 시나리오 (STOP_CRITICAL)
└── README.md                   # 이 문서
```

> **루트의 `docker-compose.local.yml`** 과는 독립적으로 동작합니다.  
> 두 파일을 동시에 실행하면 포트 충돌이 발생하니 하나만 사용하세요.

---

## 사전 조건

| 도구 | 최소 버전 | 확인 명령어 |
|------|-----------|------------|
| Docker Desktop | 4.x 이상 | `docker --version` |
| Docker Compose | v2 (compose 플러그인) | `docker compose version` |

---

## 빠른 시작

```bash
# run-factory 디렉터리로 이동
cd run-factory

# 1. 공장 전체 시작 (첫 실행 시 이미지 빌드 포함, 수 분 소요)
./factory.sh up

# 2. 연결 상태 확인
./factory.sh smoke

# 3. 전체 서비스 상태 확인
./factory.sh status
```

---

## 명령어 레퍼런스

### 공장 전체 제어

| 명령어 | 설명 |
|--------|------|
| `./factory.sh up` | 공장 전체 시작 |
| `./factory.sh down` | 공장 전체 중지 (데이터 보존) |
| `./factory.sh reset` | 데이터 볼륨 초기화 후 재시작 |
| `./factory.sh reset -y` | 확인 없이 강제 초기화 |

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

EAP 4대는 각각 독립 컨테이너로 분리되어 있습니다.  
장비 ID는 `DS-VIS-001`, `001`, `1` 등 여러 형태로 입력할 수 있습니다.

| 명령어 | 설명 |
|--------|------|
| `./factory.sh eap start <id>` | 특정 EAP 시작 |
| `./factory.sh eap stop <id>` | 특정 EAP 중지 |
| `./factory.sh eap restart <id>` | 특정 EAP 재시작 |
| `./factory.sh eap status` | EAP 4대 상태 일괄 확인 |

```bash
# 예시
./factory.sh eap stop DS-VIS-003      # DS-VIS-003 (IDLE) 중지
./factory.sh eap stop 4               # DS-VIS-004 (STOP_CRITICAL) 중지
./factory.sh eap start 003            # DS-VIS-003 재시작
./factory.sh eap status               # 전체 EAP 상태 확인
```

#### EAP 시나리오 매핑

| 컨테이너 | 장비 ID | 시나리오 | 설명 |
|----------|---------|---------|------|
| `eap-vis-001` | DS-VIS-001 | `RUN_NORMAL` | 정상 양산 (96.2% 수율) |
| `eap-vis-002` | DS-VIS-002 | `RUN_DEGRADED` | Teaching 미완성, WARNING 알람 |
| `eap-vis-003` | DS-VIS-003 | `IDLE` | LOT 대기 상태 |
| `eap-vis-004` | DS-VIS-004 | `STOP_CRITICAL` | 카메라 타임아웃 STOP + CRITICAL 알람 |

---

### 상태 및 로그

```bash
# 전체 서비스 상태 표
./factory.sh status

# 포트 연결 확인 (MQTT:1883, historian-db:5434, oracle-db:5435)
./factory.sh smoke

# 특정 서비스 로그 스트리밍 (Ctrl+C로 종료)
./factory.sh logs eap-vis-001
./factory.sh logs historian
./factory.sh logs oracle
./factory.sh logs dispatcher
./factory.sh logs mqtt
./factory.sh logs historian-db
./factory.sh logs oracle-db
./factory.sh logs mes
```

---

### 빌드

```bash
# 캐시 사용 빌드 (코드 변경 후)
./factory.sh build

# 강제 전체 재빌드 (Dockerfile 또는 기반 이미지 변경 시)
./factory.sh rebuild
```

---

## 포트 매핑

| 서비스 | 호스트 포트 | 프로토콜 | 설명 |
|--------|------------|---------|------|
| MQTT | 1883 | TCP | Eclipse Mosquitto broker |
| Historian DB | 5434 | PostgreSQL | TimescaleDB (ds_historian) |
| Oracle DB | 5435 | PostgreSQL | TimescaleDB (oracle) |

---

## 데이터 초기화

`./factory.sh reset` 은 다음 볼륨을 삭제합니다.

| 볼륨 | 내용 |
|------|------|
| `ds-factory_mqtt_auth` | MQTT passwd / ACL 파일 |
| `ds-factory_mqtt_data` | MQTT persistence 데이터 |
| `ds-factory_historian_db_data` | Historian TimescaleDB 전체 |
| `ds-factory_oracle_db_data` | Oracle DB 전체 |
| `ds-factory_dispatcher_state` | dispatcher dead_letter / sent_lots |

> **주의**: DB 스키마는 컨테이너 재시작 시 자동으로 다시 생성됩니다.  
> 단, 적재된 데이터(heartbeat, inspection, lot 이력 등)는 영구 삭제됩니다.

---

## 환경변수 오버라이드

스크립트 실행 전 환경변수로 기본값을 재정의할 수 있습니다.

```bash
# 예시: AI 서버를 다른 주소로 변경
AI_SERVER_URL=http://192.168.1.10:8000/api/ingest ./factory.sh up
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

### Q. `./factory.sh up` 실행 후 historian 컨테이너가 바로 종료됩니다.
historian-db healthcheck 가 완료되기 전에 시작되는 타이밍 문제일 수 있습니다.  
`./factory.sh logs historian` 으로 오류 메시지를 확인하고, 잠시 후 `./factory.sh up` 을 다시 실행하세요.

### Q. EAP 컨테이너가 MQTT 연결에 실패합니다.
`./factory.sh smoke` 로 MQTT 포트(1883)가 열려 있는지 확인하세요.  
mqtt 서비스가 healthcheck를 통과하지 못한 경우 `./factory.sh logs mqtt` 를 확인하세요.

### Q. 포트 충돌 오류가 발생합니다.
루트의 `docker-compose.local.yml` 이 이미 실행 중인 경우 포트가 충돌합니다.  
`docker compose -f ../docker-compose.local.yml down` 으로 먼저 중지하세요.

### Q. EAP를 껐다가 다시 켜도 데이터가 이어지지 않습니다.
각 EAP는 stateless 시뮬레이터이므로 재시작 시 시나리오를 처음부터 다시 실행합니다.  
이는 의도된 동작입니다.

---

## MQTT 계정 정보 (로컬 개발용)

| 계정 | 비밀번호 | 권한 |
|------|---------|------|
| `eap_vis_001` | testpass123 | `ds/DS-VIS-001/#` write |
| `eap_vis_002` | testpass123 | `ds/DS-VIS-002/#` write |
| `eap_vis_003` | testpass123 | `ds/DS-VIS-003/#` write |
| `eap_vis_004` | testpass123 | `ds/DS-VIS-004/#` write |
| `mes_server` | testpass123 | `ds/#` readwrite |
| `historian` | testpass123 | `ds/#` read |
| `oracle_server` | testpass123 | 제한적 read/write |
| `mobile_app` | testpass123 | `ds/+/control` write, `ds/#` read |
