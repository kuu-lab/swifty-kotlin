@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

// KUU-3250: supertypes that fail to resolve must not be dropped silently.
// kotlinc reports `unresolved reference` for names that match nothing, so
// KSwiftK emits KSWIFTK-SEMA-0025 on the declaring nominal. Resolution also
// covers classifiers inherited through an enclosing class's supertypes
// (member types are visible by simple name inside the class body) and
// type-use annotations wrapping the supertype.

@Suite
struct UnresolvedSupertypeDiagnosticTests {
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

    @Test func unresolvableSuperclassIsReported() throws {
        try withSemaContext("""
        class C : NonExistent()
        """) { ctx in
            #expect(errorCodes(ctx).contains("KSWIFTK-SEMA-0025"),
                    "Expected KSWIFTK-SEMA-0025, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func unresolvableQualifiedSupertypeReportsRoot() throws {
        try withSemaContext("""
        class C : NotExist.Nested()
        """) { ctx in
            #expect(errorCodes(ctx).contains("KSWIFTK-SEMA-0025"),
                    "Expected KSWIFTK-SEMA-0025, got: \(ctx.diagnostics.diagnostics)")
            #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0025" && $0.message.contains("'NotExist'") })
        }
    }

    @Test func unresolvableQualifiedSupertypeReportsMissingTail() throws {
        try withSemaContext("""
        open class Outer { open inner class I }
        class C : Outer.Missing()
        """) { ctx in
            #expect(errorCodes(ctx).contains("KSWIFTK-SEMA-0025"),
                    "Expected KSWIFTK-SEMA-0025, got: \(ctx.diagnostics.diagnostics)")
            #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0025" && $0.message.contains("'Missing'") })
        }
    }

    @Test func unresolvableInterfaceSupertypeIsReported() throws {
        try withSemaContext("""
        interface J : NotExist
        """) { ctx in
            #expect(errorCodes(ctx).contains("KSWIFTK-SEMA-0025"),
                    "Expected KSWIFTK-SEMA-0025, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func unresolvableObjectSupertypeIsReported() throws {
        try withSemaContext("""
        object O : NotExist()
        """) { ctx in
            #expect(errorCodes(ctx).contains("KSWIFTK-SEMA-0025"),
                    "Expected KSWIFTK-SEMA-0025, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func unresolvableEnumSupertypeIsReported() throws {
        try withSemaContext("""
        enum class E : NotExist { A }
        """) { ctx in
            #expect(errorCodes(ctx).contains("KSWIFTK-SEMA-0025"),
                    "Expected KSWIFTK-SEMA-0025, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func annotatedUnresolvableSupertypeIsReported() throws {
        try withSemaContext("""
        @Target(AnnotationTarget.TYPE)
        annotation class Anno
        class C : @Anno NotExist()
        """) { ctx in
            #expect(errorCodes(ctx).contains("KSWIFTK-SEMA-0025"),
                    "Expected KSWIFTK-SEMA-0025, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func unresolvableSupertypeTypeArgumentIsReported() throws {
        try withSemaContext("""
        class Box<T>
        class C : Box<NotExist>()
        """) { ctx in
            #expect(errorCodes(ctx).contains("KSWIFTK-SEMA-0025"),
                    "Expected KSWIFTK-SEMA-0025, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func unresolvableDelegationSupertypeIsReported() throws {
        try withSemaContext("""
        interface A
        class Z(a: A) : A by a, NotExist
        """) { ctx in
            #expect(errorCodes(ctx).contains("KSWIFTK-SEMA-0025"),
                    "Expected KSWIFTK-SEMA-0025, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func localClassWithUnresolvableSupertypeIsReported() throws {
        try withSemaContext("""
        fun f() {
            class C : NonExistent()
        }
        """) { ctx in
            #expect(errorCodes(ctx).contains("KSWIFTK-SEMA-0025"),
                    "Expected KSWIFTK-SEMA-0025, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func typeParameterSupertypeDoesNotReportUnresolvedName() throws {
        // `T` resolves to the type parameter; kotlinc rejects it under a
        // different diagnostic ("supertype is not a class or interface"), so
        // no unresolved-name report may fire for the resolved name.
        try withSemaContext("""
        class C<T> : T()
        """) { ctx in
            #expect(!errorCodes(ctx).contains("KSWIFTK-SEMA-0025"),
                    "Unexpected KSWIFTK-SEMA-0025, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func typeParameterQualifiedSupertypeReportsMissingTail() throws {
        try withSemaContext("""
        class C<T> : T.Nested()
        """) { ctx in
            #expect(errorCodes(ctx).contains("KSWIFTK-SEMA-0025"),
                    "Expected KSWIFTK-SEMA-0025, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func annotatedResolvableSupertypeBindsInheritedMembers() throws {
        // `@Anno Base()` previously dropped the edge entirely; member access
        // on the subtype proves the edge is bound.
        try withSemaContext("""
        @Target(AnnotationTarget.TYPE)
        annotation class Anno
        open class Base { fun f() = 42 }
        class C : @Anno Base()
        fun use(c: C) = c.f()
        """) { ctx in
            #expect(errorCodes(ctx).isEmpty,
                    "Expected no errors, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func inheritedMemberClassifierResolvesAsSupertype() throws {
        // `I` inside `Sub.M` names `Outer.I` through `Sub`'s inherited member
        // scope; the bound edge makes `C` assignable to `I`. `M` is inner so
        // `C`'s receiver chain reaches `Sub`'s `Outer` instance — kotlinc
        // accepts this shape and rejects a non-inner `M` ("outer class 'Sub'
        // of non-inner class cannot be used as receiver", KUU-3236).
        try withSemaContext("""
        open class Outer { open inner class I }
        class Sub : Outer() {
            inner class M {
                inner class C : I()
                fun asI(c: C): I = c
            }
        }
        """) { ctx in
            #expect(errorCodes(ctx).isEmpty,
                    "Expected no errors, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func inheritedMemberClassifierResolvesInTypePositions() throws {
        try withSemaContext("""
        open class Outer {
            interface I
            open class Group { open class Nested }
        }
        class Sub : Outer() {
            class M {
                fun f(i: I): I = i
                class Child : Group.Nested()
                fun asNested(c: Child): Group.Nested = c
            }
        }
        """) { ctx in
            #expect(errorCodes(ctx).isEmpty,
                    "Expected no errors, got: \(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let child = try #require(ctx.symbol("Sub.M.Child"))
            let parent = try #require(ctx.symbol("Outer.Group.Nested"))
            #expect(sema.symbols.directSupertypes(for: child).contains(parent))
        }
    }

    @Test func typealiasSupertypeStillBinds() throws {
        try withSemaContext("""
        open class Base { fun f() = 1 }
        typealias TB = Base
        class C : TB()
        fun use(c: C) = c.f()
        """) { ctx in
            #expect(errorCodes(ctx).isEmpty,
                    "Expected no errors, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func duplicateSupertypeIsRejected() throws {
        // KUU-3120: kotlinc reports "a supertype appears twice" when the same
        // resolved classifier is listed more than once.
        try withSemaContext("""
        interface I
        class C : I, I
        """) { ctx in
            #expect(errorCodes(ctx).contains("KSWIFTK-SEMA-0440"),
                    "Expected KSWIFTK-SEMA-0440, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func duplicateInterfaceSupertypeIsRejected() throws {
        try withSemaContext("""
        interface I
        interface J : I, I
        """) { ctx in
            #expect(errorCodes(ctx).contains("KSWIFTK-SEMA-0440"),
                    "Expected KSWIFTK-SEMA-0440, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func duplicateSupertypeThroughTypealiasIsRejected() throws {
        try withSemaContext("""
        interface I
        typealias TI = I
        class C : I, TI
        """) { ctx in
            #expect(errorCodes(ctx).contains("KSWIFTK-SEMA-0440"),
                    "Expected KSWIFTK-SEMA-0440, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func distinctSupertypesStayLegal() throws {
        try withSemaContext("""
        interface A
        interface B
        open class Base
        class C : Base(), A, B
        """) { ctx in
            #expect(!errorCodes(ctx).contains("KSWIFTK-SEMA-0440"),
                    "Unexpected KSWIFTK-SEMA-0440, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func qualifiedNestedSupertypeStillResolves() throws {
        try withSemaContext("""
        package model
        import model.Outer as Alias
        import model.*
        open class Outer { open class Nested }
        class C : Outer.Nested()
        class D : Alias.Nested()
        class E : model.Outer.Nested()
        """) { ctx in
            #expect(!errorCodes(ctx).contains("KSWIFTK-SEMA-0025"),
                    "Unexpected KSWIFTK-SEMA-0025, got: \(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let parent = try #require(ctx.symbol("model.Outer.Nested"))
            for name in ["C", "D", "E"] {
                let child = try #require(ctx.symbol("model.\(name)"))
                #expect(sema.symbols.directSupertypes(for: child).contains(parent))
            }
        }
    }

    @Test func companionObjectSupertypeResolvesInheritedNestedClassifier() throws {
        // KUU-3128: `Nested` in a companion object's superclass header is a
        // member classifier inherited from the enclosing class's superclass
        // (`Base.Nested` through `Impl`). The bound edge makes both the bare
        // class name and `Impl.Companion` acceptable as `Base.Nested`.
        try withSemaContext("""
        open class Base { open class Nested }
        class Impl : Base() { companion object : Nested() }
        fun takeNested(value: Base.Nested) {}
        fun box() { takeNested(Impl); takeNested(Impl.Companion) }
        """) { ctx in
            #expect(errorCodes(ctx).isEmpty,
                    "Expected no errors, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func companionObjectSupertypeInheritedNestedClassifierAssignment() throws {
        try withSemaContext("""
        open class Base { open class Nested }
        class Impl : Base() { companion object : Nested() }
        fun box() {
            val a: Base.Nested = Impl
            val b: Base.Nested = Impl.Companion
        }
        """) { ctx in
            #expect(errorCodes(ctx).isEmpty,
                    "Expected no errors, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func companionObjectSupertypePrefersNearestInheritedNestedClassifier() throws {
        // KUU-3128 / KT-54645: `Derived` redeclares `Nested`, so the name in
        // `Impl`'s companion header resolves to `Derived.Nested` (the nearest
        // superclass member), not `Base.Nested`.
        try withSemaContext("""
        abstract class Base { open class Nested }
        sealed class Derived : Base() { open class Nested }
        class Impl : Derived() { companion object : Nested() }
        fun takeDerivedNested(x: Derived.Nested) {}
        fun box() { takeDerivedNested(Impl); takeDerivedNested(Impl.Companion) }
        """) { ctx in
            #expect(errorCodes(ctx).isEmpty,
                    "Expected no errors, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func companionObjectShadowedNestedSupertypeIsNotOuterNestedSubtype() throws {
        // `Derived.Nested` shadows `Base.Nested` inside `Impl`; the companion
        // is a `Derived.Nested`, which kotlinc does not accept as a
        // `Base.Nested` argument.
        try withSemaContext("""
        abstract class Base { open class Nested }
        sealed class Derived : Base() { open class Nested }
        class Impl : Derived() { companion object : Nested() }
        fun takeBaseNested(x: Base.Nested) {}
        fun box() { takeBaseNested(Impl.Companion) }
        """) { ctx in
            #expect(!errorCodes(ctx).isEmpty,
                    "Expected a subtype error, got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func unrelatedCompanionObjectIsNotInheritedNestedSubtype() throws {
        // Negative control: a companion whose superclass is unrelated to the
        // expected nested classifier is still rejected.
        try withSemaContext("""
        open class Base { open class Nested }
        class Impl : Base() { companion object : Nested() }
        class Unrelated { companion object }
        fun takeNested(value: Base.Nested) {}
        fun box() { takeNested(Unrelated) }
        """) { ctx in
            #expect(!errorCodes(ctx).isEmpty,
                    "Expected a subtype error, got: \(ctx.diagnostics.diagnostics)")
        }
    }
}

@Suite
struct UnresolvedAnnotationTests {
    @Test
    func unresolvedDeclarationAnnotationIsReported() throws {
        let ctx = try semaContext(from: """
            @NonExistent
            fun f() = 1

            fun main() { println(f()) }
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0022", atLeast: true)], includeStdlib: true, allowDefaultStdlibLibrary: true)

        let unresolvedAnnotations = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0022" && $0.message == "Unresolved reference 'NonExistent'."
        }
        #expect(unresolvedAnnotations.count == 1, "Expected one unresolved annotation diagnostic, got: \(unresolvedAnnotations)")
    }
}

@Suite
struct EponymousExtensionResolutionTests {
    @Test
    func implicitMemberRemainsVisibleBesideSameNamedExtension() throws {
        let source = """
        class Chan {
            fun cancel(cause: Throwable?) {}
        }
        fun Chan.cancel() {}
        fun Chan.read2() {
            cancel(null)
            try { cancel(null) } catch (cause: Throwable) { cancel(cause) }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected implicit member calls: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let member = try #require(ctx.symbol("Chan.cancel"))
        let calls = sema.bindings.callBindings.filter { $0.value.chosenCallee == member }
        #expect(calls.count == 3)
        #expect(calls.keys.allSatisfy { sema.bindings.implicitReceiverMemberNames[$0] == ctx.interner.intern("cancel") })
    }

    @Test
    func coroutineHandleSpellingDoesNotSupplyUndeclaredMembers() throws {
        let ctx = try semaContext(
            from: """
            class Job
            class Deferred

            suspend fun rejectMissingMembers(job: Job, deferred: Deferred?) {
                job.cancel()
                deferred?.cancel()
                job.join()
                deferred?.await()
                job.isActive
                job.isCompleted
                deferred?.isCancelled
                job.isClosedForSend
                deferred?.isClosedForReceive
            }
            """,
            expecting: [.error(count: 9)],
            includeStdlib: false
        )
        #expect(ctx.errorDiagnostics.map(\.code) == Array(repeating: "KSWIFTK-SEMA-0024", count: 9))
    }

    @Test
    func sameNamedExtensionDelegatesToDifferentReceiver() throws {
        let source = """
        import kotlin.coroutines.cancellation.CancellationException
        class Job
        fun Job.getCancellationException(): CancellationException = CancellationException("job")
        interface ChannelJob { val job: Job }
        fun ChannelJob.getCancellationException(): CancellationException = job.getCancellationException()
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected extension delegation: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "getCancellationException", in: ast, interner: ctx.interner).filter {
            guard case let .memberCall(_, _, _, _, range) = ast.arena.expr($0) else { return false }
            return ctx.sourceManager.origin(of: range.start.file) == .user
        }
        #expect(calls.count == 1)
        let call = try #require(calls.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let receiver = try #require(sema.symbols.functionSignature(for: binding.chosenCallee)?.receiverType)
        let job = try #require(ctx.symbol("Job"))
        guard case let .classType(receiverClass) = sema.types.kind(of: receiver) else {
            Issue.record("Expected a nominal Job extension receiver")
            return
        }
        #expect(receiverClass.classSymbol == job)
    }

    @Test
    func sameNamedExtensionDelegatesToInheritedMember() throws {
        let source = """
        open class BaseChan {
            fun cancel(cause: Throwable?): Int = 1
        }
        class Chan : BaseChan()
        fun Chan.cancel(): Int = cancel(null)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected inherited member delegation: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let member = try #require(ctx.symbol("BaseChan.cancel"))
        let call = try #require(sema.bindings.callBindings.first { $0.value.chosenCallee == member }?.key)
        #expect(sema.bindings.implicitReceiverMemberNames[call] == ctx.interner.intern("cancel"))
    }

    @Test(arguments: [true, false])
    func delegationRespectsExtensionImports(importExtension: Bool) throws {
        let declarations = """
        package library
        class Job
        fun Job.getCancellationException(): Int = 7
        """
        let usage = """
        package consumer
        import library.Job
        \(importExtension ? "import library.getCancellationException" : "")
        interface ChannelJob { val job: Job }
        fun ChannelJob.getCancellationException(): Int = job.getCancellationException()
        """
        let ctx = try semaContext(from: [declarations, usage], expecting: importExtension ? [] : [.error(count: 1)], includeStdlib: true)
        if importExtension {
            #expect(!ctx.diagnostics.hasError, "Expected imported delegation: \(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let delegate = try #require(ctx.symbol("library.getCancellationException"))
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == delegate })
        } else {
            let errors = ctx.errorDiagnostics
            #expect(errors.count == 1, "An unimported extension must remain unavailable: \(errors)")
        }
    }
}
