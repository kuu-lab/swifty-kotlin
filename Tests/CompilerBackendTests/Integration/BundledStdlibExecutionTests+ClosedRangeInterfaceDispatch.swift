import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testSourceBackedOpenRangeInterfaceDispatch() throws {
        try compileAndRunKotlin(
            """
            class CustomOpenRange : OpenEndRange<Float> {
                override val start: Float get() = 7.0f
                override val endExclusive: Float get() = 9.0f
                override fun contains(value: Float): Boolean = value == 42.0f
                override fun isEmpty(): Boolean = true
            }

            class CustomClosedRange : ClosedRange<Int> {
                override val start: Int get() = 1
                override val endInclusive: Int get() = 9
                override fun isEmpty(): Boolean = true
            }

            fun main() {
                val floatOpen = 1.25f..<3.75f
                println(floatOpen.start)
                println(floatOpen.endExclusive)
                println(1.25f in floatOpen)
                println(floatOpen.contains(3.75f))
                println(floatOpen.isEmpty())

                val doubleOpen = 2.5..<5.5
                println(doubleOpen.start)
                println(doubleOpen.endExclusive)
                println(doubleOpen.contains(4.0f))
                println(5.5 in doubleOpen)

                val custom = CustomOpenRange()
                println(custom.start)
                println(custom.endExclusive)
                println(42.0f in custom)
                println(custom.contains(8.0f))

                val nullable: OpenEndRange<Float>? = custom
                println(nullable?.endExclusive)
                val absent: OpenEndRange<Float>? = null
                println(absent?.endExclusive)

                val star: ClosedRange<*> = CustomClosedRange()
                println(star.isEmpty())
            }
            """,
            expectedOutput: """
            1.25
            3.75
            true
            false
            false
            2.5
            5.5
            true
            false
            7.0
            9.0
            true
            false
            9.0
            null
            true

            """,
            moduleName: "SourceBackedOpenRangeInterfaceDispatch",
            allowDefaultStdlibLibrary: false
        )
    }
}
