// Plugin locale di DressIt per l'AI sul telefono (modello della struttura generata da
// `flutter create --template=plugin --platforms=android`). Dipendenze: SOLO le due approvate dal proprietario,
// con il modello di ML Kit dentro l'APK (niente download da Google Play services). Niente Firebase, niente
// WorkManager. Lo controlla test/permissions_privacy_test.dart.
group = "it.lorenzomp7.dressit.ai"
version = "1.0-SNAPSHOT"

buildscript {
    val kotlinVersion = "2.4.20"
    repositories {
        google()
        mavenCentral()
    }

    dependencies {
        classpath("com.android.tools.build:gradle:9.3.1")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlinVersion")
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

plugins {
    id("com.android.library")
}

android {
    namespace = "it.lorenzomp7.dressit.ai"

    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
        }
    }

    defaultConfig {
        minSdk = 26
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // Etichette delle immagini, con il modello nell'APK.
    implementation("com.google.mlkit:image-labeling:17.0.9")
    // Gemini Nano attraverso AICore (solo se il telefono lo ha già pronto: mai download dall'app).
    implementation("com.google.mlkit:genai-prompt:1.0.0")
}
