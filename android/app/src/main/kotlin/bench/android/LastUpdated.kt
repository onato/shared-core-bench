package bench.android

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.time.LocalTime

/** When the list last loaded a page, by the clock it was given. */
class LastUpdated(
    private val now: () -> LocalTime,
) {
    var time by mutableStateOf<LocalTime?>(null)
        private set

    val loaded: () -> Unit = { time = now() }
}
