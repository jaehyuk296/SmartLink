# 채민호수 v2 | 반도체 비전 검사 스마트 팩토리

반도체 후공정 비전 검사 장비의 데이터를 수집하고, LOT 단위 품질을 판정하며, 운영 현황과 AI 분석 결과를 한곳에서 확인하는 스마트 팩토리 프로젝트입니다. 로컬 공장 환경에서 장비 이벤트부터 웹 대시보드와 AI 질의응답까지 이어지는 데이터 흐름을 구현했습니다.

> 캡스톤디자인 프로젝트 · W-38조

## 🎬 데모 영상

[![YouTube Demo](https://img.shields.io/badge/YouTube-Demo-red?style=flat&logo=youtube)](https://youtu.be/c47GDe8GNIs)

> ▶️ 위 링크에서 앱 소개 영상을 확인하세요

## 주요 기능

- **장비 상태 모니터링**: MQTT로 장비 상태, 검사 결과, LOT, 알람, 레시피 이벤트를 전달하고 웹에서 장비별 현황을 확인합니다.
- **LOT 품질 판정**: Oracle 판정 엔진이 38개 규칙과 통계적 검증을 이용해 LOT을 분석하고 NORMAL, WARNING, DANGER 등급을 산출합니다.
- **검사 데이터 이력**: Historian이 검사 이벤트를 시계열 데이터베이스에 저장해 품질과 장비 이력을 조회할 수 있도록 합니다.
- **대시보드와 리포트**: 웹 화면에서 장비별 통계, 불량 코드, 품질 지표 및 분석 리포트를 확인합니다.
- **AI 기반 질의응답 및 보고서**: 비식별화된 검사 데이터를 AI 서버로 전달하고, RAG 기반 질의응답과 자동 일간·주간 보고서 생성을 지원합니다.
- **로컬 공장 시뮬레이션**: 서로 다른 상태의 EAP 장비 4대를 Docker Compose로 실행해 정상, 경고, 대기, 치명 알람 시나리오를 재현합니다.

## 주요 화면

| 모바일 통합 대시보드 | 품질 분석 |
|---|---|
| <img width="201" height="384" alt="image" src="https://github.com/user-attachments/assets/ee9f6bb4-a851-4261-8853-a741abc2ddef" />|<img width="201" height="384" alt="image" src="https://github.com/user-attachments/assets/79d5fe52-e379-400a-9b73-49c986be321d" />


| 불합격 알람 | 자동 생성 리포트 |
|---|---|
| <img width="201" height="384" alt="image" src="https://github.com/user-attachments/assets/7d6cd8f9-ee07-4e06-bebd-6ee1fb9687fd" />|<img width="201" height="384" alt="image" src="https://github.com/user-attachments/assets/5c87e4c9-204e-494d-a83e-9dfa59ebd6fe" />

| 웹 통합 대시보드 |
|---|
| <img width="567" height="319" alt="image" src="https://github.com/user-attachments/assets/962d2827-a5f7-43ad-b2a1-2e6a3a9f20c6" />
|<img width="567" height="319" alt="image" src="https://github.com/user-attachments/assets/69bd88c3-e528-4ed5-82f7-f3d8317b9de1" />
|<img width="567" height="319" alt="image" src="https://github.com/user-attachments/assets/ea14c9d1-5ba3-4f13-88f5-84b285a2a55f" />



## 시스템 구성

```text
EAP 장비 시뮬레이터 4대
        │ 장비 이벤트
        ▼
  MQTT (Mosquitto)
   ├── Historian ── TimescaleDB : 검사 이벤트 이력
   ├── Oracle ───── LOT 규칙 기반 판정
   ├── MES ──────── 중앙 제어
   └── Dispatcher ─ 비식별화 및 AI 서버 전송
                         │
                         ▼
                 AI 분석 서버 ─ PostgreSQL + pgvector

  웹 프런트엔드 ─ Spring Boot 백엔드 ─ 대시보드 / 리포트 / AI 질의
```

<img width="567" height="371" alt="image" src="https://github.com/user-attachments/assets/5b8e962d-e29a-4409-b033-180c12cc5e9a" />
<img width="567" height="280" alt="image" src="https://github.com/user-attachments/assets/aa790ce7-3874-49dd-a96a-671216f5b076" />



## 기술 스택

| 영역 | 사용 기술 |
|---|---|
| 웹 프런트엔드 | React, TypeScript, Vite, Tailwind CSS, TanStack Query, Recharts |
| 웹 백엔드 | Java 17, Spring Boot, Spring Security, JPA, Flyway |
| 데이터 수집·저장 | MQTT (Eclipse Mosquitto), Node.js, TimescaleDB |
| LOT 판정 엔진 | Python 3.11+, asyncio, 규칙 기반 분석 및 통계적 이상 탐지 |
| AI 분석 서버 | FastAPI, PostgreSQL, pgvector, multilingual-e5 임베딩, Claude API |
| 로컬 실행 | Docker Compose |

## 저장소 구조

```text
.
├── smart-link-web/      # React 웹 대시보드 및 리포트
├── Web-Backend/         # Spring Boot 웹 API
├── AI_Server/ai-server/ # RAG 질의응답 및 자동 보고서 API
├── Historian/           # MQTT 검사 데이터 적재
├── Oracle/              # LOT 판정 엔진
├── dispatcher/          # AI 서버 연동 및 데이터 비식별화
├── MES/                 # 중앙 제어 서비스
├── EAP_VM/              # 가상 비전 검사 장비
├── MQTT/                # MQTT 브로커 설정
└── run-factory/         # 로컬 공장 통합 Docker Compose 실행 도구
```

## 빠른 시작

### 전체 로컬 공장

필요한 도구: Docker Desktop 4.x 이상 및 Docker Compose v2

```bash
cd run-factory
./factory.sh up
./factory.sh smoke
./factory.sh status
```

`run-factory/factory.sh`는 로컬 개발·시연용 전체 서비스를 시작합니다. 중지하려면 `./factory.sh down`을 실행하세요. 초기화 명령 `./factory.sh reset`은 관련 데이터 볼륨도 초기화합니다. Windows에서는 [Windows 실행 안내](run-factory/windows/README.md)를 참고하세요.

### 웹 프런트엔드

```bash
cd smart-link-web
npm install
npm run dev
```

개발 서버는 Vite가 출력하는 로컬 주소에서 확인할 수 있습니다. 백엔드 API 주소와 인증 정보 등 환경 변수는 각 서비스의 설정 예시를 확인해 구성하세요. 실제 배포·연동 시에는 비밀키와 API 키를 저장소에 커밋하지 마세요.

### 개별 서비스

각 서비스의 의존성과 환경 변수, 데이터베이스 준비 방법은 해당 디렉터리의 README 및 설정 예시를 확인하세요. AI 서버는 Python 3.11 이상과 PostgreSQL/pgvector, 모델 API 인증 설정이 필요합니다.

## EAP 시뮬레이션 시나리오

| 장비 | 상태 | 시연 내용 |
|---|---|---|
| DS-VIS-001 | RUN_NORMAL | 정상 양산, 시나리오 기준 수율 96.2% |
| DS-VIS-002 | RUN_DEGRADED | Teaching 미완성 및 WARNING 알람 |
| DS-VIS-003 | IDLE | LOT 대기 |
| DS-VIS-004 | STOP_CRITICAL | 카메라 타임아웃 및 CRITICAL 알람 |


## 팀

- **팀명**: 채민호수 v2
- **팀 번호**: W-38조
