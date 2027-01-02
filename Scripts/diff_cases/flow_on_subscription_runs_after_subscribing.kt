import kotlinx.coroutines.*
import kotlinx.coroutines.flow.*

fun main() = runBlocking {
    val shared = MutableSharedFlow<Int>(extraBufferCapacity = 2)
    println(withTimeoutOrNull(2000) { shared.onSubscription { shared.tryEmit(1) }.first() })
    println(withTimeoutOrNull(2000) { shared.asSharedFlow().onSubscription { shared.tryEmit(2) }.first() })
    println(withTimeoutOrNull(2000) {
        shared.onSubscription { emit(3) }.onSubscription { emit(4) }.take(2).toList()
    })

    val replaying = MutableSharedFlow<Int>(replay = 2, extraBufferCapacity = 2)
    replaying.tryEmit(5)
    replaying.tryEmit(6)
    println(withTimeoutOrNull(2000) {
        replaying.onSubscription {
            emit(7)
            replaying.tryEmit(8)
        }.take(4).toList()
    })

    val state = MutableStateFlow(10)
    println(withTimeoutOrNull(2000) { state.onSubscription { emit(11) }.take(2).toList() })
    println(withTimeoutOrNull(2000) { state.onSubscription { state.value = 12 }.first() })
    println(withTimeoutOrNull(2000) { state.asStateFlow().onSubscription { state.value = 13 }.first() })

    try {
        shared.onSubscription { throw IllegalStateException("from action") }.first()
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    println(shared.subscriptionCount.value)
}
