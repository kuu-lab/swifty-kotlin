@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CPointerLexicalAliasPrecedenceTests {
    private func addFixtures(to ctx: CompilationContext, partial: Bool = false) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for suffix in ["/internal/Annotations.kt", "/cinterop/CPointerPrimitiveArithmetic.kt"] {
            let file = try #require(sources.first { $0.path.hasSuffix(suffix) })
            var contents = file.contents
            if partial, suffix.hasSuffix("CPointerPrimitiveArithmetic.kt") {
                let text = try #require(String(data: contents, encoding: .utf8))
                let absent = """
                    @kotlin.internal.KsSymbolName("kk_cpointer_plus")
                    public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.UIntVar>?.plus(index: kotlin.Long): kotlinx.cinterop.CPointer<kotlinx.cinterop.UIntVar>?
                    """
                try #require(text.components(separatedBy: absent).count == 2)
                contents = Data(text.replacingOccurrences(of: absent, with: "").utf8)
            }
            _ = ctx.sourceManager.addFile(path: file.path, contents: contents, origin: .bundledStdlib)
        }
        try addAppleBytePointerOperatorFixture(to: ctx, sources: sources)
    }

    @Test(arguments: [false, true], [false, true])
    func ordinaryNonNullAppleExtensionWinsOverNullableRuntimeAlias(imported: Bool, partial: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("PointerOperators.kklib")
        if imported {
            let producer = makeCompilationContext(inputs: [], moduleName: "PointerOperators", emit: .library,
                outputPath: library.path, includeStdlib: false, stdlibOnly: true)
            try addFixtures(to: producer, partial: partial)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }
        let direct = "/virtual/apple-pointer-direct.kt"
        let aliased = "/virtual/apple-pointer-alias.kt"
        let ctx = makeCompilationContext(inputs: [direct, aliased], includeStdlib: false,
            stdlibLibraryPath: imported ? library.path : nil)
        _ = ctx.sourceManager.addFile(path: direct, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            fun appleByte(p: CPointer<ByteVar>, i: Int): CPointer<ByteVar> = p.plus(index = i)
            fun appleUByte(p: CPointer<UByteVar>, i: Long): CPointer<UByteVar> = p.plus(index = i)
            """.utf8))
        _ = ctx.sourceManager.addFile(path: aliased, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            import kotlinx.cinterop.plus as shift
            fun appleByteViaAlias(p: CPointer<ByteVar>, i: Int): CPointer<ByteVar> = p.shift(index = i)
            fun appleUByteViaAlias(p: CPointer<UByteVar>, i: Long): CPointer<UByteVar> = p.shift(index = i)
            fun appleByteWithAliasImport(p: CPointer<ByteVar>, i: Int): CPointer<ByteVar> = p.plus(index = i)
            fun appleUByteWithAliasImport(p: CPointer<UByteVar>, i: Long): CPointer<UByteVar> = p.plus(index = i)
            """.utf8))
        if !imported { try addFixtures(to: ctx, partial: partial) }
        try runToKIR(ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        var chosenByWidth: [String: Set<SymbolID>] = [:]
        var checked = 0
        for declaration in ast.sortedFiles.flatMap(\.topLevelDecls) {
            guard case let .funDecl(function) = ast.arena.decl(declaration),
                  ctx.interner.resolve(function.name).hasPrefix("apple"),
                  case let .expr(body, _) = function.body else { continue }
            let name = ctx.interner.resolve(function.name)
            let chosen = try #require(sema.bindings.callBinding(for: body)?.chosenCallee)
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            let receiver = try #require(signature.receiverType)
            #expect(sema.types.makeNonNullable(receiver) == receiver, "\(name)")
            #expect(signature.returnType == receiver)
            #expect(sema.symbols.externalLinkName(for: chosen) != "kk_cpointer_plus")
            #expect(sema.symbols.symbol(chosen)?.flags.contains(.extensionMemberAlias) == false)
            #expect(sema.symbols.isSourceBackedSymbol(chosen))
            let width = name.contains("UByte") ? "UByte" : "Byte"
            chosenByWidth[width, default: []].insert(chosen)
            checked += 1
        }
        #expect(checked == 6)
        #expect(chosenByWidth.keys.sorted() == ["Byte", "UByte"])
        #expect(chosenByWidth.values.allSatisfy { $0.count == 1 })
    }

    @Test
    func sourceAliasStillProvidesExistingFallbackWhenNoScopedExtensionApplies() throws {
        let path = "/virtual/no-scoped-pointer-extension.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.ByteVar
            fun noScopeFallback(p: CPointer<ByteVar>, i: Int): CPointer<ByteVar>? = p.plus(index = i)
            """.utf8))
        try addFixtures(to: ctx)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let body = try #require(ast.sortedFiles.flatMap(\.topLevelDecls).compactMap { decl -> ExprID? in
            guard case let .funDecl(function) = ast.arena.decl(decl),
                  ctx.interner.resolve(function.name) == "noScopeFallback",
                  case let .expr(expr, _) = function.body else { return nil }
            return expr
        }.first)
        let chosen = try #require(sema.bindings.callBinding(for: body)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.flags.contains(.extensionMemberAlias) == true)
        #expect(sema.symbols.externalLinkName(for: chosen) == "kk_cpointer_plus")
    }

    @Test
    func realNominalMemberStillOutranksVisibleExtension() throws {
        let path = "/virtual/real-member-operator-precedence.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            class Receiver {
                operator fun plus(index: Int): Int = index
            }
            operator fun Receiver.plus(index: Int): String = "extension"
            fun memberStillWins(receiver: Receiver, index: Int): Int = receiver.plus(index)
            """.utf8))
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let body = try #require(ast.sortedFiles.flatMap(\.topLevelDecls).compactMap { decl -> ExprID? in
            guard case let .funDecl(function) = ast.arena.decl(decl),
                  ctx.interner.resolve(function.name) == "memberStillWins",
                  case let .expr(expr, _) = function.body else { return nil }
            return expr
        }.first)
        let chosen = try #require(sema.bindings.callBinding(for: body)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.fqName.map(ctx.interner.resolve) == ["Receiver", "plus"])
        #expect(sema.symbols.symbol(chosen)?.flags.contains(.extensionMemberAlias) == false)
        #expect(sema.symbols.functionSignature(for: chosen)?.returnType == sema.types.intType)
    }
}

