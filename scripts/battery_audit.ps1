<#
.SYNOPSIS
  Read-only Android power, wake-lock, alarm, memory, and service telemetry probe for ReplyX.
.DESCRIPTION
  Inspects the connected physical Android device via ADB without resetting device-wide
  battery statistics, changing device settings, or transmitting SMS messages.
#>
param(
  [string]$PackageName = "cc.ubermensch.ctm",
  [string]$DeviceId = ""
)

$ErrorActionPreference = "Stop"

$devices = adb devices | Select-String "\bdevice$" | ForEach-Object { ($_ -split "\s+")[0] }
if (-not $devices) {
  Write-Host "No physical Android device or emulator connected over ADB."
  exit 2
}

$target = if ($DeviceId) { $DeviceId } else { $devices | Select-Object -First 1 }
Write-Host "=== Target Device: $target ($PackageName) ==="
Write-Host ("Model: " + (adb -s $target shell getprop ro.product.manufacturer) + " " +
  (adb -s $target shell getprop ro.product.model) + " | Android " +
  (adb -s $target shell getprop ro.build.version.release) + " (SDK " +
  (adb -s $target shell getprop ro.build.version.sdk) + ")")

$pkg = adb -s $target shell pm list packages $PackageName
if (-not $pkg) {
  Write-Host "Package $PackageName is not installed on $target."
  exit 3
}

Write-Host "`n--- App Process & Thread Count ---"
$appPid = (adb -s $target shell pidof $PackageName).Trim()
if ($appPid) {
  Write-Host "PID: $appPid"
  adb -s $target shell cat "/proc/$appPid/status" | Select-String -Pattern "^(Name:|State:|VmRSS:|Threads:)"
} else {
  Write-Host "Process: not running (zero idle RAM/CPU footprint)"
}

Write-Host "`n--- Running Services ---"
adb -s $target shell dumpsys activity services $PackageName

Write-Host "`n--- Scheduled Alarms ---"
adb -s $target shell dumpsys alarm | Select-String -Pattern ([regex]::Escape($PackageName)) -Context 1,2

Write-Host "`n--- Active Wake Locks & Power State ---"
adb -s $target shell dumpsys power | Select-String -Pattern "mWakefulness=|autoreply:|cc\.ubermensch\.ctm|PARTIAL_WAKE_LOCK"

Write-Host "`n--- App Standby Bucket & Doze Allowlist ---"
adb -s $target shell am get-standby-bucket $PackageName
$wl = adb -s $target shell dumpsys deviceidle whitelist | Select-String ([regex]::Escape($PackageName))
Write-Host ("Doze whitelist: " + ($(if ($wl) { $wl } else { "Not whitelisted" })))

Write-Host "`n--- Memory Summary (dumpsys meminfo) ---"
if ($appPid) {
  adb -s $target shell dumpsys meminfo $PackageName | Select-Object -First 35
} else {
  Write-Host "Skipped: process not currently resident."
}

Write-Host "`n--- BatteryStats Summary ---"
adb -s $target shell dumpsys batterystats --package $PackageName | Select-Object -First 60
