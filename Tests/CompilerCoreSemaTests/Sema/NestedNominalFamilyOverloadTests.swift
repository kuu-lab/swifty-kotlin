@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NestedNominalFamilyOverloadTests {
    @Test
    func genericFactoryResultFamilyEliminatesIncompatibleExpectations() throws {
        let ctx = try semaContext(from: """
        fun <T> genericFactory(): Array<T> = null!!
        fun <T> MutableCollection<in T>.bulk(elements: Array<out T>): Boolean = true
        fun <T> MutableCollection<in T>.bulk(elements: Iterable<T>): Boolean = false
        fun <T> MutableCollection<in T>.bulk(elements: Sequence<T>): Boolean = false
        fun inferred(c: MutableCollection<Int>): Boolean = c.bulk(genericFactory())
        fun explicit(c: MutableCollection<Int>): Boolean = c.bulk(genericFactory<Int>())
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = memberCallExprIDs(named: "bulk", in: ast, interner: ctx.interner)
        #expect(calls.count == 2)
        let array = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", "Array"].map(ctx.interner.intern)))
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let parameter = try #require(signature.parameterTypes.first)
            let parameterClass = try #require(resolveClassType(parameter, sema: sema))
            #expect(parameterClass.classSymbol == array)
            #expect(binding.substitutedTypeArguments == [sema.types.intType])
            guard case let .memberCall(_, _, _, args, _) = ast.arena.expr(call),
                  let nested = args.first?.expr
            else {
                Issue.record("Expected nested generic factory argument")
                continue
            }
            let nestedBinding = try #require(sema.bindings.callBinding(for: nested))
            #expect(nestedBinding.substitutedTypeArguments == [sema.types.intType])
        }
    }

    @Test
    func nominalSubtypeAndAliasStayApplicable() throws {
        _ = try semaContext(from: """
        interface Parent<T>
        class Child<T> : Parent<T>
        class Other<T>
        class Receiver
        typealias ParentAlias<T> = Parent<T>
        fun <T> childFactory(): Child<T> = null!!
        fun Receiver.choose(value: ParentAlias<String>): String = "parent"
        fun Receiver.choose(value: Other<String>): String = "other"
        fun inferred(r: Receiver): String = r.choose(childFactory())
        fun explicit(r: Receiver): String = r.choose(childFactory<String>())
        """, includeStdlib: false)
    }

    @Test
    func sameNominalFamilyAndUncertainNestedDeclarationRemainAmbiguous() throws {
        _ = try semaContext(from: """
        class Receiver
        fun <T> genericFactory(): Array<T> = null!!
        fun Receiver.choose(value: Array<Int>): String = "int"
        fun Receiver.choose(value: Array<String>): String = "string"
        fun ambiguous(r: Receiver) = r.choose(genericFactory())
        """, expecting: [.error("KSWIFTK-SEMA-0003"), .error("KSWIFTK-SEMA-INFER")], includeStdlib: false)
        _ = try semaContext(from: """
        class A<T>
        class B<T>
        class Receiver
        fun <T> genericFactory(x: Int = 0): A<T> = null!!
        fun <T> genericFactory(x: String = ""): B<T> = null!!
        fun Receiver.choose(value: A<Int>): String = "a"
        fun Receiver.choose(value: B<Int>): String = "b"
        fun ambiguous(r: Receiver) = r.choose(genericFactory())
        """, expecting: [.error("KSWIFTK-SEMA-0003"), .error("KSWIFTK-SEMA-INFER")], includeStdlib: false)
    }
}

#if canImport(Testing)
import Foundation

@Suite
struct MemberDispatchSubstitutionReuseTests {
    @Test
    func inheritedGenericOverloadsKeepReceiverSpecificSelection() throws {
        let source = """
        interface Root<T> {
            fun choose(value: T): T
            fun <U : T> choose(value: U, marker: Int): U
            fun empty(): Int
        }
        interface Left<T> : Root<T>
        interface Right<T> : Root<T>
        open class Base<T> : Left<T>, Right<T> {
            override fun choose(value: T): T = value
            override fun <U : T> choose(value: U, marker: Int): U = value
            override fun empty(): Int = 1
        }
        class Text : Base<String>() {
            override fun choose(value: String): String = value
        }
        class Number : Base<Int>() {
            override fun choose(value: Int): Int = value
        }
        fun text(receiver: Text): String = receiver.choose("x", 1)
        fun number(receiver: Number): Int = receiver.choose(4, 1)
        fun leaf(receiver: Text): String = receiver.choose("y")
        fun empty(receiver: Number): Int = receiver.empty()
        """
        let path = "member-dispatch-substitution-reuse.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        let ctx = CompilationContext(
            options: CompilerOptions(
                moduleName: "MemberDispatchSubstitutionReuse", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            ),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(ctx)
        try SemaPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let helpers = TypeCheckHelpers()
        let base = try #require(sema.symbols.lookupNominal(fqName: [ctx.interner.intern("Base")]))
        let root = try #require(sema.symbols.lookupNominal(fqName: [ctx.interner.intern("Root")]))
        let choose = ctx.interner.intern("choose")
        var chosen: Set<SymbolID> = []
        for name in ["Text", "Number", "Text"] {
            let owner = try #require(sema.symbols.lookupNominal(fqName: [ctx.interner.intern(name)]))
            let receiver = sema.types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
            let candidates = helpers.collectMemberFunctionCandidates(
                named: choose, receiverType: receiver, sema: sema, interner: ctx.interner
            )
            #expect(candidates.count == 2)
            #expect(candidates.map { sema.symbols.parentSymbol(for: $0) } == [owner, base])
            chosen.formUnion(candidates)
            let rootCandidates = helpers.collectMemberFunctionCandidates(
                named: choose, receiverType: receiver, sema: sema,
                allowedOwnerSymbols: [root], interner: ctx.interner
            )
            #expect(rootCandidates.count == 2)
            #expect(rootCandidates.allSatisfy { sema.symbols.parentSymbol(for: $0) == root })
            let empty = helpers.collectMemberFunctionCandidates(
                named: ctx.interner.intern("empty"), receiverType: receiver, sema: sema, interner: ctx.interner
            )
            #expect(empty.count == 1)
            #expect(empty.first.flatMap { sema.symbols.parentSymbol(for: $0) } == base)
        }

        let calls = ast.arena.snapshot().expressions.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, name, _, _, _) = expression, name == choose else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(calls.count == 3)
        for call in calls {
            let selected = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(chosen.contains(selected))
        }
    }
}
#endif
