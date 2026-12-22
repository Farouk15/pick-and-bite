@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0find_computer.ps1"
echo Now press Run in Android Studio again.
if not "%1"=="quiet" pause
