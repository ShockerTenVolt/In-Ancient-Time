@echo off
setlocal DisableDelayedExpansion
set "IAT_ARG1=%~1"
set "IAT_ARG2=%~2"
powershell.exe -NoLogo -NoProfile -Command "$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; $path=Join-Path ([IO.Path]::GetTempPath()) ('IAT-'+[guid]::NewGuid().ToString('N')+'.bat'); $code=1; try { Write-Host 'Downloading In Ancient Time 1.3.47 from GitHub Releases...'; Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/ShockerTenVolt/In-Ancient-Time/releases/download/v1.3.47/Install-In-Ancient-Time.bat' -OutFile $path; if ((Get-Item -LiteralPath $path).Length -ne 299073843 -or (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne 'd3d22cd0315eaa83b969fe5a0854093833c1f7cd5ae06c67ec8b966818a1b5fe') { throw 'The download failed verification.' }; $options=@(); if ($env:IAT_ARG1) { $options+=$env:IAT_ARG1 }; if ($env:IAT_ARG2) { $options+=$env:IAT_ARG2 }; & $path @options; $code=$LASTEXITCODE } catch { Write-Host $_; Read-Host 'Press Enter to close' } finally { if ([IO.File]::Exists($path)) { [IO.File]::Delete($path) } }; exit $code"
exit /b %ERRORLEVEL%
