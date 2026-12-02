import java.nio.file.Files

plugins {
    application
}

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

tasks.withType<JavaCompile>().configureEach {
    options.release.set(17)
    options.encoding = "UTF-8"
    options.compilerArgs.addAll(listOf("-Xlint:all", "-Xlint:-serial"))
}

application {
    applicationName = "ItemSync"
    mainClass.set("github.gtouming.itemsync.desktop.DesktopLauncher")
}

val javafxVersion = "21.0.13"

dependencies {
    implementation(project(":core-sync"))
    implementation(project(":core-store"))
    implementation(project(":core-transport"))
    implementation(project(":platform-desktop"))
    implementation(libs.gson)
    runtimeOnly(libs.sqlite.jdbc)

    implementation("org.openjfx:javafx-base:$javafxVersion:win")
    implementation("org.openjfx:javafx-graphics:$javafxVersion:win")
    implementation("org.openjfx:javafx-controls:$javafxVersion:win")

    testImplementation(libs.junit.jupiter)
    testRuntimeOnly(libs.junit.platform.launcher)
}

tasks.test {
    useJUnitPlatform()
    testLogging {
        events("passed", "skipped", "failed")
    }
}

val packageApp = tasks.register<Exec>("packageApp") {
    group = "distribution"
    description = "Builds a Windows app image with jpackage"
    dependsOn(tasks.installDist)

    val appVersion = project.version.toString().substringBefore('-')
    val mainJar = "desktop-${project.version}.jar"
    val inputDir = layout.buildDirectory.dir("install/ItemSync/lib")
    val outputName = providers.gradleProperty("windowsImageSuffix").map { suffix ->
        require(suffix.matches(Regex("[A-Za-z0-9][A-Za-z0-9_-]*"))) {
            "windowsImageSuffix must contain only letters, numbers, underscores, and hyphens"
        }
        "jpackage-$suffix"
    }.orElse("jpackage")
    val destDir = layout.buildDirectory.dir(outputName.get())

    doFirst {
        val target = destDir.get().asFile
        logger.lifecycle("Cleaning {}", target)
        project.delete(target)
        if (target.exists()) {
            throw IllegalStateException("Could not clean $target")
        }
    }
    commandLine(
        "${System.getProperty("java.home")}/bin/jpackage",
        "--type", "app-image",
        "--name", "ItemSync",
        "--app-version", appVersion,
        "--vendor", "ItemSync",
        "--input", inputDir.get().asFile.absolutePath,
        "--dest", destDir.get().asFile.absolutePath,
        "--main-jar", mainJar,
        "--main-class", "github.gtouming.itemsync.desktop.DesktopLauncher",
        "--java-options", "-Dfile.encoding=UTF-8"
    )
    doLast {
        logger.lifecycle(
            "App image: ${destDir.get().asFile.resolve("ItemSync/ItemSync.exe")}"
        )
    }
}

val webDir = rootProject.layout.projectDirectory.dir("web")
val webBuild = webDir.dir("build")
val managementFiles = listOf("live.js", "live.css", "live.html", "navigation.js",
    "LUCIDE-LICENSE.txt", "VUE-LICENSE.txt", "live.js.LEGAL.txt")
val buildManagementWeb = tasks.register<Exec>("buildManagementWeb") {
    workingDir(webDir)
    commandLine("cmd.exe", "/d", "/c", "npm", "run", "build")
}
val managementAssets = layout.buildDirectory.dir("management-assets")
val syncManagementAssets = tasks.register<Sync>("syncManagementAssets") {
    dependsOn(buildManagementWeb)
    from(webBuild) {
        include(managementFiles)
        into("management")
    }
    into(managementAssets)
    doFirst {
        require(managementFiles.all { webBuild.file(it).asFile.isFile }) {
            "Missing browser management assets; rebuild web/ with npm run build"
        }
    }
}
tasks.jar {
    dependsOn(syncManagementAssets)
    from(managementAssets)
}
tasks.named<JavaExec>("run") {
    dependsOn(syncManagementAssets)
    classpath += files(managementAssets)
}
val managementRunDirectory = objects.directoryProperty()
val cleanManagementRun = tasks.register<Delete>("cleanManagementRun") {
    onlyIf { managementRunDirectory.isPresent }
    delete(managementRunDirectory)
}
tasks.register<JavaExec>("managementDev") {
    group = "application"
    description = "Run an isolated loopback management UI with disposable node data"
    dependsOn(tasks.testClasses, syncManagementAssets)
    classpath = sourceSets.test.get().runtimeClasspath + files(managementAssets)
    mainClass.set("github.gtouming.itemsync.desktop.ManagementDev")
    finalizedBy(cleanManagementRun)
    doFirst {
        // A running JVM may load password classes long after another build has replaced their JAR.
        val snapshot = Files.createTempDirectory("itemsync-management-runtime-").toFile()
        managementRunDirectory.set(snapshot)
        val entries = classpath.files.filter { it.exists() }.mapIndexed { index, source ->
            val target = snapshot.resolve("$index").resolve(source.name)
            source.copyRecursively(target)
            target
        }
        setClasspath(files(entries))
    }
}
