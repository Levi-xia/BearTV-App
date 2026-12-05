import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
}

android {
    namespace = "com.levicy.bear.bear_tv_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.levicy.bear.bear_tv_mobile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        // Release 构建使用 android/key.properties。该文件和 keystore 都被
        // .gitignore 排除；CI 从 GitHub Secrets 恢复固定的发布签名。
        // 本地没有 key.properties 时回退 debug，方便开发，但 release 流水线
        // 会明确拒绝 debug 证书，避免发布不可覆盖升级的 APK。
        create("release") {
            val props = Properties()
            val propsFile = rootProject.file("key.properties")
            if (propsFile.exists()) propsFile.inputStream().use { props.load(it) }
            fun p(key: String, env: String) = props.getProperty(key) ?: System.getenv(env)
            val storePath = p("storeFile", "RELEASE_STORE_FILE")
            if (!storePath.isNullOrEmpty()) {
                storeFile = rootProject.file(storePath)
                storePassword = p("storePassword", "RELEASE_STORE_PASSWORD")
                keyAlias = p("keyAlias", "RELEASE_KEY_ALIAS")
                keyPassword = p("keyPassword", "RELEASE_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            val releaseConfig = signingConfigs.findByName("release")
            signingConfig = if (releaseConfig?.storeFile != null) {
                releaseConfig
            } else {
                signingConfigs.getByName("debug")
            }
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
