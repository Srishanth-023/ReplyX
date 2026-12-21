@echo off
setlocal enabledelayedexpansion

REM Interactive/scriptable ReplyX release builder & installer:
REM - Dynamically resolves JDK, Android SDK, Flutter, ABI, and signing config.
REM - Cites previous version from app\pubspec.yaml and prompts for the target version.
REM - Builds universal + split release APKs and release AAB, verifies signatures,
REM   stages everything under releases\build-v<version>\ alongside SHA256SUMS.txt
REM   and RELEASE.md. Does not auto-install over USB unless --install is passed.

set "ROOT_DIR=%~dp0"
if "%ROOT_DIR:~-1%"=="\" set "ROOT_DIR=%ROOT_DIR:~0,-1%"
set "APP_DIR=%ROOT_DIR%\app"
set "PUBSPEC_FILE=%APP_DIR%\pubspec.yaml"
set "OUT_DIR=%APP_DIR%\build\app\outputs\flutter-apk"
set "BUNDLE_OUT=%APP_DIR%\build\app\outputs\bundle\release\app-release.aab"
set "SYMBOLS_DIR=%APP_DIR%\build\app\outputs\symbols"

REM --- 1. Resolve JAVA_HOME dynamically ---
if defined JAVA_HOME if not exist "%JAVA_HOME%\bin\java.exe" set "JAVA_HOME="
if not defined JAVA_HOME (
    for /f "delims=" %%J in ('where java.exe 2^>nul') do (
        if not defined JAVA_HOME (
            for %%D in ("%%~dpJ..") do (
                if exist "%%~fD\bin\javac.exe" set "JAVA_HOME=%%~fD"
            )
        )
    )
)
if not defined JAVA_HOME (
    for %%D in (
        "%ProgramFiles%\Android\Android Studio\jbr"
        "%LocalAppData%\Programs\Android Studio\jbr"
        "D:\Dev\Projects\Expense Tracker\TrackX\.trackx-tooling\jdk-21.0.13.1+2"
    ) do (
        if not defined JAVA_HOME if exist "%%~D\bin\java.exe" set "JAVA_HOME=%%~D"
    )
)
if not defined JAVA_HOME (
    for %%R in (
        "%ProgramFiles%\Eclipse Adoptium"
        "%ProgramFiles%\Java"
        "%ProgramFiles%\Microsoft"
        "%USERPROFILE%\.jdks"
    ) do (
        if exist "%%~R" (
            for /f "delims=" %%K in ('dir /b /ad /o-n "%%~R\jdk*" 2^>nul') do (
                if not defined JAVA_HOME if exist "%%~R\%%K\bin\java.exe" set "JAVA_HOME=%%~R\%%K"
            )
        )
    )
)
if not defined JAVA_HOME (
    for /f "delims=" %%K in ('dir /b /ad /o-n "C:\jdk*" 2^>nul') do (
        if not defined JAVA_HOME if exist "C:\%%K\bin\java.exe" set "JAVA_HOME=C:\%%K"
    )
)
if defined JAVA_HOME set "PATH=%JAVA_HOME%\bin;%PATH%"

REM --- 2. Resolve Android SDK dynamically ---
if defined ANDROID_SDK_ROOT if not exist "%ANDROID_SDK_ROOT%\platform-tools\adb.exe" set "ANDROID_SDK_ROOT="
if not defined ANDROID_SDK_ROOT if defined ANDROID_HOME if exist "%ANDROID_HOME%\platform-tools\adb.exe" set "ANDROID_SDK_ROOT=%ANDROID_HOME%"
if not defined ANDROID_SDK_ROOT (
    for %%S in (
        "%LOCALAPPDATA%\Android\Sdk"
        "%USERPROFILE%\AppData\Local\Android\Sdk"
        "C:\Android\Sdk"
    ) do (
        if not defined ANDROID_SDK_ROOT if exist "%%~S\platform-tools\adb.exe" set "ANDROID_SDK_ROOT=%%~S"
    )
)
if not defined ANDROID_SDK_ROOT (
    for /f "delims=" %%A in ('where adb.exe 2^>nul') do (
        if not defined ANDROID_SDK_ROOT (
            for %%D in ("%%~dpA..") do set "ANDROID_SDK_ROOT=%%~fD"
        )
    )
)
if defined ANDROID_SDK_ROOT (
    set "ANDROID_HOME=%ANDROID_SDK_ROOT%"
    set "PATH=%ANDROID_SDK_ROOT%\platform-tools;%PATH%"
)

