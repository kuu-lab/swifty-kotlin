import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func kclassSupertypeDisplay(fromArtifact: Bool) throws {
        try compileAndRunKotlin(
            """
            interface Generic<T>
            interface Refined : Generic<String>
            enum class Choice : Generic<String> { One }
            annotation class Marker
            open class Parent<T>
            class WithParent : Parent<String>(), Refined
            class WithInterface : Generic<String>
            class Plain

            fun main() {
                println(Any::class.supertypes)
                println(Choice::class.supertypes)
                println(Marker::class.supertypes)
                println(Refined::class.supertypes)
                println(WithParent::class.supertypes)
                println(WithInterface::class.supertypes)
                println(Plain::class.supertypes)
            }
            """,
            expectedOutput: """
            []
            [Generic<kotlin.String>, kotlin.Enum<Choice>]
            [kotlin.Annotation, kotlin.Any]
            [Generic<kotlin.String>, kotlin.Any]
            [Parent<kotlin.String>, Refined]
            [Generic<kotlin.String>, kotlin.Any]
            [kotlin.Any]

            """,
            moduleName: "KClassSupertypeDisplay",
            allowDefaultStdlibLibrary: fromArtifact
        )
    }
}
