@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionJoinDeclarationResolutionTests {
    @Test
    func bareJoinRequiresAVisibleDeclaration() throws {
        let ctx = try semaContext(from: """
        fun list(xs: List<Int>) = xs.joinToString()
        fun named(xs: List<Int>) = xs.joinToString(prefix = "<", postfix = ">")
        fun transform(xs: List<Int>) = xs.joinToString { it.toString() }
        fun typed(xs: List<Int>, f: (Int) -> String) = xs.joinToString(transform = f)
        fun safe(xs: List<Int>?) = xs?.joinToString()
        fun iterable(xs: Iterable<Int>) = xs.joinToString()
        fun sequence(xs: Sequence<Int>) = xs.joinToString()
        fun array(xs: Array<Int>) = xs.joinToString()
        fun primitive(xs: IntArray) = xs.joinToString()
        fun chars(xs: List<Char>) = xs.joinToString()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.filter { $0.code == "KSWIFTK-SEMA-0024" }.count == 10)
    }

    @Test
    func declaredJoinUsesOrdinarySelectionWithoutBundledSource() throws {
        let ctx = try semaContext(from: """
        fun List<Int>.joinToString(label: String): String = label
        fun Array<Int>.joinToString(label: String): String = label
        fun named(xs: List<Int>): String = xs.joinToString(label = "list")
        fun safe(xs: Array<Int>?): String? = xs?.joinToString(label = "array")
        fun local(xs: List<Int>): String {
            fun List<Int>.joinToString(label: Int): String = "local"
            return xs.joinToString(label = 2)
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ids = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                return ctx.interner.resolve(callee) == "joinToString" ? id : nil
            default:
                return nil
            }
        }
        #expect(ids.count == 3)
        for id in ids {
            let chosen = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            #expect(sema.symbols.isSourceBackedSymbol(chosen))
            #expect(!sema.symbols.isSyntheticStubSymbol(chosen))
        }
    }

    @Test
    func stockSourceJoinResolvesAndLowersThroughDeclarations() throws {
        let ctx = makeContextFromSource("""
        fun list(xs:List<Int>) = xs.joinToString()
        fun listNamed(xs:List<Int>) = xs.joinToString(prefix="<",postfix=">")
        fun listLambda(xs:List<Int>) = xs.joinToString { (it+1).toString() }
        fun listTyped(xs:List<Int>, fn:(Int)->String) = xs.joinToString(transform=fn)
        fun listSafe(xs:List<Int>?) = xs?.joinToString(separator=":")
        fun genericIterable(xs:Iterable<String>) = xs.joinToString { it.uppercase() }
        fun sequence(xs:Sequence<Int>) = xs.joinToString(limit=2) { (it+1).toString() }
        fun objectArray(xs:Array<String>) = xs.joinToString { it.uppercase() }
        fun primitiveArray(xs:IntArray) = xs.joinToString { (it+1).toString() }
        fun chars(xs:List<Char>) = xs.joinToString()
        fun range() = (1..4).joinToString { it.toString() }
        fun local(xs:List<Int>): String {
            fun List<Int>.joinToString(label: Int): String = label.toString()
            return xs.joinToString(label=2)
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.filter { $0.severity == .error })")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var selected: [(range: SourceRange, callee: SymbolID)] = []
        var bundledCount = 0
        var userCount = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let callee: InternedString
            let range: SourceRange
            let safe: Bool
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, site)?:
                (callee, range, safe) = (name, site, false)
            case let .safeMemberCall(_, name, _, _, site)?:
                (callee, range, safe) = (name, site, true)
            default:
                continue
            }
            guard ctx.sourceManager.origin(of: range.start.file) == .user,
                  ctx.interner.resolve(callee) == "joinToString" else { continue }
            let chosen = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(chosen))
            let file = try #require(sema.symbols.sourceFileID(for: chosen) ?? symbol.declSite?.start.file)
            #expect(sema.symbols.isSourceBackedSymbol(chosen))
            #expect(!sema.symbols.isSyntheticStubSymbol(chosen))
            #expect(sema.bindings.exprType(for: id) == (safe ? sema.types.makeNullable(sema.types.stringType) : sema.types.stringType))
            if ctx.sourceManager.origin(of: file) == .user { userCount += 1 }
            else { bundledCount += 1 }
            selected.append((range, chosen))
        }
        #expect(bundledCount == 11)
        #expect(userCount == 1)

        let kir = try #require(ctx.kir)
        var loweredCount = 0
        for decl in kir.arena.declarations {
            guard case let .function(fn) = decl,
                  let range = fn.sourceRange, ctx.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            for instruction in fn.body {
                guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction else { continue }
                let spelling = ctx.interner.resolve(callee)
                guard spelling == "joinToString" || spelling == "joinToString$default" else { continue }
                loweredCount += 1
                let candidates = selected.filter { call in
                    range.start.file == call.range.start.file
                        && range.start.offset <= call.range.start.offset
                        && call.range.end.offset <= range.end.offset
                }
                #expect(candidates.count == 1)
                let chosen = try #require(candidates.first?.callee)
                let expected = spelling == "joinToString$default"
                    ? SyntheticSymbolScheme.defaultStubSymbol(for: chosen) : chosen
                #expect(symbol == expected)
            }
        }
        #expect(loweredCount == 12)
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.filter { $0.severity == .error })")
        #expect(KIRVerifier.verify(module: kir, symbols: sema.symbols, interner: ctx.interner).isEmpty)
    }
}
