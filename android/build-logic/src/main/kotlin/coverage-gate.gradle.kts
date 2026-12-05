import kotlinx.kover.gradle.plugin.dsl.CoverageUnit
import kotlinx.kover.gradle.plugin.dsl.KoverProjectExtension

// What "passing" means for :app's coverage; build.gradle.kts applies it after Kover.
configure<KoverProjectExtension> {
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
                    coverageUnits = CoverageUnit.LINE
                    minValue = 100
                }
                bound {
                    coverageUnits = CoverageUnit.BRANCH
                    minValue = 95
                }
            }
        }
    }
}
