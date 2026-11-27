#!/usr/bin/env bash
# DS Factory 제어 스크립트
# 사용법: ./factory.sh <command> [args]
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPOSE_FILE="$SCRIPT_DIR/docker-compose.factory.yml"
PROJECT="${DS_PROJECT_NAME:-ds-factory}"

# ─── 내부 헬퍼 ────────────────────────────────────────────────────────────────

dc() {
  docker compose -p "$PROJECT" -f "$COMPOSE_FILE" "$@"
}

log()  { printf '\033[0;32m[factory]\033[0m %s\n' "$*"; }
warn() { printf '\033[0;33m[factory][warn]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[0;31m[factory][ERR]\033[0m %s\n' "$*" >&2; exit 1; }

# EAP ID → docker compose 서비스명 변환
# DS-VIS-001, vis-001, 001, 1 등 다양한 형태를 허용합니다.
eap_service() {
  local raw="${1:-}"
  [[ -n "$raw" ]] || die "EAP ID를 지정하세요. (예: DS-VIS-001, 001, 1)"
  local lower
  lower="$(printf '%s' "$raw" | tr '[:upper:]' '[:lower:]')"
  case "$lower" in
    ds-vis-001|vis-001|eap-vis-001|001|1) echo "eap-vis-001" ;;
    ds-vis-002|vis-002|eap-vis-002|002|2) echo "eap-vis-002" ;;
    ds-vis-003|vis-003|eap-vis-003|003|3) echo "eap-vis-003" ;;
    ds-vis-004|vis-004|eap-vis-004|004|4) echo "eap-vis-004" ;;
    *) die "알 수 없는 EAP ID: '$raw'. 사용 가능: DS-VIS-001~004 또는 001~004 또는 1~4" ;;
  esac
}

require_docker() {
  command -v docker >/dev/null 2>&1 || die "docker 명령어가 없습니다. Docker Desktop을 설치하세요."
  docker info >/dev/null 2>&1 || die "Docker 데몬이 실행 중이 아닙니다. Docker Desktop을 시작하세요."
}

# ─── 명령어 구현 ──────────────────────────────────────────────────────────────

cmd_up() {
  require_docker
  log "공장 시작 중 (mqtt → DB → historian → oracle → eap × 4 → mes → dispatcher)..."
  log "첫 실행 시 이미지 빌드로 수 분이 걸릴 수 있습니다."
  dc --profile eap up -d --build
  log "모든 서비스 시작 완료."
  log "상태 확인: ./factory.sh status"
  log "연결 확인: ./factory.sh smoke"
}

cmd_down() {
  require_docker
  log "공장 중지 중..."
  dc --profile eap down
  log "완료. 데이터 볼륨은 보존됩니다. (초기화: ./factory.sh reset)"
}

cmd_reset() {
  require_docker
  warn "데이터 초기화: historian-db, oracle-db, MQTT 데이터 볼륨이 모두 삭제됩니다."
  warn "이 작업은 되돌릴 수 없습니다."
  if [[ -t 0 ]]; then
    read -r -p "정말 초기화하시겠습니까? [y/N] " confirm
    [[ "${confirm,,}" == "y" ]] || { log "취소됨."; exit 0; }
  else
    warn "비대화형 모드: -y 플래그 없이 reset을 실행하면 중단합니다."
    die "reset을 비대화형으로 실행하려면 'factory.sh reset -y'를 사용하세요."
  fi
  log "컨테이너 및 볼륨 삭제 중..."
  dc --profile eap down -v
  log "재시작 중..."
  dc --profile eap up -d --build
  log "초기화 및 재시작 완료."
}

cmd_reset_force() {
  require_docker
  warn "강제 데이터 초기화 (-y): 볼륨 삭제 후 재시작합니다."
  dc --profile eap down -v
  dc --profile eap up -d --build
  log "초기화 및 재시작 완료."
}

cmd_eap() {
  require_docker
  local subcmd="${1:-}"
  shift || true

  case "$subcmd" in
    start)
      local svc
      svc=$(eap_service "${1:-}")
      log "EAP 시작: $svc (프로파일: $svc)"
      # 프로파일을 지정해야 profile 서비스를 up할 수 있습니다.
      dc --profile "$svc" up -d "$svc"
      log "$svc 시작됨. 로그: ./factory.sh logs $svc"
      ;;
    stop)
      local svc
      svc=$(eap_service "${1:-}")
      log "EAP 중지: $svc"
      dc stop "$svc"
      log "$svc 중지됨. 재시작: ./factory.sh eap start $svc"
      ;;
    restart)
      local svc
      svc=$(eap_service "${1:-}")
      log "EAP 재시작: $svc"
      dc stop "$svc"
      dc --profile "$svc" up -d "$svc"
      log "$svc 재시작됨."
      ;;
    status)
      log "EAP 4대 상태:"
      dc ps eap-vis-001 eap-vis-002 eap-vis-003 eap-vis-004 2>/dev/null \
        || dc --profile eap ps | grep -E "eap-vis" || log "(실행 중인 EAP 없음)"
      ;;
    *)
      die "eap 서브 명령어: start <id> | stop <id> | restart <id> | status"
      ;;
  esac
}

