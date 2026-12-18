@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [0, 2])
    func produceBuilderSurvivesInapplicableSameName(optimization: Int) throws {
        let source = try diffCaseSource("produce_inapplicable_scope_extension.kt", file: #filePath)
        try compileAndRunKotlin(
            source, expectedOutput: "1\n", moduleName: "ProduceInapplicableScopeExtension",
            allowDefaultStdlibLibrary: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)), expectedStderr: ""
        )
    }

    @Test
    func nearerUserProduceRemainsSelected() throws {
        let source = try diffCaseSource("produce_nearer_user_extension.kt", file: #filePath)
        try compileAndRunKotlin(
            source, expectedOutput: "13\n", moduleName: "ProduceNearerUserExtension",
            allowDefaultStdlibLibrary: false, expectedStderr: ""
        )
    }

    @Test(arguments: [0, 2])
    func produceBuilderSurvivesSameArityNonCallableArgument(optimization: Int) throws {
        let source = try diffCaseSource("produce_same_arity_wrong_type.kt", file: #filePath)
        try compileAndRunKotlin(
            source, expectedOutput: "7\n", moduleName: "ProduceSameArityWrongType",
            allowDefaultStdlibLibrary: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)), expectedStderr: ""
        )
    }
}
