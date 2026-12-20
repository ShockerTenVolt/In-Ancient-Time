@echo off
setlocal DisableDelayedExpansion
set "IAT_ARG1=%~1"
set "IAT_ARG2=%~2"
powershell.exe -NoLogo -NoProfile -Command "$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; $path=Join-Path ([IO.Path]::GetTempPath()) ('IAT-'+[guid]::NewGuid().ToString('N')+'.bat'); $code=1; try { Write-Host 'Downloading In Ancient Time 1.3.57 from GitHub Releases...'; Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/ShockerTenVolt/In-Ancient-Time/releases/download/v1.3.57/Install-In-Ancient-Time.bat' -OutFile $path; if ((Get-Item -LiteralPath $path).Length -ne 301832370 -or (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne '3d05aa5332d88d5046fc50b3ff6b49aceda906c4080f7d46a1032686472ea978') { throw 'The download failed verification.' }; $options=@(); if ($env:IAT_ARG1) { $options+=$env:IAT_ARG1 }; if ($env:IAT_ARG2) { $options+=$env:IAT_ARG2 }; & $path @options; $code=$LASTEXITCODE } catch { Write-Host $_; Read-Host 'Press Enter to close' } finally { if ([IO.File]::Exists($path)) { [IO.File]::Delete($path) } }; exit $code"
exit /b %ERRORLEVEL%
