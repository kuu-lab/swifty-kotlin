@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LoopOperatorLeanMigrationTests {
    @Test
    func candidateEligibilityMatchesPreviousRules() {
        for mask in 0 ..< 128 {
            let isMemberExtension = mask & 1 != 0
            let expectedMemberExtension = mask & 2 != 0
            let isOperator = mask & 4 != 0
            let hasZeroParameters = mask & 8 != 0
            let synthetic = mask & 16 != 0
            let sourceBacked = mask & 32 != 0
            let excludesUnbackedSynthetic = mask & 64 != 0
            let expected = isMemberExtension == expectedMemberExtension && isOperator && hasZeroParameters
                && (!synthetic || !excludesUnbackedSynthetic || sourceBacked)
            #expect(LeanParser.isEligibleLoopOperator(
                memberExtension: isMemberExtension,
                expectedMemberExtension: expectedMemberExtension,
                isOperator: isOperator,
                zeroParameters: hasZeroParameters,
                synthetic: synthetic,
                sourceBacked: sourceBacked,
                excludesUnbackedSynthetic: excludesUnbackedSynthetic
            ) == expected)
        }
    }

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
