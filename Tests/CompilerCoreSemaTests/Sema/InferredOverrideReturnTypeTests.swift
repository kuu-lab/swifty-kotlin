#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct InferredOverrideReturnTypeTests {
    @Test
    func rejectsStringReturnForImplicitUnitAbstractMethod() throws {
        let ctx = try semaContext(from: """
        abstract class A { abstract fun a(); fun b() = "b" }
        class B : A() { override fun a() = "a" }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-OVERRIDE-RETURN", atLeast: true)])

        let diagnostics = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-OVERRIDE-RETURN"
        }
        #expect(diagnostics.count == 1, "Got: \(ctx.diagnostics.diagnostics)")
        #expect(
            diagnostics.first?.message == "Override of 'a' has incompatible return type. Expected subtype of 'Unit' but found 'String'.",
            "Got: \(diagnostics.first?.message ?? "<missing diagnostic>")"
        )
    }

    @Test
    func acceptsInferredCovariantAndUnitReturns() throws {
        let ctx = try semaContext(from: """
        open class A {
            open fun value(): Any = "base"
            open fun action() {}
        }
        class B : A() {
            override fun value() = "child"
            override fun action() = Unit
        }
        """)

        let diagnostics = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-OVERRIDE-RETURN"
        }
        #expect(diagnostics.isEmpty, "Got: \(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func rejectsExplicitReturnOverInferredParentReturn() throws {
        // The header check compares `String` against the parent's `anyType`
        // placeholder and passes silently; the deferred pass must re-check
        // once the inferred `Int` is published.
        let ctx = try semaContext(from: """
        open class A { open fun f() = 5 }
        class B : A() { override fun f(): String = "s" }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-OVERRIDE-RETURN", atLeast: true)])

        let diagnostics = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-OVERRIDE-RETURN"
        }
        #expect(diagnostics.count == 1, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func acceptsMatchingExplicitReturnOverInferredParentReturn() throws {
        let ctx = try semaContext(from: """
        open class A { open fun f() = "x" }
        class B : A() { override fun f(): String = "y" }
        """)

        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func rejectsInferredReturnInsideObjectLiteral() throws {
        let ctx = try semaContext(from: """
        open class B { open fun g() = 5 }
        val p = object : B() { override fun g() = "s" }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-OVERRIDE-RETURN", atLeast: true)])

        let diagnostics = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-OVERRIDE-RETURN"
        }
        #expect(diagnostics.count == 1, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func rejectsExplicitReturnOverInferredParentInsideObjectLiteral() throws {
        let ctx = try semaContext(from: """
        open class B { open fun g() = 5 }
        val q = object : B() { override fun g(): String = "s" }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-OVERRIDE-RETURN", atLeast: true)])

        let diagnostics = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-OVERRIDE-RETURN"
        }
        #expect(diagnostics.count == 1, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func rejectsInferredReturnInsideLocalClass() throws {
        let ctx = try semaContext(from: """
        open class B { open fun g() = 5 }
        fun f() { class L : B() { override fun g() = 1.5 } }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-OVERRIDE-RETURN", atLeast: true)])

        let diagnostics = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-OVERRIDE-RETURN"
        }
        #expect(diagnostics.count == 1, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func acceptsMatchingInferredReturnInsideObjectLiteral() throws {
        let ctx = try semaContext(from: """
        open class B { open fun g() = 5 }
        val p = object : B() { override fun g() = 7 }
        fun f() { class L : B() { override fun g() = 9 } }
        """)

        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }
}
#endif
