# DS 스마트 팩토리 — 프로젝트 개요

## 프로젝트 성격

이 저장소는 **망 분리된 반도체 후공정 공장 현장**에서 N대의 비전 검사 장비(EAP)를 모니터링·판정·제어하는 스마트 팩토리 시스템이다. 로컬 Wi-Fi 기반 MQTT 통신망 위에서 동작하며, `run-factory`를 사용해 전체 시스템을 Docker Compose 로컬 서버로 구동한다.

---

## 로컬 공장 서버 구동 방법

```bash
cd run-factory

# 공장 전체 시작 (첫 실행 시 이미지 빌드 포함)
./factory.sh up

# 상태 확인
./factory.sh status
./factory.sh smoke
```

자세한 명령어는 [run-factory/README.md](run-factory/README.md) 참조.

---

## 시스템 구성 (서비스 목록)

```
EAP_VM (C#/MQTTnet) × 4대
        │
        │  MQTT Publish (8종 이벤트, JSON)
        ▼
   Eclipse Mosquitto Broker  ← 로컬 Wi-Fi 허브
        │
        ├──→ Historian  (Node.js + TimescaleDB)  — 시계열 데이터 적재
        ├──→ Oracle     (Python + asyncio)        — Rule 기반 LOT 판정 엔진
        ├──→ MES        (C# 서버)                 — 중앙 제어
        ├──→ dispatcher (Node.js)                 — AI 서버로 보안 전송
        └──→ 모바일 앱   (Flutter)                — 실시간 N:1 타일 모니터링
```

### 서비스별 역할 요약

| 디렉터리 | 언어/런타임 | 역할 |
|---|---|---|
| `EAP_VM/` | C# (MQTTnet) | 가상 비전 검사 장비 시뮬레이터 (4대) |
| `Historian/` | Node.js / TimescaleDB | MQTT 이벤트 시계열 적재 |
| `Oracle/` | Python 3.11+ (asyncio) | Rule-based LOT 판정 엔진 (1차 검증) |
| `MES/` | C# | 중앙 제어 서버 |
| `dispatcher/` | Node.js | AI 서버로 데이터 비식별화·전송 |
| `MQTT/` | — | Mosquitto Broker 설정 |
| `run-factory/` | bash / Docker Compose | 로컬 공장 전체 구동·중지·초기화 스크립트 |

---

## EAP 시나리오 (4대)

| 컨테이너 | 장비 ID | 시나리오 |
|---|---|---|
| `eap-vis-001` | DS-VIS-001 | RUN_NORMAL — 정상 양산 (수율 96.2%) |
| `eap-vis-002` | DS-VIS-002 | RUN_DEGRADED — Teaching 미완성, WARNING 알람 |
| `eap-vis-003` | DS-VIS-003 | IDLE — LOT 대기 상태 |
| `eap-vis-004` | DS-VIS-004 | STOP_CRITICAL — 카메라 타임아웃 CRITICAL 알람 |

---

## 주요 포트

| 서비스 | 포트 | 프로토콜 |
|---|---|---|
| MQTT Broker | 1883 | TCP |
| Historian DB | 5434 | PostgreSQL (TimescaleDB) |
| Oracle DB | 5435 | PostgreSQL (TimescaleDB) |

---

## 핵심 도메인 개념

- **EAP (Equipment Automation Program)**: 비전 검사 장비 제어 소프트웨어
- **LOT**: 한 배치(349 Strip × 8슬롯 = 2,792 유닛)의 검사 단위
- **Oracle**: LOT_END 이벤트를 트리거로 Historian에서 검사 결과를 일괄 조회하고, 38개 Rule로 판정 등급(NORMAL / WARNING / DANGER)을 결정하는 로컬 판정 엔진
- **Rule R01~R38**: 수율, 검사 품질, 알람 빈도, 레시피 유효성, 장비 상태 전환 등 판정 기준 전체
- **MQTT 토픽**: `ds/{equipment_id}/{event_type}` 형식 (heartbeat / status / result / lot / alarm / recipe / control / oracle)