// Reuse genuine Apple wrapper and native binding slices in pointer ownership
// regressions; keep the actual catalog source authoritative.
func addAppleBytePointerOperatorFixture(
    to ctx: CompilationContext, sources: [(path: String, contents: Data)]
) throws {
    // Retain the actual distinct, non-null Apple byte-pointer overloads
    // and their genuine existing native binding without loading unrelated
    // platform/Foundation declarations.
    let apple = try #require(sources.first { $0.path.hasSuffix("/cinterop/AppleBytePointers.kt") })
    let appleText = try #require(String(data: apple.contents, encoding: .utf8))
    let begin = try #require(appleText.range(of: "public operator fun CPointer<UByteVar>.plus(index: Int)"))
    let end = try #require(appleText.range(of: "// Use the non-null byte-offset binding"))
    let prefix = "@file:OptIn(ExperimentalForeignApi::class)\npackage kotlinx.cinterop\n"
    _ = ctx.sourceManager.addFile(path: apple.path, contents: Data((prefix + appleText[begin.lowerBound..<end.lowerBound]).utf8), origin: .bundledStdlib)
    let foundation = try #require(sources.first { $0.path.hasSuffix("/Foundation/PrivateBindings.kt") })
    let foundationText = try #require(String(data: foundation.contents, encoding: .utf8))
    let binding = """
        @KsSymbolName("__kk_foundation_byte_pointer_add")
        internal external fun __foundation_byte_pointer_add(pointer: CPointer<*>, offset: Long): CPointer<ByteVar>
        """
    try #require(foundationText.contains(binding))
    let header = "@file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)\npackage platform.Foundation\nimport kotlin.internal.KsSymbolName\nimport kotlinx.cinterop.*\n"
    _ = ctx.sourceManager.addFile(path: foundation.path, contents: Data((header + binding).utf8), origin: .bundledStdlib)
}

extension CPointerLexicalAliasPrecedenceTests {
    @Test(arguments: [false, true])
    func bundledLaunchInPreservesLexicalImportOrExistingAliasFallback(explicitImport: Bool) throws {
        let ctx = makeCompilationContext(inputs: [], includeStdlib: false, stdlibOnly: true)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for suffix in ["/internal/Annotations.kt", "/coroutines/Builders.kt"] {
            let file = try #require(sources.first { $0.path.hasSuffix(suffix) })
            _ = ctx.sourceManager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib)
        }
        let flow = try #require(sources.first { $0.path.hasSuffix("/coroutines/flow/Flow.kt") })
        let flowText = try #require(String(data: flow.contents, encoding: .utf8))
        let flowEnd = try #require(flowText.range(of: "@KsSymbolName(\"kk_flow_collect\")"))
        _ = ctx.sourceManager.addFile(path: flow.path, contents: Data(flowText[..<flowEnd.lowerBound].utf8), origin: .bundledStdlib)
        let scope = try #require(sources.first { $0.path.hasSuffix("/coroutines/flow/Scope.kt") })
        let scopeText = try #require(String(data: scope.contents, encoding: .utf8))
        let scopeEnd = try #require(scopeText.range(of: "public fun <T> Flow<T>.produceIn"))
        var snippet = String(scopeText[..<scopeEnd.lowerBound])
        // Minimize only the independent flow-collection body; preserve the
        // actual bundled source file's package/imports and launch call shape.
        // A separate full bundled-source gate checks the real collect body.
        let collectBody = "        source.collect { }\n"
        try #require(snippet.components(separatedBy: collectBody).count == 2)
        snippet = snippet.replacingOccurrences(of: collectBody, with: "")
        if explicitImport {
            try #require(snippet.contains("import kotlinx.coroutines.Job\n"))
            snippet = snippet.replacingOccurrences(of: "import kotlinx.coroutines.Job\n", with: "import kotlinx.coroutines.Job\nimport kotlinx.coroutines.launch\n")
        }
        let scopeFile = ctx.sourceManager.addFile(path: scope.path, contents: Data(snippet.utf8), origin: .bundledStdlib)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("launch")
        let scopes = TypeCheckScopeBuilder().buildFileScopes(ast: ast, sema: sema, interner: ctx.interner, sourceManager: ctx.sourceManager)
        let fileScope = try #require(scopes[scopeFile.rawValue])
        let lexical = fileScope.lookupMergingChain(name)
        #expect(lexical.isEmpty == !explicitImport)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let selected = sema.bindings.callBindings.compactMap { expr, binding -> SymbolID? in
            guard case let .memberCall(_, callee, _, _, range) = ast.arena.expr(expr),
                  callee == name, range.start.file == scopeFile else { return nil }
            return binding.chosenCallee
        }
        #expect(selected.count == 1)
        let chosen = try #require(selected.first)
        let declaration = try #require(sema.symbols.symbol(chosen))
        #expect(declaration.flags.contains(.extensionMemberAlias) == !explicitImport)
        #expect(sema.symbols.externalLinkName(for: chosen) == "__kk_coroutine_scope_launch_context")
        #expect(sema.symbols.functionSignature(for: chosen)?.valueParameterHasDefaultValues == [true, true, false])
    }
}
