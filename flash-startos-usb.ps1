<#
.SYNOPSIS
    Make a bootable StartOS USB installer for the ASUS Ascent GX10 / NVIDIA DGX
    Spark (and other ARM64 UEFI computers).

.DESCRIPTION
    Easiest: double-click Flash-StartOS-USB.bat and answer the questions.

    The StartOS ARM64 .iso files only contain a boot record for optical discs
    and no partition table, so writing them byte-for-byte to a USB drive (Rufus
    "DD mode", balenaEtcher, Win32 Disk Imager) does not boot. This script
    creates a FAT32 partition and copies the installer's files onto it - the
    layout UEFI firmware boots from USB drives - then checks every file against
    the installer's own checksums.

.PARAMETER IsoPath
    The StartOS installer .iso. If left out, you'll be asked.

.PARAMETER DiskNumber
    The USB drive's disk number (as shown by Get-Disk). If left out, you'll be asked.

.PARAMETER Yes
    Don't ask for confirmation before erasing the USB drive.

.EXAMPLE
    .\flash-startos-usb.ps1

.EXAMPLE
    .\flash-startos-usb.ps1 -IsoPath "$HOME\Downloads\startos-0.4.2.1-44a6f80_aarch64-nvidia.iso" -DiskNumber 2
#>
[CmdletBinding()]
param(
    [string]$IsoPath,
    [int]$DiskNumber = -1,
    [switch]$Yes
)

$ErrorActionPreference = 'Stop'
$Label        = 'STARTOS'
$Fat32MaxFile = 4GB - 1
# Windows refuses to format FAT32 partitions larger than 32 GB, so on bigger
# drives only the first 31 GB is used (the installer needs ~3 GB).
$MaxPartMB    = 31 * 1024

function Write-Step($msg) { Write-Host ''; Write-Host "==> $msg" -ForegroundColor Cyan }
function Write-Warn($msg) { Write-Host "WARNING: $msg" -ForegroundColor Yellow }
function Format-Size([double]$bytes) {
    $u = 'B', 'KB', 'MB', 'GB', 'TB'; $i = 0
    while ($bytes -ge 1000 -and $i -lt 4) { $bytes /= 1000; $i++ }
    if ($i -eq 0) { return "$bytes B" }
    return ('{0:N1} {1}' -f $bytes, $u[$i])
}
function Close-Window([int]$code) {
    Write-Host ''
    Read-Host 'Press Enter to close this window' | Out-Null
    exit $code
}

# ---------------------------------------------------------------------------
# Run as Administrator (needed to erase and write a drive)
# ---------------------------------------------------------------------------

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    if (-not $PSCommandPath) {
        Write-Host 'Please run this from a PowerShell window opened with "Run as administrator".' -ForegroundColor Red
        exit 1
    }
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$PSCommandPath`"")
    if ($IsoPath)          { $argList += @('-IsoPath', "`"$((Resolve-Path -LiteralPath $IsoPath).Path)`"") }
    if ($DiskNumber -ge 0) { $argList += @('-DiskNumber', "$DiskNumber") }
    if ($Yes)              { $argList += '-Yes' }
    try {
        Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argList
        exit 0
    } catch {
        Write-Host 'Administrator permission is needed to write to the USB drive. Please try again and click "Yes".' -ForegroundColor Red
        Close-Window 1
    }
}

# ---------------------------------------------------------------------------
# Questions
# ---------------------------------------------------------------------------

function Get-DownloadsFolder {
    try {
        $p = (New-Object -ComObject Shell.Application).NameSpace('shell:Downloads').Self.Path
        if ($p -and (Test-Path -LiteralPath $p)) { return $p }
    } catch { }
    return (Join-Path $env:USERPROFILE 'Downloads')
}

function Select-IsoWithDialog([string]$startDir) {
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = 'Choose the StartOS installer (.iso file)'
    $dlg.Filter = 'Disc images (*.iso)|*.iso|All files (*.*)|*.*'
    if (Test-Path -LiteralPath $startDir) { $dlg.InitialDirectory = $startDir }
    $owner = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true }
    try {
        if ($dlg.ShowDialog($owner) -ne [System.Windows.Forms.DialogResult]::OK) {
            throw 'No installer file was chosen.'
        }
        return $dlg.FileName
    } finally { $owner.Dispose() }
}

