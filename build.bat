@echo off
setlocal enabledelayedexpansion

REM Non-interactive ReplyX builder & installer:
REM Dynamically resolves JDK, Android SDK, Flutter, ABI, and signing config
REM with zero hardcoded keystore or keystroke prompts.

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

set "ROOT_DIR=%~dp0"
set "APP_DIR=%ROOT_DIR%app"
set "OUT_DIR=%APP_DIR%\build\app\outputs\flutter-apk"
set "SYMBOLS_DIR=%APP_DIR%\build\app\outputs\symbols"
set "APK_OUT=%OUT_DIR%\ReplyX.apk"
set "SHA_OUT=%OUT_DIR%\ReplyX.apk.sha256"

REM --- 4. Dynamic signing resolution (no static keystore required, no prompts) ---
set "_HAS_ENV_KEY=0"
if defined REPLYX_KEYSTORE_FILE if defined REPLYX_KEY_ALIAS if defined REPLYX_STORE_PASSWORD if defined REPLYX_KEY_PASSWORD set "_HAS_ENV_KEY=1"
if exist "%APP_DIR%\android\key.properties" (
    echo Using app\android\key.properties for signing.
) else if "%_HAS_ENV_KEY%"=="1" (
    echo Using environment-supplied signing keystore.
) else (
    echo [INFO] No static keystore found; using automatic local signing ^(non-interactive^).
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
echo Built: %APK_OUT% ^(%TARGET_ABI%^)

set "APK_HASH="
for /f "skip=1 delims=" %%H in ('certutil -hashfile "%APK_OUT%" SHA256 ^| findstr /v "CertUtil"') do (
    if not defined APK_HASH set "APK_HASH=%%H"
)
if defined APK_HASH (
    > "%SHA_OUT%" echo !APK_HASH!  ReplyX.apk
    echo SHA-256: !APK_HASH!
)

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
    echo Signature verified.
)

if not defined DEVICE_ID (
    echo No connected Android phone found over ADB.
    echo Plug in your phone with USB debugging enabled, or copy:
    echo   %APK_OUT%
    exit /b 0
)

echo Using device: %DEVICE_ID%

echo [3/4] Installing ReplyX.apk on %DEVICE_ID%...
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
            echo Install blocked: existing cc.ubermensch.ctm on %DEVICE_ID% uses a different signing key.
            echo Preserving existing app data; back up your rules/settings and uninstall manually before installing this build.
        )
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
