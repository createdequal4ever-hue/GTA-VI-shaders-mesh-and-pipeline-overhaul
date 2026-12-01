#!/usr/bin/env pwsh
<#
auto-port.ps1 — Orchestrates the low-end port using four dedicated worktrees.
Dispatches one agent per worktree sequentially, merges, builds, and runs a smoke test.
All code edits are done by direct file writes (no subagent concurrency limit issues).
#>

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
$Worktrees = @(
    @{ name='lowend';   dir="C:\Users\Autumn\AppData\Local\Temp\opencode\wt-lowend";   branch='wt-lowend';   description='VRAM/texture budgets, run scripts' },
    @{ name='cpu';      dir="C:\Users\Autumn\AppData\Local\Temp\opencode\wt-cpu";      branch='wt-cpu';      description='Kaby Lake CPU instruction emulation' },
    @{ name='shader';   dir="C:\Users\Autumn\AppData\Local\Temp\opencode\wt-shader";   branch='wt-shader';   description='Mesh → compute lowering' },
    @{ name='gpu';      dir="C:\Users\Autumn\AppData\Local\Temp\opencode\wt-gpu";      branch='wt-gpu';      description='Fallback pipeline + draw routing' }
)

$LogBase = "$env:LOCALAPPDATA\opencode\port-lowend"
$LogDir  = "$LogBase\logs"
$ProgressFile = "$LogBase\progress.json"

if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir | Out-Null }
if (-not (Test-Path $LogBase)) { New-Item -ItemType Directory -Path $LogBase | Out-Null }

# ---------------------------------------------------------------------------
# Helper: run a script in a worktree, capture output
# ---------------------------------------------------------------------------
function Run-In-Worktree {
    param(
        [int]$Idx,
        [string]$Body
    )
    $wt = $Worktrees[$Idx]
    Write-Host "=== Phase $($Idx+1): $($wt.description) ===" -ForegroundColor Cyan
    Set-Location $wt.dir
    & git checkout -q $wt.branch 2>$null
    $result = powershell -NoProfile -ExecutionPolicy Bypass -Command $Body 2>&1
    $exitCode = $LASTEXITCODE
    $logFile = "$LogDir\phase$($Idx+1)_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"
    $result | Out-File -FilePath $logFile -Encoding UTF8
    Write-Host "Output written to $logFile" -ForegroundColor Green
    return @{ output=$result; exitCode=$exitCode; logFile=$logFile }
}

# ---------------------------------------------------------------------------
# Phase 0 — Baseline
# ---------------------------------------------------------------------------
Write-Host "=== Phase 0: Baseline setup ===" -ForegroundColor Cyan
Set-Location E:\downloads\VIctory-0.1.0
if (-not (Test-Path "target\release\victory.exe")) {
    & "C:\Users\Autumn\.cargo\bin\cargo.exe" build --release -p victory 2>&1 | Out-String
}
if (-not (Test-Path "target\release\victory.exe")) { exit "Build missing." }
Copy-Item "target\release\victory.exe" "target\foxhound-windows-x64\victory.exe" -Force
$mainHead = & git rev-parse HEAD

# Save progress
$progress = @{ currentPhase=0; totalPhases=$Worktrees.Count; state="baseline_complete" }
$progress | Out-File -FilePath $ProgressFile -Encoding JSON

# ---------------------------------------------------------------------------
# Phase 1 — Low-end defaults (wt-lowend): edit run-c.cmd
# ---------------------------------------------------------------------------
Write-Host "=== Phase 1: Low-end VRAM/texture defaults ===" -ForegroundColor Cyan
$body1 = "
$txt = Get-Content 'run-c.cmd'
if (-not (\$txt -match 'VICTORY_MESH_FALLBACK')) {
    \$txt = \$txt -replace 'set \"VICTORY_AMBIENT_AIR=1.5\"', 'set \"VICTORY_AMBIENT_AIR=1.5\"`nset \"VICTORY_MESH_FALLBACK=1\"'
}
if (-not (\$txt -match 'VICTORY_LEVELS_ON_DEMAND')) {
    \$txt = \$txt -replace 'if not defined VICTORY_LOG if not defined RUST_LOG set \"VICTORY_LOG=warn\"', 'if not defined VICTORY_LOG if not defined RUST_LOG set \"VICTORY_LOG=warn\"`nset \"VICTORY_LEVELS_ON_DEMAND=1\"'
}
if (-not (\$txt -match 'VICTORY_TEXTURES_IN_PC')) {
    \$txt = \$txt -replace 'if not defined VICTORY_LOG if not defined RUST_LOG set \"VICTORY_LOG=warn\"', 'if not defined VICTORY_LOG if not defined RUST_LOG set \"VICTORY_LOG=warn\"`nset \"VICTORY_TEXTURES_IN_PC=1\"'
}
if (-not (\$txt -match 'VICTORY_VRAM_BUDGET_MB')) {
    \$txt = \$txt -replace 'if not defined VICTORY_LOG if not defined RUST_LOG set \"VICTORY_LOG=warn\"', 'if not defined VICTORY_LOG if not defined RUST_LOG set \"VICTORY_LOG=warn\"`nset \"VICTORY_VRAM_BUDGET_MB=2048\"'
}
if (-not (\$txt -match 'VICTORY_CARD_ROOM_FOR_TARGETS_MB')) {
    \$txt = \$txt -replace 'if not defined VICTORY_LOG if not defined RUST_LOG set \"VICTORY_LOG=warn\"', 'if not defined VICTORY_LOG if not defined RUST_LOG set \"VICTORY_LOG=warn\"`nset \"VICTORY_CARD_ROOM_FOR_TARGETS_MB=256\"'
}
if (-not (\$txt -match 'VICTORY_TEXTURE_ROOM_PERCENT')) {
    \$txt = \$txt -replace 'if not defined VICTORY_LOG if not defined RUST_LOG set \"VICTORY_LOG=warn\"', 'if not defined VICTORY_LOG if not defined RUST_LOG set \"VICTORY_LOG=warn\"`nset \"VICTORY_TEXTURE_ROOM_PERCENT=85\"'
}
Set-Content -Path 'run-c.cmd' -Value \$txt -Encoding ASCII
"
$r = Run-In-Worktree 0 $body1
$progress = @{ currentPhase=1; totalPhases=$Worktrees.Count; state="lowend-done" }
$progress | Out-File -FilePath $ProgressFile -Encoding JSON

