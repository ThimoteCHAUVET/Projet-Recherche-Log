@echo off
rem Lance banc-vmware.ps1 (montage du banc sous VMware et essai E10). Garder cette fenetre ouverte.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0banc-vmware.ps1" %*
echo.
echo Fin du script : voir journal.txt dans ce dossier.
pause