cmd_status() {
  require_docker
  log "=== 전체 서비스 상태 ==="
  dc --profile eap ps
}

cmd_logs() {
  require_docker
  local svc="${1:-}"
  [[ -n "$svc" ]] || die "서비스 이름을 지정하세요.
사용 가능: mqtt, historian-db, oracle-db, historian, oracle, dispatcher, mes,
           eap-vis-001, eap-vis-002, eap-vis-003, eap-vis-004"
  log "로그 스트리밍: $svc (Ctrl+C로 종료)"
  dc logs -f --tail=200 "$svc"
}

cmd_smoke() {
  require_docker
  log "=== 연결 상태 확인 ==="
  local all_ok=true

  check_port() {
    local label="$1" host="$2" port="$3"
    if (echo >/dev/tcp/"$host"/"$port") 2>/dev/null; then
      printf '  \033[0;32mOK\033[0m   %s (%s:%s)\n' "$label" "$host" "$port"
    else
      printf '  \033[0;31mFAIL\033[0m %s (%s:%s)\n' "$label" "$host" "$port"
      all_ok=false
    fi
  }

  check_port "MQTT broker"    localhost 1883
  check_port "Historian DB"   localhost 5434
  check_port "Oracle DB"      localhost 5435

  if $all_ok; then
    log "smoke check 통과 — 모든 포트 응답 중."
  else
    warn "일부 포트가 닫혀 있습니다. 서비스가 아직 시작 중이거나 오류가 있을 수 있습니다."
    warn "로그 확인: ./factory.sh logs <service-name>"
  fi
}

cmd_build() {
  require_docker
  log "이미지 빌드 중 (캐시 사용)..."
  dc --profile eap build
  log "빌드 완료."
}

cmd_rebuild() {
  require_docker
  log "이미지 강제 재빌드 중 (--no-cache)..."
  dc --profile eap build --no-cache
  log "재빌드 완료."
}

# ─── 도움말 ───────────────────────────────────────────────────────────────────

usage() {
  cat <<'EOF'

사용법: ./factory.sh <command> [args]

공장 제어 명령어:
  up                공장 전체 시작
                    순서: mqtt → historian-db → oracle-db
                          → historian → oracle
                          → eap-vis-001~004 → mes → dispatcher
  down              공장 전체 중지 (컨테이너 제거, 볼륨 보존)
  reset             데이터 볼륨 초기화 후 전체 재시작 [확인 필요]
  reset -y          확인 없이 강제 초기화

EAP 개별 제어 명령어:
  eap start <id>    특정 EAP 시작
  eap stop  <id>    특정 EAP 중지
  eap restart <id>  특정 EAP 재시작
  eap status        EAP 4대 상태 확인

  <id> 형식: DS-VIS-001, DS-VIS-002, DS-VIS-003, DS-VIS-004
             또는 약식: 001, 002, 003, 004 / 1, 2, 3, 4

상태 및 로그:
  status            전체 서비스 컨테이너 상태
  logs <service>    서비스 로그 스트리밍 (Ctrl+C 종료)
  smoke             포트 연결 상태 확인 (MQTT:1883, historian:5434, oracle:5435)

빌드:
  build             이미지 빌드 (캐시 사용)
  rebuild           이미지 강제 재빌드 (--no-cache)

환경변수 오버라이드:
  DS_PROJECT_NAME=ds-factory   docker compose 프로젝트명
  HISTORIAN_TSDB_PASSWORD      historian DB 비밀번호 (기본: historian_dev)
  ORACLE_DB_PASSWORD           oracle DB 비밀번호 (기본: oracle_secret)
  AI_SERVER_URL                dispatcher가 push할 AI 서버 URL
  AI_SERVER_API_KEY            AI 서버 API 키

예시:
  ./factory.sh up
  ./factory.sh eap stop DS-VIS-003
  ./factory.sh eap start 003
  ./factory.sh logs eap-vis-001
  ./factory.sh reset
  ./factory.sh reset -y

EOF
}

# ─── 진입점 ───────────────────────────────────────────────────────────────────

main() {
  local cmd="${1:-help}"
  shift || true

  case "$cmd" in
    up)          cmd_up "$@" ;;
    down)        cmd_down "$@" ;;
    reset)
      if [[ "${1:-}" == "-y" ]]; then
        cmd_reset_force
      else
        cmd_reset
      fi
      ;;
    eap)         cmd_eap "$@" ;;
    status)      cmd_status "$@" ;;
    logs)        cmd_logs "$@" ;;
    smoke)       cmd_smoke "$@" ;;
    build)       cmd_build "$@" ;;
    rebuild)     cmd_rebuild "$@" ;;
    -h|--help|help) usage ;;
    *)           usage >&2; die "알 수 없는 명령어: '$cmd'" ;;
  esac
}

main "$@"
