@testable import CompilerCore
import Testing

@Suite(.serialized)
struct ProvideDelegateKPropertyStubExecutionTests {
    @Test
    func localAndMutableMemberDelegatesWorkAcrossInstances() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        try compileAndRunKotlin(
            """
            import kotlin.reflect.KProperty

            fun ownerLabel(thisRef: Any?): String = if (thisRef is Owner) thisRef.id else "local"

            class Delegate(initial: String) {
                var stored = initial

                operator fun provideDelegate(thisRef: Any?, property: KProperty<*>): Delegate {
                    println("provide:${ownerLabel(thisRef)}:${property.name}:$stored")
                    return this
                }

                operator fun getValue(thisRef: Any?, property: KProperty<*>): String {
                    println("get:${ownerLabel(thisRef)}:${property.name}:$stored")
                    return stored
                }

                operator fun setValue(thisRef: Any?, property: KProperty<*>, value: String) {
                    println("set:${ownerLabel(thisRef)}:${property.name}:$value")
                    stored = value
                }
            }

            class Owner(val id: String) {
                var value by Delegate("${id}-start")
            }

            fun main() {
                var local by Delegate("local-start")
                println(local)
                local = "local-after"
                println(local)

                val first = Owner("first")
                val second = Owner("second")
                println(first.value)
                println(second.value)
                first.value = "first-after"
                println(first.value)
                println(second.value)
            }
            """,
            expectedOutput: """
            provide:local:local:local-start
            get:local:local:local-start
            local-start
            set:local:local:local-after
            get:local:local:local-after
            local-after
            provide:first:value:first-start
            provide:second:value:second-start
            get:first:value:first-start
            first-start
            get:second:value:second-start
            second-start
            set:first:value:first-after
            get:first:value:first-after
            first-after
            get:second:value:second-start
            second-start
            """ + "\n",
            moduleName: "ProvideDelegateKPropertyStub",
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            requireNoCompilerDiagnostics: true
        )
    }
}
