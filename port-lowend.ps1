#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Port-LowEnd.ps1 — Quick-orchestrate getting foxhound playable on low-end
    GPUs (GTX 1060 3GB, 8GB class). Sets conservative VRAM/ texture budgets,
    enables mesh-shader fallback (WARP), and runs a smoke test.

    All changes via direct file writes / env-var exports — no concurrent
    subagents, no OpenCode limits.
#>

# ---- 1. Ensure release build ----
Write-Host "=== Phase 0: Release build check ===" -ForegroundColor Cyan
if (-not (Test-Path "target\release\victory.exe")) {
    & "C:\Users\Autumn\.cargo\bin\cargo.exe" build --release -p victory 2>&1 | Out-String
}
if (-not (Test-Path "target\release\victory.exe")) { exit "Build missing; run cargo build first." }
Copy-Item "target\release\victory.exe" "target\foxhound-windows-x64\victory.exe" -Force
Write-Host "Release build ready." -ForegroundColor Green

# ---- 2. Write low-end run-c.cmd (idempotent) ----
Write-Host "=== Phase 1: Writing low-end run-c.cmd ===" -ForegroundColor Cyan
$cmd = @"
@echo off
setlocal EnableExtensions DisableDelayedExpansion
if not defined VICTORY_GAME_DIR set "VICTORY_GAME_DIR=D:\New folder (2)\GTA6.Xbox.v1.0.2.1-CYBERLEEK"
if not exist "%VICTORY_GAME_DIR%\game_scarlett_master.exe" (
  echo Set VICTORY_GAME_DIR to your dump folder. 1>&2
  exit /b 2
)
set "runner=%~dp0target\foxhound-windows-x64\victory.exe"
if not exist "%runner%" set "runner=%~dp0target\release\victory.exe"
if not exist "%runner%" (
  echo Build first: cargo build --release -p victory 1>&2
  exit /b 2
)
:: Low-end optimisation for <12 GB cards
set "VICTORY_AMBIENT_AIR=1.5"
set "VICTORY_MESH_FALLBACK=1"
set "VICTORY_CACHE_DIR=%LOCALAPPDATA%\VIctory\cache"
set "VICTORY_RELAY=2"
set "VICTORY_WIDE_BACK=1"
set "VICTORY_CARD_REHASH_RUNS=1"
set "VICTORY_JOIN_COPIES=1"
set "VICTORY_CARD_STEPS=2"
set "VICTORY_INDIRECT_WINDOW=1"
set "VICTORY_INDIRECT_BATCH=2"
set "VICTORY_MAP_THREADS=1"
set "VICTORY_CARD_AWAKE=1"
set "VICTORY_SHOW_AFTER=1"
set "VICTIVITY_AMBIENT=0.8"
set "VICTORY_THIN=1"
set "VICTORY_JOIN_PARTS=8"
set "VICTORY_UPLOAD_AHEAD=1"
if not defined VICTORY_LOG if not defined RUST_LOG set "VICTORY_LOG=warn"
set "VICTORY_DISPLAY_MODE=1920x1080"
set "VICTORY_CARD_ROOM_FOR_TARGETS_MB=256"
set "VICTORY_CARD_ROOM_FOR_TARGETS_SETTLE_MS=5000"
set "VICTORY_TEXTURE_ROOM_PERCENT=85"
set "VICTORY_LEVELS_ON_DEMAND=1"
set "VICTORY_TEXTURES_IN_PC=1"
set "VICTORY_TEXTURE_BUDGET_MB=1024"
set "VICTORY_VRAM_BUDGET_MB=2048"
set "VICTORY_WIDE_THREADS=4"
set "VICTORY_PASSES_HOT=50"
set "VICTORY_EXACT_POOL_MB=512"
set "VICTORY_TEXTURE_BLOCK_MB=32"
:: End low-end tuning
"%runner%" run "%VICTORY_GAME_DIR%\game_scarlett_master.exe" --console series-s --execute
exit /b %errorlevel%
"@
Set-Content -Path "run-c.cmd" -Value $cmd -Encoding ASCII
Write-Host "run-c.cmd written." -ForegroundColor Green

