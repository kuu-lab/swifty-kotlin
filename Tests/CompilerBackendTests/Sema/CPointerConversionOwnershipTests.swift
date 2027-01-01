@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CPointerConversionOwnershipTests {
    enum Mode: String, CaseIterable, Sendable {
        case bare, source, partialSource, artifact, partialArtifact, legacyArtifact
        var importsArtifact: Bool {
            self == .artifact || self == .partialArtifact || self == .legacyArtifact
        }
        var partial: Bool { self == .partialSource || self == .partialArtifact }
        var hasAuthoredSource: Bool { self != .bare && self != .legacyArtifact }
    }

    private func addSources(to ctx: CompilationContext, mode: Mode) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let annotation = try #require(sources.first { $0.path == "__bundled_kotlin/internal/Annotations.kt" })
        _ = ctx.sourceManager.addFile(path: annotation.path, contents: annotation.contents, origin: .bundledStdlib)
        guard mode.hasAuthoredSource else { return }
        let conversion = try #require(sources.first { $0.path.hasSuffix("/cinterop/CPointerConversions.kt") })
        var contents = conversion.contents
        if mode.partial {
            var text = try #require(String(data: contents, encoding: .utf8))
            let full = "<T : CPointed> CPointer<T>?.toLong(): Long"
            try #require(text.components(separatedBy: full).count == 2)
            text = text.replacingOccurrences(of: full, with: "<T : CVariable> CPointer<T>?.toLong(): Long")
            contents = Data(text.utf8)
        }
        _ = ctx.sourceManager.addFile(path: conversion.path, contents: contents, origin: .bundledStdlib)
    }

    private func makeLibraryIfNeeded(in directory: URL, mode: Mode) throws -> String? {
        guard mode.importsArtifact else { return nil }
        let library = directory.appendingPathComponent("PointerConversions.kklib")
        let producer = makeCompilationContext(inputs: [], moduleName: "PointerConversions", emit: .library,
                                               outputPath: library.path, includeStdlib: false, stdlibOnly: true)
        try addSources(to: producer, mode: mode)
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        try CodegenPhase().run(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        return library.path
    }

    @Test(arguments: Mode.allCases, [false, true])
    func narrowerNullableConversionDoesNotClaimAllPointedTypes(mode: Mode, singleImport: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = try makeLibraryIfNeeded(in: directory, mode: mode)
        let path = "/virtual/nullable-address-conversion.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false,
                                         stdlibLibraryPath: library)
        let imports = singleImport ? """
            import kotlinx.cinterop.CPointed
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.IntVar
            import kotlinx.cinterop.toLong
            """ : "import kotlinx.cinterop.*"
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            \(imports)
            import kotlinx.cinterop.toLong as address
            fun <T : CPointed> broad(p: CPointer<T>?): Long = p.toLong()
            fun <T : CPointed> broadNonNull(p: CPointer<T>): Long = p.toLong()
            fun <T : CPointed> broadAlias(p: CPointer<T>?): Long = p.address()
            fun narrow(p: CPointer<IntVar>?): Long = p.toLong()
            fun narrowAlias(p: CPointer<IntVar>?): Long = p.address()
            fun nullAddress(): Long = (null as CPointer<CPointed>?).toLong()
            fun ordinaryInteger(value: Int): Long = value.toLong()
            """.utf8))
        if !mode.importsArtifact { try addSources(to: ctx, mode: mode) }
        try runToKIR(ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let pointed = try #require(ctx.symbol("kotlinx.cinterop.CPointed"))
        let variable = try #require(ctx.symbol("kotlinx.cinterop.CVariable"))
        let pointedType = sema.types.make(.classType(ClassType(classSymbol: pointed, args: [], nullability: .nonNull)))
        let variableType = sema.types.make(.classType(ClassType(classSymbol: variable, args: [], nullability: .nonNull)))
        let fqName = ["kotlinx", "cinterop", "toLong"].map(ctx.interner.intern)
        let signatures = sema.symbols.lookupAll(fqName: fqName).compactMap { id -> (SymbolID, FunctionSignature)? in
            guard sema.symbols.externalLinkName(for: id) == "kk_cpointer_toLong",
                  let signature = sema.symbols.functionSignature(for: id) else { return nil }
            return (id, signature)
        }
        let wide = signatures.filter { $0.1.typeParameterUpperBoundsList == [[pointedType]] }
        let narrow = signatures.filter { $0.1.typeParameterUpperBoundsList == [[variableType]] }
        #expect(wide.count == 1)
        #expect(narrow.count == (mode.partial ? 1 : 0))
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("kotlinx.cinterop.CPointer") && $0.message.contains("'toLong'")
        })
        let member = ["kotlinx", "cinterop", "CPointer", "toLong"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: member).isEmpty)
        let wideID = try #require(wide.first?.0)
        let narrowID = narrow.first?.0 ?? wideID
        let expected: [String: SymbolID] = [
            "broad": wideID, "broadNonNull": wideID, "broadAlias": wideID,
            "narrow": narrowID, "narrowAlias": narrowID, "nullAddress": wideID
        ]
        var checked = 0
        for decl in ast.sortedFiles.flatMap(\.topLevelDecls) {
            guard case let .funDecl(function) = ast.arena.decl(decl),
                  let id = expected[ctx.interner.resolve(function.name)],
                  case let .expr(expr, _) = function.body else { continue }
            let chosen = sema.bindings.callBinding(for: expr)?.chosenCallee
            func details(_ value: SymbolID?) -> String {
                guard let value, let symbol = sema.symbols.symbol(value) else { return "nil" }
                let name = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
                let signature = sema.symbols.functionSignature(for: value)
                return "id=\(value.rawValue) fq=\(name) flags=\(symbol.flags.rawValue) link=\(String(describing: sema.symbols.externalLinkName(for: value))) bounds=\(String(describing: signature?.typeParameterUpperBoundsList)) receiver=\(String(describing: signature?.receiverType))"
            }
            let functionName = ctx.interner.resolve(function.name)
            #expect(chosen == id,
                    "Wrong bound for \(functionName); chosen \(details(chosen)); expected \(details(id))")
            checked += 1
        }
        #expect(checked == expected.count)
        let integerDecl = try #require(ast.sortedFiles.flatMap(\.topLevelDecls).first { decl in
            guard case let .funDecl(function) = ast.arena.decl(decl) else { return false }
            return ctx.interner.resolve(function.name) == "ordinaryInteger"
        })
        guard case let .funDecl(integerFunction) = ast.arena.decl(integerDecl),
              case let .expr(integerBody, _) = integerFunction.body else {
            Issue.record("Missing integer conversion control")
            return
        }
        #expect(sema.bindings.exprType(for: integerBody) == sema.types.longType)
        if let callee = sema.bindings.callBinding(for: integerBody)?.chosenCallee {
            #expect(sema.symbols.externalLinkName(for: callee) != "kk_cpointer_toLong")
        }
        if let source = narrow.first?.0 {
            #expect(sema.symbols.isSourceBackedSymbol(source))
            #expect(!sema.symbols.isSyntheticStubSymbol(source))
        }
    }

    @Test(arguments: [Mode.source, .artifact, .bare, .legacyArtifact])
    func nullableAddressExtensionUsesItsImportedName(mode: Mode) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = try makeLibraryIfNeeded(in: directory, mode: mode)
        let path = "/virtual/nullable-address-alias.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, stdlibLibraryPath: library)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            package client
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.IntVar
            import kotlinx.cinterop.toLong as address
            fun aliased(x: CPointer<IntVar>?): Long = x.address()
            fun unimported(x: CPointer<IntVar>?): Long = x.toLong()
            class Item { fun toLong(): String = "member" }
            fun ordinary(x: Item): String = x.toLong()
            """.utf8))
        if !mode.importsArtifact { try addSources(to: ctx, mode: mode) }
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        let conversion = try #require(ctx.symbol("kotlinx.cinterop.toLong"))
        let member = try #require(ctx.symbol("client.Item.toLong"))
        let expected: [String: SymbolID?] = [
            "aliased": conversion,
            "unimported": mode.hasAuthoredSource ? nil : conversion,
            "ordinary": member,
        ]
        var checked = 0
        for decl in ast.sortedFiles.flatMap(\.topLevelDecls) {
            guard case let .funDecl(function) = ast.arena.decl(decl),
                  let symbol = expected[ctx.interner.resolve(function.name)],
                  case let .expr(body, _) = function.body else { continue }
            #expect(sema.bindings.callBinding(for: body)?.chosenCallee == symbol)
            checked += 1
        }
        #expect(checked == expected.count)
        #expect(errors.map(\.code) == (mode.hasAuthoredSource ? ["KSWIFTK-SEMA-0024"] : []))
    }
}
