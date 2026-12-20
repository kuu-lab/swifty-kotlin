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
}
