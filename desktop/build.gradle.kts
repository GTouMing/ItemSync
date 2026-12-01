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
    val destDir = layout.buildDirectory.dir("jpackage")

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

// Integration assets are deliberately not on the shipping desktop classpath yet.
val managementAssets = layout.buildDirectory.dir("management-dev-assets")
val syncManagementAssets = tasks.register<Sync>("syncManagementAssets") {
    val webBuild = rootProject.layout.projectDirectory.dir("web/build")
    from(webBuild) { include("live.js", "live.css", "live.html", "navigation.js", "*LICENSE*.txt", "live.js.LEGAL.txt"); into("management") }
    into(managementAssets)
    doFirst { require(webBuild.file("live.js").asFile.exists()) { "Build web/ first: npm run build" } }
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
