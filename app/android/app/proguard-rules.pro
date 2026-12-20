# Manifest components (activities, receivers, services) are kept automatically by AGP,
# so no blanket `-keep ... { *; }` here: member names stay obfuscated.

# gomobile JNI bindings are looked up by name from native code.
-keep class go.** { *; }
-keep class wanative.** { *; }

# Hardening: strip verbose/info/debug logging from release builds and flatten packages.
-assumenosideeffects class android.util.Log {
    public static int v(...);
    public static int d(...);
    public static int i(...);
}
-repackageclasses ''
-allowaccessmodification