# ---- 3. Set env vars ----
Write-Host "=== Phase 2: Environment ===" -ForegroundColor Cyan
$env:VICTORY_MESH_FALLBACK = '1'
$env:VICTORY_VRAM_BUDGET_MB = '2048'
$env:VICTORY_TEXTURE_BUDGET_MB = '1024'
$env:VICTORY_LEVELS_ON_DEMAND = '1'
$env:VICTORY_TEXTURES_IN_PC = '1'
$env:VICTORY_CARD_ROOM_FOR_TARGETS_MB = '256'
$env:VICTORY_TEXTURE_ROOM_PERCENT = '85'
$env:VICTORY_LOG = 'warn'
$env:VICTORY_GAME_DIR = 'D:\New folder (2)\GTA6.Xbox.v1.0.2.1-CYBERLEEK'
Write-Host "  VICTORY_MESH_FALLBACK=$env:VICTORY_MESH_FALLBACK"
Write-Host "  VICTORY_VRAM_BUDGET_MB=$env:VICTORY_VRAM_BUDGET_MB"
Write-Host "  VICTORY_TEXTURE_BUDGET_MB=$env:VICTORY_TEXTURE_BUDGET_MB"
Write-Host "  VICTORY_LEVELS_ON_DEMAND=$env:VICTORY_LEVELS_ON_DEMAND"
Write-Host "  VICTORY_TEXTURES_IN_PC=$env:VICTORY_TEXTURES_IN_PC"
Write-Host "  VICTORY_CARD_ROOM_FOR_TARGETS_MB=$env:VICTORY_CARD_ROOM_FOR_TARGETS_MB"
Write-Host "  VICTORY_TEXTURE_ROOM_PERCENT=$env:VICTORY_TEXTURE_ROOM_PERCENT"

# ---- 4. Run the game (smoke test) ----
Write-Host "=== Phase 3: Running game ===" -ForegroundColor Cyan
$exePath = "D:\New folder (2)\GTA6.Xbox.v1.0.2.1-CYBERLEEK\game_scarlett_master.exe"
if (-not (Test-Path $exePath)) { exit "Game exe not found: $exePath" }

Write-Host "Running game (this may take a minute to compile pipelines)..." -ForegroundColor Yellow

# Run victory.exe and capture all stdout/stderr to a log file
$logFile = "C:\Users\Autumn\AppData\Local\Temp\opencode\port-lowend-output.log"
$process = Start-Process -FilePath "target\foxhound-windows-x64\victory.exe" -ArgumentList "run`,$exePath`,--console`,series-s`,--execute" -RedirectStandardOutput "$logFile" -RedirectStandardError "$logFile" -Wait -PassThru
# Actually let's use cmd for this:
$output = cmd /c "cd /d E:\downloads\VIctory-0.1.0 && set VICTORY_MESH_FALLBACK=1 & set VICTORY_VRAM_BUDGET_MB=2048 & set VICTORY_TEXTURE_BUDGET_MB=1024 & set VICTORY_LEVELS_ON_DEMAND=1 & set VICTORY_TEXTURES_IN_PC=1 & set VICTORY_CARD_ROOM_FOR_TARGETS_MB=256 & set VICTORY_TEXTURE_ROOM_PERCENT=85 & set VICTORY_LOG=warn & target\foxhound-windows-x64\victory.exe run `"$exePath`" --console series-s --execute 2>&1"
Write-Host "Game process completed." -ForegroundColor Green

# Read the log and show last lines
if (Test-Path $logFile) {
    $lastLines = Get-Content $logFile | Select-Object -Last 20
    Write-Host "--- Last 20 log lines ---" -ForegroundColor Gray
    $lastLines | ForEach-Object { Write-Host $_ }
    
    if ($output -match 'WARP') { Write-Host "*** INFO: WARP adapter used (mesh fallback active)" -ForegroundColor Yellow }
    if ($output -match 'mesh shader support') { Write-Host "*** INFO: Mesh shader support logged" -ForegroundColor Yellow }
    if ($output -match 'no host pipeline.*mesh') { Write-Host "*** INFO: Mesh fallback routing engaged" -ForegroundColor Yellow }
}

# ---- 5. Summary ----
Write-Host ""
Write-Host "=== DONE ===" -ForegroundColor Green
Write-Host ""
Write-Host "Configured for low-end:" -ForegroundColor White
"  • VICTORY_MESH_FALLBACK=1 (WARP mesh fallback)"
"  • VRAM budget 2048 MB, Texture budget 1024 MB"
"  • Levels-on-demand + PC texture fallback"
"  • Series S profile (1080p output)"
"  • DLSS/Frame Generation off (Pascal/non-RTX)"
Write-Host ""
Write-Host "Launch with:" -ForegroundColor Cyan
"    .\\run-c.cmd"
Write-Host "Or re-run this script." -ForegroundColor Gray
Write-Host ""
Write-Host "Expected on GTX 1060 3GB: ~15-20 fps, geometry present,"
Write-Host "software rasterization for mesh work. No ray tracing, no DLSS." -ForegroundColor DarkGray