@echo off
setlocal DisableDelayedExpansion
set "IAT_ARG1=%~1"
set "IAT_ARG2=%~2"
powershell.exe -NoLogo -NoProfile -Command "$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; $path=Join-Path ([IO.Path]::GetTempPath()) ('IAT-'+[guid]::NewGuid().ToString('N')+'.bat'); $code=1; try { Write-Host 'Downloading In Ancient Time 1.3.52 from GitHub Releases...'; Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/ShockerTenVolt/In-Ancient-Time/releases/download/v1.3.52/Install-In-Ancient-Time.bat' -OutFile $path; if ((Get-Item -LiteralPath $path).Length -ne 301066677 -or (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne 'f46d033154b674f84d2aa489a5706871b3b12afd4e57d5c0af38a76b2eeb5f96') { throw 'The download failed verification.' }; $options=@(); if ($env:IAT_ARG1) { $options+=$env:IAT_ARG1 }; if ($env:IAT_ARG2) { $options+=$env:IAT_ARG2 }; & $path @options; $code=$LASTEXITCODE } catch { Write-Host $_; Read-Host 'Press Enter to close' } finally { if ([IO.File]::Exists($path)) { [IO.File]::Delete($path) } }; exit $code"
exit /b %ERRORLEVEL%
