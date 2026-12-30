@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct CanonicalAtomicScalarAliasDelegationTests {
    private let specs: [(owner: String, methods: [String], legacyStoreLabel: String)] = [
        ("AtomicBoolean", ["compareAndExchange", "exchange", "load", "store", "toString"], "value"),
        ("AtomicInt", ["compareAndExchange", "exchange", "fetchAndAdd", "load", "store", "toString"], "newValue"),
        ("AtomicLong", ["compareAndExchange", "exchange", "fetchAndAdd", "load", "store", "toString"], "value"),
    ]
    private func addFixture(to ctx: CompilationContext) throws {
        let bundled = try BundledStdlib.collectBundledStdlibSources()
        let suffixes = ["/internal/Annotations.kt", "/atomics/ExperimentalAtomicApi.kt", "/atomics/Stdlib.kt"]
            + specs.flatMap { owner, _, _ in ["/atomics/\(owner)/\(owner).kt", "/atomics/\(owner)/Stdlib.kt"] }
        for suffix in suffixes {
            let source = try #require(bundled.first { $0.path.hasSuffix(suffix) }, "\(suffix)")
            // Keep byte-identical complete ordinary scalar declarations. The canonical file
            // also contains unrelated generic Array factories which require the full range library.
            let contents: Data
            if suffix == "/atomics/Stdlib.kt" {
                let text = try #require(String(data: source.contents, encoding: .utf8))
                let boundary = try #require(text.range(of: "@kotlin.concurrent.atomics.ExperimentalAtomicApi\n@SinceKotlin(\"2.1\")\n@KsSymbolName(\"kk_atomic_ref_array_new\")"))
                contents = Data(text[..<boundary.lowerBound].utf8)
            } else {
                contents = source.contents
            }
            _ = ctx.sourceManager.addFile(path: source.path, contents: contents, origin: .bundledStdlib)
        }
    }
    private let user = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicBoolean
        import kotlin.concurrent.atomics.AtomicInt
        import kotlin.concurrent.atomics.AtomicLong
        import kotlin.concurrent.atomics.load as aliasLoad
        import kotlin.concurrent.atomics.store as aliasStore
        import kotlin.concurrent.atomics.exchange as aliasExchange
        import kotlin.concurrent.atomics.compareAndExchange as aliasCompare
        import kotlin.concurrent.atomics.fetchAndAdd as aliasFetch
        import kotlin.concurrent.atomics.toString as aliasRender
        fun boolAliases(a: AtomicBoolean): String {
            a.aliasLoad()
            a.aliasStore(value = true)
            a.aliasExchange(newValue = false)
            a.aliasCompare(expectedValue = false, newValue = true)
            a.load()
            a.store(newValue = false)
            return a.aliasRender()
        }
        fun intAliases(a: AtomicInt): String {
            a.aliasLoad()
            a.aliasStore(newValue = 2147483647)
            a.aliasExchange(newValue = -1)
            a.aliasCompare(expectedValue = -1, newValue = 2)
            a.aliasFetch(delta = 1)
            a.load()
            a.store(newValue = 5)
            return a.aliasRender()
        }
        fun longAliases(a: AtomicLong): String {
            a.aliasLoad()
            a.aliasStore(value = 9223372036854775807L)
            a.aliasExchange(newValue = -1L)
            a.aliasCompare(expectedValue = -1L, newValue = 2L)
            a.aliasFetch(delta = 1L)
            a.load()
            a.store(newValue = 5L)
            return a.aliasRender()
        }
        """

    private func assertSourceBodies(_ ctx: CompilationContext) throws {
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let pkg = ["kotlin", "concurrent", "atomics"].map(ctx.interner.intern)
        for (ownerName, methods, storeLabel) in specs {
            let owner = try #require(sema.symbols.lookupNominal(fqName: pkg + [ctx.interner.intern(ownerName)]))
            for method in methods {
                let aliases = sema.symbols.lookupAll(fqName: pkg + [ctx.interner.intern(method)]).filter { id in
                    guard let info = sema.symbols.symbol(id), info.kind == .function, info.visibility == .public,
                          let sig = sema.symbols.functionSignature(for: id), let receiver = sig.receiverType,
                          case let .classType(cls) = sema.types.kind(of: receiver)
                    else { return false }
                    return cls.classSymbol == owner && sema.symbols.isSourceBackedSymbol(id)
                }
                try #require(aliases.count == 1, "\(ownerName).\(method) compatibility extension")
                let alias = try #require(aliases.first)
                let sig = try #require(sema.symbols.functionSignature(for: alias))
                if method == "store" {
                    let parameter = try #require(sig.valueParameterSymbols.first)
                    #expect(sema.symbols.symbol(parameter)?.name == ctx.interner.intern(storeLabel))
                    #expect(sig.returnType == sema.types.unitType)
                }
                let memberName = method == "toString" ? "load" : method
                let member = try #require(sema.symbols.lookupAll(fqName: pkg + [ctx.interner.intern(ownerName), ctx.interner.intern(memberName)]).first {
                    sema.symbols.parentSymbol(for: $0) == owner && sema.symbols.symbol($0)?.kind == .function
                })
                let body = try #require(findAllKIRFunctions(in: kir).first { $0.symbol == alias })
                var memberCalls = 0
                for inst in body.body {
                    guard case let .call(symbol, _, _, _, _, _, _, _) = inst else { continue }
                    if symbol == member { memberCalls += 1 }
                    #expect(symbol != alias, "\(ownerName).\(method) must not recurse into its extension")
                }
                #expect(memberCalls == 1, "\(ownerName).\(method) must delegate once to its ordinary member")
            }
        }
        let duplicateNames = [
            "__kkAtomicBoolCompareAndExchange", "__kkAtomicBoolExchange", "__kkAtomicBoolLoad", "__kkAtomicBoolStore",
            "__kkAtomicIntCompareAndExchange", "__kkAtomicIntExchange", "__kkAtomicIntFetchAndAdd", "__kkAtomicIntLoad", "__kkAtomicIntStore",
            "__kkAtomicLongCompareAndExchange", "__kkAtomicLongExchange", "__kkAtomicLongFetchAndAdd", "__kkAtomicLongLoad", "__kkAtomicLongStore",
        ]
        for name in duplicateNames {
            #expect(sema.symbols.lookupAll(fqName: pkg + [ctx.interner.intern(name)]).isEmpty, "Duplicate private bridge \(name)")
        }
    }

    @Test(arguments: [false, true])
    func ordinaryScalarAliasesPreserveMemberOwnerAndLabels(imported: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("ScalarAliases.kklib")
        if imported {
            let producer = makeCompilationContext(inputs: [], moduleName: "ScalarAliases", emit: .library,
                outputPath: library.path, includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false)
            try addFixture(to: producer)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try assertSourceBodies(producer)
            try CodegenPhase().run(producer)
        }
        let path = "/virtual/scalar-alias-consumer.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .object, includeStdlib: false,
            stdlibLibraryPath: imported ? library.path : nil, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(user.utf8))
        if !imported { try addFixture(to: ctx) }
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        if !imported { try assertSourceBodies(ctx) }
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let pkg = ["kotlin", "concurrent", "atomics"].map(ctx.interner.intern)
        for (visible, declared, count) in [("aliasLoad", "load", 3), ("aliasStore", "store", 3),
            ("aliasExchange", "exchange", 3), ("aliasCompare", "compareAndExchange", 3),
            ("aliasFetch", "fetchAndAdd", 2), ("aliasRender", "toString", 3)] {
            let calls = memberCallExprIDs(named: visible, in: ast, interner: ctx.interner).filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == count)
            for call in calls {
                let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                #expect(sema.symbols.symbol(chosen)?.fqName == pkg + [ctx.interner.intern(declared)])
                #expect(imported ? sema.symbols.isImportedStdlibSymbol(chosen) : sema.symbols.isSourceBackedSymbol(chosen))
            }
        }
        for name in ["load", "store"] {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner).filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 3)
            for call in calls {
                let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                let sig = try #require(sema.symbols.functionSignature(for: chosen))
                let receiver = try #require(sig.receiverType)
                guard case let .classType(cls) = sema.types.kind(of: receiver) else {
                    Issue.record("Expected an ordinary scalar atomic receiver")
                    continue
                }
                #expect(sema.symbols.parentSymbol(for: chosen) == cls.classSymbol)
            }
        }
    }
}
