#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite struct SuperExpressionUseTests {
    @Test func rejectsBareSuperAsAnExpression() throws {
        let ctx = try semaContext(from: ["""
        class A { fun s() = super }
        fun main() {}
        """], expecting: [.error("KSWIFTK-SEMA-0057")])

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1, "Unexpected diagnostics: \(errors.map(\.message))")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0057")
        #expect(errors.first?.message == "'super' cannot be a callee.")
    }

    @Test func rejectsSuperAsACallCallee() throws {
        let ctx = try semaContext(from: ["""
        open class Base { open fun f() = 1 }
        class A : Base() { fun s() = super() }
        """], expecting: [.error("KSWIFTK-SEMA-0057")])

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1, "Unexpected diagnostics: \(errors.map(\.message))")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0057")
    }

    @Test func genericSuperIndexedAccessUsesInheritedTypeArguments() throws {
        _ = try semaContext(from: ["""
        open class Base<T> {
            open operator fun get(index: T): Int = 0
        }
        class A : Base<String>() {
            fun indexed() = super["x"]
        }
        """])
    }

    @Test func acceptsSuperAsAReceiver() throws {
        let ctx = try semaContext(from: ["""
        open class Base {
            open fun f() = 1
            operator fun plus(other: Int) = other
            operator fun unaryPlus() = 1
            operator fun get(index: Int) = index
            operator fun contains(value: Int) = true
        }
        class A : Base() {
            fun call() = super.f()
            fun plus() = super + 1
            fun unaryPlus() = +super
            fun indexed() = super[0]
            fun containsSuper() = 1 in super
        }
        """])

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors.map(\.message))")
    }
}
#endif
