@echo off
setlocal DisableDelayedExpansion
set "DARTFORD_INSTALLER=%~f0"
set "DARTFORD_HEADER_BYTES=0000044722"
set "DARTFORD_INPUT_ZIP=%~1"
set "DARTFORD_INSTALL_QUIET=0"
set "DARTFORD_LEGACY_SERVER=0"
set "DARTFORD_REPAIR_AP=0"
set "DARTFORD_SHADOWS_ONLY=0"
set "IAT_PZO_ONLY=1"
set "IAT_CHECK_ONLY=0"
set "IAT_OFFLINE=0"
if /i "%~1"=="/pzo" set "IAT_PZO_ONLY=1"
if /i "%~1"=="/check" set "IAT_CHECK_ONLY=1"
if /i "%~1"=="/offline" set "IAT_OFFLINE=1"
if /i "%~1"=="/offline" set "DARTFORD_INPUT_ZIP="
if /i "%~2"=="/offline" set "IAT_OFFLINE=1"
if /i "%~1"=="/graphics" set "DARTFORD_SHADOWS_ONLY=1"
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
if "%DARTFORD_INSTALL_QUIET%"=="0" if not defined IAT_VERIFIED_CHILD if "%IAT_CHECK_ONLY%"=="0" pause
exit /b %DARTFORD_RESULT%
# DARTFORD INSTALLER PAYLOAD
# Embedded as plain text in Install-In-Ancient-Time.bat by the release builder.
$ErrorActionPreference = 'Stop'
$env:PSModulePath = [IO.Path]::Combine($PSHOME,'Modules') + ';' + $env:PSModulePath
$version = '1.3.28'
$expected = '380e97ac17e0efce0df65f9028a7e6875b6eb2e560e9babbda41bfeefc3cd9dc'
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
    return @($libraries | ForEach-Object { [IO.Path]::GetFullPath($_).TrimEnd('\') } | Sort-Object -Unique)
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

# Client components only. Never change Steam subscriptions, server lists or Java approvals.
function Test-ReleaseFile($path,$sha) {
    return ([IO.File]::Exists($path) -and (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -eq $sha)
}
function Get-ReleaseFile($url,$path,$sha) {
    Write-Host ("Downloading " + [IO.Path]::GetFileName($path) + " from GitHub...")
    $client = New-Object Net.WebClient
    try {
        $client.Headers['User-Agent']='In-Ancient-Time-Setup'
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $client.DownloadFile($url,$path)
    } finally { $client.Dispose() }
    if (!(Test-ReleaseFile $path $sha)) { throw "Unrecognised download for $url. Nothing from it was installed." }
}
function Find-GraphicsMod($roots,$id) {
    foreach ($root in $roots) {
        if (![IO.Directory]::Exists($root)) { continue }
        foreach ($folder in [IO.Directory]::GetDirectories($root)) {
            foreach ($part in '42','42.0','common','') {
                $file = [IO.Path]::Combine($folder,$part,'mod.info')
                if ([IO.File]::Exists($file) -and [IO.File]::ReadAllText($file) -match ('(?im)^\s*id\s*=\s*'+[regex]::Escape($id)+'\s*$')) {
                    $folder
                    break
                }
            }
        }
    }
}
function Install-ShadowSetup {
    $libraries = @(Get-SteamLibraries)
    $games = @(foreach ($lib in $libraries) {
        $directory = Join-Path $lib 'steamapps/common/ProjectZomboid'
        if ([IO.File]::Exists("$directory/ProjectZomboid64.exe") -and [IO.File]::Exists("$directory/ProjectZomboid64.json")) { $directory }
    })
    $games = @($games | Select-Object -Unique)
    if ($games.Count -ne 1) { throw 'Could not identify a single Steam game folder. Check Steam storage or use Workshop items 3619862853 and 3850957615.' }
    $game = $games[0]
    $modsDir = Join-Path $configDir 'mods'
    Assert-DirectoryPath $game
    Assert-DirectoryPath $modsDir
    $zRoots = @($modsDir)
    $sRoots = @($modsDir)
    foreach ($lib in $libraries) {
        $zRoots += Join-Path $lib 'steamapps/workshop/content/108600/3619862853/mods'
        $sRoots += Join-Path $lib 'steamapps/workshop/content/108600/3850957615/mods'
    }
    $zb = @(Find-GraphicsMod $zRoots 'ZombieBuddy')
    $sm = @(Find-GraphicsMod $sRoots 'SMB_SHADOW')
    if ($zb.Count -gt 1 -or $sm.Count -gt 1) { throw 'Multiple local or Workshop copies found. Keep one copy each of ZombieBuddy and SMB SHADOW.' }
    $jarHash='eb79b9876332010733a8e0d7ce4fe0377846059a9e28859029e2a0fb449f6cf2'
    $dllHash='c2ae9335e717ee24b2f4a40d1a3bf77f1519762a72a0459e766a2bbafc077f6c'
    $smHash='28621f26c10e37275763114ad88af0ecfdcf0b4962575a81142b69d8d807afb4'
    $jar='ZombieBuddy.jar'; $dll='zbNative.dll'
    $hashes=@{'ZombieBuddy.jar'=$jarHash;'zbNative.dll'=$dllHash}
    $jsonName='ProjectZomboid64.json'
    $settings = [IO.File]::ReadAllText("$game/$jsonName")
    $cfg = $settings | ConvertFrom-Json
    $hook = $settings -match '(?i)-agentlib:zbNative|-javaagent:.*?ZombieBuddy\.jar|-agentpath:.*?zbNative\.dll'
    $external = $cfg.mainClass -match 'PZOEntrypoint' -and $cfg.classpath -contains $jar
    $originalHash = (Get-FileHash -LiteralPath "$game/$jsonName").Hash
    if ($sm.Count -and !(Test-ReleaseFile "$($sm[0])/42/media/java/SMB_SHADOW.jar" $smHash)) {
        throw "Existing SMB SHADOW differs from 0.4.3. Left it untouched. Check $($sm[0]) and update through its source."
    }
    if ($zb.Count -and !(Test-ReleaseFile "$($zb[0])/libs/$jar" $jarHash)) {
        throw "Existing ZombieBuddy differs from 2.3.4. Update it through its source first. https://steamcommunity.com/sharedfiles/filedetails/?id=3619862853"
    }
    $needed=@()
    $old=@{}
    foreach ($name in $jar,$dll) {
        $file = Join-Path $game $name
        if (Test-ReleaseFile $file $hashes[$name]) { continue }
        if ([IO.File]::Exists($file)) {
            $old[$name]=(Get-FileHash -LiteralPath $file).Hash
            if ($name -ne $jar -or $old[$name] -ne 'c000c1ab79873314db73f53b971ae004272aa145c03a0a42f1a61279c54837fe') {
                throw "Different $name found. Kept it unchanged. Check the official updater at https://github.com/zed-0xff/ZombieBuddy/releases"
            }
        }
        $needed += $name
    }
    if ([IO.File]::Exists("$game/ZombieBuddy.jar.new")) { throw 'A ZombieBuddy update is pending. Finish that update before installing.' }
    $patch = !$hook -and !$external -and $cfg.mainClass -match '^zombie[./]gameStates[./]MainScreenState$' -and $settings -match '"vmArgs"\s*:\s*\['
    $missingHook = !$hook -and !$external
    if ($patch -and [IO.File]::Exists("$game/$jar") -and [IO.File]::Exists("$game/$dll")) {
        # A working Steam launch option cannot be inferred from game files alone.
        $patch = (Read-Host 'ZombieBuddy files exist. Add the normal launcher hook only if you have no Steam launch option for ZombieBuddy? [y/N]') -match '^y(es)?$'
    }
    Write-Host 'Client lighting | SMB SHADOW 0.4.3 by SIMBAproduz and ZombieBuddy 2.3.4 by Zed'
    Write-Host "Game: $game"
    if ($sm.Count) { Write-Host 'Found SMB SHADOW 0.4.3.' } else { Write-Host "Add SMB_SHADOW to $modsDir" }
    if ($zb.Count) { Write-Host 'Found ZombieBuddy 2.3.4.' } else { Write-Host "Add ZombieBuddy to $modsDir" }
    if ($needed.Count) { Write-Host ("Install game files: " + ($needed -join ', ')) }
    if ($patch) { Write-Host 'Back up the standard launcher and add -agentlib:zbNative to ProjectZomboid64.json. Leave Steam launch options and alternate launchers alone.' }
    if ($external) { Write-Host 'Preserving PZOptimEngine configuration. Check the ZombieBuddy version on the game menu.' }
    if (!$sm.Count -or !$zb.Count -or $needed.Count -or $patch) {
        Write-Host 'Missing files come from the authors on GitHub and are SHA-256 checked. Java mods run with your Windows account permissions.'
        if ((Read-Host 'Set up these client components now? [Y/n]') -notmatch '^(y(es)?)?$') { Write-Host 'Skipped. Run Install-Shadows.bat to add them later.'; return }
        if (!$sm.Count -or !$zb.Count -or ($needed -contains $dll -and !(Test-ReleaseFile "$($zb[0])/libs/$dll" $dllHash))) { Get-ClientVersions }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $tag=[guid]::NewGuid().ToString('N')
        $tmp=Join-Path $configDir "IAT-graphics-$tag"
        $save=Join-Path $configDir "DartfordBackups/Graphics-$tag"
        Assert-DirectoryPath $save
        [void][IO.Directory]::CreateDirectory($modsDir)
        [void][IO.Directory]::CreateDirectory($tmp)
        $newMods=@();$written=@();$temps=@()
        try {
            $libs=Join-Path $tmp 'libs'
            [void][IO.Directory]::CreateDirectory($libs)
            if (!$sm.Count) {
                $rev='62e20ae7254073faa486c6a2d18ea05f3c61a044'
                Get-ReleaseFile "https://codeload.github.com/smbprdz/PZ--SMB_SHADOW/zip/$rev" "$tmp/smb.zip" '2f3afc49988e95faee51d1fd23a01424be7c93e2a86fa0375c2ff09dde0d0767'
                [IO.Compression.ZipFile]::ExtractToDirectory("$tmp/smb.zip","$tmp/shadow")
                $from="$tmp/shadow/PZ--SMB_SHADOW-$rev"
                [IO.Directory]::Move("$from/Contents/mods/SMB_SHADOW","$tmp/SMB_SHADOW")
                [void][IO.Directory]::CreateDirectory("$tmp/SMB_SHADOW/common")
                [IO.File]::Copy("$from/LICENSE","$tmp/SMB_SHADOW/LICENSE")
                if (!(Test-ReleaseFile "$tmp/SMB_SHADOW/42/media/java/SMB_SHADOW.jar" $smHash)) { throw 'Shadow JAR mismatch.' }
            }
            if (!$zb.Count) {
                $rev='9a08a542cfb55f7c8f4973a545639430b3c601ee'
                Get-ReleaseFile "https://codeload.github.com/zed-0xff/ZombieBuddy/zip/$rev" "$tmp/zb.zip" 'd50f2c870a5bb34d1b207c9ecfaab3de911bde4863222356f221016f552e0a07'
                [IO.Compression.ZipFile]::ExtractToDirectory("$tmp/zb.zip","$tmp/framework")
                $from="$tmp/framework/ZombieBuddy-$rev"
                [void][IO.Directory]::CreateDirectory("$tmp/ZombieBuddy")
                foreach ($n in '42','common') { [IO.Directory]::Move("$from/$n","$tmp/ZombieBuddy/$n") }
                [IO.File]::Copy("$from/LICENSE.txt","$tmp/ZombieBuddy/LICENSE.txt")
                $libs="$tmp/ZombieBuddy/libs"
                [void][IO.Directory]::CreateDirectory($libs)
            }
            foreach ($name in $jar,$dll) {
                if ($zb.Count -and $needed -notcontains $name) { continue }
                $known=if ($zb.Count) { "$($zb[0])/libs/$name" } else { "$game/$name" }
                if (Test-ReleaseFile $known $hashes[$name]) { [IO.File]::Copy($known,"$libs/$name") }
                else {
                    $release=if ($name -eq $dll) { 'v2.3.3' } else { 'v2.3.4' }
                    Get-ReleaseFile "https://github.com/zed-0xff/ZombieBuddy/releases/download/$release/$name" "$libs/$name" $hashes[$name]
                }
            }
            if ($patch) {
                $rx=[regex]'"vmArgs"\s*:\s*\['
                $arg='"-agentlib:zbNative"'
                if (@($cfg.vmArgs).Count) { $arg+=',' }
                $new=$rx.Replace($settings,('$0'+$arg),1)
                $parsed=$new | ConvertFrom-Json
                if ($parsed.vmArgs[0] -ne '-agentlib:zbNative' -or $parsed.vmArgs.Count -ne ($cfg.vmArgs.Count+1)) { throw 'Launcher validation failed.' }
                [IO.File]::WriteAllText("$libs/$jsonName",$new,[Text.UTF8Encoding]::new($false))
                $old[$jsonName]=$originalHash
                $hashes[$jsonName]=(Get-FileHash -LiteralPath "$libs/$jsonName").Hash
                $needed+=$jsonName
            }
            Confirm-GameClosed
            foreach ($name in $needed) {
                $dest="$game/$name";$file="$dest.$tag.tmp"
                if ($old.ContainsKey($name)) {
                    if (!(Test-ReleaseFile $dest $old[$name]) -or ((Get-Item -LiteralPath $dest).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Changed launcher file: $name" }
                    [void][IO.Directory]::CreateDirectory($save)
                    [IO.File]::Copy($dest,"$save/$name")
                }
                [IO.File]::Copy("$libs/$name",$file);$temps+=$file
                if (!(Test-ReleaseFile $file $hashes[$name])) { throw "Copy mismatch for $name" }
            }
            foreach ($id in 'ZombieBuddy','SMB_SHADOW') {
                if ([IO.Directory]::Exists("$tmp/$id")) {
                    if ([IO.File]::ReadAllLines("$tmp/$id/42/mod.info") -notcontains "id=$id") { throw "Invalid mod identity for $id" }
                    [IO.Directory]::Move("$tmp/$id","$modsDir/$id");$newMods+=$id
                }
            }
            foreach ($name in $needed) {
                $dest="$game/$name";$file="$dest.$tag.tmp"
                if ($old.ContainsKey($name)) {
                    if (!(Test-ReleaseFile $dest $old[$name])) { throw "$name changed during setup." }
                    [IO.File]::Replace($file,$dest,[NullString]::Value)
                } else { [IO.File]::Move($file,$dest) }
                $written+=$name
                if (!(Test-ReleaseFile $dest $hashes[$name])) { throw "Failed to verify $name" }
            }
            if ($old.Count) { Write-Host "Original game files saved in $save" }
            if ($patch) { $missingHook=$false }
        } catch {
            foreach ($name in $written) {
                if (Test-ReleaseFile "$game/$name" $hashes[$name]) {
                    if ($old.ContainsKey($name)) { [IO.File]::Copy("$save/$name","$game/$name",$true) }
                    else { [IO.File]::Delete("$game/$name") }
                }
            }
            foreach ($id in $newMods) { [IO.Directory]::Move("$modsDir/$id","$tmp/$id") }
            throw
        } finally {
            foreach ($file in $temps) { if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) } }
            if ([IO.Path]::GetDirectoryName($tmp) -eq $configDir -and [IO.Path]::GetFileName($tmp) -eq "IAT-graphics-$tag") { Remove-Item -LiteralPath $tmp -Recurse -Force }
        }
    }
    if ($missingHook) { Write-Host 'Check that your existing launcher loads ZombieBuddy. For Steam, add -agentlib:zbNative -- only if no other loader is active.' }
    Write-Host 'Client files ready. Enable ZombieBuddy and SMB SHADOW in Mods. Review the Java approval prompt, then restart. Shadow quality is in Options > Mods > SMB SHADOW.'
    Write-Host 'For a Steam multiplayer server use Workshop items 3619862853 and 3850957615. Do not subscribe a second time over local copies.'
}

# The release commit fixes the catalogue and its binaries to one snapshot.
function Read-ReleaseJson([string]$Uri) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    Invoke-RestMethod -Uri $Uri -Headers @{'User-Agent'='In-Ancient-Time-Setup';'Cache-Control'='no-cache'} -TimeoutSec 15 -ErrorAction Stop
}
function Get-IatCatalogue {
    $repo='ShockerTenVolt/In-Ancient-Time'
    $commit=(Read-ReleaseJson "https://api.github.com/repos/$repo/commits/main").sha
    if ($commit -cnotmatch '^[0-9a-f]{40}$') { throw 'Invalid release commit.' }
    $index=Read-ReleaseJson "https://raw.githubusercontent.com/$repo/$commit/installer.json"
    if ($index.schema -ne 1 -or $index.mapVersion -notmatch '^\d+\.\d+\.\d+$' -or $index.zipSha256 -notmatch '^[a-f0-9]{64}$') { throw 'Invalid release catalogue.' }
    [pscustomobject]@{Commit=$commit; Index=$index}
}
function Get-IatUpdate([string]$name,[string]$local) {
    $catalogue=Get-IatCatalogue
    $index=$catalogue.Index
    $file=$index.files.$name
    if ($file.sha256 -notmatch '^[a-f0-9]{64}$' -or [long]$file.size -lt 1000 -or [long]$file.size -gt 2GB) { throw 'Invalid installer file details.' }
    if ([version]$index.mapVersion -lt [version]$version) { throw 'Local map is ahead of the published map. Refusing to downgrade.' }
    $url = if ($name -eq 'Install-In-Ancient-Time.bat') {
        "https://media.githubusercontent.com/media/ShockerTenVolt/In-Ancient-Time/$($catalogue.Commit)/$name"
    } else { "https://raw.githubusercontent.com/ShockerTenVolt/In-Ancient-Time/$($catalogue.Commit)/$name" }
    $same=([IO.FileInfo]$local).Length -eq [long]$file.size -and (Test-ReleaseFile $local $file.sha256)
    [pscustomobject]@{Latest=$same; Tag=$index.mapVersion; Hash=$file.sha256; Size=$file.size; Uri=$url; Commit=$catalogue.Commit; Name=$name}
}
function Start-IatUpdate($release) {
    $leaf='IAT-update-'+[guid]::NewGuid().ToString('N')
    $root=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
    $dir=Join-Path $root $leaf
    $next=Join-Path $dir $release.Name
    [void][IO.Directory]::CreateDirectory($dir)
    try {
        Get-ReleaseFile $release.Uri $next $release.Hash
        if (([IO.FileInfo]$next).Length -ne $release.Size -or !(Test-ReleaseFile $next $release.Hash)) { throw 'Update verification failed.' }
        if ((Get-IatCatalogue).Commit -ne $release.Commit) { throw 'The release changed during download. Run the installer again.' }
        $switches=@()
        if ($env:DARTFORD_LEGACY_SERVER -eq '1') { $switches+='/legacy' }
        if ($env:DARTFORD_SHADOWS_ONLY -eq '1') { $switches+='/graphics' }
        if ($env:IAT_PZO_ONLY -eq '1') { $switches+='/pzo' }
        Write-Host 'Verified the new installer. Continuing with the latest release.'
        $env:IAT_VERIFIED_CHILD=$release.Hash
        try {
            & $next @switches | Out-Host
            if ($LASTEXITCODE -ne 0) { throw "Updated installer exited with code $LASTEXITCODE" }
        } finally { $env:IAT_VERIFIED_CHILD=$null }
    } finally {
        if ([IO.Path]::GetFileName($dir) -eq $leaf -and [IO.Directory]::Exists($dir)) {
            if ([IO.File]::Exists($next)) { [IO.File]::Delete($next) }
            [IO.Directory]::Delete($dir)
        }
    }
}
function Confirm-IatRelease {
    $local=$env:DARTFORD_INSTALLER
    if ($env:IAT_VERIFIED_CHILD -and (Test-ReleaseFile $local $env:IAT_VERIFIED_CHILD)) { return $true }
    $name='Install-In-Ancient-Time.bat'
    if (([IO.FileInfo]$local).Length -eq [long]$env:DARTFORD_HEADER_BYTES) {
        if ($env:IAT_PZO_ONLY -eq '1') { $name='Install-PZO.bat' }
        elseif ($env:DARTFORD_SHADOWS_ONLY -eq '1') { $name='Install-Shadows.bat' }
    }
    Write-Host "Checking $name against GitHub..."
    try { $release=Get-IatUpdate $name $local }
    catch {
        if ($env:IAT_CHECK_ONLY -eq '1') { throw }
        Write-Warning "Could not confirm the latest installer. $_"
        if ($name -ne 'Install-In-Ancient-Time.bat' -or $env:IAT_PZO_ONLY -eq '1' -or $env:DARTFORD_SHADOWS_ONLY -eq '1') { throw 'Please retry with internet access.' }
        if ((Read-Host 'Use this copy offline for the map only? [y/N]') -notmatch '^y(es)?$') { return $false }
        $env:IAT_OFFLINE='1'
        return $true
    }
    Write-Host "Local map $version. Latest published map $($release.Tag) ($($release.Commit.Substring(0,7)))."
    if ($release.Latest) { Write-Host 'This installer matches the latest release.'; return $true }
    Write-Host 'The published installer differs from this copy.'
    if ($env:IAT_CHECK_ONLY -eq '1') { return $false }
    if ($env:DARTFORD_INPUT_ZIP -and $env:DARTFORD_INPUT_ZIP -notin '/pzo','/graphics') { throw 'A custom ZIP was supplied. Obtain the matching release or run without the ZIP.' }
    if ((Read-Host 'Download, verify and run the latest installer instead? [Y/n]') -match '^(y(es)?)?$') {
        Start-IatUpdate $release
    } else { Write-Host 'Stopped. Run with /offline to use the bundled map.' }
    return $false
}
function Get-ClientVersions {
    $sm=Read-ReleaseJson 'https://api.github.com/repos/smbprdz/PZ--SMB_SHADOW/releases/latest'
    $zb=@((Read-ReleaseJson 'https://api.github.com/repos/zed-0xff/ZombieBuddy/releases?per_page=50') | Where-Object {
        !$_.prerelease -and !$_.draft -and $_.tag_name -match '^v\d+\.\d+\.\d+$' -and $_.assets.name -contains 'ZombieBuddy.jar'
    } | Sort-Object { [version]$_.tag_name.Substring(1) } -Descending)
    if (!$zb.Count -or $sm.tag_name -notmatch '^v\d+\.\d+\.\d+$') { throw 'Could not identify the latest client releases.' }
    Write-Host "Latest releases: SMB SHADOW $($sm.tag_name), ZombieBuddy $($zb[0].tag_name)."
    if ($sm.tag_name -ne 'v0.4.3' -or $zb[0].tag_name -ne 'v2.3.4') { throw 'The client releases changed. Use the current Workshop editions or a refreshed installer. No outdated components were downloaded.' }
}
function Get-PzoRelease {
    $r=Read-ReleaseJson 'https://api.github.com/repos/prop11/PZO-Launcher/releases/latest'
    if ($r.draft -or $r.prerelease -or $r.tag_name -notmatch '^v\d+(\.\d+){1,3}$') { throw 'No stable PZO release found.' }
    $files=@{}
    foreach ($n in 'PZO-Setup.zip','PZOptimEngine.jar') {
        $a=@($r.assets|Where-Object { $_.name -ceq $n })
        $url="https://github.com/prop11/PZO-Launcher/releases/download/$($r.tag_name)/$n"
        if ($a.Count -ne 1 -or $a[0].browser_download_url -cne $url -or $a[0].digest -notmatch '^sha256:[a-f0-9]{64}$' -or $a[0].size -le 0 -or $a[0].size -gt 100MB) { throw "Incomplete PZO release metadata for $n" }
        $files[$n]=[pscustomobject]@{Url=$url;Hash=$a[0].digest.Substring(7);Size=$a[0].size}
    }
    Write-Host "Latest PZO for Windows: $($r.tag_name)"
    [pscustomobject]@{Tag=$r.tag_name;Files=$files}
}
function Install-PzoClient([string]$game) {
    Assert-DirectoryPath $game
    Assert-DirectoryPath "$game/Installer_Backups"
    Assert-DirectoryPath "$configDir/Lua"
    foreach ($n in 'ProjectZomboid64.json','ProjectZomboid64.bat','projectzomboid.jar','ProjectZomboid64.exe','jre64/bin/java.exe') {
        if (![IO.File]::Exists("$game/$n")) { throw "Missing required PZO game file $n" }
    }
    $rel=Get-PzoRelease
    $jar='PZOptimEngine.jar'
    $setup='PZO-Setup.zip'
    $leaf='IAT-pzo-'+[guid]::NewGuid().ToString('N')
    $dir=Join-Path ([IO.Path]::GetTempPath()) $leaf
    [void][IO.Directory]::CreateDirectory($dir)
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        Get-ReleaseFile $rel.Files[$setup].Url "$dir/$setup" $rel.Files[$setup].Hash
        $bin=Join-Path $dir 'official'
        [IO.Compression.ZipFile]::ExtractToDirectory("$dir/$setup",$bin)
        if (![IO.File]::Exists("$bin/pzo_windows_setup.ps1") -or ![IO.File]::Exists("$bin/pzo_windows_core.ps1")) { throw 'Unknown PZO setup layout.' }
        if (Test-ReleaseFile "$game/$jar" $rel.Files[$jar].Hash) {
            [IO.File]::Copy("$game/$jar","$bin/$jar")
        } else { Get-ReleaseFile $rel.Files[$jar].Url "$bin/$jar" $rel.Files[$jar].Hash }
        if (!(Test-ReleaseFile "$bin/$jar" $rel.Files[$jar].Hash)) { throw 'PZO engine did not verify.' }
        $action=if ([IO.File]::Exists("$game/$jar")) { 'update' } else { 'install' }
        Confirm-GameClosed
        $ps=Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/powershell.exe'
        & $ps -NoProfile -STA -File "$bin/pzo_windows_setup.ps1" -Game $game -UserData $configDir -Action $action -Mode both -Yes
        if ($LASTEXITCODE -ne 0) { throw "Official PZO setup failed ($LASTEXITCODE)." }
        $cfg=[IO.File]::ReadAllText("$game/ProjectZomboid64.json") | ConvertFrom-Json
        $argsFile=[IO.File]::ReadAllText("$game/pzo-launcher.args")
        if (!(Test-ReleaseFile "$game/$jar" $rel.Files[$jar].Hash) -or $cfg.mainClass -ne 'com/pzoptimizer/PZOEntrypoint' -or
            $cfg.classpath -notcontains $jar -or $argsFile -notmatch 'com\.pzoptimizer\.PZOEntrypoint' -or
            ![IO.File]::ReadAllText("$game/ProjectZomboid64.bat").Contains('pzo-launcher.args')) { throw 'PZO launcher verification failed. See Installer_Backups.' }
        if ([IO.File]::Exists("$game/ZombieBuddy.jar") -and $cfg.classpath -notcontains 'ZombieBuddy.jar') { throw 'ZombieBuddy is missing from the PZO launcher.' }
        Write-Host "PZO $($rel.Tag) verified on both Windows launchers."
    } finally {
        if ([IO.Path]::GetFileName($dir) -eq $leaf -and [IO.Directory]::Exists($dir)) { Remove-Item -LiteralPath $dir -Recurse -Force }
    }
}
function Request-PzoSetup {
    $games=@(foreach ($lib in (Get-SteamLibraries)) {
        $path=Join-Path $lib 'steamapps/common/ProjectZomboid'
        if ([IO.File]::Exists("$path/ProjectZomboid64.exe")) { $path }
    })
    if ($games.Count -ne 1) { throw 'PZO needs a single Steam installation of Project Zomboid.' }
    Write-Host "Full PZO client setup for $($games[0])."
    Write-Host 'Uses the official prop11 Windows installer to configure the runtime, memory and both launchers. Changes are backed up under Installer_Backups.'
    if ((Read-Host 'Install or update PZO from GitHub? [Y/n]') -match '^(y(es)?)?$') { Install-PzoClient $games[0] }
}


function Show-Dependencies {
    $libraries = @(Get-SteamLibraries)
    $required = @(
        @('ZombieBuddy','3619862853','ZombieBuddy for the map and its Java helpers'),
        @('MedievalZ','3661164291','Medieval Z by Nik (MedievalZ) for starting clothes, camp chest armour and books, and the Templar kit with Great Helm'),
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
    Write-Host 'Optional robes and plain bycocket from Medieval Makeshiftery by kiyoshi. Enable medievalmakeshiftery on host and clients. https://steamcommunity.com/sharedfiles/filedetails/?id=3729408022'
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
        $url = "https://steamcommunity.com/sharedfiles/filedetails/?id=" + $dep[1]
        if ($found) {
            $link = if ($dep[0] -eq 'MedievalZ') { "  " + $url } else { '' }
            Write-Host ("Found " + $dep[2] + $link)
        }
        else {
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

function Confirm-GameClosed {
    if (Get-Process -Name ProjectZomboid64,ProjectZomboid64Debug,ProjectZomboid -ErrorAction SilentlyContinue) { throw 'Close Project Zomboid before installing the map.' }
    $servers = Get-CimInstance Win32_Process -Filter "Name='java.exe' OR Name='javaw.exe'" -ErrorAction Stop
    if ($servers | Where-Object { $_.CommandLine -match 'zombie\.(network\.GameServer|gameStates\.MainScreenState)' }) { throw 'Stop Project Zomboid and its dedicated server before updating their map.' }
}
try {
    if ($env:IAT_CHECK_ONLY -eq '1') {
        [void](Confirm-IatRelease)
        [void](Get-PzoRelease)
        Get-ClientVersions
        return
    }
    Confirm-GameClosed
    $repairOnly = $env:DARTFORD_REPAIR_AP -eq '1'
    if ($repairOnly) {
        Write-Host "Checking Aegis Panel storage. No map or save files will be replaced."
        Repair-AegisPanel
        return
    }
    $offline=$env:IAT_OFFLINE -eq '1' -or $quiet
    if (!$offline -and !(Confirm-IatRelease)) { return }
    $offline=$env:IAT_OFFLINE -eq '1' -or $quiet
    if ($env:IAT_PZO_ONLY -eq '1') {
        if ($offline) { throw 'Run PZO setup online and interactively.' }
        Request-PzoSetup
        return
    }
    if ($env:DARTFORD_SHADOWS_ONLY -eq '1') {
        if ($offline) { throw 'Run shadow setup online and interactively to review the Java components.' }
        Install-ShadowSetup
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
    $names = @('DartfordLoadTime','AnimalPopulationFix','IATAtmosphere')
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
    Write-Host "Installed In Ancient Time, Dartford Load Time, Animal Population Fix and optional Atmosphere."
    Write-Host 'For client effects, enable In Ancient Time - Atmosphere with ZombieBuddy, review ancienttime.atmosphere and restart. Adjust Zomboid/Lua/IAT-Atmosphere.properties after entering a world.'
    Write-Host 'The map includes the Build 42 framework and 17 occupations. Leave the old 10 Years Later Occupations and Profession Framework add-ons disabled.'
    Write-Host 'To unlock Tell, enable Ultimate Marksman on the server and all clients. The other 16 roles work without it. https://steamcommunity.com/sharedfiles/filedetails/?id=3775366853'
    if ($moved.Count) { Write-Host "Previous installation saved at $backupRoot" }
    Repair-AegisPanel
    if (!$offline) {
        try { Install-ShadowSetup }
        catch { Write-Warning "The map is installed. Shadow setup incomplete: $_ Run Install-Shadows.bat to retry." }
        try { Request-PzoSetup }
        catch { Write-Warning "The map is installed. PZO setup incomplete: $_ Run Install-PZO.bat to retry." }
    } else { Write-Host 'Offline or quiet install. No version check or external downloads.'; $quiet=$true }
    Show-Dependencies
    Write-Host 'Enable Medieval Z by Nik, the three tile dependencies and ZombieBuddy before In Ancient Time. Enable Dartford Load Time and Animal Population Fix. Approve ancienttime.airwaves for menu music, dead radios and silent TV channels. Restart the game after enabling the map.'
    Write-Host 'Optional B&Q solar parts and magazines. Enable Plysken Solar Revolution (PSR) on the host and all clients before looting B&Q. https://steamcommunity.com/sharedfiles/filedetails/?id=3725311427'
} finally {
    if ($stage -and [IO.Directory]::Exists($stage) -and [IO.Path]::GetDirectoryName($stage) -eq $configDir -and [IO.Path]::GetFileName($stage) -match '^Dartford-install-[0-9a-f]{32}$') { Remove-Item -LiteralPath $stage -Recurse -Force }
    if ($incoming -and [IO.File]::Exists($incoming)) { Remove-Item -LiteralPath $incoming -Force }
}

