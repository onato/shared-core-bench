package bench.core

/** What [Core.create] on a [DriverFactory] returns: the core, or that its database would not open. */
sealed interface CoreOpenResult {
    data class Opened(
        val core: Core,
    ) : CoreOpenResult

    data object OpenFailed : CoreOpenResult
}
