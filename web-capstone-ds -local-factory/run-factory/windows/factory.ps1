<#
.SYNOPSIS
    DS Factory 제어 스크립트 (Windows PowerShell 버전)

.DESCRIPTION
    docker compose를 사용해 공장 서비스(mqtt, DB, historian, oracle,
    eap x4, mes, dispatcher)를 시작/중지/초기화하고 EAP를 개별 제어합니다.
    ../docker-compose.factory.yml 을 기준으로 동작합니다.

.EXAMPLE
    .\factory.ps1 up
    .\factory.ps1 eap stop DS-VIS-003
    .\factory.ps1 eap start 3
    .\factory.ps1 logs eap-vis-001
    .\factory.ps1 reset
    .\factory.ps1 reset -Force
    .\factory.ps1 help
#>

[CmdletBinding(PositionalBinding = $false)]
param(
    [Parameter(Position = 0)]
    [string]$Command = "help",

    [Parameter(Position = 1)]
    [string]$Arg1 = "",

    [Parameter(Position = 2)]
    [string]$Arg2 = "",

    # reset -Force : 확인 없이 강제 초기화
    [switch]$Force
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# ─── 경로 설정 ────────────────────────────────────────────────────────────────
$ScriptDir   = $PSScriptRoot
$ComposeFile = [IO.Path]::GetFullPath((Join-Path $ScriptDir "..\docker-compose.factory.yml"))
$Project     = if ($env:DS_PROJECT_NAME) { $env:DS_PROJECT_NAME } else { "ds-factory" }

# ─── 헬퍼 함수 ────────────────────────────────────────────────────────────────

function Write-Log   ([string]$Msg) { Write-Host "[factory] $Msg" -ForegroundColor Green }
function Write-Warn  ([string]$Msg) { Write-Host "[factory][warn] $Msg" -ForegroundColor Yellow }
function Write-Err   ([string]$Msg) { Write-Host "[factory][ERR] $Msg" -ForegroundColor Red }

function Exit-Error ([string]$Msg) {
    Write-Err $Msg
    exit 1
}

# docker compose 래퍼 — 프로젝트명과 compose 파일을 자동으로 붙입니다.
function Invoke-DC ([string[]]$CmdArgs) {
    $fullArgs = @("-p", $Project, "-f", $ComposeFile) + $CmdArgs
    & docker compose @fullArgs
    if ($LASTEXITCODE -ne 0) {
        Exit-Error "docker compose 명령 실패 (exit code $LASTEXITCODE)"
    }
}

# EAP ID → 서비스명 변환
# DS-VIS-001, vis-001, 001, 1 등 다양한 형태를 허용합니다.
function Get-EapService ([string]$Id) {
    if ([string]::IsNullOrWhiteSpace($Id)) {
        Exit-Error "EAP ID를 지정하세요. (예: DS-VIS-001, 001, 1)"
    }
    switch ($Id.ToLower()) {
        { $_ -in "ds-vis-001","vis-001","eap-vis-001","001","1" } { return "eap-vis-001" }
        { $_ -in "ds-vis-002","vis-002","eap-vis-002","002","2" } { return "eap-vis-002" }
        { $_ -in "ds-vis-003","vis-003","eap-vis-003","003","3" } { return "eap-vis-003" }
        { $_ -in "ds-vis-004","vis-004","eap-vis-004","004","4" } { return "eap-vis-004" }
        default {
            Exit-Error "알 수 없는 EAP ID: '$Id'. 사용 가능: DS-VIS-001~004 또는 001~004 또는 1~4"
        }
    }
}

# TCP 포트 연결 확인 (smoke check용)
function Test-Port ([string]$HostName, [int]$Port, [string]$Label) {
    try {
        $tcp = New-Object System.Net.Sockets.TcpClient
        $ar  = $tcp.BeginConnect($HostName, $Port, $null, $null)
        $ok  = $ar.AsyncWaitHandle.WaitOne(1500, $false)
        if ($ok -and $tcp.Connected) {
            $tcp.EndConnect($ar)
            $tcp.Close()
            Write-Host ("  OK   {0} ({1}:{2})" -f $Label, $HostName, $Port) -ForegroundColor Green
            return $true
        }
        $tcp.Close()
    } catch { }
    Write-Host ("  FAIL {0} ({1}:{2})" -f $Label, $HostName, $Port) -ForegroundColor Red
    return $false
}

function Assert-Docker {
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
        Exit-Error "docker 명령어를 찾을 수 없습니다. Docker Desktop을 설치하세요."
    }
    $null = docker info 2>&1
    if ($LASTEXITCODE -ne 0) {
        Exit-Error "Docker 데몬이 응답하지 않습니다. Docker Desktop을 시작하세요."
    }
}

