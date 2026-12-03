@echo off
rem GENESIS dedicated server (Windows). Double-click to start; close the window to stop.
rem Edit the values below, or pass your own flags: start_server.bat --port=24713 --password=secret
rem All flags: see README.md, section "Dedicated server".
rem The first start asks Windows Firewall for access: allow "private networks"
rem (and "public" only if your friends join over the internet and you trust that network).

set NAME=My GENESIS server
set WORLD=server
set MODE=coop

cd /d "%~dp0"
if "%~1"=="" (
  "%~dp0GENESISServer.console.exe" --server "--name=%NAME%" "--world=%WORLD%" "--mode=%MODE%"
) else (
  "%~dp0GENESISServer.console.exe" --server %*
)
echo.
echo The server has stopped.
pause
