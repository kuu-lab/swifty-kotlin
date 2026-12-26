#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing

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
