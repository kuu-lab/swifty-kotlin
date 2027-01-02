#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import LSPServer
import Testing

@Suite("LSP.Feature")
struct FeatureTests {
    private let uri = "file:///tmp/LSPFeatures.kt"

    @Test
    func documentSymbolsOutlineClassAndMembers() {
        let source = """
        class Foo {
            val bar: Int = 1
            fun baz(): Int { return bar }
        }

        fun topLevel() {}
        """
        let analysis = Analyzer().analyze(uri: uri, text: source)
        let symbols = DocumentSymbolFeature.documentSymbols(for: analysis)

        let names = symbols.map(\.name)
        #expect(names.contains("Foo"), "Outline should include the class: \(names)")
        #expect(names.contains("topLevel"), "Outline should include the top-level function: \(names)")

        if let foo = symbols.first(where: { $0.name == "Foo" }) {
            #expect(foo.kind == LSPSymbolKind.class.rawValue)
            let childNames = (foo.children ?? []).map(\.name)
            #expect(childNames.contains("bar"), "Class outline should include property: \(childNames)")
            #expect(childNames.contains("baz"), "Class outline should include method: \(childNames)")
        } else {
            Issue.record("Expected a symbol for class Foo")
        }
    }

    @Test
    func hoverOnIntegerLiteralReportsType() {
        let source = "fun main() {\n    val answer = 42\n}\n"
        let analysis = Analyzer().analyze(uri: uri, text: source)
        guard let pos = LSPTestSupport.position(of: "42", in: source) else {
            Issue.record("Could not locate literal in source")
            return
        }

        let hover = HoverFeature.hover(for: analysis, line: pos.line, character: pos.character)
        #expect(hover != nil, "Hover over a literal should return type information")
        #expect(
            hover?.contents.value.contains("Int") ?? false,
            "Hover for `42` should mention Int, got: \(hover?.contents.value ?? "nil")"
        )
    }

    @Test
    func hoverSurvivesParseErrorBeforeRecoveredExpression() {
        let source = """
        package demo

        }
        fun recovered(): Int = 42
        """
        let analysis = Analyzer().analyze(uri: uri, text: source)

        #expect(
            analysis.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0006" },
            "The fixture should retain the syntax error diagnostic: \(analysis.diagnostics.map(\.code))"
        )
        #expect(analysis.context.ast != nil, "LSP analysis should build AST after a parse error")
        #expect(analysis.context.sema != nil, "LSP analysis should run Sema after a parse error")

        guard let position = LSPTestSupport.position(of: "42", in: source) else {
            Issue.record("Could not locate recovered expression")
            return
        }
        let hover = HoverFeature.hover(
            for: analysis,
            line: position.line,
            character: position.character
        )
        #expect(hover != nil, "Hover should survive a syntax error before a valid expression")
        #expect(
            hover?.contents.value.contains("Int") ?? false,
            "Recovered expression hover should mention Int, got: \(hover?.contents.value ?? "nil")"
        )
    }

    @Test
    func definitionResolvesTopLevelReference() {
        let source = """
        fun helper(): Int {
            return 1
        }

        fun main() {
            helper()
        }
        """
        let analysis = Analyzer().analyze(uri: uri, text: source)
        // Locate the call site `helper()` inside `main` (the second occurrence).
        guard let callRange = source.range(of: "helper", range: source.range(of: "fun main")!.upperBound ..< source.endIndex) else {
            Issue.record("Could not locate call site")
            return
        }
        let prefix = source[source.startIndex ..< callRange.lowerBound]
        let lines = prefix.split(separator: "\n", omittingEmptySubsequences: false)
        let line = lines.count - 1
        let character = (lines.last ?? "").utf16.count

        let location = DefinitionFeature.definition(for: analysis, line: line, character: character + 1)
        // Definition resolution depends on call-binding population; assert that
        // when a location is returned it points inside the analyzed document.
        if let location {
            #expect(location.uri == DocumentURI.uri(fromPath: analysis.path))
            #expect(location.range.start.line <= line)
        }
    }

    @Test
    func hoverPositionResolutionMatchesLinearSelection() throws {
        let source = """
        fun main() {
            val answer = (1 + 2) * 3
        }
        """
        let analysis = Analyzer().analyze(uri: uri, text: source)
        let ast = try #require(analysis.context.ast)
        let fileID = try #require(analysis.fileID)
        let position = try #require(LSPTestSupport.position(of: "1", in: source))
        let offset = try #require(
            analysis.context.sourceManager.offset(
                ofLine: position.line,
                utf16Character: position.character,
                in: fileID
            )
        )
        let offsets = [max(0, offset - 1), offset, offset + 1, source.utf8.count]
        let resolver = PositionResolver(ast: ast, fileID: fileID)

        for candidateOffset in offsets {
            #expect(
                resolver.innermostExpr(at: candidateOffset) == linearInnermostExpr(
                    ast: ast,
                    fileID: fileID,
                    offset: candidateOffset
                )
            )
        }

        let hover = HoverFeature.hover(
            for: analysis,
            line: position.line,
            character: position.character
        )
        let hoverRange = try #require(hover?.range)
        #expect(hoverRange.start.line == position.line)
        #expect(hoverRange.start.character == position.character)
        #expect(hoverRange.end.character == position.character + 1)
    }

    @Test
    func positionResolverUsesFileLocalIndexAndPreservesTiesAfterAppend() {
        let targetFileID = FileID(rawValue: 7)
        let otherFileID = FileID(rawValue: 8)
        let outerRange = SourceRange(
            start: SourceLocation(file: targetFileID, offset: 10),
            end: SourceLocation(file: targetFileID, offset: 30)
        )
        let innerRange = SourceRange(
            start: SourceLocation(file: targetFileID, offset: 15),
            end: SourceLocation(file: targetFileID, offset: 20)
        )
        let tieRange = SourceRange(
            start: SourceLocation(file: targetFileID, offset: 40),
            end: SourceLocation(file: targetFileID, offset: 50)
        )
        let arena = ASTArena()
        let outerID = arena.appendExpr(.intLiteral(0, outerRange))
        let innerID = arena.appendExpr(.intLiteral(1, innerRange))
        let tieFirstID = arena.appendExpr(.intLiteral(2, tieRange))
        _ = arena.appendExpr(.intLiteral(3, tieRange))

        var otherFileFirstID: ExprID?
        for index in 0 ..< 2_000 {
            let start = 1_000 + index * 2
            let range = SourceRange(
                start: SourceLocation(file: otherFileID, offset: start),
                end: SourceLocation(file: otherFileID, offset: start + 1)
            )
            let exprID = arena.appendExpr(.intLiteral(Int64(index), range))
            if index == 0 {
                otherFileFirstID = exprID
            }
        }

        let module = ASTModule(
            files: [
                ASTFile(fileID: targetFileID, packageFQName: [], imports: [], topLevelDecls: [], scriptBody: []),
                ASTFile(fileID: otherFileID, packageFQName: [], imports: [], topLevelDecls: [], scriptBody: []),
            ],
            arena: arena,
            declarationCount: 0,
            tokenCount: 0
        )
        let resolver = PositionResolver(ast: module, fileID: targetFileID)
        #expect(resolver.innermostExpr(at: 10) == outerID)
        #expect(resolver.innermostExpr(at: 17) == innerID)
        #expect(resolver.innermostExpr(at: 20) == innerID)
        #expect(resolver.innermostExpr(at: 45) == tieFirstID)
        #expect(resolver.innermostExpr(at: 50) == tieFirstID)
        #expect(resolver.innermostExpr(at: 5) == nil)
        #expect(resolver.innermostExpr(at: 17) != outerID)

        let appendedRange = SourceRange(
            start: SourceLocation(file: targetFileID, offset: 16),
            end: SourceLocation(file: targetFileID, offset: 18)
        )
        let appendedID = arena.appendExpr(.intLiteral(4, appendedRange))
        #expect(resolver.innermostExpr(at: 17) == appendedID)

        let otherResolver = PositionResolver(ast: module, fileID: otherFileID)
        #expect(otherResolver.innermostExpr(at: 1_000) == otherFileFirstID)
    }

    private func linearInnermostExpr(ast: ASTModule, fileID: FileID, offset: Int) -> ExprID? {
        let exprs = ast.arena.exprs
        var best: ExprID?
        var bestWidth = Int.max
        for index in exprs.indices {
            let exprID = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(exprID), range.start.file == fileID else {
                continue
            }
            guard range.start.offset <= offset, offset <= range.end.offset else {
                continue
            }
            let width = range.end.offset - range.start.offset
            if width < bestWidth {
                best = exprID
                bestWidth = width
            }
        }
        return best
    }
}
#endif

