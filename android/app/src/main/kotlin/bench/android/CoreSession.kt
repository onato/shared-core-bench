package bench.android

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import bench.android.core.SharedCore

/** Opens the core a [CoreChoice] names; [empty] first deletes its database. */
fun interface CoreFactory {
    fun open(
        choice: CoreChoice,
        empty: Boolean,
    ): OpenedCore
}

/** A core a [CoreFactory] opened, or the [CoreChoice] it couldn't open. */
sealed interface OpenedCore {
    data class Opened(
        val core: SharedCore,
    ) : OpenedCore

    data class OpenFailed(
        val choice: CoreChoice,
    ) : OpenedCore
}

/** The core the app runs on, opened from the chosen [CoreChoice]. */
class CoreSession(
    private val settings: Settings,
    private val cores: CoreFactory,
    launch: CoreChoice = settings.choice,
) {
    var choice by mutableStateOf(launch)
        private set
    var opened by mutableStateOf(cores.open(choice, empty = false))
        private set

    /** Switches to [next], on an empty database so no variant reads another's rows. */
    fun choose(next: CoreChoice) {
        choice = next
        settings.choice = next
        opened = cores.open(next, empty = true)
    }

    val chooseCore: Map<CoreKind, () -> Unit> =
        CoreKind.entries.associateWith { core -> { choose(choice.copy(core = core)) } }

    // A property, not a lambda written in the screen: that gets a remember branch only a changed capture reaches.
    val chooseStorage: Map<Storage, () -> Unit> =
        Storage.entries.associateWith { storage -> { choose(choice.copy(storage = storage)) } }
}
