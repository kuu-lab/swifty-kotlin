import Testing

extension BundledStdlibExecutionTests {
    @Test
    func coroutineContextGetQueriesRightmostElementFirst() throws {
        try compileAndRunKotlin(
            """
            import kotlin.coroutines.*
            import kotlinx.coroutines.CoroutineName

            object LeftKey : CoroutineContext.Key<RoutedElement>
            object RightKey : CoroutineContext.Key<RoutedElement>
            object AliasKey : CoroutineContext.Key<RoutedElement>
            object FailingKey : CoroutineContext.Key<RoutedElement>
            object MissingKey : CoroutineContext.Key<RoutedElement>

            class RoutedElement(
                ownKey: CoroutineContext.Key<RoutedElement>,
                private val failure: IllegalStateException?
            ) : AbstractCoroutineContextElement(ownKey) {
                @Suppress("UNCHECKED_CAST")
                override fun <E : CoroutineContext.Element> get(key: CoroutineContext.Key<E>): E? {
                    if (key === FailingKey && failure != null) throw failure
                    if (key === AliasKey) return this as E
                    return super.get(key)
                }
            }

            fun main() {
                val failure = IllegalStateException("lookup failed")
                val left = RoutedElement(LeftKey, null)
                val right = RoutedElement(RightKey, failure)
                val mixed: CoroutineContext = CoroutineName("control") + left + right
                println(left[AliasKey] === left)
                println(mixed[AliasKey] === right)
                println(mixed[LeftKey] === left)
                println(mixed[RightKey] === right)
                println(mixed[CoroutineName]?.name)
                println(mixed[MissingKey] == null)
                try {
                    println(mixed[FailingKey])
                } catch (caught: IllegalStateException) {
                    println(caught === failure)
                }
            }
            """,
            expectedOutput: "true\ntrue\ntrue\ntrue\ncontrol\ntrue\ntrue\n",
            moduleName: "CoroutineContextOrderedAliasLookup",
            allowDefaultStdlibLibrary: true
        )
    }
}
