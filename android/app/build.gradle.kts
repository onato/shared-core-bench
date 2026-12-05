plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kover)
    alias(libs.plugins.ktlint)
    alias(libs.plugins.detekt)
}

android {
    namespace = "bench.android"
    compileSdk =
        libs.versions.android.compileSdk
            .get()
            .toInt()
    defaultConfig {
        applicationId = "bench.android"
        minSdk =
            libs.versions.android.minSdk
                .get()
                .toInt()
        targetSdk = compileSdk
    }
    buildTypes {
        create("benchmark") {
            initWith(getByName("release"))
            signingConfig = signingConfigs.getByName("debug")
            matchingFallbacks += "release"
            isDebuggable = false
        }
    }
    buildFeatures {
        compose = true
    }
    testOptions {
        unitTests.isIncludeAndroidResources = true
        unitTests.all { test ->
            test.useJUnitPlatform()
            val contractCases = rootDir.resolve("../contract/cases").canonicalFile
            test.inputs.dir(contractCases).withPropertyName("contractCases")
            test.systemProperty("contract.cases", contractCases.path)
            // The contract runs open the storage module's port, which loads its host SQLite natives.
            test.dependsOn(":storage:hostSqliteNatives")
            test.systemProperty(
                "java.library.path",
                project(":storage")
                    .layout.buildDirectory
                    .dir("hostSqliteNatives")
                    .get()
                    .asFile.path,
            )
            // The plain JNA jar loads the Rust core's host build, as in `:rust`'s own tests.
            test.dependsOn(":rust:cargoBuildHost")
            test.systemProperty(
                "jna.library.path",
                rootDir.resolve("../core-rust/target/debug").canonicalFile.path,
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
    implementation(project(":rust"))
    implementation(project(":storage"))
    kover(project(":benchmark"))
    kover(project(":fixtures"))
    kover(project(":rust"))
    kover(project(":storage"))
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.material3)
    implementation(libs.activity.compose)
    implementation(libs.okhttp)
    implementation(libs.paging.common)
    implementation(libs.paging.compose)
    testImplementation(platform(libs.compose.bom))
    testImplementation(libs.compose.ui.test.junit4)
    testImplementation(libs.junit)
    testImplementation(libs.jna)
    testImplementation("bench:contract-runner")
    testImplementation(libs.sqldelight.jvm.driver)
    testRuntimeOnly(libs.junit.vintage.engine)
    testRuntimeOnly(libs.junit.platform.launcher)
    testImplementation(libs.robolectric)
    testImplementation(libs.mockwebserver)
    testImplementation(libs.paging.testing)
    debugImplementation(libs.compose.ui.test.manifest)
}

kover {
    currentProject {
        createVariant("app") {
            add("debug")
        }
    }
    reports {
        filters {
            excludes {
                classes(
                    file("coverage-exclusions")
                        .readLines()
                        .map { it.substringBefore("#").trim() }
                        .filter { it.isNotEmpty() },
                )
            }
        }
        verify {
            rule {
                bound {
                    coverageUnits = kotlinx.kover.gradle.plugin.dsl.CoverageUnit.LINE
                    minValue = 100
                }
                bound {
                    coverageUnits = kotlinx.kover.gradle.plugin.dsl.CoverageUnit.BRANCH
                    minValue = 95
                }
            }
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
