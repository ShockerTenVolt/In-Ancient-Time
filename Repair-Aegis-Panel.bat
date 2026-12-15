@echo off
setlocal DisableDelayedExpansion
set "DARTFORD_INSTALLER=%~f0"
set "DARTFORD_HEADER_BYTES=0000018946"
set "DARTFORD_INPUT_ZIP=%~1"
set "DARTFORD_INSTALL_QUIET=0"
set "DARTFORD_LEGACY_SERVER=0"
set "DARTFORD_REPAIR_AP=1"
if /i "%~1"=="/aegis" set "DARTFORD_REPAIR_AP=1"
if /i "%~2"=="/aegis" set "DARTFORD_REPAIR_AP=1"
if /i "%~1"=="/legacy" set "DARTFORD_INPUT_ZIP="
if /i "%~1"=="/legacy" set "DARTFORD_LEGACY_SERVER=1"
if /i "%~2"=="/legacy" set "DARTFORD_LEGACY_SERVER=1"
if /i "%~1"=="/quiet" set "DARTFORD_INPUT_ZIP="
if /i "%~1"=="/quiet" set "DARTFORD_INSTALL_QUIET=1"
if /i "%~2"=="/quiet" set "DARTFORD_INSTALL_QUIET=1"
powershell.exe -NoLogo -NoProfile -STA -Command "try { $n=[int]$env:DARTFORD_HEADER_BYTES; $f=[IO.File]::OpenRead($env:DARTFORD_INSTALLER); try { $r=[IO.BinaryReader]::new($f); $t=[Text.Encoding]::ASCII.GetString($r.ReadBytes($n)) } finally { $f.Dispose() }; $p=[regex]::Split($t,'(?m)^# DARTFORD INSTALLER PAYLOAD\r?$'); if($p.Count -ne 2){throw 'Installer is incomplete'}; & ([scriptblock]::Create($p[1])); exit 0 } catch { [Console]::Error.WriteLine($_.Exception.Message); exit 1 }"
set "DARTFORD_RESULT=%ERRORLEVEL%"
if "%DARTFORD_INSTALL_QUIET%"=="0" pause
exit /b %DARTFORD_RESULT%
# DARTFORD INSTALLER PAYLOAD
# Embedded as plain text in Install-In-Ancient-Time.bat by the release builder.
$ErrorActionPreference = 'Stop'
$env:PSModulePath = [IO.Path]::Combine($PSHOME,'Modules') + ';' + $env:PSModulePath
$version = '1.3.15'
$expected = 'cc299001429647d85b4180248fd691f89d11155e422418e669250b20e9f9af62'
$quiet = $env:DARTFORD_INSTALL_QUIET -eq '1'
$configDir = if ($env:ZOMBOID_CACHEDIR) { $env:ZOMBOID_CACHEDIR } else { Join-Path $env:USERPROFILE 'Zomboid' }
$configDir = [IO.Path]::GetFullPath($configDir)
$incoming = $null
$stage = $null
$backup = $null
$backupMoved = $false

function Assert-DirectoryPath([string] $path) {
    for ($p = [IO.DirectoryInfo]$path; $p; $p = $p.Parent) {
        if ($p.Exists -and ($p.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "This installer cannot safely replace files through a directory link: $($p.FullName)"
        }
    }
}

function Get-SteamLibraries {
    $libraries = @()
    foreach ($key in 'HKCU:\Software\Valve\Steam','HKLM:\SOFTWARE\WOW6432Node\Valve\Steam') {
        $reg = Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue
        if ($reg) { $libraries += @($reg.SteamPath, $reg.InstallPath) | Where-Object { $_ } }
    }
    foreach ($base in @($libraries | Select-Object -Unique)) {
        $vdf = Join-Path $base 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf) {
            $libraries += [regex]::Matches([IO.File]::ReadAllText($vdf), '"path"\s+"([^"]+)"') | ForEach-Object { $_.Groups[1].Value.Replace('\\','\') }
        }
    }
    return @($libraries | Select-Object -Unique)
}

function Get-AegisDigest([string] $text) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($text))).Replace('-','') }
    finally { $sha.Dispose() }
}

