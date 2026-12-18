import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testMemberExtensionOverrideCallsCapturedReceiverFunctionParameter() throws {
        try compileAndRunKotlin(
            """
            interface Ctx { val y: String }
            interface Codec<T> { fun Ctx.decode(): T? }
            fun <T> codec(decode: Ctx.() -> T?): Codec<T> = object : Codec<T> {
                override fun Ctx.decode(): T? = decode()
            }
            fun main() {
                val t: Codec<String> = codec({ y })
                val ctx = object : Ctx { override val y = "OK" }
                println(with(t) { ctx.decode() })
            }
            """,
            expectedOutput: "OK\n",
            moduleName: "KUU2855MemberExtensionOverrideCapture"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func privateMemberExtensionDefaultArgumentRunsWithScopeReceiver() throws {
        try compileAndRunKotlin(
            """
            class A {
                fun run() = with("abc") { show() }
                private fun String.show(p: Boolean = false): String = getName() + this
                private fun getName() = "A"
            }

            fun main() {
                println(A().run())
            }
            """,
            expectedOutput: "Aabc\n",
            moduleName: "KUU3189PrivateMemberExtensionDefaultArgument"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testAnonymousObjectResolvesEnclosingPrivateMember() throws {
        try compileAndRunKotlin(
            """
            open class X(private val n: String) {
                private fun tag(): String = n
                fun prop(): String = object : X("inner") { fun print() = n }.print()
                fun call(): String = object : X("inner") { fun print() = tag() }.print()
            }
            fun main() {
                val x = X("OK")
                println(x.prop())
                println(x.call())
            }
            """,
            expectedOutput: "OK\nOK\n",
            moduleName: "KUU3212AnonymousObjectPrivateMember"
        )
    }

    @Test
    func testAnonymousObjectInheritedPublicMemberStillWins() throws {
        try compileAndRunKotlin(
            """
            open class X(val n: String) {
                fun tag(): String = n
                fun foo(): String = object : X("inner") { fun print() = tag() }.print()
            }
            fun main() { println(X("OK").foo()) }
            """,
            expectedOutput: "inner\n",
            moduleName: "KUU3212AnonymousObjectPublicMember"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testKUU3298TopLevelPropertyInInnerClassInitInsideObject(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            lateinit var foo: Any

            class A<T : Any> {
                inner class B(x: T) {
                    init { foo = x }
                }

                fun foo(t: T) {
                    object { val b: B = B(t) }
                }
            }

            fun main() {
                A<String>().foo("OK")
                println(foo as String)
            }
            """,
            expectedOutput: "OK\n",
            moduleName: "KUU3298InnerClassObjectInitTopLevelProperty",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}
