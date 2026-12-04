@echo off
rem Lance une serie du protocole v2 sur le banc Docker (par defaut E10 1 S0 S1b S2b).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0banc-docker.ps1" %*
echo.
echo Fin : voir le dossier resultats.
pause
