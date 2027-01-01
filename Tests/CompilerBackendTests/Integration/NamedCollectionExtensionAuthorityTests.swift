import Foundation
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct NamedCollectionExtensionAuthorityTests {
    @Test(arguments: [false, true])
    func namedIndexedRemoveUsesOrdinaryAuthority(fresh: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        func write(_ name: String, _ source: String) throws -> String {
            let url = directory.appendingPathComponent(name)
            try source.write(to: url, atomically: true, encoding: .utf8)
            return url.path
        }
        func context(_ inputs: [String], emit: EmitMode = .kirDump,
                     output: String = "/unused", search: [String] = [],
                     nominalSource: String? = nil) throws -> CompilationContext {
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: emit == .library ? "Provider" : "Consumer",
                inputs: inputs, outputPath: output, emit: emit, searchPaths: search, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            ), sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
            // The compiler registers the canonical collection owner itself.
            // A deliberately scoped declaration from its bundled source is the
            // real-owner control, not a second user nominal of the same FQName.
            if let nominalSource {
                _ = ctx.sourceManager.addFile(
                    path: "__bundled_kotlin/collections/MutableList.kt",
                    contents: try Data(contentsOf: URL(fileURLWithPath: nominalSource)),
                    origin: .bundledStdlib
                )
            }
            for phase: CompilerPhase in [LoadSourcesPhase(), LexPhase(), ParsePhase(), BuildASTPhase(), SemaPhase()] {
                try phase.run(ctx)
            }
            return ctx
        }
        let provider = try write("Provider.kt", """
            package kotlin.collections
            @Deprecated("Use removeAt(index) instead.", ReplaceWith("removeAt(index)"), level = DeprecationLevel.ERROR)
            public fun <T> MutableList<T>.remove(index: Int): T = null!!
            """)
        let nominal = try write("ElementMember.kt", """
            package kotlin.collections
            public interface MutableList<E> {
                public fun remove(element: E): Boolean
            }
            """)
        func produce(_ inputs: [String], output: String) throws {
            let ctx = try context(inputs, emit: .library, output: output)
            try #require(!ctx.diagnostics.hasError)
            try BuildKIRPhase().run(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            try #require(!ctx.diagnostics.hasError)
            try #require(FileManager.default.fileExists(atPath: output + "/manifest.json"))
        }
        struct Row {
            let name: String
            let source: String
            let owner: String?
            let result: String?
            let diagnostic: String?
            let realNominal: Bool
            let substitution: Bool
        }
        let rows = [
            Row(name: "direct", source: """
                @file:Suppress("DEPRECATION_ERROR")
                import kotlin.collections.remove
                fun test(list: MutableList<Int>): Int = list.remove(index = 1)
                """, owner: "kotlin.collections.remove", result: "Int", diagnostic: nil, realNominal: false, substitution: true),
            Row(name: "safe", source: """
                @file:Suppress("DEPRECATION_ERROR")
                import kotlin.collections.remove
                fun test(list: MutableList<Int>?): Int? = list?.remove(index = 1)
                """, owner: "kotlin.collections.remove", result: "Int?", diagnostic: nil, realNominal: false, substitution: true),
            Row(name: "lexical", source: """
                package probe
                fun MutableList<Int>.remove(index: Int): String = "local"
                fun test(list: MutableList<Int>): String = list.remove(index = 1)
                """, owner: "probe.remove", result: "String", diagnostic: nil, realNominal: false, substitution: false),
            Row(name: "lexicalSafe", source: """
                package probe
                fun MutableList<Int>.remove(index: Int): String = "local"
                fun test(list: MutableList<Int>?): String? = list?.remove(index = 1)
                """, owner: "probe.remove", result: "String?", diagnostic: nil, realNominal: false, substitution: false),
            Row(name: "deprecated", source: """
                import kotlin.collections.remove
                fun test(list: MutableList<Int>) { list.remove(index = 1) }
                """, owner: nil, result: nil, diagnostic: "KSWIFTK-SEMA-DEPRECATED", realNominal: false, substitution: false),
            Row(name: "deprecatedSafe", source: """
                import kotlin.collections.remove
                fun test(list: MutableList<Int>?) { list?.remove(index = 1) }
                """, owner: nil, result: nil, diagnostic: "KSWIFTK-SEMA-DEPRECATED", realNominal: false, substitution: false),
            Row(name: "wrong", source: """
                @file:Suppress("DEPRECATION_ERROR")
                import kotlin.collections.remove
                fun test(list: MutableList<Int>) { list.remove(index = "bad") }
                """, owner: nil, result: nil, diagnostic: "KSWIFTK-SEMA-0002", realNominal: false, substitution: false),
            Row(name: "wrongSafe", source: """
                @file:Suppress("DEPRECATION_ERROR")
                import kotlin.collections.remove
                fun test(list: MutableList<Int>?) { list?.remove(index = "bad") }
                """, owner: nil, result: nil, diagnostic: "KSWIFTK-SEMA-0002", realNominal: false, substitution: false),
            Row(name: "element", source: """
                import kotlin.collections.remove
                fun test(list: MutableList<Int>): Boolean = list.remove(element = 1)
                """, owner: "kotlin.collections.MutableList.remove", result: "Boolean", diagnostic: nil, realNominal: true, substitution: true),
            Row(name: "positional", source: """
                import kotlin.collections.remove
                fun test(list: MutableList<Int>): Boolean = list.remove(1)
                """, owner: "kotlin.collections.MutableList.remove", result: "Boolean", diagnostic: nil, realNominal: true, substitution: true),
            Row(name: "elementSafe", source: """
                import kotlin.collections.remove
                fun test(list: MutableList<Int>?): Boolean? = list?.remove(element = 1)
                """, owner: "kotlin.collections.MutableList.remove", result: "Boolean?", diagnostic: nil, realNominal: true, substitution: true),
        ]
        let artifact = directory.appendingPathComponent("Extension.kklib").path
        if fresh { try produce([provider], output: artifact) }
        for row in rows {
            let path = try write(row.name + ".kt", row.source)
            let ctx = try context(fresh ? [path] : [provider, path],
                                  search: fresh ? [artifact] : [],
                                  nominalSource: row.realNominal ? nominal : nil)
            let diagnostics = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
                let id = ExprID(rawValue: Int32(index))
                guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == path else { return nil }
                switch expression {
                case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                    return ctx.interner.resolve(name) == "remove" ? id : nil
                default: return nil
                }
            }
            let id = try #require(calls.count == 1 ? calls.first : nil)
            let binding = sema.bindings.callBinding(for: id)
            let chosen = binding.flatMap { sema.symbols.symbol($0.chosenCallee) }
            let actualOwner = chosen?.fqName.map(ctx.interner.resolve).joined(separator: ".")
            let result = sema.bindings.exprType(for: id)
            if fresh, let binding, actualOwner == "kotlin.collections.remove" {
                // The provider is a genuine ordinary private artifact, not an
                // imported stdlib stub. Its diagnostic metadata survived.
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                #expect(!sema.symbols.isImportedStdlibSymbol(binding.chosenCallee))
                #expect(sema.symbols.externalLinkName(for: binding.chosenCallee)?.isEmpty == false)
                #expect(sema.symbols.functionSignature(for: binding.chosenCallee)?.hasStableParameterNames == true)
                #expect(sema.symbols.annotations(for: binding.chosenCallee).contains {
                    $0.annotationFQName == "Deprecated" && $0.arguments.contains("level=DeprecationLevel.ERROR")
                })
            }
            print("NAMED_AUTHORITY", fresh, row.name, diagnostics.map(\.code), actualOwner as Any,
                  result.map(sema.types.renderType) as Any, binding?.substitutedTypeArguments.map(sema.types.renderType) as Any,
                  binding?.parameterMapping as Any)
            if let code = row.diagnostic {
                #expect(diagnostics.map(\.code) == [code], "\(fresh)/\(row.name)")
                if code == "KSWIFTK-SEMA-0002" {
                    #expect(binding == nil)
                    #expect(sema.bindings.callableTarget(for: id) == nil)
                    #expect(result == sema.types.errorType)
                    #expect(diagnostics.first?.primaryRange == ast.arena.exprRange(id))
                }
                if code == "KSWIFTK-SEMA-DEPRECATED" {
                    #expect(diagnostics.first?.primaryRange == ast.arena.exprRange(id))
                    #expect(actualOwner == "kotlin.collections.remove")
                    let selected = try #require(binding)
                    #expect(selected.parameterMapping == [0: 0])
                    #expect(selected.substitutedTypeArguments == [sema.types.intType])
                    #expect(sema.bindings.callableTarget(for: id) == .symbol(selected.chosenCallee))
                }
                continue
            }
            #expect(diagnostics.isEmpty, "\(fresh)/\(row.name)")
            let selected = try #require(binding)
            #expect(actualOwner == row.owner)
            #expect(result.map(sema.types.renderType) == row.result)
            #expect(selected.parameterMapping == [0: 0])
            #expect(selected.substitutedTypeArguments == (row.substitution ? [sema.types.intType] : []))
            #expect(sema.bindings.callableTarget(for: id) == .symbol(selected.chosenCallee))
        }
    }
}
