plugins {
    `kotlin-dsl`
}

dependencies {
    compileOnly("org.jetbrains.kotlinx:kover-gradle-plugin:${libs.versions.kover.get()}")
}
