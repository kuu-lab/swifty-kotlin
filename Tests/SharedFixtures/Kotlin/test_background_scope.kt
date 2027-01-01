@file:OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)

import kotlinx.coroutines.*
import kotlinx.coroutines.test.*

fun main() {
    var cleaned = 0
    var ticks = 0
    val step = 4
    runTest {
        val scope = backgroundScope
        println(scope === backgroundScope)
        println(scope !== this)
        scope.launch {
            try {
                while (true) {
                    delay(5)
                    ticks += step
                }
            } finally {
                cleaned += 1
            }
        }
        launch { delay(12) }
        runCurrent()
        advanceUntilIdle()
        println(currentTime)
        println(ticks)
        advanceTimeBy(3)
        runCurrent()
        println(ticks)
    }
    println(cleaned)

    runTest {
        val task = backgroundScope.launch { awaitCancellation() }
        runCurrent()
        backgroundScope.cancel()
        println(task.isCancelled)
        println(isActive)
        delay(7)
        println(currentTime)
    }

    try {
        runTest {
            backgroundScope.launch { throw IllegalStateException("background") }
            runCurrent()
            println(isActive)
            launch { delay(2); println("foreground") }
        }
    } catch (failure: IllegalStateException) {
        println(failure.message)
    }
}
