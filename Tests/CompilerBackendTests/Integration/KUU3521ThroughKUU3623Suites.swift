@testable import CompilerCore
import TestStdlibCache
import Testing

@Suite(.serialized)
struct KUU3521InterfaceDiamondTests {
    @Test
    func inheritedInterfaceOverrideResolvesDiamond() throws {
        try compileAndRunKotlin(
            """
            interface BK { fun foo(): String = "10" }
            interface KTrait: BK { override fun foo() = "30" }
            class A : BK, KTrait {}
            fun main() { println(A().foo()) }
            """,
            expectedOutput: "30\n",
            moduleName: "KUU3521InterfaceDiamond"
        )
    }
}

@Suite(.serialized)
struct KUU3590NestedInitOuterMemberCallTests {
    @Test
    func outerMemberCallFromObjectInitInsideRunPreservesEnclosingReceiver() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlin(
            diffCaseSource("kuu_3590_outer_member_call_nested_object_init.kt", file: #filePath),
            expectedOutput: "OK\n",
            moduleName: "KUU3590NestedInitOuterMemberCall",
            allowDefaultStdlibLibrary: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: "",
            requireNoCompilerDiagnostics: true
        )
    }
}

@Suite(.serialized)
struct KUU3612ValueClassCustomEqualsOperatorTests {
    @Test
    func customEqualsWorksWithEqualityOperators() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        try compileAndRunKotlin(
            """
            @file:Suppress("RESERVED_MEMBER_INSIDE_VALUE_CLASS")
            @JvmInline
            value class Z(val data: Int) {
                override fun equals(other: Any?): Boolean =
                    other is Z && data % 256 == other.data % 256
            }

            fun main() {
                println(Z(0) != Z(256))
                println(Z(0) == Z(0))
            }
            """,
            expectedOutput: "false\ntrue\n",
            moduleName: "KUU3612ValueClassCustomEqualsOperator",
            optLevel: try #require(OptimizationLevel(rawValue: optimization))
        )
    }
}

@Suite(.serialized)
struct KUU3622ValueClassExplicitEqualsTests {
    @Test
    func longBackedValueClassExplicitEqualsMatchesItsPayload() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlin(
            """
            value class FL(val x: Long)
            value class FI(val x: Int)

            fun main() {
                println(FL(42L).equals(FL(42L)))
                println(FL(42L).equals(FL(43L)))
                println(FI(42).equals(FI(42)))
                println(FL(42L) == FL(42L))
                val nullable: FL? = FL(42L)
                println(nullable?.equals(FL(42L)))
            }
            """,
            expectedOutput: "true\nfalse\ntrue\ntrue\ntrue\n",
            moduleName: "KUU3622ValueClassExplicitEquals",
            optLevel: try #require(OptimizationLevel(rawValue: optimization))
        )
    }
}

@Suite(.serialized)
struct KUU3623ValueClassMemberExtensionPropertyTests {
    @Test
    func memberExtensionPropertyMayReuseBackingFieldName() throws {
        TestStdlibCache.shared.prepare()

        try compileAndRunKotlin(
            """
            // KUU-3623: the member extension is distinct from the constructor-backed property.
            value class Z(val s: String) {
                val Int.s: Int get() = 42
            }

            fun main() { println(Z("a").toString() == "Z(s=a)") }
            """,
            expectedOutput: "true\n",
            moduleName: "KUU3623ValueClassMemberExtensionProperty"
        )
    }
}