REM --- 3. Resolve Flutter CLI dynamically ---
set "FLUTTER_BIN="
if defined FLUTTER_ROOT if exist "%FLUTTER_ROOT%\bin\flutter.bat" set "FLUTTER_BIN=%FLUTTER_ROOT%\bin\flutter.bat"
if not defined FLUTTER_BIN (
    for /f "delims=" %%F in ('where flutter.bat 2^>nul') do (
        if not defined FLUTTER_BIN set "FLUTTER_BIN=%%F"
    )
)
if not defined FLUTTER_BIN (
    for %%F in (
        "C:\flutter\bin\flutter.bat"
        "C:\flutter\flutter\bin\flutter.bat"
        "%USERPROFILE%\flutter\bin\flutter.bat"
        "%LOCALAPPDATA%\flutter\bin\flutter.bat"
    ) do (
        if not defined FLUTTER_BIN if exist "%%~F" set "FLUTTER_BIN=%%~F"
    )
)
if not defined FLUTTER_BIN (
    echo [ERROR] Flutter CLI not found. Add flutter\bin to PATH or set FLUTTER_ROOT.
    exit /b 1
)

set "ADB_BIN=adb"
if defined ANDROID_SDK_ROOT if exist "%ANDROID_SDK_ROOT%\platform-tools\adb.exe" set "ADB_BIN=%ANDROID_SDK_ROOT%\platform-tools\adb.exe"

REM --- 4. Read previous version and prompt for target version ---
if not exist "%PUBSPEC_FILE%" (
    echo [ERROR] Missing %PUBSPEC_FILE%.
    exit /b 1
)

