@echo off
cd /d "%~dp0"
where flutter >nul 2>nul
if errorlevel 1 (
  echo Flutter was not found. Install it first: see step 1 in README.md
  pause
  exit /b 1
)
echo Adding the Android and web project files for your Flutter version...
call flutter create --org com.pickbite --project-name pick_and_bite --platforms=android,web .
if errorlevel 1 goto failed
call flutter pub get
if errorlevel 1 goto failed
echo.
echo Saving the address of this computer...
call "%~dp0find_computer.bat" quiet
echo.
echo Checking the code...
call flutter analyze > analyze.txt 2>&1
type analyze.txt
echo.
echo Setup finished. If you see lines starting with "error", send analyze.txt to Claude.
pause
exit /b 0
:failed
echo.
echo Something went wrong. Copy the red text above and send it to Claude.
pause
exit /b 1