function Copy-AegisData([string] $source, [string] $dest) {
    if (![IO.Directory]::Exists($source)) { return }
    Assert-DirectoryPath $source
    Assert-DirectoryPath $dest
    foreach ($entry in (Get-ChildItem -LiteralPath $source -Force)) {
        if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        $out = Join-Path $dest $entry.Name
        if ($entry.PSIsContainer) { Copy-AegisData $entry.FullName $out }
        elseif ($entry.Extension -eq '.txt' -and !(Test-Path -LiteralPath $out)) {
            [void][IO.Directory]::CreateDirectory($dest)
            [IO.File]::Copy($entry.FullName,$out,$false)
        }
    }
}

# Only change the exact Aegis Panel release that produced the repeated stats error.
# The installer distributes our adapter, never a copy of the Workshop mod.
function Repair-AegisStore([string] $base) {
    $path = Join-Path $base 'media/lua/server/Aegis_Store.lua'
    if (![IO.File]::Exists($path)) { return $false }
    Assert-DirectoryPath ([IO.Path]::GetDirectoryName($path))
    foreach ($f in @($path,(Join-Path $base 'mod.info'))) {
        if ([IO.File]::GetAttributes($f) -band [IO.FileAttributes]::ReparsePoint) { throw "Skipping linked file $f" }
    }
    if ([IO.File]::ReadAllLines((Join-Path $base 'mod.info')) -notcontains 'id=AP') { return $false }
    $before = [IO.File]::ReadAllBytes($path)
    $bom = $before.Length -ge 3 -and $before[0] -eq 239 -and $before[1] -eq 187 -and $before[2] -eq 191
    $encoding = [Text.UTF8Encoding]::new($bom,$true)
    $raw = $encoding.GetString($before).TrimStart([char]0xfeff)
    $lf = [string][char]10
    $crlf = [string][char]13 + $lf
    $src = $raw.Replace($crlf,$lf)
    $digest = Get-AegisDigest $src
    $fixed = 'e9dd51a999d6b4dcf12b0707986528abd1e5de7d80591cbe189b233c2b306827'
    if ($digest -eq $fixed) {
        Write-Host "Aegis Panel storage fix already present at $base"
        return $true
    }
    if ($digest -ne 'c99e727e1190ff651dec11a37f9320441e13dea36d2ace3e50bc080d55953df5') {
        Write-Warning "Aegis Panel version differs from the tested version. Left unchanged at $path"
        return $false
    }
    $adapter = @(
        ''
        '-- Capture AP''s own handle before any nested timer or pcall.'
        'local apStorage = getModStorage and getModStorage("AP")'
        'local function apWrite(path, append)'
        '    if not apStorage then return getFileWriter(path, true, append) end'
        '    if append then return apStorage:appender(path) end'
        '    return apStorage:writer(path)'
        'end'
        'local function apRead(path, create)'
        '    if not apStorage then return getFileReader(path, create) end'
        '    return apStorage:reader(path)'
        'end'
        ''
    ) -join $lf
    $anchor = 'local ROOT = "Aegis"' + $lf
    $ensure = 'local function ensureFile(relPath)' + $lf
    $out = $src.Replace($anchor,$anchor+$adapter).Replace('getFileWriter(relPath, true, ','apWrite(relPath, ').Replace('getFileReader(relPath, ','apRead(relPath, ')
    $out = $out.Replace($ensure,$ensure+'    if apStorage and apStorage:exists(relPath) then return end'+$lf)
    if ((Get-AegisDigest $out) -ne $fixed) { throw "Aegis repair verification failed before writing." }
    if ($raw.Contains($crlf)) { $out = $out.Replace($lf,$crlf) }
    $folder = Join-Path $configDir 'DartfordBackups\Aegis'
    Assert-DirectoryPath $folder
    [void][IO.Directory]::CreateDirectory($folder)
    $key = [guid]::NewGuid().ToString('N')
    $backupFile = Join-Path $folder ("Aegis_Store-"+$key+".bak")
    $tempFile = $path+"."+$key+".tmp"
    try {
        [IO.File]::WriteAllText($tempFile,$out,$encoding)
        if ([IO.File]::ReadAllText($tempFile) -cne $out) { throw 'Cannot verify Aegis repair.' }
        [IO.File]::Copy($path,$backupFile,$false)
        if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($backupFile)) -cne [Convert]::ToBase64String($before)) { throw 'Aegis changed during installation. Please retry.' }
        [IO.File]::Replace($tempFile,$path,[NullString]::Value)
    } finally {
        if ([IO.File]::Exists($tempFile)) { [IO.File]::Delete($tempFile) }
    }
    Write-Host "Repaired Aegis Panel storage at $path. Original saved at $backupFile"
    return $true
}

