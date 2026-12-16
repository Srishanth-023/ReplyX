@echo off
setlocal enabledelayedexpansion

REM Build ReplyX per-ABI release APKs, generate SHA-256 checksum, verify signature,
REM install onto a connected Android phone (preserving data), push to /sdcard/Download/,
REM and launch the app.

set "_NEED_JDK=0"
if not defined JAVA_HOME set "_NEED_JDK=1"
if defined JAVA_HOME if not exist "%JAVA_HOME%\bin\java.exe" set "_NEED_JDK=1"
if "%_NEED_JDK%"=="1" (
    if exist "D:\Dev\Projects\Expense Tracker\TrackX\.trackx-tooling\jdk-21.0.13.1+2\bin\java.exe" (
        set "JAVA_HOME=D:\Dev\Projects\Expense Tracker\TrackX\.trackx-tooling\jdk-21.0.13.1+2"
    ) else if exist "C:\jdk-17\bin\java.exe" (
        set "JAVA_HOME=C:\jdk-17"
    )
)
if not defined ANDROID_SDK_ROOT if exist "%LOCALAPPDATA%\Android\Sdk" set "ANDROID_SDK_ROOT=%LOCALAPPDATA%\Android\Sdk"
if not defined ANDROID_HOME set "ANDROID_HOME=%ANDROID_SDK_ROOT%"

set "FLUTTER_BIN="
if exist "C:\flutter\bin\flutter.bat" set "FLUTTER_BIN=C:\flutter\bin\flutter.bat"
if not defined FLUTTER_BIN if exist "C:\flutter\flutter\bin\flutter.bat" set "FLUTTER_BIN=C:\flutter\flutter\bin\flutter.bat"
if not defined FLUTTER_BIN (
    for /f "delims=" %%F in ('where flutter.bat 2^>nul') do (
        if not defined FLUTTER_BIN set "FLUTTER_BIN=%%F"
    )
)
if not defined FLUTTER_BIN set "FLUTTER_BIN=flutter.bat"

if defined JAVA_HOME if exist "%JAVA_HOME%\bin\java.exe" set "PATH=%JAVA_HOME%\bin;%PATH%"
if exist "C:\flutter\bin" set "PATH=C:\flutter\bin;%PATH%"
if exist "C:\flutter\flutter\bin" set "PATH=C:\flutter\flutter\bin;%PATH%"
if defined ANDROID_SDK_ROOT set "PATH=%ANDROID_SDK_ROOT%\platform-tools;%PATH%"

set "ADB_BIN=adb"
if exist "%ANDROID_SDK_ROOT%\platform-tools\adb.exe" set "ADB_BIN=%ANDROID_SDK_ROOT%\platform-tools\adb.exe"

set "ROOT_DIR=%~dp0"
set "APP_DIR=%ROOT_DIR%app"
set "OUT_DIR=%APP_DIR%\build\app\outputs\flutter-apk"
set "SYMBOLS_DIR=%APP_DIR%\build\app\outputs\symbols"
set "APK_OUT=%OUT_DIR%\ReplyX.apk"
set "SHA_OUT=%OUT_DIR%\ReplyX.apk.sha256"

if not exist "%APP_DIR%\android\key.properties" (
    echo [WARN] app\android\key.properties not found; opting into local debug signing for dev test build.
    set "REPLYX_ALLOW_DEBUG_SIGNING=1"
)

echo [1/4] Building ReplyX release APKs...
pushd "%APP_DIR%"
call "%FLUTTER_BIN%" build apk --release --split-per-abi --split-debug-info="%SYMBOLS_DIR%" --android-skip-build-dependency-validation
if errorlevel 1 (
    popd
    echo Build failed.
    exit /b 1
)
popd

echo [2/4] Checking connected Android device...
set "DEVICE_ID="
for /f "usebackq skip=1 tokens=1,2" %%A in (`"%ADB_BIN%" devices`) do (
    if "%%B"=="device" (
        if not defined DEVICE_ID set "DEVICE_ID=%%A"
        echo %%A | findstr /b "emulator-" >nul || set "DEVICE_ID=%%A"
    )
)

set "TARGET_ABI=arm64-v8a"
if defined DEVICE_ID (
    for /f "usebackq delims=" %%A in (`"%ADB_BIN%" -s %DEVICE_ID% shell getprop ro.product.cpu.abi 2^>nul`) do (
        if not "%%A"=="" set "TARGET_ABI=%%A"
    )
)

set "APK_SRC=%OUT_DIR%\app-%TARGET_ABI%-release.apk"
if not exist "%APK_SRC%" set "APK_SRC=%OUT_DIR%\app-arm64-v8a-release.apk"
copy /y "%APK_SRC%" "%APK_OUT%" >nul
echo Built: %APK_OUT% (%TARGET_ABI%)

for /f "skip=1 delims=" %%H in ('certutil -hashfile "%APK_OUT%" SHA256 ^| findstr /v "CertUtil"') do (
    if not defined APK_HASH set "APK_HASH=%%H"
)
if defined APK_HASH (
    > "%SHA_OUT%" echo !APK_HASH!  ReplyX.apk
    echo SHA-256: !APK_HASH!
)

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
    echo Signature verified.
)

if not defined DEVICE_ID (
    echo No connected Android phone found over ADB.
    echo Plug in your phone with USB debugging enabled, or copy:
    echo   %APK_OUT%
    exit /b 1
)

echo Using device: %DEVICE_ID%

echo [3/4] Installing ReplyX.apk on %DEVICE_ID%...
set "INSTALL_LOG=%TEMP%\replyx_adb_install.log"
"%ADB_BIN%" -s %DEVICE_ID% install -r "%APK_OUT%" > "%INSTALL_LOG%" 2>&1
set "INSTALL_RC=%ERRORLEVEL%"
type "%INSTALL_LOG%"
if not "%INSTALL_RC%"=="0" (
    findstr /C:"INSTALL_FAILED_UPDATE_INCOMPATIBLE" "%INSTALL_LOG%" >nul 2>&1
    if not errorlevel 1 (
        echo.
        echo Install blocked: existing cc.ubermensch.ctm on %DEVICE_ID% uses a different signing key.
        echo Preserving existing app data; back up your rules/settings and uninstall manually before installing this build.
    )
    del /f /q "%INSTALL_LOG%" >nul 2>&1
    echo Install failed.
    exit /b 1
)
del /f /q "%INSTALL_LOG%" >nul 2>&1

"%ADB_BIN%" -s %DEVICE_ID% push "%APK_OUT%" /sdcard/Download/ReplyX.apk >nul

echo [4/4] Launching ReplyX...
"%ADB_BIN%" -s %DEVICE_ID% shell am start -W -n cc.ubermensch.ctm/.MainActivity
if errorlevel 1 (
    echo Launch failed.
    exit /b 1
)

echo Done. ReplyX is installed and running on %DEVICE_ID%.
endlocal
