@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct UnsafeVarianceSymbolsTests {
    @Test
    func recordsUnsafeVarianceSymbolsInFunctionSignature() throws {
        let ctx = try semaContext(from: """
        @Target(AnnotationTarget.TYPE)
        annotation class Marked

        class PairOf<A, B>
        class Box<T>

        fun <A, B> record(
            nested: PairOf<@Marked A, Box<@kotlin.UnsafeVariance B>>,
            stars: Box<*>,
            whole: @UnsafeVariance PairOf<A, B>
        ) {}

        interface Cell<out T> {
            fun put(value: @UnsafeVariance T): T
        }
        fun useProjected(cell: Cell<*>): Any? = cell.put("accepted")
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let record = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("record")]))
        let signature = try #require(sema.symbols.functionSignature(for: record))
        let parameters = signature.typeParameterSymbols
        try #require(parameters.count == 2)
        #expect(signature.valueParameterUnsafeVarianceTypeParameterSymbols == [[parameters[1]], [], Set(parameters)])
    }

    @Test
    func sharedTypePathsPreserveRepeatedUnsafeAnnotationInspection() {
        let arena = ASTArena()
        let interner = StringInterner()
        let base = arena.appendTypeRef(.named(path: [interner.intern("T")], args: [], nullable: false))
        let unsafe = arena.appendTypeRef(.annotated(base: base, annotations: [AnnotationNode(name: "kotlin.UnsafeVariance")]))
        let unrelated = arena.appendTypeRef(.annotated(base: base, annotations: [AnnotationNode(name: "Marked")]))
        let root = arena.appendTypeRef(.intersection(parts: [unsafe, unrelated, unsafe]))

        let types = TypeSystem()
        let local = SymbolID(rawValue: 100)
        let captured = SymbolID(rawValue: 101)
        let nonlocal = SymbolID(rawValue: 102)
        let localType = types.make(.typeParam(TypeParamType(symbol: local)))
        let capturedType = types.make(.typeParam(TypeParamType(
            symbol: captured,
            capture: CapturedTypeBounds(identity: 1, lower: types.nothingType, upper: types.intType)
        )))
        let nonlocalType = types.make(.typeParam(TypeParamType(symbol: nonlocal)))
        let resolved = types.make(.classType(ClassType(
            classSymbol: SymbolID(rawValue: 103),
            args: [.invariant(localType), .invariant(capturedType), .invariant(localType), .invariant(nonlocalType), .star]
        )))

        var inspections: [TypeRefID] = []
        let result = LeanParser.unsafeVarianceSymbols(
            in: root, arena: arena, types: types, localSymbols: [local, captured]
        ) { ref in
            inspections.append(ref)
            return resolved
        }
        #expect(inspections == [base, base])
        #expect(result == [local])
    }
}