function Repair-AegisPanel {
    $candidates = @(Join-Path $configDir 'mods\AP\42')
    foreach ($lib in (Get-SteamLibraries)) {
        $candidates += Join-Path $lib 'steamapps\workshop\content\108600\3766508989\mods\AP\42'
    }
    $found = $false
    $repaired = $false
    $failed = $false
    foreach ($base in ($candidates | Select-Object -Unique)) {
        if (![IO.Directory]::Exists($base)) { continue }
        $found = $true
        try {
            if (Repair-AegisStore $base) { $repaired = $true } else { $failed = $true }
        } catch {
            $failed = $true
            Write-Warning ("Aegis Panel repair failed at " + $base + ". " + $_.Exception.Message)
        }
    }
    if (!$found) { Write-Host 'Optional Aegis Panel not detected. No repair applied.' }
    if ($repaired) {
        try { Copy-AegisData (Join-Path $configDir 'Lua\Aegis') (Join-Path $configDir 'mod_storage\ap\Aegis') }
        catch { Write-Warning ("Could not copy old Aegis data. Original files kept. " + $_.Exception.Message); $failed = $true }
    }
    if ($failed -and $repairOnly) { throw 'Aegis repair incomplete. See warnings above.' }
    if (!$repaired -and $repairOnly) { throw 'No compatible Aegis Panel installation found.' }
}

function Show-Dependencies {
    $libraries = @(Get-SteamLibraries)
    $required = @(
        @('ZombieBuddy','3619862853','ZombieBuddy for the map and its two Java helpers'),
        @('MedievalZ','3661164291','Medieval Z by Nik for starting clothes'),
        @('UnofficialMappersCommunityTilePack','3628736763','Unofficial Mappers Community Tile Pack'),
        @('simonMDsTiles','2852704777',"Simon MD's Tiles"),
        @('TYL_B42_STABLE_UNOFFICIAL','3781486512','10 Years Later for Build 42')
    )
    $localIds = @{}
    $mods = Join-Path $configDir 'mods'
    foreach ($dir in (Get-ChildItem -LiteralPath $mods -Directory)) {
        foreach ($info in @('mod.info','42/mod.info','common/mod.info')) {
            $file = Join-Path $dir.FullName $info
            if (Test-Path -LiteralPath $file) {
                foreach ($line in [IO.File]::ReadLines($file)) {
                    if ($line -match '^\s*id\s*=\s*(\S+)\s*$') { $localIds[$Matches[1]] = $true }
                }
            }
        }
    }
    $missing = @()
    foreach ($dep in $required) {
        $found = $localIds.ContainsKey($dep[0])
        foreach ($lib in $libraries) {
            $folder = Join-Path $lib ("steamapps/workshop/content/108600/" + $dep[1] + "/mods")
            if (Test-Path -LiteralPath $folder) {
                foreach ($info in (Get-ChildItem -LiteralPath $folder -Recurse -File -Filter mod.info)) {
                    if ([IO.File]::ReadAllLines($info.FullName) -contains ("id="+$dep[0])) { $found=$true; break }
                }
            }
            if ($found) { break }
        }
        if ($found) { Write-Host ("Found " + $dep[2]) }
        else {
            $url = "https://steamcommunity.com/sharedfiles/filedetails/?id=" + $dep[1]
            Write-Host ("Subscribe to " + $dep[2] + "  " + $url)
            $missing += $url
        }
    }
    if ($missing.Count -and !$quiet) {
        if ((Read-Host 'Open the missing Workshop pages to subscribe in Steam? [Y/n]') -notmatch '^[Nn]') {
            foreach ($url in $missing) { Start-Process $url }
        }
    }
}

