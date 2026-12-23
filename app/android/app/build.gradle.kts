import java.io.FileInputStream
import java.util.Properties
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
    id("jacoco")
}

// Production release signing is read from android/key.properties (not in version control).
// Production builds fail fast unless key.properties is present, preventing accidental
// public distribution signed with a machine-specific debug keystore. Local dev builds
// can explicitly opt in with REPLYX_ALLOW_DEBUG_SIGNING=1 or -PallowDebugSigning=true.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val envKeystoreFile = System.getenv("REPLYX_KEYSTORE_FILE")?.takeIf { it.isNotBlank() }
val envKeyAlias = System.getenv("REPLYX_KEY_ALIAS")?.takeIf { it.isNotBlank() }
val envKeyPassword = System.getenv("REPLYX_KEY_PASSWORD")?.takeIf { it.isNotBlank() }
val envStorePassword = System.getenv("REPLYX_STORE_PASSWORD")?.takeIf { it.isNotBlank() }
val hasEnvKey =
    envKeystoreFile != null && envKeyAlias != null && envKeyPassword != null && envStorePassword != null
val hasReleaseKey = keystorePropertiesFile.exists() || hasEnvKey
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}
val allowDebugSigning =
    (project.findProperty("allowDebugSigning") as String?) == "true" ||
        System.getenv("REPLYX_ALLOW_DEBUG_SIGNING") == "1"

android {
    namespace = "arm.sri.cbe"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "arm.sri.cbe"
        // 26 buys notification channels, Quick Settings tiles, and adaptive icons cleanly.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        named("debug") {
            enableV1Signing = true
            enableV2Signing = true
            enableV3Signing = true
        }
        if (hasReleaseKey) {
            create("release") {
                enableV1Signing = true
                enableV2Signing = true
                enableV3Signing = true
                if (keystorePropertiesFile.exists()) {
                    val rawStorePath = (keystoreProperties.getProperty("storeFile") ?: "").trim()
                    val candidateApp = file(rawStorePath)
                    val candidateRoot = rootProject.file(rawStorePath)
                    keyAlias = (keystoreProperties.getProperty("keyAlias") ?: "").trim()
                    keyPassword = (keystoreProperties.getProperty("keyPassword") ?: "").trim()
                    storeFile = if (candidateApp.exists() || !candidateRoot.exists()) candidateApp else candidateRoot
                    storePassword = (keystoreProperties.getProperty("storePassword") ?: "").trim()
                } else {
                    keyAlias = envKeyAlias!!
                    keyPassword = envKeyPassword!!
                    storeFile = file(envKeystoreFile!!)
                    storePassword = envStorePassword!!
                }
            }
        }
    }

    buildTypes {
        debug {
            enableUnitTestCoverage = true
        }
        release {
            signingConfig = when {
                hasReleaseKey -> signingConfigs.getByName("release")
                allowDebugSigning -> signingConfigs.getByName("debug")
                else -> {
                    val isReleaseBuildRequested = gradle.startParameter.taskNames.any {
                        it.contains("Release", ignoreCase = true) ||
                            it.contains("bundle", ignoreCase = true)
                    }
                    if (isReleaseBuildRequested) {
                        throw GradleException(
                            "Release build blocked: android/key.properties is missing. " +
                                "Provide a production keystore or set REPLYX_ALLOW_DEBUG_SIGNING=1 for local dev testing only."
                        )
                    }
                    signingConfigs.getByName("debug")
                }
            }
            isMinifyEnabled = true
            isShrinkResources = true
            // Keep Dart split debug symbols and R8 mapping outside the AAB;
            // use SYMBOL_TABLE so Flutter's bundleRelease check succeeds while trimming full DWARF.
            ndk {
                debugSymbolLevel = "SYMBOL_TABLE"
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }

    lint {
        checkReleaseBuilds = false
    }

    testOptions {
        unitTests.isIncludeAndroidResources = true
        unitTests.isReturnDefaultValues = false
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation(files("libs/wanative.aar"))
    implementation("com.googlecode.libphonenumber:libphonenumber:9.0.45")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.18.1")
}

tasks.withType<Test> {
    configure<JacocoTaskExtension> {
        isIncludeNoLocationClasses = true
        excludes = listOf("jdk.internal.*")
    }
}

afterEvaluate {
    tasks.matching { it.name.startsWith("package") && it.name.endsWith("UnitTestForUnitTest") }.configureEach {
        dependsOn(tasks.matching { t -> t.name.startsWith("copyFlutterAssets") })
    }
}
