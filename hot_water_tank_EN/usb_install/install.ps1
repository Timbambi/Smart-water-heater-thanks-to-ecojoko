# Last installation by USB cable: prepares the ESP32 memory for updates over Wi-Fi,
# copying settings, passwords and history. After that, everything goes through the tank web page.
#   install.bat                         installation (nothing is written before you confirm)
#   install.ps1 -Restore <memory.bin>   puts the ESP32 back exactly as it was in the backup
#   install.ps1 -Image <memory.bin>     dry run on a file, without an ESP32
param([string]$Port, [string]$Restore, [string]$Image)
$ErrorActionPreference = 'Stop'

# Between two commands the ESP32 stays on hold (--after no-reset): its program cannot change the files during the copy.
$script:held = $false
function Restart-Esp {
  if (-not $script:held) { return }
  $script:held = $false
  & $esptool --chip esp32 --port $Port --baud 115200 --after hard-reset flash-id | Out-Null
  if ($LASTEXITCODE) { Write-Host 'Unplug then plug the ESP32 back in to restart it.' -ForegroundColor Yellow }
}

function Stop-Install([string]$Text) { Restart-Esp; Write-Host "`nSTOPPED: $Text" -ForegroundColor Red; exit 1 }

function Find-Tool([string]$Name, [string]$Dir) {
  $root = Join-Path $env:LOCALAPPDATA "Arduino15\packages\esp32\tools\$Dir"
  $t = Get-ChildItem $root -Recurse -Filter $Name -ErrorAction SilentlyContinue | Sort-Object { [version](($_.Directory.Name -split '-')[0]) } | Select-Object -Last 1
  if (-not $t) { Stop-Install "$Name not found: install the ESP32 board in the Arduino IDE." }
  $t.FullName
}

# Partition table (0x8000) of a full flash image: looks for the file area (type 1, subtype 0x82).
function Get-DataPartition([byte[]]$Flash) {
  for ($o = 0x8000; $o -lt 0x8C00; $o += 32) {
    if ($Flash[$o] -ne 0xAA -or $Flash[$o + 1] -ne 0x50) { break }
    if ($Flash[$o + 2] -eq 1 -and $Flash[$o + 3] -eq 0x82) {
      return @{ Offset = [BitConverter]::ToUInt32($Flash, $o + 4); Size = [BitConverter]::ToUInt32($Flash, $o + 8) }
    }
  }
}

$FlashSize = 0x400000; $NewOffset = 0x370000; $NewSize = 0x80000
$esptool = Find-Tool 'esptool.exe' 'esptool_py'
$mkfs    = Find-Tool 'mklittlefs.exe' 'mklittlefs'
$prog    = Join-Path $PSScriptRoot 'program'
$names   = 'bootloader.bin', 'partitions.bin', 'boot_app0.bin', 'tank.bin'

if (-not $Restore) {
  foreach ($n in $names) { if (-not (Test-Path (Join-Path $prog $n))) { Stop-Install "missing file: program\$n" } }
}
if (-not $Image) {
  if (-not $Port) {
    $ports = @([IO.Ports.SerialPort]::GetPortNames() | Sort-Object -Unique)
    if ($ports.Count -eq 0) { Stop-Install "no ESP32 found: plug in the USB cable (and close the Arduino IDE)." }
    $Port = $ports[0]
    if ($ports.Count -gt 1) { $Port = Read-Host "Several ports ($($ports -join ', ')). Which one is the main ESP32" }
  }
  $serial = '--chip', 'esp32', '--port', $Port, '--baud', '115200'
}

if ($Restore) {
  if ((Get-Item $Restore).Length -ne $FlashSize) { Stop-Install "this file is not a full backup (4 MB)." }
  if ((Read-Host "Put the ESP32 ($Port) back to the state of this backup? Type YES").Trim() -ne 'YES') { Stop-Install 'cancelled, nothing has changed.' }
  & $esptool @serial write-flash --flash-mode keep --flash-freq keep --flash-size keep 0x0 $Restore
  if ($LASTEXITCODE) { Stop-Install 'write failed: run the same command again.' }
  Write-Host "`nBackup restored." -ForegroundColor Green
  exit 0
}

