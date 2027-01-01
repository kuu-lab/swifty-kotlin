import java.util.concurrent.*
import java.util.concurrent.locks.Condition
import java.util.concurrent.locks.Lock
import java.util.concurrent.locks.ReentrantLock
import java.util.concurrent.locks.ReentrantReadWriteLock

fun outcome(block: () -> Any?): String = try {
    block().toString()
} catch (e: TimeoutException) {
    "timeout"
}

fun conditionAwait(name: String, lock: Lock) {
    lock.lock()
    val condition: Condition = lock.newCondition()
    println("$name await ${condition.await(-1, TimeUnit.NANOSECONDS)}")
    println("$name awaitNanos ${condition.awaitNanos(-1L) <= 0L}")
    lock.unlock()
}

fun main() {
    println("latch ${CountDownLatch(1).await(-1, TimeUnit.NANOSECONDS)}")
    println("barrier ${outcome { CyclicBarrier(2).await(-1, TimeUnit.NANOSECONDS) }}")
    println("task ${outcome { FutureTask { 1 }.get(-1, TimeUnit.NANOSECONDS) }}")
    println("future ${outcome { CompletableFuture<Int>().get(-1, TimeUnit.NANOSECONDS) }}")
    conditionAwait("lock", ReentrantLock())
    conditionAwait("write", ReentrantReadWriteLock().writeLock())

    val lock = ReentrantLock()
    val readWrite = ReentrantReadWriteLock()
    val held = CountDownLatch(1)
    val release = CountDownLatch(1)
    val pool = Executors.newFixedThreadPool(1)
    pool.execute {
        lock.lock()
        readWrite.writeLock().lock()
        held.countDown()
        release.await()
        readWrite.writeLock().unlock()
        lock.unlock()
    }
    held.await()
    println("tryLock ${lock.tryLock(-1, TimeUnit.NANOSECONDS)}")
    println("readTryLock ${readWrite.readLock().tryLock(-1, TimeUnit.NANOSECONDS)}")
    println("writeTryLock ${readWrite.writeLock().tryLock(-1, TimeUnit.NANOSECONDS)}")
    println("terminated ${pool.awaitTermination(-1, TimeUnit.NANOSECONDS)}")
    release.countDown()
    pool.shutdown()
}
