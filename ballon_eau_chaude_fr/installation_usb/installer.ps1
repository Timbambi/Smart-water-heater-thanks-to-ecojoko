# Derniere installation par cable USB : prepare la memoire de l'ESP32 pour les mises a jour par le Wi-Fi,
# en recopiant reglages, mots de passe et historique. Ensuite, tout passe par la page web du ballon.
#   installer.bat                          installation (rien n'est ecrit avant la confirmation)
#   installer.ps1 -Restaurer <memoire.bin> remet l'ESP32 exactement dans l'etat de la sauvegarde
#   installer.ps1 -Image <memoire.bin>     essai a blanc sur un fichier, sans ESP32
param([string]$Port, [string]$Restaurer, [string]$Image)
$ErrorActionPreference = 'Stop'

# Entre deux commandes, l'ESP32 reste en attente (--after no-reset) : son programme ne peut pas modifier les fichiers pendant la copie.
$script:held = $false
function Restart-Esp {
  if (-not $script:held) { return }
  $script:held = $false
  & $esptool --chip esp32 --port $Port --baud 115200 --after hard-reset flash-id | Out-Null
  if ($LASTEXITCODE) { Write-Host 'Debranchez puis rebranchez l''ESP32 pour le redemarrer.' -ForegroundColor Yellow }
}

function Stop-Install([string]$Text) { Restart-Esp; Write-Host "`nARRET : $Text" -ForegroundColor Red; exit 1 }

function Find-Tool([string]$Name, [string]$Dir) {
  $root = Join-Path $env:LOCALAPPDATA "Arduino15\packages\esp32\tools\$Dir"
  $t = Get-ChildItem $root -Recurse -Filter $Name -ErrorAction SilentlyContinue | Sort-Object { [version](($_.Directory.Name -split '-')[0]) } | Select-Object -Last 1
  if (-not $t) { Stop-Install "$Name introuvable : installez la carte ESP32 dans l'IDE Arduino." }
  $t.FullName
}

# Table de partitions (0x8000) d'une image complete de la flash : cherche la zone des fichiers (type 1, sous-type 0x82).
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
$prog    = Join-Path $PSScriptRoot 'programme'
$names   = 'bootloader.bin', 'partitions.bin', 'boot_app0.bin', 'ballon.bin'

if (-not $Restaurer) {
  foreach ($n in $names) { if (-not (Test-Path (Join-Path $prog $n))) { Stop-Install "fichier manquant : programme\$n" } }
}
if (-not $Image) {
  if (-not $Port) {
    $ports = @([IO.Ports.SerialPort]::GetPortNames() | Sort-Object -Unique)
    if ($ports.Count -eq 0) { Stop-Install "aucun ESP32 detecte : branchez le cable USB (et fermez l'IDE Arduino)." }
    $Port = $ports[0]
    if ($ports.Count -gt 1) { $Port = Read-Host "Plusieurs ports ($($ports -join ', ')). Lequel est l'ESP32 principal" }
  }
  $serial = '--chip', 'esp32', '--port', $Port, '--baud', '115200'
}

if ($Restaurer) {
  if ((Get-Item $Restaurer).Length -ne $FlashSize) { Stop-Install "ce fichier n'est pas une sauvegarde complete (4 Mo)." }
  if ((Read-Host "Remettre l'ESP32 ($Port) dans l'etat de cette sauvegarde ? Tapez OUI").Trim() -ne 'OUI') { Stop-Install 'annule, rien n''a change.' }
  & $esptool @serial write-flash --flash-mode keep --flash-freq keep --flash-size keep 0x0 $Restaurer
  if ($LASTEXITCODE) { Stop-Install 'ecriture echouee : relancez la meme commande.' }
  Write-Host "`nSauvegarde remise en place." -ForegroundColor Green
  exit 0
}

