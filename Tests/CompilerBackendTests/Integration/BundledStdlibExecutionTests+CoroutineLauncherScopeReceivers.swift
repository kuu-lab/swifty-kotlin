import Testing

extension BundledStdlibExecutionTests {

    @Test
    func testProduceNestedLambdaParametersInsideRunBlocking() throws {
        try compileAndRunKotlin(
            try diffCaseSource("coroutine_produce_nested_lambda.kt", file: #filePath),
            expectedOutput: "4\n5\n6\nouter\n14\n15\n16\ndone\n",
            allowDefaultStdlibLibrary: false
        )
    }

    @Test
    func testRunBlockingThisSuppliesScopeAcrossSuspensionAndNestedLambdas() throws {
        try compileAndRunKotlin(
            try diffCaseSource("coroutine_run_blocking_this.kt", file: #filePath),
            expectedOutput: "7\n8\n11\ndone\nouter\n9\n10\n",
            allowDefaultStdlibLibrary: false
        )
    }
}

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
