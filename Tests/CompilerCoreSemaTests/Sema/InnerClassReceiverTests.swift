@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

#if canImport(Testing)
// KUU-3236: an inner class used as a supertype requires an implicit receiver
// of its containing class. kotlinc rejects contexts where no such receiver is
// reachable ("constructor of the inner class ... can only be called with a
// receiver of the containing class"), and reports a distinct diagnostic when a
// non-inner boundary blocks an otherwise matching outer class ("outer class
// 'X' of non-inner class cannot be used as receiver").

@Suite
struct InnerClassSupertypeReceiverTests {
    private func withSemaContext(
        _ source: String,
        body: (CompilationContext) throws -> Void
    ) throws {
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            try runSema(ctx)
            try body(ctx)
        }
    }

    private func errorCodes(_ ctx: CompilationContext) -> [String] {
        ctx.errorDiagnostics.map(\.code)
    }

    @Test func topLevelClassExtendingInnerClassIsRejected() throws {
        try withSemaContext("""
        open class Outer { open inner class I }
        class C : Outer.I()
        """) { ctx in
            #expect(errorCodes(ctx) == ["KSWIFTK-SEMA-0439"],
                    "Expected the missing-receiver diagnostic, got: \(ctx.diagnostics.diagnostics)")
            let range = try #require(ctx.errorDiagnostics.first?.primaryRange)
            #expect(ctx.sourceManager.lineColumn(of: range.start).line == 2)
        }
    }

    @Test func nonInnerNestedClassCannotUseOuterAsReceiver() throws {
        try withSemaContext("""
        open class Outer { open inner class I
            class N : I()
        }
        """) { ctx in
            #expect(errorCodes(ctx) == ["KSWIFTK-SEMA-0440"],
                    "Expected the non-inner receiver diagnostic, got: \(ctx.diagnostics.diagnostics)")
            let range = try #require(ctx.errorDiagnostics.first?.primaryRange)
            #expect(ctx.sourceManager.lineColumn(of: range.start).line == 2)
        }
    }

    @Test func innerClassInsideOuterMayExtendSiblingInner() throws {
        try withSemaContext("""
        open class Outer { open inner class I
            inner class C : I()
        }
        sealed interface Boundary
        class Holder {
            class Child : Boundary
            interface NestedInterface : Boundary
            object NestedObject : Boundary
            companion object : Boundary
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected an inner class to capture the enclosing receiver, got: \(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let parent = try #require(ctx.symbol("Boundary"))
            for name in ["Child", "NestedInterface", "NestedObject", "Companion"] {
                let child = try #require(ctx.symbol("Holder.\(name)"))
                #expect(sema.symbols.directSupertypes(for: child).contains(parent))
            }
        }
    }

    @Test func innerClassInSubclassOfOuterIsAccepted() throws {
        try withSemaContext("""
        open class Outer { open inner class I }
        class Sub : Outer() {
            inner class C : I()
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected the subclass receiver to satisfy the inner constructor, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func nonInnerClassInSubclassCannotUseSubclassAsReceiver() throws {
        try withSemaContext("""
        open class Outer { open inner class I }
        class Sub : Outer() {
            class C : Outer.I()
        }
        """) { ctx in
            #expect(errorCodes(ctx) == ["KSWIFTK-SEMA-0440"],
                    "Expected the non-inner receiver diagnostic, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func innerClassInsideNonInnerMemberOfSubclassIsRejected() throws {
        try withSemaContext("""
        open class Outer { open inner class I }
        class Sub : Outer() {
            class M {
                inner class C : Outer.I()
            }
        }
        """) { ctx in
            #expect(errorCodes(ctx) == ["KSWIFTK-SEMA-0440"],
                    "Expected the non-inner boundary diagnostic, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func deeplyNestedInnerChainIsAccepted() throws {
        try withSemaContext("""
        open class Outer { open inner class I }
        class Sub : Outer() {
            inner class M {
                inner class C : I()
            }
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected the inner chain to reach the subclass receiver, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func unrelatedEnclosingClassIsRejected() throws {
        try withSemaContext("""
        open class Outer { open inner class I }
        class Unrelated {
            class C : Outer.I()
        }
        """) { ctx in
            #expect(errorCodes(ctx) == ["KSWIFTK-SEMA-0439"],
                    "Expected the missing-receiver diagnostic, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func companionObjectCannotUseOuterAsReceiver() throws {
        try withSemaContext("""
        open class Outer { open inner class I
            companion object : I()
        }
        """) { ctx in
            #expect(errorCodes(ctx) == ["KSWIFTK-SEMA-0439"],
                    "Expected the missing-receiver diagnostic, got: \(ctx.diagnostics.diagnostics)")
            let range = try #require(ctx.errorDiagnostics.first?.primaryRange)
            #expect(ctx.sourceManager.lineColumn(of: range.start).line == 2)
        }
    }

    @Test func localClassInTopLevelFunctionIsRejected() throws {
        try withSemaContext("""
        open class Outer { open inner class I }
        fun f() {
            class L : Outer.I()
        }
        """) { ctx in
            #expect(errorCodes(ctx) == ["KSWIFTK-SEMA-0439"],
                    "Expected the missing-receiver diagnostic, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func localClassInMemberFunctionIsAccepted() throws {
        try withSemaContext("""
        open class Outer { open inner class I
            fun f() {
                class L : I()
            }
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected the member-function receiver to satisfy the inner constructor, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func anonymousObjectInTopLevelFunctionIsRejected() throws {
        try withSemaContext("""
        open class Outer { open inner class I }
        fun f() {
            object : Outer.I() { }
        }
        """) { ctx in
            #expect(errorCodes(ctx) == ["KSWIFTK-SEMA-0439"],
                    "Expected the missing-receiver diagnostic, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func anonymousObjectInMemberFunctionIsAccepted() throws {
        try withSemaContext("""
        open class Outer { open inner class I
            fun f() {
                object : I() { }
            }
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected the member-function receiver to satisfy the inner constructor, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func anonymousObjectInInnerSuperConstructorArgumentIsAccepted() throws {
        try withSemaContext("""
        open class Base(val x: Any)
        open class Outer { open inner class I
            inner class Nested : Base(object : Outer.I() { })
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected the enclosing receiver to satisfy the inner constructor, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func anonymousObjectInNonInnerSuperConstructorArgumentIsRejected() throws {
        try withSemaContext("""
        open class Outer { open inner class I }
        open class Base(val x: Any)
        class Sub : Outer() {
            class M : Base(object : Outer.I() { })
        }
        """) { ctx in
            #expect(errorCodes(ctx) == ["KSWIFTK-SEMA-0440"],
                    "Expected the non-inner receiver diagnostic, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func localClassInExtensionFunctionIsAccepted() throws {
        // kotlinc requires the qualified name here: an extension receiver is
        // an implicit receiver, not a lexical classifier scope, so a bare `I`
        // is unresolved even though `Outer.I()` is accepted and the extension
        // receiver satisfies the inner class's enclosing-instance requirement.
        try withSemaContext("""
        open class Outer { open inner class I }
        fun Outer.extSub() {
            class L : Outer.I()
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected the extension receiver to satisfy the inner constructor, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func localClassInExtensionFunctionUnqualifiedInnerNameIsRejected() throws {
        // kotlinc: "unresolved reference 'I'" — member classifiers are not
        // reachable by bare name through an extension receiver.
        try withSemaContext("""
        open class Outer { open inner class I }
        fun Outer.extSub() {
            class L : I()
        }
        """) { ctx in
            #expect(errorCodes(ctx) == ["KSWIFTK-SEMA-0025"],
                    "Expected the unresolved-type diagnostic, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func localClassInUnrelatedExtensionFunctionIsRejected() throws {
        try withSemaContext("""
        open class Outer { open inner class I }
        class Other
        fun Other.extSub() {
            class L : Outer.I()
        }
        """) { ctx in
            #expect(errorCodes(ctx) == ["KSWIFTK-SEMA-0439"],
                    "Expected the missing-receiver diagnostic, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    // KUU-3859: the qualifier's type arguments must reach the inner
    // constructor call — `Outer<Int>.I` stores `Int` as enclosing args,
    // which the super-delegation target type needs to bind `V`. Dropping
    // them left `V` unsolved and reported SEMA-0002 even though the
    // extension receiver supplied a valid enclosing instance.
    @Test func localClassQualifiedInnerSupertypeInGenericExtensionIsAccepted() throws {
        try withSemaContext("""
        open class Outer<V> { open inner class I }
        fun Outer<Int>.extSub() {
            class L : Outer<Int>.I()
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected the extension receiver to satisfy the inner constructor, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func localClassQualifiedInnerSupertypeInTypeParamExtensionIsAccepted() throws {
        try withSemaContext("""
        open class Outer<V> { open inner class I }
        fun <V> Outer<V>.extSub() {
            class M : Outer<V>.I()
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected the extension receiver to satisfy the inner constructor, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func localClassQualifiedInnerSupertypeWithOwnTypeArgsIsAccepted() throws {
        try withSemaContext("""
        open class Outer<V> { open inner class JI<W>(val w: W) }
        fun Outer<Int>.extSub() {
            class L2 : Outer<Int>.JI<String>("s")
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected enclosing and own type arguments to bind, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func objectLiteralQualifiedInnerSupertypeInGenericExtensionIsAccepted() throws {
        try withSemaContext("""
        open class Outer<V> { open inner class I }
        fun Outer<Int>.extObj() {
            val o = object : Outer<Int>.I() {}
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected the extension receiver to satisfy the inner constructor, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func localClassQualifiedInnerSupertypeUnrelatedReceiverIsRejected() throws {
        try withSemaContext("""
        open class Outer<V> { open inner class I }
        class Other
        fun Other.extBad() {
            class Bad : Outer<Int>.I()
        }
        """) { ctx in
            #expect(errorCodes(ctx) == ["KSWIFTK-SEMA-0439"],
                    "Expected the missing-receiver diagnostic, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func memberClassQualifiedInnerSupertypeIsAccepted() throws {
        try withSemaContext("""
        open class Outer<V> { open inner class I }
        class SubOuter : Outer<Int>() {
            inner class L4 : Outer<Int>.I()
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected the enclosing receiver to satisfy the inner constructor, got: \(ctx.diagnostics.diagnostics)")
        }
    }
}

#endif

@Suite
struct InnerClassOuterProtectedPropertyTests {
    @Test
    func protectedOuterPropertyIsVisibleFromNestedClassesOnly() throws {
        let source = """
        interface Accessor {
            val x: Int
        }

        class Foo {
            protected val x: Int = 0

            inner class Inner : Accessor {
                override val x: Int = this@Foo.x
            }
        }

        class MinimalFoo {
            protected val x: Int = 0

            inner class Inner {
                val copied: Int = this@MinimalFoo.x
            }
        }

        class PublicFoo {
            val x: Int = 0

            inner class Inner {
                val copied: Int = this@PublicFoo.x
            }
        }

        class Unrelated {
            fun read(foo: MinimalFoo): Int = foo.x
        }
        """

        let context = try semaContext(from: [source], expecting: [.anySeverity("KSWIFTK-SEMA-0041", atLeast: true)], includeStdlib: false)

        let errors = context.errorDiagnostics
        #expect(errors.count == 1, "Unexpected diagnostics: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0041", "Unexpected diagnostics: \(errors)")
        #expect(errors.first?.message.contains("'x'") == true, "Unexpected diagnostics: \(errors)")
    }
}