set "PREV_FULL=0.0.0+0"
set "PREV_NAME=0.0.0"
set "PREV_CODE=0"
set "PREV_RELEASE_DIR="
for /f "usebackq tokens=1,2,3,4 delims=|" %%A in (`powershell -NoProfile -Command "$relRoot = Join-Path '%ROOT_DIR%' 'releases'; $pFile = '%PUBSPEC_FILE%'; $dirs = @(); if (Test-Path $relRoot) { $dirs = @(Get-ChildItem -Path $relRoot -Directory -Filter 'build-v*' | Sort-Object LastWriteTime -Descending) }; if ($dirs.Count -eq 0) { $raw = [System.IO.File]::ReadAllText($pFile); if ($raw -notmatch '(?m)^version:\s*0\.0\.0\+0\s*$') { $upd = [regex]::Replace($raw, '(?m)^version:\s*[^\r\n]+', 'version: 0.0.0+0'); [System.IO.File]::WriteAllText($pFile, $upd, [System.Text.UTF8Encoding]::new($false)) }; Write-Output '0.0.0+0|0.0.0|0|' } else { $latest = $dirs[0]; $vName = $latest.Name -replace '^build-v', ''; $vCode = 1; $rm = Join-Path $latest.FullName 'RELEASE.md'; if (Test-Path $rm) { $mc = Get-Content -Raw $rm; if ($mc -match 'Version\*\*:\s*`([^`+\r\n]+)\+(\d+)`') { $vName = $Matches[1]; $vCode = [int]$Matches[2] } }; Write-Output ($vName + '+' + $vCode + '|' + $vName + '|' + $vCode + '|' + $latest.FullName) }"`) do (
    set "PREV_FULL=%%A"
    set "PREV_NAME=%%B"
    set "PREV_CODE=%%C"
    set "PREV_RELEASE_DIR=%%D"
)

set /a "NEXT_CODE=PREV_CODE+1"

echo ============================================================
echo  ReplyX Release Builder
echo  Previous version: %PREV_NAME% ^(build %PREV_CODE%^)
if defined PREV_RELEASE_DIR if exist "%PREV_RELEASE_DIR%" (
    for %%D in ("%PREV_RELEASE_DIR%") do set "PREV_REL_NAME=%%~nxD"
    echo  Previous folder:  releases\!PREV_REL_NAME!
)
echo ============================================================

set "DELETE_PREV=0"
set "INSTALL_DEVICE=0"
set "DO_DELETE=0"
set "DEV_SIGNING=0"
set "ARG1="
set "ARG2="
if /i "%REPLYX_DELETE_PREV%"=="1" set "DELETE_PREV=1"
if /i "%REPLYX_INSTALL%"=="1" set "INSTALL_DEVICE=1"
if /i "%REPLYX_ALLOW_DEBUG_SIGNING%"=="1" set "DEV_SIGNING=1"
for %%P in (%*) do (
    if /i "%%~P"=="--delete-prev" (
        set "DELETE_PREV=1"
    ) else if /i "%%~P"=="--install" (
        set "INSTALL_DEVICE=1"
    ) else if /i "%%~P"=="--delete" (
        set "DO_DELETE=1"
    ) else if /i "%%~P"=="--dev-signing" (
        set "DEV_SIGNING=1"
    ) else if not defined ARG1 (
        set "ARG1=%%~P"
    ) else if not defined ARG2 (
        set "ARG2=%%~P"
    )
)

if "%DO_DELETE%"=="1" (
    set "DEL_VER=%ARG1%"
    if not defined DEL_VER set "DEL_VER=%PREV_NAME%"
    if /i "!DEL_VER:~0,1!"=="v" set "DEL_VER=!DEL_VER:~1!"
    set "TARGET_DEL=%ROOT_DIR%\releases\build-v!DEL_VER!"
    if exist "!TARGET_DEL!" (
        rmdir /s /q "!TARGET_DEL!"
        if exist "!TARGET_DEL!" (
            echo [ERROR] Failed to delete releases\build-v!DEL_VER!.
            exit /b 1
        )
        echo Deleted: releases\build-v!DEL_VER!
        powershell -NoProfile -Command "$relRoot = Join-Path '%ROOT_DIR%' 'releases'; $pFile = '%PUBSPEC_FILE%'; $dirs = @(); if (Test-Path $relRoot) { $dirs = @(Get-ChildItem -Path $relRoot -Directory -Filter 'build-v*' | Sort-Object LastWriteTime -Descending) }; $nextVer = '0.0.0+0'; if ($dirs.Count -gt 0) { $latest = $dirs[0]; $vn = $latest.Name -replace '^build-v', ''; $vc = 1; $rm = Join-Path $latest.FullName 'RELEASE.md'; if (Test-Path $rm) { $mc = Get-Content -Raw $rm; if ($mc -match 'Version\*\*:\s*`([^`+\r\n]+)\+(\d+)`') { $vn = $Matches[1]; $vc = [int]$Matches[2] } }; $nextVer = \"$vn+$vc\" }; $raw = [System.IO.File]::ReadAllText($pFile); $upd = [regex]::Replace($raw, '(?m)^version:\s*[^\r\n]+', \"version: $nextVer\"); [System.IO.File]::WriteAllText($pFile, $upd, [System.Text.UTF8Encoding]::new($false))"
    ) else (
        echo [INFO] Folder not found: releases\build-v!DEL_VER!
    )
    exit /b 0
)

set "INPUT_VER=%ARG1%"
if not defined INPUT_VER if defined REPLYX_VERSION set "INPUT_VER=%REPLYX_VERSION%"
if not defined INPUT_VER (
    if defined PREV_RELEASE_DIR (
        set /p "INPUT_VER=Enter version to build (or 'delete' to remove previous release): "
    ) else (
        set /p "INPUT_VER=Enter version to build: "
    )
)
if not defined INPUT_VER (
    echo [ERROR] Version is required.
    exit /b 1
)

if /i "%INPUT_VER%"=="delete" (
    if defined PREV_RELEASE_DIR if exist "%PREV_RELEASE_DIR%" (
        for %%D in ("%PREV_RELEASE_DIR%") do set "PREV_REL_NAME=%%~nxD"
        rmdir /s /q "%PREV_RELEASE_DIR%"
        if exist "%PREV_RELEASE_DIR%" (
            echo [ERROR] Failed to delete releases\!PREV_REL_NAME!.
            exit /b 1
        )
        echo Deleted: releases\!PREV_REL_NAME!
        powershell -NoProfile -Command "$relRoot = Join-Path '%ROOT_DIR%' 'releases'; $pFile = '%PUBSPEC_FILE%'; $dirs = @(); if (Test-Path $relRoot) { $dirs = @(Get-ChildItem -Path $relRoot -Directory -Filter 'build-v*' | Sort-Object LastWriteTime -Descending) }; $nextVer = '0.0.0+0'; if ($dirs.Count -gt 0) { $latest = $dirs[0]; $vn = $latest.Name -replace '^build-v', ''; $vc = 1; $rm = Join-Path $latest.FullName 'RELEASE.md'; if (Test-Path $rm) { $mc = Get-Content -Raw $rm; if ($mc -match 'Version\*\*:\s*`([^`+\r\n]+)\+(\d+)`') { $vn = $Matches[1]; $vc = [int]$Matches[2] } }; $nextVer = \"$vn+$vc\" }; $raw = [System.IO.File]::ReadAllText($pFile); $upd = [regex]::Replace($raw, '(?m)^version:\s*[^\r\n]+', \"version: $nextVer\"); [System.IO.File]::WriteAllText($pFile, $upd, [System.Text.UTF8Encoding]::new($false))"
    ) else (
        echo [INFO] No previous release folder found in releases\.
    )
    exit /b 0
)

set "_RAW_VER=%INPUT_VER%"
set "BUILD_NAME="
set "BUILD_CODE="
set "BUILD_FULL="
for /f "usebackq tokens=1,2,3 delims=|" %%A in (`powershell -NoProfile -Command "$raw = ($env:_RAW_VER + '').Trim() -replace '^[vV]', ''; $next = [int]%NEXT_CODE%; if ($raw -match '^([0-9]+(?:\.[0-9]+){1,2})(?:\+([0-9]+))?$') { $name = $Matches[1]; $code = if ($Matches[2]) { [int]$Matches[2] } else { $next }; if ($code -lt 1) { exit 1 }; Write-Output ($name + '|' + $code + '|' + $name + '+' + $code) } else { exit 1 }"`) do (
    set "BUILD_NAME=%%A"
    set "BUILD_CODE=%%B"
    set "BUILD_FULL=%%C"
)
set "_RAW_VER="
if not defined BUILD_NAME (
    echo [ERROR] Invalid version "%INPUT_VER%". Expected X.Y.Z or X.Y.Z+N.
    exit /b 1
)

if exist "%PREV_RELEASE_DIR%" (
    for %%D in ("%PREV_RELEASE_DIR%") do set "PREV_REL_NAME=%%~nxD"
    if "%DELETE_PREV%"=="0" if not defined ARG1 if not defined REPLYX_VERSION if not defined REPLYX_DELETE_PREV (
        set "DEL_ANSWER="
        set /p "DEL_ANSWER=Delete previous version (releases\!PREV_REL_NAME!)? [y/N]: "
        if /i "!DEL_ANSWER!"=="y" set "DELETE_PREV=1"
        if /i "!DEL_ANSWER!"=="yes" set "DELETE_PREV=1"
    )
    if "!DELETE_PREV!"=="1" (
        rmdir /s /q "%PREV_RELEASE_DIR%"
        if exist "%PREV_RELEASE_DIR%" (
            echo [ERROR] Failed to delete releases\!PREV_REL_NAME!.
            exit /b 1
        )
        echo Deleted previous release folder: releases\!PREV_REL_NAME!
    )
)

echo Building version: %BUILD_FULL% ^(name=%BUILD_NAME%, build=%BUILD_CODE%^)

REM Persist target version to pubspec.yaml so Settings and future builds track it cleanly.
powershell -NoProfile -Command "$p = '%PUBSPEC_FILE%'; $raw = [System.IO.File]::ReadAllText($p); $updated = [regex]::Replace($raw, '(?m)^version:\s*[^\r\n]+', 'version: %BUILD_FULL%'); [System.IO.File]::WriteAllText($p, $updated, [System.Text.UTF8Encoding]::new($false))"
if errorlevel 1 (
    echo [ERROR] Failed to update version in %PUBSPEC_FILE%.
    exit /b 1
)

REM --- 5. Dynamic signing resolution ---
set "_HAS_ENV_KEY=0"
set "SIGNING_MODE="
if defined REPLYX_KEYSTORE_FILE if defined REPLYX_KEY_ALIAS if defined REPLYX_STORE_PASSWORD if defined REPLYX_KEY_PASSWORD set "_HAS_ENV_KEY=1"
if exist "%APP_DIR%\android\key.properties" (
    set "SIGNING_MODE=Production keystore - app/android/key.properties"
    echo Using app\android\key.properties for production signing.
) else if "%_HAS_ENV_KEY%"=="1" (
    set "SIGNING_MODE=Environment-supplied keystore"
    echo Using environment-supplied keystore for production signing.
) else if "%DEV_SIGNING%"=="1" (
    set "SIGNING_MODE=Local debug signing - dev only"
    echo [WARN] No release keystore found; using debug signing ^(--dev-signing^).
    set "REPLYX_ALLOW_DEBUG_SIGNING=1"
) else (
    echo [ERROR] Production signing required: %APP_DIR%\android\key.properties is missing.
    echo         Configure app\android\key.properties ^(or pass --dev-signing for local testing only^).
    exit /b 1
)

set "TOTAL_STEPS=4"
if "%INSTALL_DEVICE%"=="1" set "TOTAL_STEPS=6"

echo [1/%TOTAL_STEPS%] Building universal ReplyX release APK (v%BUILD_FULL%)...
pushd "%APP_DIR%"
call "%FLUTTER_BIN%" build apk --release --obfuscate --split-debug-info="%SYMBOLS_DIR%" --build-name=%BUILD_NAME% --build-number=%BUILD_CODE% --android-skip-build-dependency-validation
if errorlevel 1 (
    popd
    echo Universal APK build failed.
    exit /b 1
)

echo [2/%TOTAL_STEPS%] Building split-ABI ReplyX release APKs (v%BUILD_FULL%)...
call "%FLUTTER_BIN%" build apk --release --split-per-abi --obfuscate --split-debug-info="%SYMBOLS_DIR%" --build-name=%BUILD_NAME% --build-number=%BUILD_CODE% --android-skip-build-dependency-validation
if errorlevel 1 (
    popd
    echo Split APK build failed.
    exit /b 1
)

echo [3/%TOTAL_STEPS%] Building ReplyX release App Bundle (.aab) (v%BUILD_FULL%)...
call "%FLUTTER_BIN%" build appbundle --release --obfuscate --split-debug-info="%SYMBOLS_DIR%" --build-name=%BUILD_NAME% --build-number=%BUILD_CODE% --android-skip-build-dependency-validation
if errorlevel 1 (
    popd
    echo AAB build failed.
    exit /b 1
)
popd

set "DEVICE_ID="
set "TARGET_ABI=universal"
if "%INSTALL_DEVICE%"=="1" (
    echo [4/%TOTAL_STEPS%] Checking connected Android device and staging release folder...
    for /f "usebackq skip=1 tokens=1,2" %%A in (`"%ADB_BIN%" devices 2^>nul`) do (
        if "%%B"=="device" (
            if not defined DEVICE_ID set "DEVICE_ID=%%A"
            echo %%A | findstr /b "emulator-" >nul || set "DEVICE_ID=%%A"
        )
    )
    if defined DEVICE_ID (
        for /f "usebackq delims=" %%A in (`"%ADB_BIN%" -s %DEVICE_ID% shell getprop ro.product.cpu.abi 2^>nul`) do (
            if not "%%A"=="" set "TARGET_ABI=%%A"
        )
    )
) else (
    echo [4/%TOTAL_STEPS%] Verifying signatures and staging release folder...
)

set "APK_SRC=%OUT_DIR%\app-release.apk"
if not exist "%APK_SRC%" set "APK_SRC=%OUT_DIR%\app-arm64-v8a-release.apk"
set "APK_OUT=%OUT_DIR%\ReplyX.apk"
set "SHA_OUT=%OUT_DIR%\ReplyX.apk.sha256"
copy /y "%APK_SRC%" "%APK_OUT%" >nul

set "APKSIGNER_BIN="
if defined ANDROID_SDK_ROOT (
    for /f "delims=" %%B in ('dir /b /ad /o-n "%ANDROID_SDK_ROOT%\build-tools" 2^>nul') do (
        if not defined APKSIGNER_BIN if exist "%ANDROID_SDK_ROOT%\build-tools\%%B\apksigner.bat" (
            set "APKSIGNER_BIN=%ANDROID_SDK_ROOT%\build-tools\%%B\apksigner.bat"
        )
    )
)
if defined APKSIGNER_BIN (
    call "%APKSIGNER_BIN%" verify "%APK_OUT%" >nul 2>&1
    if errorlevel 1 (
        echo Signature verification failed for %APK_OUT%.
        exit /b 1
    )
    for %%A in (arm64-v8a armeabi-v7a x86_64) do (
        if exist "%OUT_DIR%\app-%%A-release.apk" (
            call "%APKSIGNER_BIN%" verify "%OUT_DIR%\app-%%A-release.apk" >nul 2>&1
            if errorlevel 1 (
                echo Signature verification failed for app-%%A-release.apk.
                exit /b 1
            )
        )
    )
    echo Signature verified ^(universal + split ABIs^).
)

set "RELEASE_DIR=%ROOT_DIR%\releases\build-v%BUILD_NAME%"
set "RELEASE_APK_DIR=%RELEASE_DIR%\apk"
set "RELEASE_AAB_DIR=%RELEASE_DIR%\aab"
if not exist "%RELEASE_APK_DIR%" mkdir "%RELEASE_APK_DIR%"
if not exist "%RELEASE_AAB_DIR%" mkdir "%RELEASE_AAB_DIR%"

copy /y "%APK_SRC%" "%RELEASE_APK_DIR%\ReplyX-v%BUILD_NAME%.apk" >nul
for %%A in (arm64-v8a armeabi-v7a x86_64) do (
    if exist "%OUT_DIR%\app-%%A-release.apk" (
        copy /y "%OUT_DIR%\app-%%A-release.apk" "%RELEASE_APK_DIR%\ReplyX-v%BUILD_NAME%-%%A.apk" >nul
    )
)

if exist "%BUNDLE_OUT%" (
    copy /y "%BUNDLE_OUT%" "%RELEASE_AAB_DIR%\ReplyX-v%BUILD_NAME%.aab" >nul
) else (
    echo [ERROR] Expected AAB missing at %BUNDLE_OUT%.
    exit /b 1
)

set "APK_HASH="
for /f "skip=1 delims=" %%H in ('certutil -hashfile "%APK_OUT%" SHA256 ^| findstr /v "CertUtil"') do (
    if not defined APK_HASH set "APK_HASH=%%H"
)
if defined APK_HASH (
    > "%SHA_OUT%" echo !APK_HASH!  ReplyX.apk
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%APP_DIR%\tool\generate_release_notes.ps1" ^
  -ReleaseDir "%RELEASE_DIR%" ^
  -RootDir "%ROOT_DIR%" ^
  -BuildName "%BUILD_NAME%" ^
  -BuildCode "%BUILD_CODE%" ^
  -PrevFull "%PREV_FULL%" ^
  -SigningMode "%SIGNING_MODE%" ^
  -TargetAbi "%TARGET_ABI%"
if errorlevel 1 (
    echo [ERROR] Failed to write RELEASE.md / SHA256SUMS.txt in %RELEASE_DIR%.
    exit /b 1
)

echo.
echo Staged release artifacts in: %RELEASE_DIR%
echo   - %RELEASE_APK_DIR%\ReplyX-v%BUILD_NAME%.apk ^(universal: arm64-v8a, armeabi-v7a, x86_64^)
echo   - %RELEASE_APK_DIR%\ReplyX-v%BUILD_NAME%-^<abi^>.apk ^(split ABIs^)
echo   - %RELEASE_AAB_DIR%\ReplyX-v%BUILD_NAME%.aab
echo   - %RELEASE_DIR%\RELEASE.md
echo   - %RELEASE_DIR%\SHA256SUMS.txt
echo.

if "%INSTALL_DEVICE%"=="0" (
    echo Done. ReplyX v%BUILD_FULL% is staged in %RELEASE_DIR%.
    exit /b 0
)

if not defined DEVICE_ID (
    echo No connected Android phone found over ADB.
    echo Plug in your phone with USB debugging enabled, or install from:
    echo   %RELEASE_APK_DIR%\ReplyX-v%BUILD_NAME%.apk
    exit /b 0
)

echo Using device: %DEVICE_ID%
for /f "usebackq delims=" %%V in (`"%ADB_BIN%" -s %DEVICE_ID% shell "dumpsys package arm.sri.cbe | grep -m1 versionCode" 2^>nul`) do (
    echo Installed on %DEVICE_ID%: %%V
)

echo [5/%TOTAL_STEPS%] Installing ReplyX.apk on %DEVICE_ID%...
set "INSTALL_LOG=%TEMP%\replyx_adb_install_%RANDOM%_%RANDOM%.log"
"%ADB_BIN%" -s %DEVICE_ID% install -r "%APK_OUT%" > "%INSTALL_LOG%" 2>&1
set "INSTALL_RC=%ERRORLEVEL%"
if exist "%INSTALL_LOG%" type "%INSTALL_LOG%"
findstr /C:"Success" "%INSTALL_LOG%" >nul 2>&1
if errorlevel 1 (
    if "%INSTALL_RC%"=="0" set "INSTALL_RC=1"
)
if not "%INSTALL_RC%"=="0" (
    if exist "%INSTALL_LOG%" (
        findstr /C:"INSTALL_FAILED_UPDATE_INCOMPATIBLE" "%INSTALL_LOG%" >nul 2>&1
        if not errorlevel 1 (
            echo.
            echo Install blocked: existing arm.sri.cbe on %DEVICE_ID% uses a different signing key.
            echo Preserving existing app data; back up your rules/settings and uninstall manually before installing this build.
        )
        findstr /C:"INSTALL_FAILED_VERSION_DOWNGRADE" "%INSTALL_LOG%" >nul 2>&1
        if not errorlevel 1 (
            echo.
            echo Install blocked: existing arm.sri.cbe on %DEVICE_ID% has a higher versionCode than v%BUILD_FULL%.
            echo Either uninstall the existing ReplyX app first, or rebuild with a higher +buildNumber ^(e.g. %BUILD_NAME%+4^).
        )
    )
    del /f /q "%INSTALL_LOG%" >nul 2>&1
    echo Install failed.
    exit /b 1
)
del /f /q "%INSTALL_LOG%" >nul 2>&1

"%ADB_BIN%" -s %DEVICE_ID% push "%APK_OUT%" /sdcard/Download/ReplyX.apk >nul

echo [6/%TOTAL_STEPS%] Launching ReplyX...
"%ADB_BIN%" -s %DEVICE_ID% shell am start -W -n arm.sri.cbe/.MainActivity
if errorlevel 1 (
    echo Launch failed.
    exit /b 1
)

echo Done. ReplyX v%BUILD_FULL% is staged in %RELEASE_DIR% and running on %DEVICE_ID%.
endlocal
