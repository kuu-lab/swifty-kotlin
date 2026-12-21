import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testProducerScopeIsChecksMatchNominalInterfaces() throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.*
            import kotlinx.coroutines.channels.*
            import kotlinx.coroutines.flow.*

            fun printProducerScopeTypes(scope: ProducerScope<*>) {
                println(scope is CoroutineScope)
                println(scope is SendChannel<*>)
            }

            fun main() = runBlocking {
                callbackFlow<Int> {
                    printProducerScopeTypes(this)
                    close()
                }.collect { }
                channelFlow<Int> {
                    printProducerScopeTypes(this)
                    close()
                }.collect { }
                val producer = produce<Int> {
                    printProducerScopeTypes(this)
                    close()
                }
                producer.cancel()
            }
            """,
            expectedOutput: "true\ntrue\ntrue\ntrue\ntrue\ntrue\n",
            moduleName: "KUU1449ProducerScopeIs",
            allowDefaultStdlibLibrary: true
        )
    }
}
