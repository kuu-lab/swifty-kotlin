@file:Suppress("INVISIBLE_REFERENCE", "INVISIBLE_MEMBER")
import kotlin.coroutines.intrinsics.CoroutineSingletons

// KUU-1597 Sema owner: pin CoroutineSingletons enum values/entries/name/valueOf resolution.
fun main() {
    val values: Array<CoroutineSingletons> = CoroutineSingletons.values()
    val entries = CoroutineSingletons.entries
    val firstName: String = values[0].name
    val suspended: CoroutineSingletons = CoroutineSingletons.COROUTINE_SUSPENDED
    val undecided: CoroutineSingletons = CoroutineSingletons.UNDECIDED
    val resumed: CoroutineSingletons = CoroutineSingletons.RESUMED
    val lookup: CoroutineSingletons = CoroutineSingletons.valueOf("RESUMED")
}
