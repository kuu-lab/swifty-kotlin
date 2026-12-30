// DIFF_JVM
// DIFF_SKIP_NATIVE: Verified JVM official-runtime stdout; standalone Wasm JS is tested separately.
// DIFF_JVM_RUNTIME_PARITY: official-jar-with-classpath

private var receiverCount = 0
private var factoryCount = 0
private var argumentCount = 0
private class SafeCallableBox {
    fun makeFn(): (Int) -> Int {
        factoryCount++
        return { it + 1 }
    }
}
private fun receiver(box: SafeCallableBox?): SafeCallableBox? {
    receiverCount++
    return box
}
private fun argument(): Int {
    argumentCount++
    return 3
}

private fun caseSafeCallableSelectorChain() {
    println(receiver(null)?.makeFn()(argument()))
    println("receiver=$receiverCount factory=$factoryCount argument=$argumentCount")
    val box = SafeCallableBox()
    println(receiver(box)?.makeFn()(argument()))
    println("receiver=$receiverCount factory=$factoryCount argument=$argumentCount")
    println(box?.makeFn()(argument()))
    println("receiver=$receiverCount factory=$factoryCount argument=$argumentCount")
}

fun main() {
    caseSafeCallableSelectorChain()
}
