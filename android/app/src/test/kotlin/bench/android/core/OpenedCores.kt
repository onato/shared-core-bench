package bench.android.core

import bench.android.OpenedCore

/** The core this opened, for tests whose cores always open. */
fun OpenedCore.core(): SharedCore = (this as OpenedCore.Opened).core