function Select-Iso {
    $dl = Get-DownloadsFolder
    $desk = [Environment]::GetFolderPath('Desktop')
    $found = @(
        foreach ($dir in @($dl, $desk)) {
            if ($dir -and (Test-Path -LiteralPath $dir)) {
                Get-ChildItem -LiteralPath $dir -Filter 'startos*.iso' -File -ErrorAction SilentlyContinue
            }
        }
    ) | Sort-Object LastWriteTime -Descending
    # Offer the ARM64 installers (what the GX10 needs); if there are none, any StartOS .iso.
    $arm = @($found | Where-Object { $_.Name -match 'aarch64|arm64' })
    if ($arm.Count -gt 0) { $found = $arm } else { $found = @($found) }

    if ($found.Count -eq 0) {
        Write-Step "Couldn't find a StartOS installer (startos*.iso) in Downloads or Desktop. Please choose it."
        return (Select-IsoWithDialog $dl)
    }

    Write-Step 'Which StartOS installer should go on the USB drive?'
    for ($i = 0; $i -lt $found.Count; $i++) {
        Write-Host ('  [{0}] {1}  ({2})' -f ($i + 1), $found[$i].Name, (Format-Size $found[$i].Length))
    }
    Write-Host '  [O] Other file...'
    while ($true) {
        $ans = (Read-Host 'Type a number and press Enter [1]').Trim()
        if ($ans -eq '') { return $found[0].FullName }
        if ($ans -match '^[oO]$') { return (Select-IsoWithDialog $dl) }
        if ($ans -match '^\d+$' -and [int]$ans -ge 1 -and [int]$ans -le $found.Count) {
            return $found[[int]$ans - 1].FullName
        }
        Write-Host 'Please type one of the numbers above, or O.'
    }
}

function Get-UsbDisks {
    @(Get-Disk | Where-Object {
        # (drives under 1 GB are card readers, audio interfaces etc., not usable here)
        $_.BusType -eq 'USB' -and -not $_.IsBoot -and -not $_.IsSystem -and $_.Size -ge 1GB
    } | Sort-Object Number)
}

function Get-DiskDescription($disk) {
    $desc = '{0}  {1}' -f (Format-Size $disk.Size), $disk.FriendlyName
    $vols = @(Get-Partition -DiskNumber $disk.Number -ErrorAction SilentlyContinue |
              Where-Object { $_.DriveLetter -match '[A-Z]' } |
              ForEach-Object {
                  $v = Get-Volume -DriveLetter $_.DriveLetter -ErrorAction SilentlyContinue
                  if ($v -and $v.FileSystemLabel) { '{0}: "{1}"' -f $_.DriveLetter, $v.FileSystemLabel }
                  else { '{0}:' -f $_.DriveLetter }
              })
    if ($vols.Count -gt 0) { $desc += '  (currently ' + ($vols -join ', ') + ')' }
    return $desc
}

function Select-UsbDisk {
    Write-Step 'Which USB drive should become the StartOS installer?'
    while ($true) {
        $disks = Get-UsbDisks
        if ($disks.Count -eq 0) {
            Read-Host 'No USB drive found. Plug one in, wait a few seconds, then press Enter' | Out-Null
            continue
        }
        for ($i = 0; $i -lt $disks.Count; $i++) {
            Write-Host ('  [{0}] {1}' -f ($i + 1), (Get-DiskDescription $disks[$i]))
        }
        Write-Host '  [R] Look again (if your drive is not listed)'
        $ans = (Read-Host 'Type a number and press Enter').Trim()
        if ($ans -eq '' -or $ans -match '^[rR]$') { continue }
        if ($ans -match '^\d+$' -and [int]$ans -ge 1 -and [int]$ans -le $disks.Count) {
            return $disks[[int]$ans - 1]
        }
        Write-Host 'Please type one of the numbers above, or R.'
    }
}

# ---------------------------------------------------------------------------
# Writing
# ---------------------------------------------------------------------------

