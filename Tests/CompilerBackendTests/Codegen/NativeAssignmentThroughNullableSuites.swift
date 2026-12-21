#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct NativeNullableZeroTests {
    @Test
    func nativeNullableZeroAndElvisLeanBoundary() {
        let nominal = TypeKind.classType(ClassType(classSymbol: SymbolID(rawValue: 1), args: []))
        #expect(LeanNativeNullableZero.preservesZero(.primitive(.int, .nullable), isEnum: false, isCharset: false))
        #expect(LeanNativeNullableZero.preservesZero(.primitive(.int, .platformType), isEnum: false, isCharset: false))
        #expect(!LeanNativeNullableZero.preservesZero(.primitive(.int, .nonNull), isEnum: false, isCharset: false))
        #expect(LeanNativeNullableZero.preservesZero(nominal, isEnum: true, isCharset: false))
        #expect(LeanNativeNullableZero.preservesZero(nominal, isEnum: false, isCharset: true))
        #expect(!LeanNativeNullableZero.preservesZero(nominal, isEnum: false, isCharset: false))
        #expect(LeanNativeNullableZero.preservesZero(.nullableUnit, isEnum: false, isCharset: false))
        #expect(!LeanNativeNullableZero.preservesZero(nil, isEnum: false, isCharset: false))

        for lhs in [false, true] {
            for rhs in [false, true] {
                for result in [false, true] {
                    let plan = NativeElvisPlan.authoritative(
                        lhsAggregate: lhs, rhsAggregate: rhs, resultAggregate: result
                    )
                    #expect(plan.lhsConversion == (lhs == result ? .identity : (result ? .rawToAggregate : .aggregateToRaw)))
                    #expect(plan.rhsConversion == (rhs == result ? .identity : (result ? .rawToAggregate : .aggregateToRaw)))
                    #expect(plan.selectAggregate == result)
                }
            }
        }
    }

    @Test
    func nativeElvisPreservesScalarZeroButFallsBackForNull() throws {
        try assertKotlinOutput(
            """
            enum class Choice { FIRST, SECOND }
            fun number(x: Int?): Int = x ?: 42
            fun ordinal(x: Choice?): Int = (x ?: Choice.SECOND).ordinal
            fun encoding(x: Charset?): String = (x ?: Charsets.UTF_16).name()
            fun text(x: String?): String = x ?: "fallback"
            fun main() {
                println(number(0))
                println(number(null))
                println(ordinal(Choice.FIRST))
                println(ordinal(null))
                println(encoding(Charsets.UTF_8))
                println(encoding(null))
                println(text(null))
            }
            """,
            moduleName: "NativeNullableZero",
            expected: "0\n42\n0\n1\nUTF-8\nUTF-16\nfallback\n"
        )
    }
}
#endif
