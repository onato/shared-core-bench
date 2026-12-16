plugins {
    alias(libs.plugins.android.library)
    alias(libs.plugins.androidx.benchmark)
    alias(libs.plugins.kover)
    alias(libs.plugins.ktlint)
    alias(libs.plugins.detekt)
}

// The decode benchmark's second decoder; the core itself runs on lua-cjson.
val dkjson = rootDir.resolve("../core-lua/vendor/dkjson").canonicalFile

android {
    namespace = "bench.benchmark"
    compileSdk =
        libs.versions.android.compileSdk
            .get()
            .toInt()
    defaultConfig {
        minSdk =
            libs.versions.android.minSdk
                .get()
                .toInt()
        testInstrumentationRunner = "androidx.benchmark.junit4.AndroidBenchmarkRunner"
        testInstrumentationRunnerArguments["androidx.benchmark.output.enable"] = "true"
    }
    // Benchmarks measure release code; androidx.benchmark refuses debuggable builds.
    testBuildType = "release"
    sourceSets.named("androidTest") { assets.directories.add(dkjson.path) }
    testOptions {
        unitTests.all { test ->
            // The port workloads' tests open the storage module's port, which loads its host SQLite natives.
            test.dependsOn(":storage:hostSqliteNatives")
            // The Lua workload's tests open the host build of core-lua's C bridge.
            test.dependsOn(":lua:hostLuaBridge")
            val sqliteNatives =
                project(":storage")
                    .layout.buildDirectory
                    .dir("hostSqliteNatives")
                    .get()
                    .asFile
            val luaBridge =
                project(":lua")
                    .layout.buildDirectory
                    .dir("hostLuaBridge")
                    .get()
                    .asFile
            test.systemProperty("java.library.path", listOf(sqliteNatives, luaBridge).joinToString(File.pathSeparator))
            test.inputs.dir(luaBridge).withPropertyName("hostLuaBridge")
            val luaSources = rootDir.resolve("../core-lua/src").canonicalFile
            test.inputs.dir(luaSources).withPropertyName("luaSources")
            test.systemProperty("lua.core", luaSources.path)
            test.inputs.dir(dkjson).withPropertyName("dkjson")
            test.systemProperty("lua.dkjson", dkjson.path)
            // These tests alone run the bridge's boundary probes and workloads, so `make coverage-android` merges their
            // profiles with `:lua`'s. An output, so a run restored from the build cache brings them back with it.
            val profiles =
                layout.buildDirectory
                    .dir("jniProfiles/${test.name}")
                    .get()
                    .asFile
            test.outputs.dir(profiles).withPropertyName("jniProfiles")
            test.environment("LLVM_PROFILE_FILE", "$profiles/%p.profraw")
            test.doFirst { profiles.listFiles()?.forEach { it.delete() } }
            // The Rust workload's tests open the host build of core-rust through the plain JNA jar.
            test.dependsOn(":rust:cargoBuildHost")
            test.systemProperty(
                "jna.library.path",
                rootDir.resolve("../core-rust/target/debug").canonicalPath,
            )
        }
    }
}

kotlin {
    compilerOptions {
        allWarningsAsErrors = true
    }
}

dependencies {
    implementation("bench:core-kmp")
    implementation(project(":fixtures"))
    implementation(project(":lua"))
    implementation(project(":rust"))
    implementation(project(":storage"))
    testImplementation(libs.jna)
    testImplementation(libs.junit)
    testImplementation(libs.robolectric)
    androidTestImplementation(libs.benchmark.junit4)
    androidTestImplementation(libs.androidx.test.junit)
}

// Measured and gated with the app: its `app` variant takes this module's release unit tests.
kover {
    currentProject {
        createVariant("app") {
            add("release")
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
