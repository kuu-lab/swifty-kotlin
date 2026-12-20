#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ImportedObjectDispatchReceiverTests {
    @Test
    func ordinaryCallsBindTheImportedObjectForInheritedMembersAndAliasedAccessors() throws {
        let ctx = try semaContext(from: """
        import Receiver.read
        import Receiver.decorate as decorateValue
        import Receiver.score as importedScore

        interface Base {
            fun read(): Int = 17
            fun Int.decorate(): Int = this + read()
            val Int.score: Int get() = this + read()
        }
        object Receiver : Base

        fun readImported(): Int = read()
        fun decorateImported(): Int = 2.decorateValue()
        fun readImportedScore(): Int = 3.importedScore
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let receiver = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Receiver")]))
        let names = Set(["read", "decorateValue", "importedScore"].map(ctx.interner.intern))
        let importedCalls = sema.bindings.callBindings.compactMap { expression, binding -> InternedString? in
            let name: InternedString
            switch ast.arena.expr(expression) {
            case let .call(callee, _, _, _):
                guard case let .nameRef(calleeName, _) = ast.arena.expr(callee) else { return nil }
                name = calleeName
            case let .memberCall(_, member, _, _, _):
                name = member
            default:
                return nil
            }
            guard names.contains(name), binding.dispatchReceiverSymbol == receiver else { return nil }
            return name
        }
        #expect(Set(importedCalls) == names)
    }

    @Test
    func ordinaryJavaStaticCallsBindTheImportedCompanion() throws {
        let sources = [
            "import java.lang.StrictMath.multiplyHigh\nfun named(): Long = multiplyHigh(7L, 11L)",
            "import java.lang.StrictMath.multiplyHigh as highProduct\nfun aliased(): Long = highProduct(7L, 11L)",
            "import java.lang.StrictMath.*\nfun wildcard(): Long = multiplyHigh(7L, 11L)",
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, emit: .jvmJar, includeStdlib: false)
            try LoadSourcesPhase().run(ctx)
            try JVMPreparationPhase().run(ctx)
            try runSema(ctx)
            assertExpectedDiagnostics([], in: ctx)
            let sema = try #require(ctx.sema)
            let owner = try #require(sema.symbols.lookupNominal(
                fqName: ["java", "lang", "StrictMath"].map(ctx.interner.intern)
            ))
            let companion = try #require(sema.symbols.companionObjectSymbolIfKnown(for: owner))
            let method = ctx.interner.intern("multiplyHigh")
            let calls = sema.bindings.callBindings.values.filter {
                sema.symbols.symbol($0.chosenCallee)?.name == method
            }
            #expect(calls.count == sources.count)
            for call in calls {
                #expect(sema.symbols.isJVMJavaMethod(call.chosenCallee))
                #expect(call.dispatchReceiverSymbol == companion)
            }
        }
    }

}
#endif