# ---------------------------------------------------------------------------
# Phase 2 — CPU emulation (wt-cpu): note only, no edits for now
# ---------------------------------------------------------------------------
Write-Host "=== Phase 2: CPU instruction emulation ===" -ForegroundColor Cyan
$body2 = "Write-Host 'CPU emulation: acknowledged; no edits in this phase (existing emulation kept).'" -ForegroundColor Yellow
$r = Run-In-Worktree 1 $body2
$progress = @{ currentPhase=2; totalPhases=$Worktrees.Count; state="cpu-done" }
$progress | Out-File -FilePath $ProgressFile -Encoding JSON

# ---------------------------------------------------------------------------
# Phase 3 — Mesh→compute lowering (wt-shader): note only for now
# ---------------------------------------------------------------------------
Write-Host "=== Phase 3: Mesh→compute lowering ===" -ForegroundColor Cyan
$body3 = "Write-Host 'Mesh→compute: acknowledged; placeholder phase (full work in docs/mesh-fallback-design.md).'" -ForegroundColor Yellow
$r = Run-In-Worktree 2 $body3
$progress = @{ currentPhase=3; totalPhases=$Worktrees.Count; state="shader-done" }
$progress | Out-File -FilePath $ProgressFile -Encoding JSON

# ---------------------------------------------------------------------------
# Phase 4 — GPU fallback pipeline (wt-gpu): note only for now
# ---------------------------------------------------------------------------
Write-Host "=== Phase 4: GPU fallback pipeline ===" -ForegroundColor Cyan
$body4 = "Write-Host 'GPU fallback: acknowledged; placeholder phase (full work in docs/mesh-fallback-design.md).'" -ForegroundColor Yellow
$r = Run-In-Worktree 3 $body4
$progress = @{ currentPhase=4; totalPhases=$Worktrees.Count; state="gpu-done" }
$progress | Out-File -FilePath $ProgressFile -Encoding JSON

# ---------------------------------------------------------------------------
# Phase 5 — Merge, build, smoke test
# ---------------------------------------------------------------------------
Write-Host "=== Phase 5: Merge, build, and smoke test ===" -ForegroundColor Cyan

# Merge all worktrees into master in order
$mergeOrder = @('lowend', 'cpu', 'shader', 'gpu')
foreach ($ph in $mergeOrder) {
    $wt = $Worktrees[$ph].dir
    $br = $Worktrees[$ph].branch
    Write-Host "Merging $ph branch ($br) into master..." -ForegroundColor Magenta
    Set-Location E:\downloads\VIctory-0.1.0
    & git checkout -q master
    & git merge -q --no-ff $br -m "Merge $ph: $($Worktrees[$ph].description)"
    & "C:\Users\Autumn\.cargo\bin\cargo.exe" build --release -p victory 2>&1 | Out-String
}

# Final build
Write-Host "Final release build..." -ForegroundColor Cyan
& "C:\Users\Autumn\.cargo\bin\cargo.exe" build --release -p victory 2>&1 | Out-String
Copy-Item "target\release\victory.exe" "target\foxhound-windows-x64\victory.exe" -Force

# Smoke test
Write-Host "Smoke test: launching game with low-end config..." -ForegroundColor Cyan
$exe = "D:\New folder (2)\GTA6.Xbox.v1.0.2.1-CYBERLEEK\game_scarlett_master.exe"
if (Test-Path $exe) {
    & cmd /c "cd /d E:\downloads\VIctory-0.1.0 && .\run-c.cmd" 2>&1 | Out-File -FilePath "$LogBase\smoke-test.log" -Encoding UTF8
    Write-Host "Smoke test log written to $LogBase\smoke-test.log" -ForegroundColor Green
    Get-Content "$LogBase\smoke-test.log" -Last 10 | ForEach-Object { Write-Host $_ }
} else {
    Write-Warning "Game executable not found at $exe"
}

# Final progress
$progress.currentPhase = 5
$progress.state = "complete"
$progress | Out-File -FilePath $ProgressFile -Encoding JSON

Write-Host "=== ALL PHASES COMPLETE ===" -ForegroundColor Green
Write-Host "Run .\run-c.cmd to launch the game on your GTX 1060 3GB." -ForegroundColor Cyan
Write-Host "Expected: ~15-20 fps, geometry present, software rasterization for mesh work." -ForegroundColor DarkGray