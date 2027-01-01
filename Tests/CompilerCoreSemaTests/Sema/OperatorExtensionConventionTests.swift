@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ComponentOperatorExtensionLeanTests {
    private let componentModel = """
    package model
    class P
    """
    private let componentExtensions = """
    package extensions
    import model.P
    operator fun P.component1(): Int = 1
    private operator fun P.component2(): String = "private"
    fun local(p: P): String { val (x, y) = p; return y }
    """

    @Test
    func importedExtensionsAndApplicableOuterLexicalTiersRemainAvailable() throws {
        _ = try semaContext(from: [componentModel, componentExtensions, """
        package consumer
        import model.P
        import extensions.component1
        fun direct(p: P): Int { val (x) = p; return x }
        fun lambda(): (P) -> Int = { (x) -> x }
        fun loop(xs: Array<P>): Int { for ((x) in xs) return x; return 0 }
        fun shadow(p: P): Int {
            operator fun String.component1(): Int = 2
            val (x) = p
            return x
        }
        fun near(p: P): String {
            operator fun P.component1(): String = "local"
            val (x) = p
            return x
        }
        """, """
        package localtier
        import model.P
        import extensions.component1
        operator fun P.component1(): String = "package"
        fun shadow(p: P): Int {
            operator fun String.component1(): Int = 2
            val (x) = p
            return x
        }
        """], includeStdlib: false)
    }

    @Test
    func unimportedAndRenamedExtensionsDoNotRecoverByGlobalComponentName() throws {
        let ctx = try semaContext(from: [componentModel, componentExtensions, """
        package consumer
        import model.P
        fun direct(p: P): Int { val (x) = p; return x }
        fun lambda(): (P) -> Int = { (x) -> x }
        fun loop(xs: Array<P>): Int { for ((x) in xs) return x; return 0 }
        """, """
        package aliaser
        import model.P
        import extensions.component1 as first
        fun direct(p: P): Int { val (x) = p; return x }
        fun explicit(p: P): Int = p.first()
        """], expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0086", severity: .error).count == 3)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0087", severity: .error).count == 1)
    }

    @Test
    func privateCrossFileExtensionDoesNotRecoverByGlobalName() throws {
        let ctx = try semaContext(from: [componentModel, componentExtensions, """
        package extensions
        import model.P
        fun denied(p: P): String { val (x, y) = p; return y }
        """], expecting: [.error(atLeast: true)], includeStdlib: false)
        // The exact invisible-extension diagnostic is a separate recovery
        // contract; the inaccessible real declaration must not be selected.
        #expect(ctx.diagnostics.hasError)
    }


    @Test
    func memberAndExtensionComponentsAreInferredInDeclarationAndLoop() throws {
        _ = try semaContext(from: """
        class Box(val text: String) {
            operator fun component1(): Int = 1
        }
        operator fun Box.component1(): Boolean = false
        operator fun Int.component2(): Boolean = false
        operator fun Box.component2(): String = text

        class BoxIterator(val box: Box) {
            operator fun hasNext(): Boolean = false
            operator fun next(): Box = box
        }
        class Boxes(val box: Box) {
            operator fun iterator(): BoxIterator = BoxIterator(box)
        }

        fun verify(number: Int, text: String) {}

        fun declaration(box: Box) {
            val (number, text) = box
            verify(number, text)
        }

        fun loop(boxes: Boxes) {
            for ((number, text) in boxes) {
                verify(number, text)
            }
        }
        """, includeStdlib: false)
    }
}

@Suite
struct IndexedOperatorExtensionLeanTests {