# 1. Full copy of the memory (it contains the passwords: keep it to yourself)
$work = Join-Path ([Environment]::GetFolderPath('MyDocuments')) ('tank-backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory $work | Out-Null
$dump = Join-Path $work 'memory.bin'
if ($Image) { Copy-Item $Image $dump }
else {
  # In 256 KB pieces: noise on the USB only makes that piece be read again, slower and slower.
  Write-Host "1/4 Full copy of the ESP32 memory (2 to 8 minutes)..."
  $script:held = $true
  $bauds = 460800, 230400, 115200, 115200, 115200
  $b = 0; $chunk = 0x40000; $piece = Join-Path $work 'piece.bin'
  $out = [IO.File]::Create($dump)
  try {
    for ($pos = 0; $pos -lt $FlashSize; $pos += $chunk) {
      $ok = $false
      for ($try = 0; $try -lt 5 -and -not $ok; $try++) {
        if (Test-Path $piece) { Remove-Item $piece }
        & $esptool --chip esp32 --port $Port --baud $bauds[$b] --after no-reset read-flash $pos $chunk $piece | Out-Null
        $ok = $LASTEXITCODE -eq 0 -and (Test-Path $piece) -and (Get-Item $piece).Length -eq $chunk
        if (-not $ok) {
          if ($b -lt $bauds.Count - 1) { $b++ }
          Write-Host "    Read interrupted, trying again at $($bauds[$b]) baud..." -ForegroundColor Yellow
          Start-Sleep -Seconds 1
        }
      }
      if (-not $ok) { break }
      $bytes = [IO.File]::ReadAllBytes($piece)
      $out.Write($bytes, 0, $bytes.Length)
      Write-Host "    $([int](($pos + $chunk) * 100 / $FlashSize)) %"
    }
  } finally { $out.Close() }
  if (Test-Path $piece) { Remove-Item $piece }
  if (-not $ok) { Stop-Install "cannot read, nothing has changed. Try another (short) USB cable or another port of the PC, without a hub, and close the Arduino IDE." }
}
$flash = [IO.File]::ReadAllBytes($dump)
if ($flash.Length -ne $FlashSize) { Stop-Install "incomplete copy, nothing has changed." }

# 2. Extraction of the files
Write-Host '2/4 Reading the settings and the history...'
$old = Get-DataPartition $flash
if (-not $old) { Stop-Install "file area not found, nothing has changed." }
$write = @('0x1000', "$prog\bootloader.bin", '0x8000', "$prog\partitions.bin", '0xe000', "$prog\boot_app0.bin", '0x10000', "$prog\tank.bin")
if ($old.Offset -eq $NewOffset -and $old.Size -eq $NewSize) {
  Write-Host 'Memory already prepared: only the program will be written, the files are not touched.'
} else {
  $oldFs = Join-Path $work 'files-before.bin'; $newFs = Join-Path $work 'files-after.bin'
  $files = Join-Path $work 'files'; $check = Join-Path $work 'check'
  New-Item -ItemType Directory $files, $check | Out-Null
  $part = New-Object byte[] $old.Size
  [Array]::Copy($flash, [long]$old.Offset, $part, 0, [long]$old.Size)
  [IO.File]::WriteAllBytes($oldFs, $part)
  Push-Location $work # relative paths: mklittlefs cannot open a folder by its full Windows path
  & $mkfs -u files -b 4096 -p 256 -s $old.Size files-before.bin | Out-Null
  if ($LASTEXITCODE) { Stop-Install "files unreadable, nothing has changed. Backup: $work" }
  # The old web page is no longer needed (it is inside the program); nor are the temporary files.
  Get-ChildItem $files -File | Where-Object { $_.Name -like 'index.html*' -or $_.Name -like '*.tmp' } | Remove-Item
  $cfg = Join-Path $files 'config.json'
  if (-not (Test-Path $cfg)) { Stop-Install "settings not found in the ESP32, nothing has changed. Backup: $work" }
  try { $c = [IO.File]::ReadAllText($cfg) | ConvertFrom-Json } catch { Stop-Install "settings unreadable, nothing has changed. Backup: $work" }
  if (-not $c.wifiSsid) { Stop-Install "no Wi-Fi in the settings read, nothing has changed. Backup: $work" }

  # 3. New file area, read back and compared file by file
  Write-Host '3/4 Preparing the new area and checking...'
  & $mkfs -c files -b 4096 -p 256 -s $NewSize files-after.bin | Out-Null
  if ($LASTEXITCODE) { Stop-Install "the files do not fit in the new area, nothing has changed. Backup: $work" }
  & $mkfs -u check -b 4096 -p 256 -s $NewSize files-after.bin | Out-Null
  if ($LASTEXITCODE) { Stop-Install "check failed, nothing has changed. Backup: $work" }
  $src = @(Get-ChildItem $files -File -Recurse)
  foreach ($f in $src) {
    $copy = Join-Path $check $f.FullName.Substring($files.Length + 1)
    if (-not (Test-Path $copy) -or (Get-FileHash $copy).Hash -ne (Get-FileHash $f.FullName).Hash) { Stop-Install "copy differs for $($f.Name), nothing has changed. Backup: $work" }
  }
  Write-Host "    $($src.Count) files copied identically (Wi-Fi '$($c.wifiSsid)' found):"
  $src | ForEach-Object { Write-Host "      $($_.Name)  $($_.Length) bytes" }
  Pop-Location
  $write += ('0x{0:x}' -f $NewOffset), $newFs
}

# 4. Write
if ($Image) { Write-Host "`nDry run finished, nothing was written. Result: $work" -ForegroundColor Green; exit 0 }
Write-Host "`nReady to write. Do not unplug the cable during the operation (2 to 3 minutes)."
if ((Read-Host 'Type YES to continue').Trim() -ne 'YES') { Stop-Install "cancelled, nothing has changed." }
Write-Host '4/4 Writing...'
& $esptool @serial write-flash --flash-mode keep --flash-freq keep --flash-size keep @write
$script:held = $false
if ($LASTEXITCODE) {
  Stop-Install "write interrupted. Your data is in $work. Go back to the previous state with:`n  powershell -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Port $Port -Restore `"$dump`"`nthen start again."
}
Write-Host "`nDone. The next updates are made on the tank page: System > Program update." -ForegroundColor Green
Write-Host "Full backup (with your passwords, do not share it): $work"
