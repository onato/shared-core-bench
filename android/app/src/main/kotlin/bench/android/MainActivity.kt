package bench.android

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import bench.android.core.AndroidCores
import okhttp3.OkHttpClient
import java.time.LocalTime

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val cores = AndroidCores.create(this)
        val settings = Settings(this)
        val session = CoreSession(settings, cores, launchChoice(intent.getStringExtra("core"), settings.choice))
        val fixtureRecords = intent.getIntExtra("fixtureRecords", 0)
        val client =
            if (fixtureRecords > 0) {
                fixtureClient(fixtureRecords, seed = intent.getLongExtra("fixtureSeed", 0))
            } else {
                OkHttpClient()
            }
        val now = if (fixtureRecords > 0) fixtureClock(start = LocalTime.now()) else LocalTime::now
        val fetcher = OkHttpFetcher(client)
        setContent { BenchApp(session, fetcher::fetch, now) }
    }
}