# ─── 명령어 구현 ──────────────────────────────────────────────────────────────

function Invoke-Up {
    Assert-Docker
    Write-Log "공장 시작 중 (mqtt → DB → historian → oracle → eap × 4 → mes → dispatcher)..."
    Write-Log "첫 실행 시 이미지 빌드로 수 분이 걸릴 수 있습니다."
    Invoke-DC @("--profile", "eap", "up", "-d", "--build")
    Write-Log "모든 서비스 시작 완료."
    Write-Log "상태 확인: .\factory.ps1 status"
    Write-Log "연결 확인: .\factory.ps1 smoke"
}

function Invoke-Down {
    Assert-Docker
    Write-Log "공장 중지 중..."
    Invoke-DC @("--profile", "eap", "down")
    Write-Log "완료. 데이터 볼륨은 보존됩니다. (초기화: .\factory.ps1 reset)"
}

function Invoke-Reset ([bool]$ForceYes) {
    Assert-Docker
    Write-Warn "데이터 초기화: historian-db, oracle-db, MQTT 데이터 볼륨이 모두 삭제됩니다."
    Write-Warn "이 작업은 되돌릴 수 없습니다."
    if (-not $ForceYes) {
        $confirm = Read-Host "정말 초기화하시겠습니까? [y/N]"
        if ($confirm.Trim().ToLower() -ne "y") {
            Write-Log "취소됨."
            return
        }
    }
    Write-Log "컨테이너 및 볼륨 삭제 중..."
    Invoke-DC @("--profile", "eap", "down", "-v")
    Write-Log "재시작 중..."
    Invoke-DC @("--profile", "eap", "up", "-d", "--build")
    Write-Log "초기화 및 재시작 완료."
}

