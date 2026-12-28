@echo off
rem ============================================================================
rem  NCM Converter - Windows installer one-click build script
rem
rem  Produces dist\NCMConverter-Setup-3.0.0.exe (Inno Setup installer wizard).
rem  Requires:
rem    - Flutter SDK (stable) in PATH
rem    - Visual Studio 2022+ with "Desktop development with C++" workload
rem      (or a portable MSVC + SDK toolchain configured for the Ninja fallback)
rem    - Inno Setup 6 (script can auto-install it via winget into user scope)
rem ============================================================================

setlocal EnableExtensions
cd /d "%~dp0"

rem ---- 1. Locate Flutter -----------------------------------------------------
where flutter >nul 2>nul
if errorlevel 1 (
    if exist "D:\flutter-sdk\flutter\bin\flutter.bat" (
        set "PATH=D:\flutter-sdk\flutter\bin;%PATH%"
    ) else if exist "C:\flutter\bin\flutter.bat" (
        set "PATH=C:\flutter\bin;%PATH%"
    ) else if exist "%USERPROFILE%\flutter\bin\flutter.bat" (
        set "PATH=%USERPROFILE%\flutter\bin;%PATH%"
    ) else (
        echo [ERROR] Flutter SDK not found in PATH.
        echo Please install Flutter stable and add its bin directory to PATH.
        pause
        exit /b 1
    )
)

echo [1/5] flutter pub get ...
call flutter pub get
if errorlevel 1 goto :fail

rem ---- 2. Plugin symlink fallback (NTFS Junction, no admin needed) -----------
call dart run tool/ensure_plugin_junctions.dart

echo [2/5] Running tests ...
call flutter analyze
if errorlevel 1 goto :fail
call flutter test
if errorlevel 1 goto :fail

rem ---- 3. Build Windows Release ---------------------------------------------
echo [3/5] Building Windows Release ...
call flutter build windows --release
if errorlevel 1 (
    echo Standard flutter build failed (likely missing Visual Studio C++ toolchain).
    echo Trying local portable MSVC + Ninja fallback ...
    call dart run tool/build_windows_ninja_fallback.dart
    if errorlevel 1 goto :fail
)

rem ---- 4. Locate Inno Setup compiler (ISCC.exe) ------------------------------
echo [4/5] Checking Inno Setup ...
set "ISCC="
for %%P in (
    "%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe"
    "C:\Program Files (x86)\Inno Setup 6\ISCC.exe"
    "C:\Program Files\Inno Setup 6\ISCC.exe"
) do (
    if not defined ISCC if exist "%%~P" set "ISCC=%%~P"
)
if not defined ISCC (
    for /f "delims=" %%I in ('where ISCC.exe 2^>nul') do if not defined ISCC set "ISCC=%%I"
)
if not defined ISCC (
    echo Inno Setup 6 not found. Installing user-scope via winget ...
    winget install --id JRSoftware.InnoSetup -e --source winget --scope user --silent --accept-package-agreements --accept-source-agreements
    if exist "%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe" set "ISCC=%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe"
)
if not defined ISCC (
    echo [ERROR] Could not find ISCC.exe. Please install Inno Setup 6 and re-run.
    goto :fail
)

rem ---- 5. Compile the installer wizard ---------------------------------------
echo [5/5] Compiling installer with Inno Setup ...
"%ISCC%" /Q "installer\windows\NCMConverter.iss"
if errorlevel 1 goto :fail

echo.
echo [SUCCESS] Installer generated:
echo   %CD%\dist\NCMConverter-Setup-3.0.0.exe
echo.
echo Double-click the .exe to run the installation wizard.
pause
exit /b 0

:fail
echo.
echo [FAILED] Build aborted. See messages above.
pause
exit /b 1
