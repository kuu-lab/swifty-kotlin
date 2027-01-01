package kotlinx.coroutines


// Top-level parameter forms of `joinAll` / `awaitAll`. The
// `Collection<Deferred<T>>.awaitAll()` / `Collection<Job>.joinAll()` receivers
// in CoroutineScope.kt cover the `list.awaitAll()` call shape; these cover
// `joinAll(j1, j2)` / `awaitAll(list)`, which real kotlinx also declares
// top-level in Await.kt. Both collection spellings of awaitAll share the same observers.
public suspend fun joinAll(vararg jobs: Job) {
    for (job in jobs) {
        job.join()
    }
}

public suspend fun <T> awaitAll(deferreds: Collection<Deferred<T>>): List<T> = deferreds.awaitAll()
