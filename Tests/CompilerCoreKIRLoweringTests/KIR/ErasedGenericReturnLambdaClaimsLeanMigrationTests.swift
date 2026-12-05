#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct ErasedGenericReturnLambdaClaimsLeanMigrationTests {
    @Test
    func namedArgumentUsesMappedParameterAndExplicitTypeArgument() throws {
        let words: [UInt64] = [
            1,
            2, 2, 2, 2, 2,
            100, 1, 1, 900,
            101, 0, 0, 0,
            1, 902, 0,
            2, 903, 11,
            0, 1,
            1, 0,
            5, 11,
            50, 77,
        ]

        let result = try #require(LeanParser.erasedGenericReturnLambdaClaims(words: words))
        #expect(result == [100, 11, 77])
    }

    @Test
    func lambdaExpressionFunctionTypeSuppliesFallbackReturnType() throws {
        let words: [UInt64] = [
            1,
            1, 1, 1, 1, 0,
            200, 1, 1, 201,
            2, 902, 30,
            0, 0,
            30,
        ]

        let result = try #require(LeanParser.erasedGenericReturnLambdaClaims(words: words))
        #expect(result == [200, 30, 201])
    }

    @Test
    func declaredFunctionReturnTypeSuppliesFinalFallback() throws {
        let words: [UInt64] = [
            1,
            1, 1, 1, 1, 0,
            300, 1, 0, 0,
            2, 904, 31,
            0, 0,
            31,
        ]

        let result = try #require(LeanParser.erasedGenericReturnLambdaClaims(words: words))
        #expect(result == [300, 31, 904])
    }
}
#endif
