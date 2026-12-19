@echo off
rem Met a jour le depot local sur la branche indiquee puis compile l executable release.
rem Usage, depuis PowerShell ouvert dans le dossier du depot :
rem   scripts\windows\maj-build.bat NOM_DE_BRANCHE
rem Tout tient dans un seul bloc, que cmd lit en entier avant de commencer : ainsi
rem une modification de ce fichier par git checkout en cours de route est sans effet.
(if "%~1"=="" (echo Usage : scripts\windows\maj-build.bat ^<nom-de-branche^> & exit /b 2) else (powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0maj-build.ps1" -Branch "%~1" -Destination "%~dp0..\.." & exit /b))