# 1. Copie complete de la memoire (elle contient les mots de passe : a garder pour soi)
$work = Join-Path ([Environment]::GetFolderPath('MyDocuments')) ('sauvegarde-ballon-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory $work | Out-Null
$dump = Join-Path $work 'memoire.bin'
if ($Image) { Copy-Item $Image $dump }
else {
  # Par morceaux de 256 Ko : un parasite sur l'USB ne fait relire que le morceau, de plus en plus lentement.
  Write-Host "1/4 Copie complete de la memoire de l'ESP32 (2 a 8 minutes)..."
  $script:held = $true
  $bauds = 460800, 230400, 115200, 115200, 115200
  $b = 0; $chunk = 0x40000; $piece = Join-Path $work 'morceau.bin'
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
          Write-Host "    Lecture coupee, nouvel essai a $($bauds[$b]) bauds..." -ForegroundColor Yellow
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
  if (-not $ok) { Stop-Install "lecture impossible, rien n'a change. Essayez un autre cable USB (court) ou une autre prise du PC, sans hub, et fermez l'IDE Arduino." }
}
$flash = [IO.File]::ReadAllBytes($dump)
if ($flash.Length -ne $FlashSize) { Stop-Install "copie incomplete, rien n'a change." }

# 2. Extraction des fichiers
Write-Host '2/4 Lecture des reglages et de l''historique...'
$old = Get-DataPartition $flash
if (-not $old) { Stop-Install "zone des fichiers introuvable, rien n'a change." }
$write = @('0x1000', "$prog\bootloader.bin", '0x8000', "$prog\partitions.bin", '0xe000', "$prog\boot_app0.bin", '0x10000', "$prog\ballon.bin")
if ($old.Offset -eq $NewOffset -and $old.Size -eq $NewSize) {
  Write-Host 'Memoire deja preparee : seul le programme sera ecrit, les fichiers ne sont pas touches.'
} else {
  $oldFs = Join-Path $work 'fichiers-avant.bin'; $newFs = Join-Path $work 'fichiers-apres.bin'
  $files = Join-Path $work 'fichiers'; $check = Join-Path $work 'controle'
  New-Item -ItemType Directory $files, $check | Out-Null
  $part = New-Object byte[] $old.Size
  [Array]::Copy($flash, [long]$old.Offset, $part, 0, [long]$old.Size)
  [IO.File]::WriteAllBytes($oldFs, $part)
  Push-Location $work # chemins relatifs : mklittlefs ne sait pas ouvrir un dossier par son chemin Windows complet
  & $mkfs -u fichiers -b 4096 -p 256 -s $old.Size fichiers-avant.bin | Out-Null
  if ($LASTEXITCODE) { Stop-Install "fichiers illisibles, rien n'a change. Sauvegarde : $work" }
  # L'ancienne page web n'est plus utile (elle est dans le programme) ; les fichiers temporaires non plus.
  Get-ChildItem $files -File | Where-Object { $_.Name -like 'index.html*' -or $_.Name -like '*.tmp' } | Remove-Item
  $cfg = Join-Path $files 'config.json'
  if (-not (Test-Path $cfg)) { Stop-Install "reglages introuvables dans l'ESP32, rien n'a change. Sauvegarde : $work" }
  try { $c = [IO.File]::ReadAllText($cfg) | ConvertFrom-Json } catch { Stop-Install "reglages illisibles, rien n'a change. Sauvegarde : $work" }
  if (-not $c.wifiSsid) { Stop-Install "pas de Wi-Fi dans les reglages lus, rien n'a change. Sauvegarde : $work" }

  # 3. Nouvelle zone de fichiers, relue et comparee fichier par fichier
  Write-Host '3/4 Preparation de la nouvelle zone et controle...'
  & $mkfs -c fichiers -b 4096 -p 256 -s $NewSize fichiers-apres.bin | Out-Null
  if ($LASTEXITCODE) { Stop-Install "les fichiers ne tiennent pas dans la nouvelle zone, rien n'a change. Sauvegarde : $work" }
  & $mkfs -u controle -b 4096 -p 256 -s $NewSize fichiers-apres.bin | Out-Null
  if ($LASTEXITCODE) { Stop-Install "controle echoue, rien n'a change. Sauvegarde : $work" }
  $src = @(Get-ChildItem $files -File -Recurse)
  foreach ($f in $src) {
    $copy = Join-Path $check $f.FullName.Substring($files.Length + 1)
    if (-not (Test-Path $copy) -or (Get-FileHash $copy).Hash -ne (Get-FileHash $f.FullName).Hash) { Stop-Install "copie differente pour $($f.Name), rien n'a change. Sauvegarde : $work" }
  }
  Write-Host "    $($src.Count) fichiers recopies a l'identique (Wi-Fi « $($c.wifiSsid) » retrouve) :"
  $src | ForEach-Object { Write-Host "      $($_.Name)  $($_.Length) octets" }
  Pop-Location
  $write += ('0x{0:x}' -f $NewOffset), $newFs
}

# 4. Ecriture
if ($Image) { Write-Host "`nEssai a blanc termine, rien n'a ete ecrit. Resultat : $work" -ForegroundColor Green; exit 0 }
Write-Host "`nPret a ecrire. Ne debranchez pas le cable pendant l'operation (2 a 3 minutes)."
if ((Read-Host 'Tapez OUI pour continuer').Trim() -ne 'OUI') { Stop-Install "annule, rien n'a change." }
Write-Host '4/4 Ecriture...'
& $esptool @serial write-flash --flash-mode keep --flash-freq keep --flash-size keep @write
$script:held = $false
if ($LASTEXITCODE) {
  Stop-Install "ecriture interrompue. Vos donnees sont dans $work. Remettez l'ancien etat avec :`n  powershell -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Port $Port -Restaurer `"$dump`"`npuis recommencez."
}
Write-Host "`nTermine. Les prochaines mises a jour se font sur la page du ballon : Systeme > Mise a jour du programme." -ForegroundColor Green
Write-Host "Sauvegarde complete (avec vos mots de passe, a ne pas partager) : $work"