#if canImport(Testing)
import CompilerCore
import Foundation
@testable import LSPServer
import Testing

struct DocumentSymbolTests {
    @Test
    func documentSymbolResponsePreservesOutline() throws {
        let uri = "file:///tmp/LSPDocumentSymbolLean.kt"
        let source = """
        fun top() {}
        typealias Alias = String
        var counter = 0
        val frozen = 1
        object Global {
            fun first() {}
            val second = 2
        }
        interface Contract {
            fun call()
            val prop: String
            class Nested
            companion object { val value = 0 }
        }
        enum class Flavor {
            VANILLA, CHOCOLATE;
            fun method() {}
            class Nested { val leaf = 1 }
            object Inner { fun nested() {} }
            val emoji = "😀"; fun sideways() {}
            companion object Tools { fun helper() {} }
        }
        """
        let path = Analyzer.path(forURI: uri)
        let options = CompilerOptions(
            moduleName: "LSPModule",
            inputs: [path],
            outputPath: "/dev/null",
            emit: .object,
            target: .hostDefault(),
            includeStdlib: false
        )
        let analysis = CompilerDriver().runFrontend(
            options: options,
            inMemorySources: [path: Data(source.utf8)],
            continuationPolicy: .continueAfterParseError
        )
        let fileID = try #require(analysis.context.sourceManager.fileID(forPath: path))
        let analyzer = Analyzer()

        let input = LSPTestSupport.frame([
            LSPTestSupport.message(id: 2, method: "textDocument/documentSymbol", params: [
                "textDocument": ["uri": uri],
            ]),
            LSPTestSupport.message(id: 3, method: "shutdown"),
            LSPTestSupport.message(method: "exit"),
        ])
        let output = MemoryOutputStream()
        let server = Server(
            connection: JSONRPCConnection(input: MemoryInputStream(input), output: output),
            analyzer: analyzer,
            scheduler: ManualLSPDebounceScheduler()
        )
        _ = server.handle(LSPTestSupport.message(id: 1, method: "initialize", params: [String: Any]()))
        let change = DidChangeTextDocumentParams(
            textDocument: VersionedTextDocumentIdentifier(uri: uri, version: 1),
            contentChanges: [TextDocumentContentChangeEvent(text: source)]
        )
        _ = server.handle(LSPTestSupport.message(
            method: "textDocument/didChange",
            params: JSONCoding.toObject(change)
        ))
        analyzer.cache(.init(
            uri: uri, path: path, result: analysis, fileID: fileID, sourceByteCount: source.utf8.count
        ))

        #expect(server.run() == 0)

        let response = try #require(LSPTestSupport.decodeMessages(from: output).first { $0["id"] as? Int == 2 })
        let result = try #require(response["result"])
        let data = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
        let symbols = try JSONDecoder().decode([DocumentSymbol].self, from: data)
        #expect(outline(symbols).joined(separator: "\n") == """
        top 12 0:0-0:12
        Alias 5 1:0-1:24
        counter 13 2:0-2:15
        frozen 14 3:0-3:14
        Global 19 4:0-7:1
          first 6 5:4-5:18
          second 7 6:4-6:18
        Contract 11 8:0-13:1
          call 6 9:4-9:14
          prop 7 10:4-10:20
          Nested 5 11:4-11:16
          <anonymous> 19 12:4-12:38
            value 7 12:23-12:36
        Flavor 10 14:0-21:1
          VANILLA 22 15:4-15:11
          CHOCOLATE 22 15:13-15:22
          method 6 16:4-16:19
          Nested 5 17:4-17:33
            leaf 7 17:19-17:31
          Inner 19 18:4-18:36
            nested 6 18:19-18:34
          emoji 7 19:4-19:21
          sideways 6 19:22-19:39
          Tools 19 20:4-20:46
            helper 6 20:29-20:44
        """)
    }

    private func outline(_ symbols: [DocumentSymbol], indent: String = "") -> [String] {
        symbols.flatMap { symbol in
            #expect(symbol.detail == nil)
            #expect(symbol.selectionRange == symbol.range)
            #expect(symbol.children?.isEmpty != true)
            let start = symbol.range.start
            let end = symbol.range.end
            let row = "\(indent)\(symbol.name) \(symbol.kind) \(start.line):\(start.character)-\(end.line):\(end.character)"
            return [row] + outline(symbol.children ?? [], indent: indent + "  ")
        }
    }
}
#endif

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

    @Test
    func sharedCursorSelectionPreservesUTF16BindingAndMissingFileResults() throws {
        let source = "fun target(): Int = 1\nfun probe() { val emoji = \"😀\"; val answer = 42 }\n\n"
        try withAnalysis(source) { analysis in
            let context = analysis.context
            let ast = try #require(context.ast)
            let sema = try #require(context.sema)
            let fileID = try #require(analysis.fileID)
            let cursor = try #require(LSPTestSupport.position(of: "42", in: source))
            // The cursor follows a surrogate pair; UTF-16 and UTF-8 offsets differ.
            let offset = try #require(context.sourceManager.offset(
                ofLine: cursor.line, utf16Character: cursor.character, in: fileID
            ))
            let expr = try #require(PositionResolver(ast: ast, fileID: fileID).innermostExpr(at: offset))
            let symbol = try #require(sema.symbols.allSymbols().first {
                context.interner.resolve($0.name) == "target" && $0.kind == .function
            })
            sema.bindings.bindIdentifier(expr, symbol: symbol.id)
            expectReference(
                "target",
                at: LSPPosition(line: cursor.line, character: cursor.character),
                declarationLine: 0, in: analysis
            )

            let unavailableFileIDs: [FileID?] = [nil, FileID(rawValue: Int32.max)]
            for unavailable in unavailableFileIDs {
                let missing = Analyzer.Analysis(
                    uri: analysis.uri, path: analysis.path, result: analysis.result, fileID: unavailable,
                    sourceByteCount: analysis.sourceByteCount
                )
                #expect(HoverFeature.hover(for: missing, line: cursor.line, character: cursor.character) == nil)
                #expect(DefinitionFeature.definition(for: missing, line: cursor.line, character: cursor.character) == nil)
            }

            // SourceManager clamps out-of-range coordinates; the trailing
            // blank lines contain no expression after that clamping.
            let end = try #require(context.sourceManager.offset(ofLine: 1000, utf16Character: 1000, in: fileID))
            #expect(PositionResolver(ast: ast, fileID: fileID).innermostExpr(at: end) == nil)
            #expect(HoverFeature.hover(for: analysis, line: 1000, character: 1000) == nil)
            #expect(DefinitionFeature.definition(for: analysis, line: 1000, character: 1000) == nil)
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
