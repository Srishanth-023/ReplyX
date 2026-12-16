@echo off
setlocal enabledelayedexpansion

REM Build the ReplyX release APK, install it onto a connected Android phone,
REM copy ReplyX.apk to /sdcard/Download/, and launch the app.

if not defined JAVA_HOME if exist "C:\jdk-17\bin\java.exe" set "JAVA_HOME=C:\jdk-17"
if not defined ANDROID_SDK_ROOT if exist "%LOCALAPPDATA%\Android\Sdk" set "ANDROID_SDK_ROOT=%LOCALAPPDATA%\Android\Sdk"
if not defined ANDROID_HOME set "ANDROID_HOME=%ANDROID_SDK_ROOT%"

set "FLUTTER_BIN=flutter"
if exist "C:\flutter\bin\flutter.bat" set "FLUTTER_BIN=C:\flutter\bin\flutter.bat"

if defined JAVA_HOME set "PATH=%JAVA_HOME%\bin;%PATH%"
if exist "C:\flutter\bin" set "PATH=C:\flutter\bin;%PATH%"
if defined ANDROID_SDK_ROOT set "PATH=%ANDROID_SDK_ROOT%\platform-tools;%PATH%"

set "ADB_BIN=adb"
if exist "%ANDROID_SDK_ROOT%\platform-tools\adb.exe" set "ADB_BIN=%ANDROID_SDK_ROOT%\platform-tools\adb.exe"

set "ROOT_DIR=%~dp0"
set "APP_DIR=%ROOT_DIR%app"
set "OUT_DIR=%APP_DIR%\build\app\outputs\flutter-apk"
set "APK_SRC=%OUT_DIR%\app-release.apk"
set "APK_OUT=%OUT_DIR%\ReplyX.apk"

echo [1/4] Building ReplyX release APK...
pushd "%APP_DIR%"
call "%FLUTTER_BIN%" build apk --release --android-skip-build-dependency-validation
if errorlevel 1 (
    popd
    echo Build failed.
    exit /b 1
)
popd

copy /y "%APK_SRC%" "%APK_OUT%" >nul
echo Built: %APK_OUT%

echo [2/4] Checking connected Android device...
set "DEVICE_ID="
for /f "usebackq skip=1 tokens=1,2" %%A in (`"%ADB_BIN%" devices`) do (
    if "%%B"=="device" (
        if not defined DEVICE_ID set "DEVICE_ID=%%A"
        echo %%A | findstr /b "emulator-" >nul || set "DEVICE_ID=%%A"
    )
)

if not defined DEVICE_ID (
    echo No connected Android phone found over ADB.
    echo Plug in your phone with USB debugging enabled, or copy:
    echo   %APK_OUT%
    exit /b 1
)

echo Using device: %DEVICE_ID%

echo [3/4] Installing ReplyX.apk on %DEVICE_ID%...
"%ADB_BIN%" -s %DEVICE_ID% install -r "%APK_OUT%"
if errorlevel 1 (
    echo Install failed.
    exit /b 1
)

"%ADB_BIN%" -s %DEVICE_ID% push "%APK_OUT%" /sdcard/Download/ReplyX.apk >nul

echo [4/4] Launching ReplyX...
"%ADB_BIN%" -s %DEVICE_ID% shell am start -W -n cc.ubermensch.ctm/.MainActivity
if errorlevel 1 (
    echo Launch failed.
    exit /b 1
)

echo Done. ReplyX is installed and running on %DEVICE_ID%.
endlocal
