import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release 签名：私钥与口令放在仓库外（~/.lume-stock/release.keystore.properties，
// chmod 600，不入库；可用环境变量 LUME_KEYSTORE_PROPS 覆盖路径）。
// 文件不存在时回退 debug 签名（本地开发），并让 Dart 侧 APK 证书 pin 只在 release 生效。
val keystorePropsFile = System.getenv("LUME_KEYSTORE_PROPS")?.let { file(it) }
    ?: file(System.getProperty("user.home") + "/.lume-stock/release.keystore.properties")
val keystoreProps = Properties()
if (keystorePropsFile.exists()) {
    FileInputStream(keystorePropsFile).use { keystoreProps.load(it) }
}

android {
    namespace = "com.lume.lume_stock"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.lume.lume_stock"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keystoreProps.isNotEmpty()) {
            create("release") {
                storeFile = file(keystoreProps.getProperty("storeFile"))
                storePassword = keystoreProps.getProperty("storePassword")
                keyAlias = keystoreProps.getProperty("keyAlias")
                keyPassword = keystoreProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // 有仓库外 release 密钥则用它签名（Dart 侧 pinnedApkCertSha256 与之对应）；
            // 否则回退 debug 签名（仅本地开发，release 证书 pin 不会命中 debug 证书）。
            signingConfig = if (keystoreProps.isNotEmpty()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }

    packaging {
        jniLibs {
            // lume-core 可执行文件以 liblume.so 形态随包分发（arm64-v8a 等）。
            // targetSdk 29+ 禁止从应用数据目录 exec 二进制，nativeLibraryDir 是
            // 唯一可执行位置 —— 而 useLegacyPackaging=false 时 .so 不会解包落盘，
            // 因此必须显式开启。
            useLegacyPackaging = true
        }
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
