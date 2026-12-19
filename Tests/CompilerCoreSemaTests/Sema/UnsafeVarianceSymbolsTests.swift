@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct UnsafeVarianceSymbolsTests {
    @Test
    func resolvesAnnotatedBasesInReferenceOrder() {
        let arena = ASTArena()
        let interner = StringInterner()
        let name = interner.intern("Node")

        func leaf() -> TypeRefID {
            arena.appendTypeRef(.named(path: [name], args: [], nullable: false))
        }

        func annotate(_ base: TypeRefID, _ names: String...) -> TypeRefID {
            arena.appendTypeRef(.annotated(base: base, annotations: names.map { AnnotationNode(name: $0) }))
        }

        let context = leaf()
        let receiver = leaf()
        let argument = leaf()
        let parameter = leaf()
        let unmarked = leaf()
        let innerResult = leaf()
        let innerAnnotation = annotate(innerResult, "UnsafeVariance", "kotlin.UnsafeVariance")
        let result = arena.appendTypeRef(.intersection(parts: [annotate(unmarked, "other.UnsafeVariance"), innerAnnotation]))
        let conjunction = arena.appendTypeRef(.qualifiedNamed(segments: [
            NamedTypeSegment(name: name, args: [.star, .out(annotate(context, "kotlin.UnsafeVariance"))]),
            NamedTypeSegment(name: name, args: [.in(annotate(receiver, "UnsafeVariance"))]),
        ], nullable: false))
        let named = arena.appendTypeRef(.named(
            path: [name], args: [.invariant(annotate(parameter, "UnsafeVariance"))], nullable: false
        ))
        let nested = arena.appendTypeRef(.functionType(
            contextReceivers: [conjunction],
            receiver: annotate(annotate(argument, "UnsafeVariance"), "Other"),
            params: [named, TypeRefID(rawValue: -1), named],
            returnType: annotate(result, "UnsafeVariance"),
            isSuspend: false,
            nullable: false
        ))

        var resolved: [TypeRefID] = []
        let symbols = LeanParser.unsafeVarianceSymbols(in: nested, arena: arena, types: TypeSystem(), localSymbols: []) {
            resolved.append($0)
            return nil
        }

        #expect(resolved == [context, receiver, argument, parameter, parameter, result, innerResult])
        #expect(symbols.isEmpty)
    }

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
}
