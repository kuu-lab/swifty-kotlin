@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("Parent<(Int) -> String>", false, 0),
        ("(Int) -> String", false, 0),
        ("Parent<Int>.(String) -> Unit", false, 0),
        ("Parent<(Int) -> String>()", true, 0),
        ("Parent<(Int) -> String>(factory(1))", true, 1),
    ])
    func supertypeConstructorTailStartsAfterTheCompleteType(
        type: String, hasCall: Bool, argumentCount: Int
    ) throws {
        let (ast, context) = try buildASTModule(from: "class Box : \(type)", includeStdlib: false)
        let box = try #require(firstClassDecl(named: "Box", in: ast, interner: context.interner))
        let entry = try #require(box.superTypeEntries.first)
        #expect(box.superTypeEntries.count == 1)
        #expect(entry.hasConstructorCallSyntax == hasCall)
        #expect(entry.constructorArgs.count == argumentCount)
        assertExpectedDiagnostics([], in: context)
    }

    @Test
    func supertypeConstructorTailRequiresOuterCloseAndSemicolonSuffix() {
        let valid = lex("Parent ((value));;")
        let tail = valid.tokens.dropFirst().dropLast()
        #expect(LeanParser.scanSupertypeConstructorTail(tail, diagnostics: valid.diagnostics) ==
                .call(arguments: 2..<5))
        for source in ["Parent ((value)", "Parent () -> Unit", "Parent ;", "Parent () ; value"] {
            let invalid = lex(source)
            #expect(LeanParser.scanSupertypeConstructorTail(
                invalid.tokens.dropFirst().dropLast(), diagnostics: invalid.diagnostics
            ) == nil)
        }
    }
}
