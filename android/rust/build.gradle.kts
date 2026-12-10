import com.android.build.api.variant.LibraryAndroidComponentsExtension

plugins {
    alias(libs.plugins.android.library)
    alias(libs.plugins.kover)
    alias(libs.plugins.ktlint)
    alias(libs.plugins.detekt)
}

val crateDir = rootDir.resolve("../core-rust").canonicalFile
val hostLibraryDir = crateDir.resolve("target/debug")

// Cargo decides what is stale, so these tasks always run and cargo makes them no-ops.
val cargoBuildHost =
    tasks.register<Exec>("cargoBuildHost") {
        workingDir(crateDir)
        commandLine("cargo", "build")
    }

abstract class UniffiBindgen : DefaultTask() {
    // uniffi-bindgen runs `cargo metadata` and reads `uniffi.toml` from its working directory.
    @get:Internal
    abstract val crate: DirectoryProperty

    @get:InputFile
    abstract val hostLibrary: RegularFileProperty

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @get:Inject
    abstract val exec: ExecOperations

    @TaskAction
    fun generate() {
        val library = hostLibrary.get().asFile
        exec.exec {
            workingDir(crate.get().asFile)
            commandLine(library.resolveSibling("uniffi-bindgen"), "generate", "--library", library)
            args("--no-format", "--language", "kotlin", "--out-dir", outputDir.get().asFile)
        }
    }
}

val bindings =
    tasks.register<UniffiBindgen>("uniffiBindings") {
        dependsOn(cargoBuildHost)
        crate.set(crateDir)
        hostLibrary.set(hostLibraryDir.resolve(System.mapLibraryName("shared_core")))
        outputDir.set(layout.buildDirectory.dir("generated/uniffi"))
    }

// Only the tasks that package jniLibs depend on this, so unit tests and lint never need the NDK.
abstract class CargoNdk : DefaultTask() {
    @get:Internal
    abstract val crate: DirectoryProperty

    @get:Input
    abstract val minSdk: Property<Int>

    @get:OutputDirectory
    abstract val jniLibs: DirectoryProperty

    @get:Inject
    abstract val exec: ExecOperations

    @TaskAction
    fun build() {
        exec.exec {
            workingDir(crate.get().asFile)
            commandLine("cargo", "ndk", "-t", "arm64-v8a", "-t", "x86_64", "-P", minSdk.get())
            args("-o", jniLibs.get().asFile)
            args("build", "--release", "--lib")
        }
    }
}

val cargoNdk =
    tasks.register<CargoNdk>("cargoNdk") {
        crate.set(crateDir)
        minSdk.set(
            libs.versions.android.minSdk
                .map(String::toInt),
        )
        jniLibs.set(layout.buildDirectory.dir("cargoNdk"))
        outputs.upToDateWhen { false }
    }

android {
    namespace = "bench.rust"
    compileSdk =
        libs.versions.android.compileSdk
            .get()
            .toInt()
    defaultConfig {
        minSdk =
            libs.versions.android.minSdk
                .get()
                .toInt()
    }
    testOptions {
        unitTests.all { test ->
            test.dependsOn(cargoBuildHost)
            test.systemProperty("jna.library.path", hostLibraryDir.path)
        }
    }
}

extensions.getByType<LibraryAndroidComponentsExtension>().onVariants { variant ->
    variant.sources.kotlin?.addGeneratedSourceDirectory(bindings, UniffiBindgen::outputDir)
    variant.sources.jniLibs?.addGeneratedSourceDirectory(cargoNdk, CargoNdk::jniLibs)
}

kotlin {
    compilerOptions {
        allWarningsAsErrors = true
    }
}

dependencies {
    implementation("bench:core-kmp")
    implementation("${libs.jna.get()}@aar")
    testImplementation(libs.jna)
    testImplementation(libs.junit)
}

ktlint {
    version = libs.versions.ktlint.get()
}

detekt {
    buildUponDefaultConfig = true
    config.setFrom(rootProject.file("config/detekt/detekt.yml"))
    source.setFrom("src")
}

// Measured and gated with the app: its `app` variant takes this module's debug unit tests.
kover {
    currentProject {
        createVariant("app") {
            add("debug")
        }
    }
}