function Invoke-Diskpart([string[]]$commands) {
    $script = [IO.Path]::GetTempFileName()
    try {
        Set-Content -LiteralPath $script -Value $commands -Encoding ASCII
        $out = & diskpart.exe /s $script 2>&1
        if ($LASTEXITCODE -ne 0) {
            $out | Select-Object -Last 15 | ForEach-Object { Write-Host "    $_" }
            throw "diskpart failed (exit code $LASTEXITCODE)."
        }
    } finally { Remove-Item -LiteralPath $script -ErrorAction SilentlyContinue }
}

function Wait-DriveLetter([int]$diskNumber) {
    for ($i = 0; $i -lt 20; $i++) {
        $part = Get-Partition -DiskNumber $diskNumber -ErrorAction SilentlyContinue |
                Where-Object { $_.DriveLetter -match '[A-Z]' } | Select-Object -First 1
        if ($part) { return [string]$part.DriveLetter }
        if ($i -eq 5) {
            Get-Partition -DiskNumber $diskNumber -ErrorAction SilentlyContinue | Select-Object -First 1 |
                Add-PartitionAccessPath -AssignDriveLetter -ErrorAction SilentlyContinue
        }
        Start-Sleep -Milliseconds 500
    }
    throw 'The USB drive was formatted but Windows did not give it a drive letter. Unplug it, plug it back in, and try again.'
}

function Test-CopiedFiles([string]$root) {
    $sumFile = Join-Path $root 'sha256sum.txt'
    if (-not (Test-Path -LiteralPath $sumFile)) {
        Write-Warn "The installer has no sha256sum.txt, so the copy can't be checked."
        return
    }
    $entries = @(Get-Content -LiteralPath $sumFile | Where-Object { $_ -match '^[0-9a-fA-F]{64}\s' })
    $bad = @()
    $n = 0
    foreach ($line in $entries) {
        $n++
        if ($line -notmatch '^([0-9a-fA-F]{64})\s+\*?(?:\./)?(.+)$') { continue }
        $expected = $Matches[1].ToUpperInvariant()
        $rel = $Matches[2] -replace '/', '\'
        Write-Progress -Activity 'Checking files on the USB drive' -Status $rel -PercentComplete ($n * 100 / $entries.Count)
        $path = Join-Path $root $rel
        if (-not (Test-Path -LiteralPath $path)) { $bad += "$rel (missing)"; continue }
        if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $expected) { $bad += $rel }
    }
    Write-Progress -Activity 'Checking files on the USB drive' -Completed
    if ($bad.Count -gt 0) {
        $bad | Select-Object -First 20 | ForEach-Object { Write-Host "    BAD: $_" -ForegroundColor Red }
        throw "Some files on the USB drive don't match the installer. The drive may be faulty; try another one."
    }
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

