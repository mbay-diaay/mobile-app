import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Numéro de build automatique pour les stores.
// À chaque génération d'AAB (tâche `bundleRelease`, lancée par `flutter build appbundle`
// ou par le bouton « Build App Bundle » de l'IDE), on lit `version: x.y.z+N` dans
// pubspec.yaml, on passe à N+1, on réécrit pubspec.yaml et on signe l'AAB avec N+1.
// Un `--build-number` plus grand passé à Flutter reste prioritaire.
// Les autres builds (debug, flutter run, APK) ne touchent pas au numéro.
fun storeVersionCode(flutterVersionCode: Int): Int {
    val isStoreBuild = gradle.startParameter.taskNames.any {
        it.substringAfterLast(':').startsWith("bundleRelease")
    }
    if (!isStoreBuild) return flutterVersionCode
    val pubspec = rootProject.file("../pubspec.yaml")
    val text = pubspec.readText()
    val line = Regex("""(?m)^version:\s*(\d+\.\d+\.\d+)\+(\d+)[ \t]*\r?$""").find(text)
        ?: throw GradleException("pubspec.yaml : ligne « version: x.y.z+N » introuvable.")
    val current = line.groupValues[2].toInt()
    val next = maxOf(current + 1, flutterVersionCode)
    pubspec.writeText(text.replaceRange(line.range, "version: ${line.groupValues[1]}+$next"))
    logger.lifecycle("Mbay Diaay : code de version $current → $next (pubspec.yaml mis à jour)")
    return next
}

android {
    namespace = "com.cradesc.mbaydiaay"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.cradesc.mbaydiaay"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = storeVersionCode(flutter.versionCode)
        versionName = flutter.versionName
    }

    // Release : `android/key.properties` est obligatoire. Sans lui, la
    // compilation s'arrête : jamais de signature debug sur un binaire release.
    // Ne jamais committer key.properties / *.jks (voir .gitignore).
    val keystorePropertiesFile = rootProject.file("key.properties")
    val keystoreProperties = Properties()
    if (keystorePropertiesFile.exists()) {
        keystoreProperties.load(FileInputStream(keystorePropertiesFile))
        signingConfigs {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            if (keystorePropertiesFile.exists()) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }
}

// Uniquement les tâches release : le debug local reste possible sans keystore.
gradle.taskGraph.whenReady {
    val releaseBuild = allTasks.any { task ->
        val n = task.name
        n.contains("Release") &&
            (n.startsWith("assemble") ||
                n.startsWith("bundle") ||
                n.startsWith("package") ||
                n.contains("assemble") ||
                n.contains("bundle"))
    }
    if (releaseBuild && !rootProject.file("key.properties").exists()) {
        throw GradleException(
            "android/key.properties manquant : la compilation release refuse la clé debug.",
        )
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
