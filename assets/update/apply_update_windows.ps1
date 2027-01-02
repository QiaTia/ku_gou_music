# Applies a staged Windows update after the running app exits.
# Supports rollback and requests UAC elevation when the install directory is not writable.
# ASCII-only on purpose: Windows PowerShell 5.1 reads BOM-less scripts as ANSI.
param(
  [Parameter(Mandatory = $true)][int]$ParentPid,
  [Parameter(Mandatory = $true)][string]$StagedDir,
  [Parameter(Mandatory = $true)][string]$InstallDir,
  [Parameter(Mandatory = $true)][string]$ExeName,
  [Parameter(Mandatory = $true)][string]$ResultFile
)

$ErrorActionPreference = 'Stop'

function Write-Result([string]$Status, [string]$Message) {
  try {
    $payload = @{
      status  = $Status
      message = $Message
      time    = (Get-Date).ToString('o')
    } | ConvertTo-Json -Compress
    $dir = Split-Path -Parent $ResultFile
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
      New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($ResultFile, $payload, (New-Object System.Text.UTF8Encoding($false)))
  } catch {
    # Result file is best-effort diagnostics only.
  }
}

function Test-IsElevated {
  try {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
  } catch {
    return $false
  }
}

function Test-ParentWritable([string]$Dir) {
  try {
    $parent = Split-Path -Parent $Dir
    if (-not $parent) { return $false }
    $probe = Join-Path $parent ('.kgm_update_probe_' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType File -Path $probe -Force | Out-Null
    Remove-Item -LiteralPath $probe -Force
    return $true
  } catch {
    return $false
  }
}

# Restart the current (old) version when the update cannot proceed.
function Start-OldApp {
  try {
    if (Test-Path -LiteralPath $InstallDir) {
      $oldExe = Join-Path $InstallDir $ExeName
      if (Test-Path -LiteralPath $oldExe) {
        Start-Process -FilePath $oldExe -WorkingDirectory $InstallDir | Out-Null
      }
    }
  } catch {
    # Best-effort restart; nothing else to do here.
  }
}

# Move a directory, falling back to copy + delete when source and destination
# are on different volumes (Windows PowerShell 5.1 cannot Move-Item directories across drives).
function Move-Directory([string]$Source, [string]$Destination) {
  try {
    Move-Item -LiteralPath $Source -Destination $Destination -Force -ErrorAction Stop
  } catch {
    if (Test-Path -LiteralPath $Destination) {
      Remove-Item -LiteralPath $Destination -Recurse -Force -ErrorAction Stop
    }
    Copy-Item -LiteralPath $Source -Destination $Destination -Recurse -Force -ErrorAction Stop
    Remove-Item -LiteralPath $Source -Recurse -Force -ErrorAction Stop
  }
}

# 1. Wait for the app (and its windows) to exit so files are no longer locked.
$deadline = (Get-Date).AddSeconds(60)
while ($true) {
  $proc = Get-Process -Id $ParentPid -ErrorAction SilentlyContinue
  if (-not $proc) { break }
  if ((Get-Date) -gt $deadline) {
    Write-Result 'failed' 'Timed out waiting for the app to exit'
    exit 1
  }
  Start-Sleep -Milliseconds 250
}

try {
  $InstallDir = [System.IO.Path]::GetFullPath($InstallDir).TrimEnd('\')
  $StagedDir = [System.IO.Path]::GetFullPath($StagedDir).TrimEnd('\')
} catch {
  Write-Result 'failed' 'Invalid paths'
  exit 1
}

$stagedExe = Join-Path $StagedDir $ExeName
if (-not (Test-Path -LiteralPath $stagedExe)) {
  Write-Result 'failed' 'Staged executable is missing'
  exit 1
}
if (-not (Test-Path -LiteralPath $InstallDir)) {
  Write-Result 'failed' 'Install directory is missing'
  exit 1
}

# 2. Elevate once when the parent directory is not writable (e.g. Program Files).
if (-not (Test-ParentWritable $InstallDir)) {
  if (-not (Test-IsElevated)) {
    try {
      $argLine = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $PSCommandPath +
        '" -ParentPid ' + $ParentPid +
        ' -StagedDir "' + $StagedDir +
        '" -InstallDir "' + $InstallDir +
        '" -ExeName "' + $ExeName +
        '" -ResultFile "' + $ResultFile + '"'
      Start-Process -FilePath 'powershell.exe' -ArgumentList $argLine -Verb RunAs | Out-Null
      exit 0
    } catch {
      Write-Result 'failed' 'Administrator privileges are required to update this install directory'
      Start-OldApp
      exit 1
    }
  }
  Write-Result 'failed' 'Install directory is not writable'
  Start-OldApp
  exit 1
}

# 3. Swap directories with backup/rollback.
$stamp = Get-Date -Format 'yyyyMMddHHmmss'
$backupDir = "$InstallDir.bak-$stamp"
$movedOld = $false

try {
  Move-Directory $InstallDir $backupDir
  $movedOld = $true
  Move-Directory $StagedDir $InstallDir
} catch {
  $reason = $_.Exception.Message
  try {
    if (Test-Path -LiteralPath $InstallDir) {
      Remove-Item -LiteralPath $InstallDir -Recurse -Force
    }
    if ($movedOld -and (Test-Path -LiteralPath $backupDir)) {
      Move-Item -LiteralPath $backupDir -Destination $InstallDir -Force
    }
    $restoredExe = Join-Path $InstallDir $ExeName
    if (Test-Path -LiteralPath $restoredExe) {
      Start-Process -FilePath $restoredExe -WorkingDirectory $InstallDir | Out-Null
    }
  } catch {
    # Best-effort rollback; original error is reported below.
  }
  Write-Result 'failed' ('Replace failed: ' + $reason)
  exit 1
}

# 4. Start the updated app, then clean up the backup.
$newExe = Join-Path $InstallDir $ExeName
try {
  Start-Process -FilePath $newExe -WorkingDirectory $InstallDir | Out-Null
} catch {
  Write-Result 'failed' 'Updated files are in place but restarting the app failed'
  exit 1
}
if ($movedOld) {
  try {
    if (Test-Path -LiteralPath $backupDir) {
      Remove-Item -LiteralPath $backupDir -Recurse -Force
    }
  } catch {
    # Backup cleanup failure is harmless.
  }
}
Write-Result 'success' ''
exit 0
