import com.android.build.api.variant.LibraryAndroidComponentsExtension
import java.io.ByteArrayOutputStream

plugins {
    alias(libs.plugins.android.library)
    alias(libs.plugins.kover)
    alias(libs.plugins.ktlint)
    alias(libs.plugins.detekt)
}

// Warnings are errors in the JNI C alone: the vendored C is as upstream wrote it.
abstract class LuaBridgeBuild : DefaultTask() {
    @get:Internal
    abstract val core: DirectoryProperty

    @get:InputFiles
    @get:PathSensitive(PathSensitivity.RELATIVE)
    val sources: FileTree
        get() =
            core.asFileTree.matching {
                include("vendor/*/*.c", "vendor/*/*.h", "bridge/scb.c", "bridge/scb.h", "bridge/jni/*")
            }

    @get:Input
    abstract val warningFlags: ListProperty<String>

    @get:OutputDirectory
    abstract val libraries: DirectoryProperty

    @get:Inject
    abstract val exec: ExecOperations

    protected fun build(
        library: File,
        clang: String,
        flags: List<String>,
        jniFlags: List<String> = emptyList(),
        linkerFlags: List<String> = emptyList(),
    ) {
        val (jni, linked) = sources.filter { it.extension == "c" }.partition { it.parentFile.name == "jni" }
        val coreDir = core.get().asFile
        val common = listOf(clang, "-fPIC", "-fvisibility=hidden", "-DLUA_USE_POSIX", "-I$coreDir/vendor/lua") + flags
        temporaryDir.deleteRecursively()
        temporaryDir.mkdirs()
        library.parentFile.mkdirs()
        exec.exec {
            workingDir(temporaryDir)
            commandLine(common + warningFlags.get() + jniFlags + "-I$coreDir/bridge" + "-c" + jni)
        }
        exec.exec {
            workingDir(temporaryDir)
            commandLine(common + "-c" + linked)
        }
        exec.exec {
            commandLine(common + "-shared" + linkerFlags + temporaryDir.listFiles()!!)
            args("-lm", "-ldl", "-o", library)
        }
    }
}

abstract class HostLuaBridge : LuaBridgeBuild() {
    @TaskAction
    fun buildForHost() {
        val headers = jniHeaders()
        val platform = headers.listFiles()!!.single { it.resolve("jni_md.h").exists() }
        build(
            libraries.get().asFile.resolve(System.mapLibraryName("shared_core_lua")),
            "clang",
            listOf("-I$headers", "-I$platform"),
            jniFlags = listOf("-fprofile-instr-generate", "-fcoverage-mapping"),
            // Compiling and linking in one command would instrument the vendored C too.
            linkerFlags = listOf("-fprofile-instr-generate"),
        )
    }

    private fun jniHeaders(): File {
        val candidates = listOfNotNull(System.getProperty("java.home"), macDefaultJdk()).map { File(it, "include") }
        return candidates.firstOrNull { it.resolve("jni.h").exists() }
            ?: throw GradleException("No jni.h in $candidates: run Gradle on a JDK that ships it")
    }

    // Android Studio's JDK ships no jni.h, so a build it runs takes the one macOS names as the default.
    private fun macDefaultJdk(): String? {
        if ("mac" !in System.getProperty("os.name").lowercase()) return null
        val output = ByteArrayOutputStream()
        val result =
            exec.exec {
                commandLine("/usr/libexec/java_home")
                standardOutput = output
                isIgnoreExitValue = true
            }
        return output.toString().trim().takeIf { result.exitValue == 0 }
    }
}

// Only the tasks that package jniLibs depend on this, so unit tests and lint never need the NDK.
abstract class NdkLuaBridge : LuaBridgeBuild() {
    @get:Input
    abstract val ndk: Property<String>

    @get:Input
    abstract val minSdk: Property<String>

