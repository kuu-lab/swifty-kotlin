@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct OnlyInputTypesLeanTests {

    private static let annotation = """
    package kotlin.internal
    annotation class OnlyInputTypes
    """

    @Test
    func rejectsCommonSupertypeInferredFromDifferentInputs() throws {
        let ctx = try semaContext(from: [Self.annotation, """
        import kotlin.internal.OnlyInputTypes

        open class Parent
        class Left : Parent()
        class Right : Parent()

        fun <T> unrestricted(a: T, b: T) {}
        fun <@OnlyInputTypes T> restricted(a: T, b: T) {}

        fun test(left: Left, right: Right) {
            unrestricted(left, right)
            restricted(left, right)
        }
        """], expecting: [.error("KSWIFTK-SEMA-0002", containing: "No viable overload")], includeStdlib: false)
        let range = try #require(ctx.errorDiagnostics.first?.primaryRange)
        #expect(ctx.sourceManager.lineColumn(of: range.start).line == 12)
    }

    @Test
    func acceptsAnExplicitlyTypedNullableAnyInput() throws {
        _ = try semaContext(from: [Self.annotation, """
        import kotlin.internal.OnlyInputTypes

        fun <@OnlyInputTypes T> restricted(a: T, b: T) {}

        fun test(known: String, erased: Any?) {
            restricted(known, erased)
            restricted(erased, known)
        }
        """], includeStdlib: false)
    }
}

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
