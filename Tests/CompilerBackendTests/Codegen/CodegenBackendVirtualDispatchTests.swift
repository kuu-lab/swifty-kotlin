#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendVirtualDispatchTests {

    // Cached-stdlib execution is covered in calls_generics.kt.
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
    }

    // Cached-stdlib execution is covered in classes_delegation.kt.
    @Test
    func testInterfaceBlockBodiesDispatchAcrossImplementations() throws {
        let source = try diffCaseSource("kuu947_interface_method_bodies.kt")
        try assertKotlinOutput(
            source,
            moduleName: "Kuu947InterfaceBlockBodyDispatch",
            expected: "1\n1\n7\n3\n3\n1\n42\ntotal:41\n43\n",
            allowDefaultStdlibLibrary: false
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

}
#endif
