import CompilerCore
import Testing
@testable import LSPServer

struct LSPReferenceSymbolTests {
    private let uri = "file:///tmp/LSPReferenceSymbol.kt"

    @Test
    func hoverAndDefinitionChooseHighestPriorityBindingOnSameExpression() throws {
        let source = """
        fun valueCandidate() = 1
        fun targetCandidate() = 2
        fun callCandidate() = 3
        fun identifierCandidate() = 4
        fun probe() = 42
        """
        try withAnalysis(source) { analysis in
            let context = analysis.context
            let ast = try #require(context.ast)
            let sema = try #require(context.sema)
            let fileID = try #require(analysis.fileID)
            let cursor = try #require(LSPTestSupport.position(of: "42", in: source))
            let position = LSPPosition(line: cursor.line, character: cursor.character)
            let offset = try #require(context.sourceManager.offset(
                ofLine: position.line, utf16Character: position.character, in: fileID
            ))
            let expr = try #require(PositionResolver(ast: ast, fileID: fileID).innermostExpr(at: offset))
            let symbols = sema.symbols.allSymbols()

            func symbolID(_ name: String) throws -> SymbolID {
                try #require(symbols.first {
                    context.interner.resolve($0.name) == name && $0.kind == .function
                }?.id)
            }

            let functionType = sema.types.make(.functionType(FunctionType(params: [], returnType: sema.types.intType)))
            sema.bindings.bindCallableValueCall(
                expr,
                binding: CallableValueCallBinding(
                    target: nil,
                    functionType: functionType,
                    parameterMapping: [:]
                )
            )
            let hover = HoverFeature.hover(for: analysis, line: position.line, character: position.character)
            #expect(hover?.contents.value == "```kotlin\nInt\n```")
            #expect(DefinitionFeature.definition(for: analysis, line: position.line, character: position.character) == nil)

            sema.bindings.bindCallableValueCall(
                expr,
                binding: CallableValueCallBinding(
                    target: .symbol(try symbolID("valueCandidate")),
                    functionType: functionType,
                    parameterMapping: [:]
                )
            )
            expectReference("valueCandidate", at: position, declarationLine: 0, in: analysis)

            sema.bindings.bindCallableTarget(expr, target: .symbol(try symbolID("targetCandidate")))
            expectReference("targetCandidate", at: position, declarationLine: 1, in: analysis)

            sema.bindings.bindCall(
                expr,
                binding: CallBinding(
                    chosenCallee: try symbolID("callCandidate"), substitutedTypeArguments: [], parameterMapping: [:]
                )
            )
            expectReference("callCandidate", at: position, declarationLine: 2, in: analysis)

            sema.bindings.bindIdentifier(expr, symbol: try symbolID("identifierCandidate"))
            expectReference("identifierCandidate", at: position, declarationLine: 3, in: analysis)
        }
    }

    @Test
    func hoverAndDefinitionResolveLocalFunctionValueAndCallableReference() throws {
        let source = """
        fun target(): Int = 1
        fun probe() {
            val action: () -> Int = ::target
            action()
            missingName
        }
        """
        try withAnalysis(source) { analysis in
            let call = try #require(LSPTestSupport.position(of: "action()", in: source))
            expectReference(
                "action",
                at: LSPPosition(line: call.line, character: call.character + "action(".utf16.count),
                declarationLine: 2,
                in: analysis
            )

            let reference = try #require(LSPTestSupport.position(of: "::target", in: source))
            expectReference(
                "target",
                at: LSPPosition(line: reference.line, character: reference.character),
                declarationLine: 0,
                in: analysis
            )

            let missing = try #require(LSPTestSupport.position(of: "missingName", in: source))
            #expect(analysis.diagnostics.contains { $0.message.contains("missingName") })
            let hover = HoverFeature.hover(for: analysis, line: missing.line, character: missing.character)
            #expect(hover?.contents.value == "```kotlin\n<error>\n```")
            #expect(DefinitionFeature.definition(for: analysis, line: missing.line, character: missing.character) == nil)
        }
    }

    private func withAnalysis(_ source: String, _ body: (Analyzer.Analysis) throws -> Void) throws {
        try LSPTestSupport.withEmptyStdlibArtifact { artifactPath in
            try body(Analyzer(stdlibLibraryPath: artifactPath).analyze(uri: uri, text: source))
        }
    }

    private func expectReference(
        _ name: String,
        at position: LSPPosition,
        declarationLine: Int,
        in analysis: Analyzer.Analysis,
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) {
        let hover = HoverFeature.hover(for: analysis, line: position.line, character: position.character)
        #expect(hover?.contents.value.contains("\n\(name): ") == true, sourceLocation: sourceLocation)
        let definition = DefinitionFeature.definition(for: analysis, line: position.line, character: position.character)
        #expect(definition?.uri == uri, sourceLocation: sourceLocation)
        #expect(definition?.range.start.line == declarationLine, sourceLocation: sourceLocation)
    }
}
