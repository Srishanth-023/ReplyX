# Keep AndroidManifest entry points and their class names intact under R8.
-keep class cc.ubermensch.ctm.MainActivity { *; }
-keep class cc.ubermensch.ctm.PhoneStateReceiver { *; }
-keep class cc.ubermensch.ctm.BootReceiver { *; }
-keep class cc.ubermensch.ctm.MissedCallAlarmReceiver { *; }
-keep class cc.ubermensch.ctm.DailySummaryReceiver { *; }
-keep class cc.ubermensch.ctm.SmsResultReceiver { *; }
-keep class cc.ubermensch.ctm.WatchdogService { *; }
-keep class cc.ubermensch.ctm.WhatsAppAutomationService { *; }