$isoMountedByUs = $false
$exitCode = 0
try {
    $Host.UI.RawUI.WindowTitle = 'StartOS USB installer maker'
    Write-Host ''
    Write-Host 'StartOS USB installer maker - for ASUS Ascent GX10 / NVIDIA DGX Spark' -ForegroundColor White

    # 1. the installer file
    if ($IsoPath) {
        if (-not (Test-Path -LiteralPath $IsoPath -PathType Leaf)) { throw "File not found: $IsoPath" }
        $IsoPath = (Resolve-Path -LiteralPath $IsoPath).Path
    } else {
        $IsoPath = Select-Iso
    }
    $isoName = Split-Path -Leaf $IsoPath
    if ($isoName -notmatch 'aarch64|arm64') {
        Write-Warn "$isoName doesn't look like an ARM64 (aarch64) installer, which the GX10 needs."
    }

    # 2. the USB drive
    if ($DiskNumber -ge 0) {
        $disk = Get-UsbDisks | Where-Object { $_.Number -eq $DiskNumber }
        if (-not $disk) {
            throw "Disk $DiskNumber isn't a USB drive. To protect your computer's own disks, this tool only writes to USB drives."
        }
    } else {
        $disk = Select-UsbDisk
    }

    # 3. confirm
    Write-Host ''
    Write-Host "  Installer:  $isoName"
    Write-Host ("  USB drive:  {0}   (disk {1})" -f (Get-DiskDescription $disk), $disk.Number)
    Write-Host ''
    if (-not $Yes) {
        Write-Host 'Everything on this USB drive will be permanently erased.' -ForegroundColor Red
        $ans = Read-Host 'Type ERASE and press Enter to continue (anything else cancels)'
        if ($ans.Trim() -ne 'ERASE') {   # -ne is case-insensitive
            Write-Host 'Cancelled. Nothing was changed.'
            Close-Window 0
        }
    }

    # 4. open the installer
    Write-Step 'Opening the installer'
    $image = Get-DiskImage -ImagePath $IsoPath
    if (-not $image.Attached) {
        $image = Mount-DiskImage -ImagePath $IsoPath -StorageType ISO -PassThru
        $isoMountedByUs = $true
    }
    $isoLetter = $null
    for ($i = 0; $i -lt 20 -and -not $isoLetter; $i++) {
        $isoLetter = ($image | Get-Volume -ErrorAction SilentlyContinue).DriveLetter
        if (-not $isoLetter) { Start-Sleep -Milliseconds 500 }
    }
    if (-not $isoLetter) { throw "Windows opened the .iso but didn't give it a drive letter." }
    $src = "${isoLetter}:\"

    if (-not (Test-Path -LiteralPath (Join-Path $src 'EFI\boot\bootaa64.efi'))) {
        throw "This .iso has no ARM64 UEFI boot loader (EFI\boot\bootaa64.efi). Make sure you downloaded the aarch64 StartOS installer."
    }
    $files = @(Get-ChildItem -LiteralPath $src -Recurse -Force -File)
    $big = $files | Where-Object { $_.Length -gt $Fat32MaxFile } | Select-Object -First 1
    if ($big) { throw "$($big.Name) is larger than 4 GB, which FAT32 can't store. This tool can't flash this installer." }
    $isoBytes = ($files | Measure-Object -Property Length -Sum).Sum
    $partMB = [Math]::Min([Math]::Floor($disk.Size / 1MB) - 2, $MaxPartMB)
    if ($partMB * 1MB -lt $isoBytes + 100MB) {
        throw ("The USB drive is too small: it holds {0}, but the installer needs at least {1}." -f
               (Format-Size $disk.Size), (Format-Size ($isoBytes + 100MB)))
    }

    # 5. erase and format
    Write-Step 'Erasing and formatting the USB drive'
    Invoke-Diskpart @(
        "select disk $($disk.Number)",
        'attributes disk clear readonly noerr',
        'online disk noerr',
        'clean',
        'convert mbr noerr',
        "create partition primary size=$partMB",
        'active',
        "format fs=fat32 quick label=$Label",
        'assign'
    )
    $dstLetter = Wait-DriveLetter $disk.Number
    $dst = "${dstLetter}:\"

    # 6. copy
    Write-Step 'Copying the installer to the USB drive (this takes a few minutes)'
    & robocopy.exe $src $dst /E /R:2 /W:2 /A-:R /NDL /NJH /NJS /NC /NS
    if ($LASTEXITCODE -ge 8) {
        throw "Copying files to the USB drive failed (robocopy code $LASTEXITCODE). The drive may be faulty; try another one."
    }
    Write-Host ''

    # 7. verify
    Write-Step 'Checking every file on the USB drive'
    Test-CopiedFiles $dst
    Write-Host '    All files OK.'

    # 8. eject
    Write-Step 'Ejecting the USB drive'
    if ($isoMountedByUs) { Dismount-DiskImage -ImagePath $IsoPath | Out-Null; $isoMountedByUs = $false }
    try {
        (New-Object -ComObject Shell.Application).Namespace(17).ParseName("${dstLetter}:").InvokeVerb('Eject')
        Start-Sleep -Seconds 2
    } catch { }

    Write-Host ''
    Write-Host 'Done! Your StartOS USB installer is ready.' -ForegroundColor Green
    Write-Host 'Unplug it, plug it into the GX10, and turn the GX10 on. After a few minutes,'
    Write-Host 'open http://start.local in a web browser (see Step 2 in the README).'
}
catch {
    Write-Host ''
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    $exitCode = 1
}
finally {
    if ($isoMountedByUs) { Dismount-DiskImage -ImagePath $IsoPath -ErrorAction SilentlyContinue | Out-Null }
}
Close-Window $exitCode
