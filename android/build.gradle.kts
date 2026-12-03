plugins {
    id("com.android.application")
}

val webDir = rootProject.layout.projectDirectory.dir("web")
val npm = if (System.getProperty("os.name").startsWith("Windows", ignoreCase = true)) {
    listOf("cmd.exe", "/d", "/c", "npm")
} else listOf("npm")
abstract class BuildManagementWeb : Exec() {
    @get:OutputDirectory abstract val assets: DirectoryProperty
}
val installManagementWeb = tasks.register<Exec>("installManagementWeb") {
    workingDir(webDir)
    commandLine(npm + if (gradle.startParameter.isOffline) listOf("ci", "--offline") else listOf("ci"))
    onlyIf { !webDir.file("node_modules/.package-lock.json").asFile.isFile }
}
val buildManagementWeb = tasks.register<BuildManagementWeb>("buildManagementWeb") {
    dependsOn(installManagementWeb)
    workingDir(webDir)
    commandLine(npm + listOf("run", "build"))
    assets.set(layout.buildDirectory.dir("generated/management-assets"))
    doFirst { environment("ITEMSYNC_ANDROID_WEB_ASSETS", assets.get().asFile.absolutePath) }
    inputs.dir(webDir.dir("src"))
    inputs.files(listOf("build.js", "android.html", "package.json", "package-lock.json").map { webDir.file(it).asFile })
}

android {
    namespace = "github.gtouming.itemsync.android"
    compileSdk = 36

    defaultConfig {
        applicationId = "github.gtouming.itemsync"
        minSdk = 29
        targetSdk = 36
        versionCode = 1
        versionName = "0.1.0-SNAPSHOT"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    testOptions {
        unitTests.isIncludeAndroidResources = true
        unitTests.all {
            it.maxHeapSize = "2g"
            it.jvmArgs(
                "--add-exports=java.base/jdk.internal.access=ALL-UNNAMED",
                "--add-opens=java.base/jdk.internal.access=ALL-UNNAMED"
            )
        }
    }

    packaging {
        resources {
            excludes += "/META-INF/LICENSE.md"
            excludes += "/META-INF/NOTICE.md"
            excludes += "/META-INF/LICENSE.txt"
            excludes += "/META-INF/NOTICE.txt"
        }
    }
}

androidComponents.onVariants { variant ->
    variant.sources.assets?.addGeneratedSourceDirectory(buildManagementWeb, BuildManagementWeb::assets)
}

dependencies {
    implementation(libs.androidx.activity)
    implementation(project(":core-sync"))
    implementation(project(":core-store"))
    implementation(libs.gson)

    testImplementation(project(":core-store-testkit"))
    testImplementation(libs.junit4)
    testImplementation(libs.robolectric)
}
