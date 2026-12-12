#if canImport(Testing)
import CompilerCore
import Foundation
@testable import LSPServer
import Testing

struct DocumentSymbolLeanMigrationTests {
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
        analyzer.cache(.init(uri: uri, path: path, result: analysis, fileID: fileID))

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

    @Test
    func plannerKeepsSiblingTiesAndRootOrder() {
        typealias Candidate = LeanDocumentSymbolPlan.Candidate
        let candidates: [Candidate] = [
            .init(shape: .objectDecl, role: .companion, line: 2, character: 7),
            .init(shape: .functionDecl, role: .memberFunction, line: 2, character: 7),
            .init(shape: .enumEntry, role: .enumEntry, line: 2, character: 7),
            .init(shape: .objectDecl, role: .nestedObject, line: 2, character: 7),
            .init(shape: .immutableProperty, role: .memberProperty, line: 2, character: 7),
            .init(shape: .mutableProperty, role: .memberProperty, line: 2, character: 7),
            .init(shape: .classDecl, role: .nestedClass, line: 2, character: 7),
            .init(shape: .functionDecl, role: .memberFunction, line: 1, character: 100),
            .init(shape: .mutableProperty, role: .memberProperty, line: 2, character: 0),
        ]
        let children = LeanDocumentSymbolPlan.plan(count: candidates.count, isChildren: true) { candidates[$0] }
        #expect(children.map(\.index) == [7, 8, 2, 4, 5, 1, 6, 3, 0])
        #expect(children.map(\.kind) == [6, 7, 22, 7, 7, 6, 5, 19, 19])

        let roots: [Candidate] = [
            .init(shape: .immutableProperty, role: .topLevel, line: 5, character: 0),
            .init(shape: .mutableProperty, role: .topLevel, line: 1, character: 0),
        ]
        let topLevel = LeanDocumentSymbolPlan.plan(count: roots.count, isChildren: false) { roots[$0] }
        #expect(topLevel.map(\.index) == [0, 1])
        #expect(topLevel.map(\.kind) == [14, 13])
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
