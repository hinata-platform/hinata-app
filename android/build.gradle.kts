allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

// The Rust plugins behind super_clipboard still build with cargokit, which
// Gradle 9 broke; see cargokit_gradle9.gradle. They also still compile
// against API 31, and AGP 9 checks a library against the AndroidX releases
// it pulls in (which want 34) where AGP 8 only checked the app.
subprojects {
    if (name == "irondash_engine_context" || name == "super_native_extensions") {
        apply(from = rootProject.file("cargokit_gradle9.gradle"))
        afterEvaluate {
            extensions.configure<com.android.build.api.dsl.LibraryExtension> {
                compileSdk = maxOf(compileSdk ?: 0, 36)
            }
        }
    }
}

// Our flutter_local_notifications fork compiles against API 37 for the
// Android 17 metric style, and AGP 9 hands a library's compileSdk on to the
// app as the lowest it may compile against. The app cannot follow: cargokit
// (see above) reads the app's compileSdk as a whole number and fails on
// AGP 9's "android-37.0". The plugin's API 37 calls are compiled inside the
// plugin and guarded at runtime, so the app keeps Flutter's compileSdk, as it
// did on AGP 8. Goes with cargokit_gradle9.gradle.
subprojects {
    if (name == "flutter_local_notifications") {
        pluginManager.withPlugin("com.android.library") {
            extensions.configure<com.android.build.api.dsl.LibraryExtension> {
                defaultConfig.aarMetadata.minCompileSdk = 36
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
