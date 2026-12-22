#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendVirtualDispatchTests {

    @Test func testExpectedTypeSelectsSameNamedPropertyOrFunction() throws {
        let source = """
        import kotlin.reflect.KProperty1

        class A {
            val x: Int = 1
            fun x(): String = "OK"
        }

        fun main() {
            val property: KProperty1<A, Int> = A::x
            val propertyFunction: (A) -> Int = A::x
            val function: (A) -> String = A::x
            val value = A()
            println(property.get(value))
            println(propertyFunction(value))
            println(function(value))
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "KUU2315PropertyFunctionCallableReferenceSource",
            expected: "1\n1\nOK\n",
            optLevel: .O0,
            allowDefaultStdlibLibrary: false
        )
        for optLevel in [OptimizationLevel.O0, .O2] {
            try assertKotlinOutput(
                source,
                moduleName: "KUU2315PropertyFunctionCallableReferenceArtifact",
                expected: "1\n1\nOK\n",
                optLevel: optLevel,
                allowDefaultStdlibLibrary: true
            )
        }
    }

    @Test(arguments: [true, false])
    func testNestedObjectGenericReturnUsesErasedDispatchABI(allowDefaultStdlibLibrary: Bool) throws {
        for optLevel in [OptimizationLevel.O0, .O2] {
            try assertKotlinOutput(
                try diffCaseSource("nested_object_generic_return.kt"),
                moduleName: "KUU1966NestedObjectGenericReturn",
                expected: "conv=hi\nname=objname\nnum=7\n",
                optLevel: optLevel,
                allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
            )
        }
    }

    @Test(arguments: [true, false])
    func testNestedObjectGenericReturnAcrossDeclarationAndValueShapes(allowDefaultStdlibLibrary: Bool) throws {
        for optLevel in [OptimizationLevel.O0, .O2] {
            try assertKotlinOutput(
                try diffCaseSource("nested_object_generic_return_matrix.kt"),
                moduleName: "KUU1966NestedObjectGenericReturnMatrix",
                expected: "direct\nbase\ngeneric\nin.txt\n42\n43\ntrue\nfalse\nSECOND\npair:7\necho\n8\nplain\nnested-class\ntop\nobject-nested\n",
                optLevel: optLevel,
                allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
            )
        }
    }

    @Test func testContextParameterSamLambdaPassesContextToBody() throws {
        let source = """
        @file:OptIn(kotlin.ExperimentalContextParameters::class)

        open class A { fun foo(s: String) = s }
        context(ctx: T)
        fun <T> get(): T = ctx
        fun interface Sam { context(i: A) fun accept(s: String): String }
        val sam = Sam { s: String -> get<A>().foo(s) }
        context(i: A)
        fun invokeSam() { println(sam.accept("OK")) }
        fun <T, R> withValue(value: T, block: T.() -> R): R = block(value)
        fun main() { withValue(A()) { invokeSam() } }
        """

        try assertKotlinOutput(
            source,
            moduleName: "KUU3281ContextParameterSamLambda",
            expected: "OK\n",
            optLevel: .O0
        )
    }

    @Test
    func testNestedRunForEachKeepsLabeledClassReceiverForGenericVisitor() throws {
        let source = try diffCaseSource("kuu_1909_nested_run_foreach_this_printer.kt")
        for optLevel in [OptimizationLevel.O0, .O2] {
            try assertKotlinOutput(
                source,
                moduleName: "KUU1909NestedLabeledClassReceiver",
                expected: "3\n3\n3\n",
                optLevel: optLevel,
                allowDefaultStdlibLibrary: true
            )
        }
    }

    @Test
    func testNestedGenericOverridesDispatchThroughItable() throws {
        try assertKotlinOutput(
            try diffCaseSource("generic_method_itable_dispatch.kt"),
            moduleName: "NestedGenericItableDispatch",
            expected: "1\n7\n8\n9\n11\n",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testGeneratedCoroutineUsesCustomInterceptorOverrides() throws {
        try assertKotlinOutput(
            try diffCaseSource("coroutine_generated_interception.kt"),
            moduleName: "GeneratedCoroutineInterceptorDispatch",
            expected: """
            true
            true
            true
            true
            calls=1
            completed-releases=0
            42
            resumes=0,releases=0
            true
            true
            false
            true
            calls=1
            release-identity=true
            completed-releases=1
            42
            resumes=1,releases=1
            true
            true
            false
            true
            calls=1
            release-identity=true
            completed-releases=1
            body failure
            resumes=1,releases=1
            true
            true
            false
            true
            calls=1
            release-identity=true
            completed-releases=1
            start failure
            resumes=1,releases=1
            suspended-releases=0
            true
            release-identity=true
            delayed=73,releases=1
            true
            ordinary-calls=1

            """,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testCustomMutableEntrySetValueDispatchesThroughInterface() throws {
        try assertKotlinOutput(
            try diffCaseSource("custom_mutable_map_entry_set_value.kt"),
            moduleName: "CustomMutableEntrySetValue",
            expected: "custom\n1\n1\n4\n4\n9\n2\n5\nnull\nbefore\nnull\nnull\nafter\n3\n8\n8\nruntime\n8\ncaught\n10\n",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testInterfaceBlockBodyMinimalReproducer() throws {
        let source = """
        interface I {
            fun f(): Int { return 1 }
        }
        class C : I

        fun main() {
            println(C().f())
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "Kuu947InterfaceBlockBody",
            expected: "1\n",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test(arguments: [true, false])
    func testInterfaceBlockBodiesDispatchAcrossImplementations(allowDefaultStdlibLibrary: Bool) throws {
        let source = try diffCaseSource("kuu947_interface_method_bodies.kt")
        try assertKotlinOutput(
            source,
            moduleName: "Kuu947InterfaceBlockBodyDispatch",
            expected: "1\n1\n7\n3\n3\n1\n42\ntotal:41\n43\n",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test
    func testContextMemberExtensionDispatchThroughInterfaceKeepsAllReceivers() throws {
        let source = try diffCaseSource("kuu_3282_context_member_extension_interface_dispatch.kt")
        try assertKotlinOutput(
            source,
            moduleName: "KUU3282ContextMemberExtensionInterfaceDispatch",
            expected: "OK\nOK\n",
            optLevel: .O0,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testSuperCallThroughTwoLevelGenericSuperclassUsesSpecializedOverrideBridge() throws {
        let source = """
        open class A<R> {
            open fun foo(r: R): R = r
        }
        open class B : A<String>()
        open class C : B() {
            override fun foo(r: String): String = super.foo(r)
        }
        fun main() { C().foo("O") }
        """
        for optLevel in [OptimizationLevel.O0, .O2] {
            try assertKotlinOutput(
                source,
                moduleName: "KUU2898TwoLevelGenericSuper",
                expected: "",
                optLevel: optLevel,
                includeStdlib: false,
                allowDefaultStdlibLibrary: false,
                prepareTestStdlibCache: false
            )
        }
    }

    @Test
    func testGenericPropertyOverrideUsesRootVtableAccessorABI() throws {
        let source = """
        open class A<R>(open val value: R)
        open class B : A<String>("O")
        open class C : B() {
            override val value: String get() = super.value
        }
        fun main() { C().value }
        """
        for optLevel in [OptimizationLevel.O0, .O2] {
            try assertKotlinOutput(
                source,
                moduleName: "KUU2898GenericPropertyVtableABI",
                expected: "",
                optLevel: optLevel,
                includeStdlib: false,
                allowDefaultStdlibLibrary: false,
                prepareTestStdlibCache: false
            )
        }
    }

    @Test
    func testKuu2091CastInitializerKeepsOriginalInterfaceDispatch() throws {
        let source = try diffCaseSource("kuu_2091_smartcast_after_as_bridge.kt")
        for optLevel in [OptimizationLevel.O0, .O2] {
            try assertKotlinOutput(
                source,
                moduleName: "KUU2091CastInitializerVtableDispatch",
                expected: "OK\n",
                optLevel: optLevel
            )
        }
    }
}
#endif
