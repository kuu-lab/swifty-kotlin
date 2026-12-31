@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct RangeLiteralEndpointDeclarationTests {
    private static let provider = """
        package kotlin.ranges
        class IntRange(val first: String, val start: Boolean, val step: String)
        class LongRange
        class CharRange
        """

    @Test(arguments: [false, true])
    func normalizedRangeLiteralRequiresDeclaredEndpoint(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("EndpointOwners.kklib")
        let providerPath = "/virtual/endpoint-owner.kt"
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(
                inputs: [providerPath], moduleName: "EndpointOwners", emit: .library,
                outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(Self.provider.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("manifest.json").path))
        }
        func context(_ source: String, bare: Bool = false) -> CompilationContext {
            let path = "/virtual/endpoint-consumer.kt"
            let ctx = CompilerTestSupport.makeCompilationContext(
                inputs: imported || bare ? [path] : [providerPath, path],
                searchPaths: imported && !bare ? [library.path] : [],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            if !imported && !bare {
                _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(Self.provider.utf8))
            }
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
            return ctx
        }
        let invalid = context("""
            package client
            fun a() = (1..3).endInclusive
            fun b() = (1..3).endExclusive
            fun c() = (1L..3L).first
            fun d() = ('a'..'b').last
            fun e() = (1L..3L).step
            """)
        try CompilerTestSupport.runSema(invalid)
        let sema = try #require(invalid.sema)
        let ast = try #require(invalid.ast)
        for name in ["IntRange", "LongRange", "CharRange"] {
            let ownerID = try #require(sema.symbols.lookupNominal(
                fqName: ["kotlin", "ranges", name].map(invalid.interner.intern)
            ))
            let owner = try #require(sema.symbols.symbol(ownerID))
            #expect(owner.kind == .class)
            #expect(sema.symbols.isSourceBackedSymbol(ownerID))
            #expect(owner.flags.contains(.importedLibrary) == imported)
            #expect(!sema.symbols.isImportedStdlibSymbol(ownerID))
            if !imported {
                let file = try #require(sema.symbols.sourceFileID(for: ownerID) ?? owner.declSite?.start.file)
                #expect(invalid.sourceManager.origin(of: file) == .user)
            }
        }
        let expectedNames = ["endInclusive", "endExclusive", "first", "last", "step"]
        let errors = invalid.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == Array(repeating: "KSWIFTK-SEMA-0024", count: expectedNames.count))
        var expectedRanges: Set<SourceRange> = []
        var names: [String] = []
        for (i, expr) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(receiver, name, _, arguments, range) = expr,
                  invalid.sourceManager.path(of: range.start.file) == "/virtual/endpoint-consumer.kt"
            else { continue }
            let id = ExprID(rawValue: Int32(i))
            names.append(invalid.interner.resolve(name))
            expectedRanges.insert(range)
            #expect(arguments.isEmpty)
            #expect(!ast.arena.isExplicitCall(id))
            #expect(sema.bindings.isRangeExpr(receiver))
            #expect(sema.bindings.identifierSymbol(for: id) == nil)
            #expect(sema.bindings.callBinding(for: id) == nil)
            #expect(sema.bindings.exprType(for: id) == sema.types.errorType)
        }
        #expect(names == expectedNames)
        #expect(Set(errors.compactMap(\.primaryRange)) == expectedRanges)

        let valid = context("""
            package client
            import kotlin.ranges.IntRange
            fun a() = (1..3).first
            fun b() = (1..3).start
            fun c() = (1..3).step
            fun d(r: IntRange?) = r?.first
            """)
        try CompilerTestSupport.runSema(valid)
        try #require(!valid.diagnostics.hasError)
        let validSema = try #require(valid.sema)
        let validAST = try #require(valid.ast)
        let expected: [(String, TypeID)] = [
            ("first", validSema.types.stringType), ("start", validSema.types.booleanType),
            ("step", validSema.types.stringType), ("first", validSema.types.makeNullable(validSema.types.stringType)),
        ]
        var seen = 0
        for (i, expr) in validAST.arena.exprs.enumerated() {
            let range: SourceRange
            let name: InternedString
            switch expr {
            case let .memberCall(_, member, _, _, r), let .safeMemberCall(_, member, _, _, r):
                range = r; name = member
            default: continue
            }
            guard valid.sourceManager.path(of: range.start.file) == "/virtual/endpoint-consumer.kt" else { continue }
            try #require(seen < expected.count)
            let (expectedName, expectedType) = expected[seen]
            let id = ExprID(rawValue: Int32(i))
            #expect(valid.interner.resolve(name) == expectedName)
            let chosen = try #require(validSema.bindings.identifierSymbol(for: id))
            #expect(validSema.symbols.symbol(chosen)?.fqName.map(valid.interner.resolve)
                == ["kotlin", "ranges", "IntRange", expectedName])
            #expect(validSema.bindings.exprType(for: id) == expectedType)
            seen += 1
        }
        #expect(seen == expected.count)

        let bare = context("""
            fun a() = (1..3).first
            fun b() = (1L..3L).last
            fun c() = ('a'..'b').first
            fun d() = (1..<3).endExclusive
            """, bare: true)
        try CompilerTestSupport.runSema(bare)
        try #require(!bare.diagnostics.hasError)
        let bareSema = try #require(bare.sema)
        let bareAST = try #require(bare.ast)
        let expectedBare = [bareSema.types.intType, bareSema.types.longType,
                            bareSema.types.charType, bareSema.types.intType]
        var bareSeen = 0
        for (i, expr) in bareAST.arena.exprs.enumerated() {
            guard case let .memberCall(receiver, _, _, _, range) = expr,
                  bare.sourceManager.path(of: range.start.file) == "/virtual/endpoint-consumer.kt"
            else { continue }
            try #require(bareSeen < expectedBare.count)
            let id = ExprID(rawValue: Int32(i))
            #expect(bareSema.bindings.isRangeExpr(receiver))
            #expect(bareSema.bindings.exprType(for: id) == expectedBare[bareSeen])
            #expect(bareSema.bindings.identifierSymbol(for: id) == nil)
            bareSeen += 1
        }
        #expect(bareSeen == expectedBare.count)
    }
}
