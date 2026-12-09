#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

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
        ctx.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code)
    }

    @Test func topLevelClassExtendingInnerClassIsRejected() throws {
        try withSemaContext("""
        open class Outer { open inner class I }
        class C : Outer.I()
        """) { ctx in
            #expect(errorCodes(ctx) == ["KSWIFTK-SEMA-0439"],
                    "Expected the missing-receiver diagnostic, got: \(ctx.diagnostics.diagnostics)")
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
        }
    }

    @Test func innerClassInsideOuterMayExtendSiblingInner() throws {
        try withSemaContext("""
        open class Outer { open inner class I
            inner class C : I()
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected an inner class to capture the enclosing receiver, got: \(ctx.diagnostics.diagnostics)")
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

@Suite
struct InnerClassOuterReceiverCallTests {
    private func context(_ source: String) throws -> CompilationContext {
        let path = "/inner-class-typealias-constructor.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        return ctx
    }

    @Test func topLevelTypeAliasToInnerClassResolvesThroughOuterReceiver() throws {
        let ctx = try context("""
        class Outer { inner class Child(val value: String) }
        typealias ChildAlias = Outer.Child
        fun box(): String {
            val outer = Outer()
            return outer.ChildAlias("OK").value
        }
        """)

        #expect(!ctx.diagnostics.hasError,
                "Expected a typealias to an inner class to resolve through its outer receiver, got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func inheritedInnerClassConstructorResolvesThroughSubclassReceiver() throws {
        let ctx = try context("""
        abstract class Base {
            inner class Inner { fun o() = "O"; fun k() = "K" }
        }
        class Child : Base()
        fun value(): String = Child().Inner().o()
        """)

        #expect(!ctx.diagnostics.hasError,
                "Expected an inherited inner constructor to resolve through its subclass receiver, got: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(memberCallExprIDs(named: "Inner", in: ast, interner: ctx.interner).first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let innerClass = try #require(sema.symbols.parentSymbol(for: binding.chosenCallee))

        #expect(sema.symbols.symbol(binding.chosenCallee)?.kind == .constructor)
        #expect(sema.symbols.symbol(innerClass)?.fqName.map(ctx.interner.resolve) == ["Base", "Inner"])
    }

    @Test func genericInnerTypeAliasesMapOuterAndInnerArguments() throws {
        let ctx = try context("""
        class Foo<T> {
            inner class Inner(val p: String)
            inner class Inner2<T2>
        }
        typealias InnerAlias<K> = Foo<K>.Inner
        typealias InnerAlias2<K, K2> = Foo<K>.Inner2<K2>
        typealias InnerAlias3<K, K2> = Foo<K2>.Inner2<K>
        fun use(foo: Foo<String>): String {
            val inner = foo.InnerAlias("OK")
            foo.InnerAlias2<String, Int>()
            foo.InnerAlias3<Int, String>()
            val make = Foo<String>::InnerAlias
            return make(foo, "OK").p + inner.p
        }
        """)

        #expect(!ctx.diagnostics.hasError,
                "Expected generic inner typealias constructors and references to resolve, got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func typeAliasConstructorReferencesResolveFromOuterTypeAndScope() throws {
        let ctx = try context("""
        class C {
            inner class Inner
            inner class Inner2<K>
            fun create() {
                TA()
                TA2<String>()
                val callable = ::TA
                callable()
            }
        }
        typealias TA = C.Inner
        typealias TA2<K> = C.Inner2<K>
        fun use() {
            val c = C()
            c.TA()
            c.TA2<String>()
            val callable = C::TA
            callable(c)
        }
        """)

        #expect(!ctx.diagnostics.hasError,
                "Expected inner constructor aliases in scoped and unbound references to resolve, got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func unqualifiedCallResolvesToOuterClassMember() throws {
        try withSemaContext("""
        class Outer(val value: Int) {
            fun fetch(index: Int): Int = value + index
            inner class Inner {
                fun compute(): Int = fetch(1)
            }
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected unqualified outer member call to resolve, got: \(ctx.diagnostics.diagnostics.map(\.message))")
        }
    }

    @Test func nestedClassCanCallEnclosingObjectMembers() throws {
        try withSemaContext("""
        object Owner {
            fun answer(): Int = 1
            fun answerFromBody(): Int = answer()
            class Nested {
                fun answerFromOwner(): Int = answer()
                fun qualifiedAnswer(): Int = Owner.answer()
            }
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected nested class calls to resolve through the enclosing object, got: \(ctx.diagnostics.diagnostics.map(\.message))")
        }
    }

    @Test func nestedClassSuperConstructorArgumentCanUseEnclosingObjectThis() throws {
        try withSemaContext("""
        open class Base(val value: String)
        object Owner {
            class Nested : Base(this.answer())
            fun answer(): String = "OK"
        }
        """) { ctx in
            #expect(!ctx.diagnostics.hasError,
                    "Expected nested class super arguments to resolve the enclosing object's this, got: \(ctx.diagnostics.diagnostics.map(\.message))")
        }
    }

    @Test func regularNestedClassDoesNotCaptureEnclosingInstance() throws {
        try withSemaContext("""
        class RegularOwner {
            fun answer(): Int = 2
            class Nested {
                fun implicitAnswer(): Int = answer()
                fun qualifiedAnswer(owner: RegularOwner): Int = owner.answer()
            }
        }
        """, expecting: [.error(atLeast: true)]) { ctx in
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.count == 1, "Expected only the implicit instance-member call to fail, got: \(errors)")
            #expect(errors.first?.code == "KSWIFTK-SEMA-0002",
                    "Expected the non-inner nested class to keep rejecting an implicit outer instance call, got: \(errors)")
        }
    }

    private func withSemaContext(
        _ source: String,
        expecting: [ExpectedDiagnostic] = [],
        body: (CompilationContext) throws -> Void
    ) throws {
        let ctx = try semaContext(from: source, expecting: expecting, includeStdlib: false, allowDefaultStdlibLibrary: false)
        try body(ctx)
    }
}
#endif
