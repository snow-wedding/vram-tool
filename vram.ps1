<#
.SYNOPSIS
  vram.ps1 - Show what's using GPU VRAM and safely free it up for LLM work.

.DESCRIPTION
  Commands:
    status              Show total VRAM + per-process usage (default)
    free                Interactively close non-essential processes using VRAM
                          -TargetFreeGB <n>   Stop once this much VRAM is free
                          -MinMB <n>          Only consider processes using >= n MB (default 100)
                          -Yes                Close all candidates without per-process prompts
                          -DryRun             Show what would be closed, touch nothing

  Safety: system-critical processes (dwm, explorer, csrss, shell hosts, this
  terminal, etc.) are never touched. Everything else requires confirmation
  unless -Yes is passed. Graceful window-close is tried before any kill.

.EXAMPLE
  .\vram.ps1                    # status report
  .\vram.ps1 free               # interactive cleanup
  .\vram.ps1 free -TargetFreeGB 24
  .\vram.ps1 free -DryRun
#>
param(
    [Parameter(Position = 0)]
    [ValidateSet('status', 'free', 'menu')]
    [string]$Command = 'status',

    [double]$TargetFreeGB = 0,
    [int]$MinMB = 100,
    [switch]$Yes,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

# Processes we will never close: Windows session/shell infrastructure, the
# terminal you're likely running this from, and Claude itself.
$Protected = @(
    'csrss', 'dwm', 'winlogon', 'wininit', 'services', 'lsass', 'svchost',
    'explorer', 'sihost', 'ctfmon', 'fontdrvhost', 'RuntimeBroker', 'taskhostw',
    'ShellExperienceHost', 'ShellHost', 'SearchHost', 'StartMenuExperienceHost',
    'TextInputHost', 'LockApp', 'ApplicationFrameHost', 'SystemSettings',
    'WindowsTerminal', 'OpenConsole', 'conhost', 'claude', 'powershell', 'pwsh',
    'MicrosoftSecurityApp', 'MsMpEng', 'audiodg'
)

function Get-GpuTotals {
    # Returns total/used/free MiB from nvidia-smi, or $null if unavailable.
    try {
        $line = (& nvidia-smi --query-gpu=memory.total,memory.used,memory.free --format=csv,noheader,nounits 2>$null) | Select-Object -First 1
        if (-not $line) { return $null }
        $parts = $line -split ',\s*'
        [pscustomobject]@{
            TotalMB = [int]$parts[0]
            UsedMB  = [int]$parts[1]
            FreeMB  = [int]$parts[2]
        }
    } catch { $null }
}

function Get-VramByProcess {
    # Per-process GPU memory via Windows performance counters (nvidia-smi
    # cannot report per-process memory under the WDDM driver).
    # Use 'Local Usage', not 'Dedicated Usage': the latter can be wildly
    # inflated for overlay/compositor processes, summing to far more than the
    # card physically has.
    $samples = (Get-Counter '\GPU Process Memory(*)\Local Usage' -ErrorAction Stop).CounterSamples |
        Where-Object CookedValue -gt 0

    $samples | ForEach-Object {
        if ($_.InstanceName -match 'pid_(\d+)_') {
            [pscustomobject]@{ ProcId = [int]$Matches[1]; Bytes = [int64]$_.CookedValue }
        }
    } | Group-Object ProcId | ForEach-Object {
        $bytes = ($_.Group | Measure-Object Bytes -Sum).Sum
        $proc  = Get-Process -Id $_.Name -ErrorAction SilentlyContinue
        if (-not $proc) { return }
        [pscustomobject]@{
            ProcId    = $proc.Id
            Name      = $proc.ProcessName
            VramMB    = [math]::Round($bytes / 1MB)
            Window    = $proc.MainWindowTitle
            Path      = $proc.Path
            Protected = ($Protected -contains $proc.ProcessName) -or
                        ($proc.Path -and $proc.Path -like 'C:\Windows\*')
            Process   = $proc
        }
    } | Sort-Object VramMB -Descending
}

function Show-Status {
    $totals = Get-GpuTotals
    if ($totals) {
        $gpuName = (& nvidia-smi --query-gpu=name --format=csv,noheader) | Select-Object -First 1
        Write-Host ''
        Write-Host ("  {0}" -f $gpuName) -ForegroundColor Cyan
        $barWidth = 40
        $usedChars = [math]::Round($barWidth * $totals.UsedMB / $totals.TotalMB)
        $bar = ('#' * $usedChars).PadRight($barWidth, '-')
        Write-Host ("  [{0}] {1:N1} / {2:N1} GB used   {3:N1} GB free" -f `
            $bar, ($totals.UsedMB / 1024), ($totals.TotalMB / 1024), ($totals.FreeMB / 1024))
        Write-Host ''
    } else {
        Write-Warning 'nvidia-smi not found - totals unavailable, showing per-process counters only.'
    }

    $all = @(Get-VramByProcess)
    $all | Where-Object VramMB -ge 25 | ForEach-Object {
        [pscustomobject]@{
            'VRAM'    = '{0:N0} MB' -f $_.VramMB
            'PID'     = $_.ProcId
            'Process' = $_.Name
            'Status'  = if ($_.Protected) { '[protected]' } else { '' }
            'Window'  = if ($_.Window.Length -gt 45) { $_.Window.Substring(0, 42) + '...' } else { $_.Window }
        }
    } | Format-Table -AutoSize

    if ($totals) {
        $listedMB = ($all | Measure-Object VramMB -Sum).Sum
        $otherMB  = [math]::Max(0, $totals.UsedMB - $listedMB)
        Write-Host ("  Apps: {0:N1} GB   Not attributed to any one app: about {1:N1} GB" -f `
            ($listedMB / 1024), ($otherMB / 1024)) -ForegroundColor DarkGray
        Write-Host ''
    }
}

function Invoke-Free {
    param(
        [double]$TargetFreeGB = 0,
        [int]$MinMB = 100,
        [switch]$Yes,
        [switch]$DryRun
    )
    $totals = Get-GpuTotals
    if ($TargetFreeGB -gt 0 -and $totals -and ($totals.FreeMB / 1024) -ge $TargetFreeGB) {
        Write-Host ("Already {0:N1} GB free (target {1} GB) - nothing to do." -f ($totals.FreeMB / 1024), $TargetFreeGB) -ForegroundColor Green
        return
    }

    $candidates = Get-VramByProcess |
        Where-Object { -not $_.Protected -and $_.VramMB -ge $MinMB }

    if (-not $candidates) {
        Write-Host "No closable processes using >= $MinMB MB of VRAM." -ForegroundColor Green
        return
    }

    Write-Host ''
    Write-Host 'Closable VRAM users (largest first):' -ForegroundColor Cyan
    $candidates | Format-Table @{L = 'VRAM'; E = { '{0:N0} MB' -f $_.VramMB } }, ProcId, Name, Window -AutoSize

    if ($DryRun) {
        Write-Host 'Dry run - nothing was closed.' -ForegroundColor Yellow
        return
    }

    foreach ($c in $candidates) {
        # Re-check the target after each close.
        if ($TargetFreeGB -gt 0) {
            $t = Get-GpuTotals
            if ($t -and ($t.FreeMB / 1024) -ge $TargetFreeGB) {
                Write-Host ("Target reached: {0:N1} GB free." -f ($t.FreeMB / 1024)) -ForegroundColor Green
                return
            }
        }
        if (-not (Get-Process -Id $c.ProcId -ErrorAction SilentlyContinue)) { continue }

        if (-not $Yes) {
            $answer = Read-Host ("Close {0} (PID {1}, {2:N0} MB)? [y]es / [N]o / [q]uit" -f $c.Name, $c.ProcId, $c.VramMB)
            if ($answer -eq 'q') { break }
            if ($answer -ne 'y') { continue }
        }

        # Try a graceful window close first so apps can save state.
        $closed = $false
        try {
            if ($c.Process.MainWindowHandle -ne 0) {
                $null = $c.Process.CloseMainWindow()
                $closed = $c.Process.WaitForExit(4000)
            }
        } catch { }

        if (-not $closed -and (Get-Process -Id $c.ProcId -ErrorAction SilentlyContinue)) {
            if ($Yes) {
                Stop-Process -Id $c.ProcId -Force -ErrorAction SilentlyContinue
            } else {
                $answer = Read-Host ("  {0} did not close gracefully. Force kill? [y/N]" -f $c.Name)
                if ($answer -eq 'y') { Stop-Process -Id $c.ProcId -Force -ErrorAction SilentlyContinue }
            }
        }

        if (-not (Get-Process -Id $c.ProcId -ErrorAction SilentlyContinue)) {
            Write-Host ("  closed {0}" -f $c.Name) -ForegroundColor Green
        }
    }

    Start-Sleep -Seconds 2
    $t = Get-GpuTotals
    if ($t) {
        Write-Host ''
        Write-Host ("VRAM now: {0:N1} GB free of {1:N1} GB." -f ($t.FreeMB / 1024), ($t.TotalMB / 1024)) -ForegroundColor Cyan
    }
}

function Show-Menu {
    # Interactive mode for double-click launching.
    while ($true) {
        Clear-Host
        Write-Host '  VRAM Tool' -ForegroundColor White
        Show-Status
        Write-Host '  [Enter] refresh    [F] free up VRAM    [T] free until target    [Q] quit' -ForegroundColor Cyan
        $choice = (Read-Host '  Choice')
        switch ($choice.Trim().ToLower()) {
            'f' {
                Invoke-Free
                $null = Read-Host 'Press Enter to return to the menu'
            }
            't' {
                $gb = Read-Host 'How many GB of free VRAM do you want (e.g. 24)'
                if ($gb -as [double]) {
                    Invoke-Free -TargetFreeGB ([double]$gb)
                } else {
                    Write-Host 'Not a number - cancelled.' -ForegroundColor Yellow
                }
                $null = Read-Host 'Press Enter to return to the menu'
            }
            'q' { return }
            default { }
        }
    }
}

switch ($Command) {
    'status' { Show-Status }
    'free'   { Invoke-Free -TargetFreeGB $TargetFreeGB -MinMB $MinMB -Yes:$Yes -DryRun:$DryRun }
    'menu'   { Show-Menu }
}
