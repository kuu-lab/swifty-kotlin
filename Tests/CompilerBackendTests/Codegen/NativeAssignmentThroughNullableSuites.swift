#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct NativeNullableZeroTests {
    @Test
    func rawRepresentationsKeepZeroDistinctFromNull() {
        func preserves(_ kind: TypeKind?, isEnum: Bool = false, isCharset: Bool = false) -> Bool {
            LeanNativeNullableZero.preservesZero(kind, isEnum: isEnum, isCharset: isCharset)
        }
        #expect(preserves(.primitive(.int, .nullable)))
        #expect(preserves(.primitive(.long, .platformType)))
        #expect(!preserves(.primitive(.int, .nonNull)))
        #expect(preserves(.unit))
        #expect(preserves(.nullableUnit))
        #expect(preserves(.platformUnit))
        let nominal = TypeKind.classType(ClassType(classSymbol: SymbolID(rawValue: 1), nullability: .nullable))
        #expect(preserves(nominal, isEnum: true))
        #expect(preserves(nominal, isCharset: true))
        #expect(!preserves(nominal))
        #expect(!preserves(.any(.nullable)))
        #expect(!preserves(nil))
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
