import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func filterIsInstanceOnCollectionAndSetReceiversLinks(fromArtifact: Bool) throws {
        try compileAndRunKotlin(
            """
            class C { fun f(): Int = 1 }

            fun viaCollection(xs: Collection<Any?>): List<String> = xs.filterIsInstance<String>()
            fun viaSet(xs: Set<Any?>): List<Int> = xs.filterIsInstance<Int>()
            fun viaIterable(xs: Iterable<Any?>): List<String> = xs.filterIsInstance<String>()

            fun main() {
                println(viaCollection(setOf("a", 1, null, "b")))
                println(viaSet(setOf("a", 1, 2)))
                println(viaIterable(listOf("x", 3)))
                println(C::class.members.filterIsInstance<kotlin.reflect.KFunction<*>>().any { it.name == "f" })
            }
            """,
            expectedOutput: """
            [a, b]
            [1, 2]
            [x]
            true
            """ + "\n",
            moduleName: "CollectionFilterIsInstance",
            allowDefaultStdlibLibrary: fromArtifact
        )
    }
}

extension BundledStdlibExecutionTests {
    // JVM kotlinc requires friend access to this internal @PublishedApi helper.
    @Test(arguments: [true, false])
    func testCollectionsOverflowHelpersRunCandidateOnly(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            package kotlin.collections
            @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")

            private fun indexOverflowMessage(): String = try {
                checkIndexOverflow(-1)
                "no throw"
            } catch (e: ArithmeticException) {
                e.message ?: "null"
            }

            fun main() {
                println(indexOverflowMessage())
                println(indexOverflowMessage() == "Index overflow has happened.")
            }
            """,
            expectedOutput: "Index overflow has happened.\ntrue\n",
            moduleName: "KUU1499CollectionsOverflowHelpers",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func companionInitializationFollowsConstructorArgumentEvaluation(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu_3404_companion_constructor_argument_init_order.kt", file: #filePath),
            expectedOutput: "args;A.<clinit>;A.<init>;\n",
            moduleName: "KUU3404CompanionConstructorArgumentOrder",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func constructorParametersAndCallByDefaults(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            data class WithDefault(val value: String = "fallback")
            class WithRequiredAndDefault(val required: String, val suffix: String = "!")

            fun main() {
                val constructor = WithDefault::class.constructors.single()
                println(constructor.parameters.size)
                val parameter = constructor.parameters.single()
                println(parameter.name)
                println(parameter.isOptional)
                println((constructor.callBy(emptyMap()) as WithDefault).value)

                val mixed = WithRequiredAndDefault::class.constructors.single()
                val instance = mixed.callBy(mapOf(mixed.parameters[0] to "given")) as WithRequiredAndDefault
                println(instance.required + instance.suffix)
            }
            """,
            expectedOutput: "1\nvalue\ntrue\nfallback\ngiven!\n",
            moduleName: "KConstructorCallByDefaults",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}
