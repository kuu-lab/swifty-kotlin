#if canImport(Testing)
import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FunctionParameterBoundariesLeanParityTests {

    @Test(arguments: [
        ("() -> Unit", 0, false, nil, 0),
        ("(Int,) -> Unit", 1, false, nil, 0),
        ("(Map<A, B>, Pair<C, D>) -> Unit", 2, false, nil, 0),
        ("(callback: (A, B) -> C, result: Map<K, V>) -> Unit", 2, false, 0, 2),
        ("Array<Int>.(left: Pair<A, B>, callback: (C, D) -> E,) -> Unit", 2, true, 1, 2),
    ])
    func preservesFunctionTypeAST(
        source: String,
        parameterCount: Int,
        expectsReceiver: Bool,
        nestedFunctionParameterIndex: Int?,
        nestedParameterCount: Int
    ) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parsed = try #require(TypeRefParserCore.parseTypeRefPrefix(
            lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            options: .declaration,
            diagnostics: lexed.diagnostics
        ))
        #expect(parsed.consumed == lexed.tokens.count - 1)
        #expect(lexed.diagnostics.diagnostics.isEmpty)

        guard case let .functionType(_, receiver, parameters, _, _, _) = arena.typeRef(parsed.ref) else {
            Issue.record("Expected a function type for \(source)")
            return
        }
        #expect(parameters.count == parameterCount)
        #expect((receiver != nil) == expectsReceiver)
        if let nestedFunctionParameterIndex {
            try #require(parameters.indices.contains(nestedFunctionParameterIndex))
            let nestedParameter = parameters[nestedFunctionParameterIndex]
            guard case let .functionType(_, _, nestedParameters, _, _, _) = arena.typeRef(nestedParameter) else {
                Issue.record("Expected a nested function parameter for \(source)")
                return
            }
            #expect(nestedParameters.count == nestedParameterCount)
        }
    }

    @Test(arguments: [
        "(, Int) -> Unit",
        "(Int,, String) -> Unit",
        "(label:) -> Unit",
        "(label: Int,, String) -> Unit",
    ])
    func preservesRejectionAndDiagnosticsForEmptyParameterSegments(_ source: String) {
        let lexed = lex(source)
        let result = TypeRefParserCore.parseTypeRefPrefix(
            lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            options: .declaration,
            diagnostics: lexed.diagnostics
        )

        #expect(result.map(\.consumed) == nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

}
#endif