function Invoke-Eap ([string]$SubCmd, [string]$Id) {
    Assert-Docker
    switch ($SubCmd.ToLower()) {
        "start" {
            $svc = Get-EapService $Id
            Write-Log "EAP 시작: $svc"
            Invoke-DC @("--profile", $svc, "up", "-d", $svc)
            Write-Log "$svc 시작됨. 로그: .\factory.ps1 logs $svc"
        }
        "stop" {
            $svc = Get-EapService $Id
            Write-Log "EAP 중지: $svc"
            Invoke-DC @("stop", $svc)
            Write-Log "$svc 중지됨. 재시작: .\factory.ps1 eap start $svc"
        }
        "restart" {
            $svc = Get-EapService $Id
            Write-Log "EAP 재시작: $svc"
            Invoke-DC @("stop", $svc)
            Invoke-DC @("--profile", $svc, "up", "-d", $svc)
            Write-Log "$svc 재시작됨."
        }
        "status" {
            Write-Log "EAP 4대 상태:"
            & docker compose -p $Project -f $ComposeFile ps `
                eap-vis-001 eap-vis-002 eap-vis-003 eap-vis-004 2>$null
            if ($LASTEXITCODE -ne 0) {
                & docker compose -p $Project -f $ComposeFile --profile eap ps |
                    Where-Object { $_ -match "eap-vis" }
            }
        }
        default {
            Exit-Error "eap 서브 명령어: start <id> | stop <id> | restart <id> | status"
        }
    }
}

function Invoke-Status {
    Assert-Docker
    Write-Log "=== 전체 서비스 상태 ==="
    Invoke-DC @("--profile", "eap", "ps")
}

function Invoke-Logs ([string]$Svc) {
    Assert-Docker
    if ([string]::IsNullOrWhiteSpace($Svc)) {
        Exit-Error @"
서비스 이름을 지정하세요.
사용 가능: mqtt, historian-db, oracle-db, historian, oracle, dispatcher, mes,
           eap-vis-001, eap-vis-002, eap-vis-003, eap-vis-004
"@
    }
    Write-Log "로그 스트리밍: $Svc (Ctrl+C로 종료)"
    Invoke-DC @("logs", "-f", "--tail=200", $Svc)
}

function Invoke-Smoke {
    Assert-Docker
    Write-Log "=== 연결 상태 확인 ==="
    $allOk = $true
    if (-not (Test-Port "localhost" 1883  "MQTT broker"))   { $allOk = $false }
    if (-not (Test-Port "localhost" 5434  "Historian DB"))  { $allOk = $false }
    if (-not (Test-Port "localhost" 5435  "Oracle DB"))     { $allOk = $false }

    if ($allOk) {
        Write-Log "smoke check 통과 — 모든 포트 응답 중."
    } else {
        Write-Warn "일부 포트가 닫혀 있습니다. 서비스가 아직 시작 중이거나 오류가 있을 수 있습니다."
        Write-Warn "로그 확인: .\factory.ps1 logs <service-name>"
    }
}

function Invoke-Build {
    Assert-Docker
    Write-Log "이미지 빌드 중 (캐시 사용)..."
    Invoke-DC @("--profile", "eap", "build")
    Write-Log "빌드 완료."
}

function Invoke-Rebuild {
    Assert-Docker
    Write-Log "이미지 강제 재빌드 중 (--no-cache)..."
    Invoke-DC @("--profile", "eap", "build", "--no-cache")
    Write-Log "재빌드 완료."
}

function Show-Usage {
    Write-Host @"

사용법: .\factory.ps1 <command> [args] [-Force]

공장 제어 명령어:
  up                공장 전체 시작
                    순서: mqtt → historian-db → oracle-db
                          → historian → oracle
                          → eap-vis-001~004 → mes → dispatcher
  down              공장 전체 중지 (컨테이너 제거, 볼륨 보존)
  reset             데이터 볼륨 초기화 후 전체 재시작 [확인 필요]
  reset -Force      확인 없이 강제 초기화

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
  `$env:DS_PROJECT_NAME      docker compose 프로젝트명 (기본: ds-factory)
  `$env:HISTORIAN_TSDB_PASSWORD   historian DB 비밀번호
  `$env:ORACLE_DB_PASSWORD        oracle DB 비밀번호
  `$env:AI_SERVER_URL             dispatcher push 대상 URL
  `$env:AI_SERVER_API_KEY         AI 서버 API 키

예시:
  .\factory.ps1 up
  .\factory.ps1 eap stop DS-VIS-003
  .\factory.ps1 eap start 3
  .\factory.ps1 logs eap-vis-001
  .\factory.ps1 reset
  .\factory.ps1 reset -Force

"@
}

# ─── 진입점 ───────────────────────────────────────────────────────────────────

switch ($Command.ToLower()) {
    "up"      { Invoke-Up }
    "down"    { Invoke-Down }
    "reset"   { Invoke-Reset -ForceYes $Force.IsPresent }
    "eap"     { Invoke-Eap -SubCmd $Arg1 -Id $Arg2 }
    "status"  { Invoke-Status }
    "logs"    { Invoke-Logs -Svc $Arg1 }
    "smoke"   { Invoke-Smoke }
    "build"   { Invoke-Build }
    "rebuild" { Invoke-Rebuild }
    { $_ -in "help", "-h", "--help", "" } { Show-Usage }
    default   {
        Write-Err "알 수 없는 명령어: '$Command'"
        Show-Usage
        exit 1
    }
}