    @TaskAction
    fun buildForDevices() {
        val toolchain = File(ndk.get(), "toolchains/llvm/prebuilt").listFiles()!!.single { it.isDirectory }
        val targets = mapOf("arm64-v8a" to "aarch64-linux-android", "x86_64" to "x86_64-linux-android")
        targets.forEach { (abi, target) ->
            build(
                libraries.get().asFile.resolve("$abi/libshared_core_lua.so"),
                "$toolchain/bin/clang",
                listOf("--target=$target${minSdk.get()}", "-O2"),
                // Android 15 devices with 16 KB pages need it, and NDK 26 doesn't default to it.
                linkerFlags = listOf("-Wl,-z,max-page-size=16384"),
            )
        }
    }
}

val coreDir = rootDir.resolve("../core-lua").canonicalFile

tasks.withType<LuaBridgeBuild>().configureEach {
    core.set(coreDir)
    warningFlags.set(
        providers
            .fileContents(layout.projectDirectory.file("../../gates.mk"))
            .asText
            .map { gates ->
                val flags = Regex("(?m)^LUA_BRIDGE_WARNING_FLAGS := (.*)$").find(gates)!!.groupValues[1]
                flags.split(" ")
            },
    )
}

val hostLuaBridge =
    tasks.register<HostLuaBridge>("hostLuaBridge") {
        libraries.set(layout.buildDirectory.dir("hostLuaBridge"))
    }

val newestNdk =
    providers.environmentVariable("ANDROID_HOME").map { sdk ->
        val installed = File(sdk, "ndk").listFiles().orEmpty().filter { it.isDirectory }
        installed.maxBy { ndk -> ndk.name.split(".").joinToString(".") { it.padStart(10, '0') } }.path
    }

val ndkLuaBridge =
    tasks.register<NdkLuaBridge>("ndkLuaBridge") {
        ndk.set(providers.environmentVariable("ANDROID_NDK_HOME").orElse(newestNdk))
        minSdk.set(libs.versions.android.minSdk)
        libraries.set(layout.buildDirectory.dir("ndkLuaBridge"))
    }

android {
    namespace = "bench.lua"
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
    sourceSets.named("main") { assets.directories.add(coreDir.resolve("src").path) }
    testOptions {
        unitTests.isIncludeAndroidResources = true
        unitTests.all { test ->
            test.inputs.files(hostLuaBridge).withPropertyName("hostLuaBridge")
            val luaBridge =
                hostLuaBridge
                    .get()
                    .libraries
                    .get()
                    .asFile
            // The storage port's tests run on the app's SQLite port, which loads its host natives.
            test.dependsOn(":storage:hostSqliteNatives")
            val sqliteNatives =
                project(":storage")
                    .layout.buildDirectory
                    .dir("hostSqliteNatives")
                    .get()
                    .asFile
            test.systemProperty("java.library.path", listOf(luaBridge, sqliteNatives).joinToString(File.pathSeparator))
            val luaSources = coreDir.resolve("src")
            test.inputs.dir(luaSources).withPropertyName("luaSources")
            test.systemProperty("lua.core", luaSources.path)
            // An output, so a run restored from the build cache brings its profiles back with it.
            val profiles =
                layout.buildDirectory
                    .dir("jniProfiles/${test.name}")
                    .get()
                    .asFile
            test.outputs.dir(profiles).withPropertyName("jniProfiles")
            test.environment("LLVM_PROFILE_FILE", "$profiles/%p.profraw")
            test.doFirst { profiles.listFiles()?.forEach { it.delete() } }
        }
    }
}

extensions.getByType<LibraryAndroidComponentsExtension>().onVariants { variant ->
    variant.sources.jniLibs?.addGeneratedSourceDirectory(ndkLuaBridge, NdkLuaBridge::libraries)
}

kotlin {
    compilerOptions {
        allWarningsAsErrors = true
    }
}

dependencies {
    implementation("bench:core-kmp")
    testImplementation(project(":fixtures"))
    testImplementation(project(":storage"))
    testImplementation(libs.junit)
    testImplementation(libs.robolectric)
}

// Measured and gated with the app: its `app` variant takes this module's debug unit tests.
kover {
    currentProject {
        createVariant("app") {
            add("debug")
        }
    }
}

ktlint {
    version = libs.versions.ktlint.get()
}

detekt {
    buildUponDefaultConfig = true
    config.setFrom(rootProject.file("config/detekt/detekt.yml"))
    source.setFrom("src")
}