    @Test
    func indexedReadKeepsLocalAndApplicableDispatchReceiverPriority() throws {
        let ctx = try semaContext(from: """
        class Slots
        class OuterKey
        class InnerKey

        fun <T, R> inScope(receiver: T, body: T.() -> R): R = receiver.body()
        operator fun Slots.get(index: OuterKey): Boolean = true

        class Inner {
            operator fun Slots.get(index: InnerKey): Int = 1
        }

        class Outer {
            operator fun Slots.get(index: OuterKey): Long = 1L
            operator fun Slots.set(index: OuterKey, value: Int) {}

            fun read(slots: Slots, outer: OuterKey, inner: InnerKey, scope: Inner) {
                inScope(scope) {
                    val fromOuter = slots[outer]
                    val fromInner = slots[inner]
                    slots[outer] = 1
                    operator fun Slots.get(index: InnerKey): Char = 'a'
                    val fromLocal = slots[inner]
                }
            }
        }

        fun readScoped(slots: Slots, key: OuterKey) = slots[key]
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let readTypes = ast.arena.exprs.enumerated().compactMap { index, expression -> TypeID? in
            guard case .indexedAccess = expression else { return nil }
            return sema.bindings.exprType(for: ExprID(rawValue: Int32(index)))
        }
        #expect(readTypes == [
            sema.types.longType, sema.types.intType, sema.types.charType, sema.types.booleanType,
        ])
        let set = try #require(firstExprID(in: ast) { _, expression in
            if case .indexedAssign = expression { return true }
            return false
        })
        let setter = try #require(sema.bindings.callBinding(for: set)?.chosenCallee)
        let owner = try #require(sema.symbols.memberExtensionOwnerSymbol(for: setter))
        #expect(sema.symbols.symbol(owner)?.name == ctx.interner.intern("Outer"))
    }
}

@Suite
struct LocalOperatorExtensionLeanTests {
    private func indexedAccessTypes(in ctx: CompilationContext) throws -> [TypeID] {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        return ast.arena.exprs.enumerated().compactMap { index, expression in
            guard case .indexedAccess = expression else { return nil }
            return sema.bindings.exprType(for: ExprID(rawValue: Int32(index)))
        }
    }

    @Test
    func localExtensionOperatorIsAccepted() throws {
        let ctx = try semaContext(from: """
        class Slots
        class Key
        fun probe(slots: Slots, key: Key) {
            operator fun Slots.get(index: Key): Int = 1
            val value = slots[key]
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(try indexedAccessTypes(in: ctx) == [sema.types.intType])
    }

    @Test
    func inapplicableLocalCandidateFallsThroughToOuterExtension() throws {
        let ctx = try semaContext(from: """
        class Slots
        class InnerKey
        class OuterKey
        operator fun Slots.get(index: OuterKey): Boolean = true
        fun probe(slots: Slots, inner: InnerKey, outer: OuterKey) {
            operator fun Slots.get(index: InnerKey): Int = 1
            val fromLocal = slots[inner]
            val fromOuter = slots[outer]
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(try indexedAccessTypes(in: ctx) == [sema.types.intType, sema.types.booleanType])
    }

    @Test
    func receiverMismatchedLocalCandidateFallsThroughToOuterExtension() throws {
        let ctx = try semaContext(from: """
        class Slots
        class Other
        class Key
        operator fun Slots.get(index: Key): Boolean = true
        fun probe(slots: Slots, key: Key) {
            operator fun Other.get(index: Key): Int = 2
            val value = slots[key]
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(try indexedAccessTypes(in: ctx) == [sema.types.booleanType])
    }

    @Test
    func hiddenLocalCandidateFallsThroughToOuterExtension() throws {
        let ctx = try semaContext(from: """
        class Slots
        class Key
        operator fun Slots.get(index: Key): Boolean = true
        fun probe(slots: Slots, key: Key) {
            @Deprecated("hidden", level = DeprecationLevel.HIDDEN)
            operator fun Slots.get(index: Key): Int = 2
            val value = slots[key]
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(try indexedAccessTypes(in: ctx) == [sema.types.booleanType])
    }

}

@Suite
struct LoopOperatorResolutionTests {

    @Test
    func bindsDirectThenMemberExtensionThenScopedExtension() throws {
        let ctx = try semaContext(from: """
        class IntCursor {
            operator fun hasNext(): Boolean = false
            operator fun next(): Int = 1
        }
        class StringCursor {
            operator fun hasNext(): Boolean = false
            operator fun next(): String = "ok"
        }
        class BooleanCursor
        operator fun BooleanCursor.hasNext(): Boolean = false
        operator fun BooleanCursor.next(): Boolean = true

        class Direct {
            operator fun iterator(): IntCursor = IntCursor()
        }
        class Member
        class Scoped

        operator fun Direct.iterator(): BooleanCursor = BooleanCursor()
        operator fun Member.iterator(): BooleanCursor = BooleanCursor()
        operator fun Scoped.iterator(): BooleanCursor = BooleanCursor()

        class Scope {
            operator fun Direct.iterator(): StringCursor = StringCursor()
            operator fun Member.iterator(): StringCursor = StringCursor()

            fun test() {
                for (directValue in Direct()) {}
                for (memberValue in Member()) {}
                for (scopedValue in Scoped()) {}
            }
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)

        let direct = try binding(for: "directValue", in: ctx)
        let member = try binding(for: "memberValue", in: ctx)
        let scoped = try binding(for: "scopedValue", in: ctx)
        let directCall = try #require(direct.iteratorCall)
        let memberCall = try #require(member.iteratorCall)
        let scopedCall = try #require(scoped.iteratorCall)
        let directClass = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Direct")]))
        let scopeClass = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Scope")]))

        #expect(sema.symbols.parentSymbol(for: directCall.chosenCallee) == directClass)
        #expect(sema.symbols.memberExtensionOwnerSymbol(for: memberCall.chosenCallee) == scopeClass)
        #expect(sema.symbols.symbol(scopedCall.chosenCallee)?.fqName == [ctx.interner.intern("iterator")])
        #expect(direct.elementType == sema.types.intType)
        #expect(member.elementType == sema.types.stringType)
        #expect(scoped.elementType == sema.types.booleanType)
        #expect(sema.symbols.symbol(scoped.hasNextCall.chosenCallee)?.fqName == [ctx.interner.intern("hasNext")])
        #expect(sema.symbols.symbol(scoped.nextCall.chosenCallee)?.fqName == [ctx.interner.intern("next")])
    }

    @Test
    func usesIteratorItselfUnlessACustomIteratorCallWasResolved() throws {
        let ctx = try semaContext(from: """
        class Cursor {
            operator fun hasNext(): Boolean = false
            operator fun next(): String = "ok"
        }
        class Custom : Iterator<Int> {
            override fun hasNext(): Boolean = false
            override fun next(): Int = 1
            operator fun iterator(): Cursor = Cursor()
        }
        fun test(input: Iterator<Int>, custom: Custom) {
            for (identityValue in input) {}
            for (customValue in custom) {}
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let identity = try binding(for: "identityValue", in: ctx)
        let custom = try binding(for: "customValue", in: ctx)
        let customClass = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Custom")]))
        let customCall = try #require(custom.iteratorCall)
        #expect(identity.iteratorCall == nil)
        #expect(identity.elementType == sema.types.intType)
        #expect(sema.symbols.parentSymbol(for: customCall.chosenCallee) == customClass)
        #expect(custom.elementType == sema.types.stringType)
    }

    @Test
    func preservesIteratorConventionAndMemberAmbiguityDiagnostics() throws {
        _ = try semaContext(from: """
        interface Left
        interface Right
        class Both : Left, Right
        class Broken
        class Cursor {
            fun hasNext(): Boolean = false
        }
        class Scope {
            operator fun Left.iterator(): Cursor = Cursor()
            operator fun Right.iterator(): Cursor = Cursor()

            fun test() {
                for (item in Both()) {}
                for (item in Broken()) {}
            }
        }
        operator fun Both.iterator(): Cursor = Cursor()
        operator fun Broken.iterator(): Cursor = Cursor()
        """, expecting: [
            .error("KSWIFTK-SEMA-0003"),
            .error("KSWIFTK-SEMA-0432", containing: "'operator' modifier is required on 'hasNext'"),
            .error("KSWIFTK-SEMA-0172", containing: "'next()' cannot be called on 'iterator()'"),
        ], includeStdlib: false)
    }

    private func binding(for loopVariable: String, in ctx: CompilationContext) throws -> LoopIterationBinding {
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern(loopVariable)
        let index = try #require(ast.arena.exprs.firstIndex { expr in
            if case let .forExpr(variable, _, _, _, _) = expr { return variable == name }
            return false
        })
        return try #require(ctx.sema?.bindings.loopIterationBinding(for: ExprID(rawValue: Int32(index))))
    }
}

@Suite
struct UnaryNotOperatorResolutionTests {
    @Test
    func customNotUsesReceiverTypeAndPreservesItsReturnType() throws {
        let source = """
        class BooleanNotReceiver
        operator fun BooleanNotReceiver.not(): Boolean = true
        fun boxMin(): String = if (!BooleanNotReceiver()) "OK" else "FAIL"
        fun explicitNotControl(): Boolean = BooleanNotReceiver().not()

        class SameNotReceiver
        operator fun SameNotReceiver.not(): SameNotReceiver = this
        fun discardedRepeatedNot() { !!!!!SameNotReceiver() }

        class IntNotReceiver
        operator fun IntNotReceiver.not(): Int = 1
        fun intResult(): Int = !IntNotReceiver()

        fun builtinNot(value: Boolean): Boolean = !value
        """

        let ctx = try kirContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let expressions = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case .unaryExpr(.not, _, let range) = expression,
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath()
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }

        #expect(expressions.count == 8)
        #expect(expressions.filter { sema.bindings.callBindings[$0] != nil }.count == 7)

        let booleanSymbol = try #require(ctx.symbol("BooleanNotReceiver"))
        let sameSymbol = try #require(ctx.symbol("SameNotReceiver"))
        let booleanReceiverType = sema.types.make(.classType(ClassType(
            classSymbol: booleanSymbol,
            args: [],
            nullability: .nonNull
        )))
        let sameReceiverType = sema.types.make(.classType(ClassType(
            classSymbol: sameSymbol,
            args: [],
            nullability: .nonNull
        )))
        let resultTypes = expressions.compactMap { sema.bindings.exprType(for: $0) }
        #expect(resultTypes.filter { $0 == sema.types.booleanType }.count == 2)
        #expect(resultTypes.filter { $0 == sameReceiverType }.count == 5)
        #expect(resultTypes.filter { $0 == sema.types.intType }.count == 1)
        #expect(expressions.contains { id in
            sema.bindings.callBindings[id].map { binding in
                sema.symbols.functionSignature(for: binding.chosenCallee)?.receiverType == booleanReceiverType
            } ?? false
        })
    }

    @Test
    func nonBooleanWithoutNotOperatorIsRejected() throws {
        let source = """
        class UnsupportedReceiver
        fun rejected() = !UnsupportedReceiver()
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: false)
        #expect(diagnosticsForPath(ctx.inputPath(), in: ctx).contains {
            $0.code == "KSWIFTK-SEMA-0002" && $0.severity == .error
        })
    }
}
