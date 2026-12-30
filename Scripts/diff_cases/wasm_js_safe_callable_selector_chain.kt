// DIFF_WASM_JS_EXPORT: checkSafeChain
// DIFF_SKIP_NATIVE
private var receiverCount = 0
private var factoryCount = 0
private var argumentCount = 0
private class SafeCallableBox {
    fun makeFn(): (Int) -> Int {
        factoryCount++
        return { it + 1 }
    }
}
private fun receiver(box: SafeCallableBox?): SafeCallableBox? { receiverCount++; return box }
private fun argument(): Int { argumentCount++; return 3 }
fun checkSafeChain(): Long {
    receiverCount = 0; factoryCount = 0; argumentCount = 0
    if (receiver(null)?.makeFn()(argument()) != null) return 1L
    if (receiverCount != 1 || factoryCount != 0 || argumentCount != 0) return 2L
    val box = SafeCallableBox()
    if (receiver(box)?.makeFn()(argument()) != 4) return 3L
    if (receiverCount != 2 || factoryCount != 1 || argumentCount != 1) return 4L
    if (box?.makeFn()(argument()) != 4) return 5L
    if (receiverCount != 2 || factoryCount != 2 || argumentCount != 2) return 6L
    return 0L
}
