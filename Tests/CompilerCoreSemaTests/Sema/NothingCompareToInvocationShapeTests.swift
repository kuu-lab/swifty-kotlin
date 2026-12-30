@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NothingCompareToInvocationShapeTests {
    @Test(arguments: [false, true])
    func ambiguityRequiresAnApplicableBuiltinInvocationShape(bundled: Bool) throws {
        let files = bundled ? ["kotlin/internal/Annotations.kt", "kotlin/Comparable.kt"] : []
        let ctx = try semaContext(from: """
        fun a(x: Byte, y: Nothing): Int = x.compareTo(y)
        fun b(x: Short?, y: Nothing): Int? = x?.compareTo(other=y)
        fun c(x: Int, y: Nothing): Int = x.compareTo(y)
        fun d(x: Long?, y: Nothing): Int? = x?.compareTo(other=y)
        fun e(x: Float, y: Nothing): Int = x.compareTo(y)
        fun f(x: Double?, y: Nothing): Int? = x?.compareTo(other=y)

        fun wrongLabel(x: Short, y: Nothing): Int = x.compareTo(bad=y)
        fun wrongTypes(x: Int?, y: Nothing): Int? = x?.compareTo<String>(y)
        fun wrongSpread(x: Byte, y: Nothing): Int = x.compareTo(*y)
        fun wrongNamedSpread(x: Double?, y: Nothing): Int? = x?.compareTo(other=*y)

        fun lexicalGeneric(x: Byte, y: Nothing): String {
            fun <T> Byte.compareTo(other: Nothing): String = "generic"
            return x.compareTo<String>(y)
        }
        fun lexicalGenericSafe(x: Int?, y: Nothing): String? {
            fun <T> Int.compareTo(other: Nothing): String = "generic"
            return x?.compareTo<String>(y)
        }
        fun lexicalNamed(x: Short, y: Nothing): String {
            fun Short.compareTo(bad: Nothing): String = "named"
            return x.compareTo(bad=y)
        }
        fun lexicalNamedSafe(x: Double?, y: Nothing): String? {
            fun Double.compareTo(bad: Nothing): String = "named"
            return x?.compareTo(bad=y)
        }
        """, expecting: [.error(count: 10)], bundledStdlibFiles: files)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let compareTo = ctx.interner.intern("compareTo")
        let calls = ast.arena.exprs.indices.compactMap { index -> (ExprID, SourceRange)? in
            let id = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, range), let .safeMemberCall(_, name, _, _, range):
                guard name == compareTo, ctx.sourceManager.origin(of: range.start.file) == .user else { return nil }
                return (id, range)
            default: return nil
            }
        }.sorted { $0.1.start.offset < $1.1.start.offset }
        try #require(calls.count == 14)
        for (index, row) in calls.prefix(10).enumerated() {
            #expect(sema.bindings.callBinding(for: row.0) == nil)
            let diagnostics = ctx.errorDiagnostics.filter { diagnostic in
                guard let point = diagnostic.primaryRange?.start else { return false }
                return point.file == row.1.start.file
                    && point.offset >= row.1.start.offset && point.offset < row.1.end.offset
            }
            try #require(diagnostics.count == 1)
            if index < 6 {
                #expect(diagnostics[0].code == "KSWIFTK-SEMA-0003")
            } else {
                #expect(diagnostics[0].code != "KSWIFTK-SEMA-0003")
            }
        }
        for (index, row) in calls.dropFirst(10).enumerated() {
            let binding = try #require(sema.bindings.callBinding(for: row.0))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.flags.contains(.localFunction))
            #expect(binding.substitutedTypeArguments == (index < 2 ? [sema.types.stringType] : []))
            #expect(binding.parameterMapping == [0: 0])
            #expect(sema.bindings.exprType(for: row.0) == (
                index % 2 == 0 ? sema.types.stringType : sema.types.makeNullable(sema.types.stringType)
            ))
        }
    }

    @Test
    func ordinaryComparableNamedAndPositionalControlsRemainAvailable() throws {
        let ctx = try semaContext(from: """
        fun a(x: Byte, y: Int): Int = x.compareTo(other=y)
        fun b(x: UInt?, y: UInt): Int? = x?.compareTo(other=y)
        fun c(x: Int, y: Int): Int = x.compareTo(other=y)
        fun d(x: Byte, y: Int): Int = x.compareTo(y)
        fun e(x: UInt?, y: ULong): Int? = x?.compareTo(y)
        """, bundledStdlibFiles: ["kotlin/internal/Annotations.kt", "kotlin/Comparable.kt"])
        let sema = try #require(ctx.sema)
        let target = ["kotlin", "Comparable", "compareTo"].map(ctx.interner.intern)
        let bindings = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == target
        }
        #expect(bindings.count == 5)
        #expect(bindings.allSatisfy { $0.parameterMapping == [0: 0] })
    }
}