try {
    if (Get-Process -Name ProjectZomboid64,ProjectZomboid64Debug,ProjectZomboid -ErrorAction SilentlyContinue) { throw 'Close Project Zomboid before installing the map.' }
    $servers = Get-CimInstance Win32_Process -Filter "Name='java.exe' OR Name='javaw.exe'" -ErrorAction Stop
    if ($servers | Where-Object { $_.CommandLine -match 'zombie\.(network\.GameServer|gameStates\.MainScreenState)' }) { throw 'Stop Project Zomboid and its dedicated server before updating their map.' }
    $repairOnly = $env:DARTFORD_REPAIR_AP -eq '1'
    if ($repairOnly) {
        Write-Host "Checking Aegis Panel storage. No map or save files will be replaced."
        Repair-AegisPanel
        return
    }
    Write-Host "Installing In Ancient Time $version for Project Zomboid Build 42."
    $archive = $env:DARTFORD_INPUT_ZIP
    if (!$archive) {
        $incoming = Join-Path ([IO.Path]::GetTempPath()) ("Dartford-"+[guid]::NewGuid()+".zip")
        $source = [IO.File]::OpenRead($env:DARTFORD_INSTALLER)
        try {
            $source.Position = [long]$env:DARTFORD_HEADER_BYTES
            $stream = [IO.File]::Open($incoming,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
            try { $source.CopyTo($stream) } finally { $stream.Dispose() }
        } finally { $source.Dispose() }
        $archive = $incoming
    }
    if (!(Test-Path -LiteralPath $archive -PathType Leaf)) { throw 'The supplied release ZIP could not be found.' }
    $hasher = [Security.Cryptography.SHA256]::Create()
    $inputStream = [IO.File]::OpenRead($archive)
    try { $actual = [BitConverter]::ToString($hasher.ComputeHash($inputStream)).Replace('-','') }
    finally { $inputStream.Dispose(); $hasher.Dispose() }
    if ($actual -ne $expected) { throw "ZIP verification failed. Obtain the installer and ZIP from the same release." }
    $mods = Join-Path $configDir 'mods'; $target = Join-Path $mods 'DartfordAfterfall'
    $backups = Join-Path $configDir 'DartfordBackups'
    Assert-DirectoryPath $target; Assert-DirectoryPath $backups
    [void][IO.Directory]::CreateDirectory($mods)
    $token = [guid]::NewGuid().ToString('N')
    $stage = Join-Path $configDir ("Dartford-install-"+$token)
    [void][IO.Directory]::CreateDirectory($stage)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($archive,$stage)
    $mapId = 'InAncientTime'
    $old = Test-Path -LiteralPath (Join-Path $mods 'DartfordAfterfall')
    if ($old -and (Test-Path -LiteralPath (Join-Path $mods $mapId))) { throw 'Both map identities are installed. Move the unused copy outside the mods folder before upgrading.' }
    $payload = Join-Path $stage $mapId
    $manifest = Join-Path $payload '42/mod.info'
    $info = [IO.File]::ReadAllLines($manifest)
    if ($info -notcontains 'id=InAncientTime' -or $info -notcontains "modversion=$version") { throw 'Unexpected map identity or version.' }
    $map = Join-Path $payload '42/media/maps/In Ancient Time'
    if (!(Test-Path -LiteralPath (Join-Path $map 'worldmap.xml.bin'))) { throw 'Missing compiled map.' }
    # Both clients and dedicated hosts get the same registered occupation IDs.
    $media = Join-Path $payload '42/media'
    foreach ($relative in @('registries.lua','scripts/IATOccupations.txt','lua/shared/IATProfessionFramework.lua','lua/shared/IATRoleOrder.lua','lua/shared/IATRoleText.lua','lua/shared/Translate/EN/UI.json','lua/client/IATOccupationMenu.lua','lua/client/IATSkeletonMenu.lua','lua/shared/TimedActions/IATSmashSkeleton.lua')) {
        if (![IO.File]::Exists((Join-Path $media $relative))) { throw "Incomplete map package. Missing $relative" }
    }
    $registered = [regex]::Matches([IO.File]::ReadAllText((Join-Path $media 'registries.lua')), 'CharacterProfession\.register\("iat:iat_[a-z]+"\)')
    if ($registered.Count -ne 17) { throw 'Expected all seventeen In Ancient Time occupations.' }
    foreach ($relative in @('lua/server/IATRoleKits.lua','lua/shared/IATBlooder.lua','lua/shared/AncientTimeWardrobe.lua')) {
        if (![IO.File]::Exists((Join-Path $media $relative))) { throw "Incomplete occupation package. Missing $relative" }
    }
    foreach ($role in @('templar','highwayman','architect','blooder','tell','serf')) {
        if (![IO.File]::Exists((Join-Path $media "textures/profession_iat_$role.png"))) { throw "Missing $role icon" }
    }
    $names = @('DartfordLoadTime','AnimalPopulationFix')
    foreach ($name in $names) {
        $base = Join-Path $stage $name
        if ([IO.File]::ReadAllLines((Join-Path $base '42/mod.info')) -notcontains "id=$name" -or !(Test-Path -LiteralPath (Join-Path $base "42/media/java/$name.jar"))) { throw "Missing helper $name" }
    }
    if ($env:DARTFORD_LEGACY_SERVER -eq '1' -and (Test-Path -LiteralPath (Join-Path $mods $mapId))) { throw 'A new-identity install already exists. Move it outside mods before selecting legacy-server mode.' }
    if ($old -or $env:DARTFORD_LEGACY_SERVER -eq '1') {
        # Existing saves and server INIs keep their technical keys.
        $utf = [Text.UTF8Encoding]::new($false)
        [IO.File]::WriteAllText($manifest,([IO.File]::ReadAllText($manifest).Replace('id=InAncientTime','id=DartfordAfterfall')),$utf)
        foreach ($file in (Get-ChildItem -LiteralPath (Join-Path $payload '42/media/lua') -Filter '*.lua' -File -Recurse)) {
            $txt = [IO.File]::ReadAllText($file.FullName)
            if ($txt.Contains('In Ancient Time')) {
                [IO.File]::WriteAllText($file.FullName,$txt.Replace('In Ancient Time','Dartford Afterfall'),$utf)
            }
        }
        [IO.Directory]::Move($map,(Join-Path (Split-Path -Parent $map) 'Dartford Afterfall'))
        $mapId = 'DartfordAfterfall'
        [IO.Directory]::Move($payload,(Join-Path $stage $mapId))
    }
    $backupRoot = Join-Path $backups ("Release-"+(Get-Date -Format yyyyMMdd-HHmmss)+"-"+$token.Substring(0,8))
    $moved = @()
    $installed = @()
    try {
        foreach ($name in (@($mapId)+$names)) {
            $target = Join-Path $mods $name
            Assert-DirectoryPath $target
            if ([IO.Directory]::Exists($target)) {
                [void][IO.Directory]::CreateDirectory($backupRoot)
                [IO.Directory]::Move($target,(Join-Path $backupRoot $name)); $moved += $name
            }
            [IO.Directory]::Move((Join-Path $stage $name),$target); $installed += $name
        }
    } catch {
        foreach ($name in $installed) { [IO.Directory]::Move((Join-Path $mods $name),(Join-Path $stage $name)) }
        foreach ($name in $moved) { [IO.Directory]::Move((Join-Path $backupRoot $name),(Join-Path $mods $name)) }
        throw
    }
    Write-Host "Installed In Ancient Time, Dartford Load Time and Animal Population Fix."
    Write-Host 'The map includes the Build 42 framework and 17 occupations. Leave the old 10 Years Later Occupations and Profession Framework add-ons disabled.'
    Write-Host 'To unlock Tell, enable Ultimate Marksman on the server and all clients. The other 16 roles work without it. https://steamcommunity.com/sharedfiles/filedetails/?id=3775366853'
    if ($moved.Count) { Write-Host "Previous installation saved at $backupRoot" }
    Repair-AegisPanel
    Show-Dependencies
    Write-Host 'Enable Medieval Z by Nik, the three tile dependencies and ZombieBuddy before In Ancient Time. Enable Dartford Load Time and Animal Population Fix. Approve ancienttime.airwaves for menu music, dead radios and silent TV channels. Restart the game after enabling the map.'
} finally {
    if ($stage -and [IO.Directory]::Exists($stage) -and [IO.Path]::GetDirectoryName($stage) -eq $configDir -and [IO.Path]::GetFileName($stage) -match '^Dartford-install-[0-9a-f]{32}$') { Remove-Item -LiteralPath $stage -Recurse -Force }
    if ($incoming -and [IO.File]::Exists($incoming)) { Remove-Item -LiteralPath $incoming -Force }
}

