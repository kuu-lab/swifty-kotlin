import Testing

extension EnumBaseStringificationTests {
    @Test
    func concreteEnumStringificationSelectsOverridesAndFallbacks() throws {
        try assertKotlinOutput(
            """
            enum class Combined {
                A { override fun toString() = "entry" }, B;
                override fun toString() = "class"
            }
            enum class Direct { A; override fun toString() = "direct" }
            enum class EntryOnly { A { override fun toString() = "special" }, B }
            enum class Plain { A }

            fun render(value: Combined) {
                println(value)
                println("$value")
                println(value.toString())
            }

            fun main() {
                render(Combined.A)
                render(Combined.B)
                println("${Direct.A}:${Direct.A.toString()}")
                println("${EntryOnly.A}:${EntryOnly.A.toString()}")
                println("${EntryOnly.B}:${EntryOnly.B.toString()}")
                println("${Plain.A}:${Plain.A.toString()}")
            }
            """,
            moduleName: "ConcreteEnumStringification",
            expected: """
            entry
            entry
            entry
            class
            class
            class
            direct:direct
            special:special
            B:B
            A:A

            """
        )
    }
}
