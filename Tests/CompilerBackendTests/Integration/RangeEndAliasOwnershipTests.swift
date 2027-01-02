@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeEndAliasOwnershipTests {
    @Test(arguments: [
        "fun bad() = (1..8).end",
        "fun bad() = (1L..8L).end",
        "fun bad() = ('a'..'z').end",
        "fun bad() = (1u..8u).end",
        "fun bad() = (1uL..8uL).end",
        "fun bad() = (1L..8L step 2L).end",
        "fun bad() = (1..8)?.end",
        "fun bad() { val r = 'a'..'z'; r.end }",
        "fun bad() = (1..8).end()",
    ])
    func nonexistentEndAliasRequiresOrdinaryDeclaration(source: String) throws {
        let ctx = makeContextFromSource(source)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1, "\(source): \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0024", "\(source): \(errors)")
    }

    @Test
    func genuineBareEndpointsKeepTheirExistingGetterABI() throws {
        let ctx = try kirContext(from: """
            fun first(): Int = (1..8).first
            fun start(): Long = (1L..8L).start
            fun last(): Char = ('a'..'z').last
            fun inclusive(): UInt = (1u..8u).endInclusive
            fun exclusive(): Long = (1L..8L).endExclusive
            fun unsignedExclusive(): ULong = (1uL..8uL).endExclusive
            """, includeStdlib: false)
        let kir = try #require(ctx.kir)
        for (name, link) in [
            ("first", "__kk_range_first"), ("start", "__kk_range_first"),
            ("last", "__kk_range_last"), ("inclusive", "__kk_range_last"),
            ("exclusive", "__kk_range_endExclusive"), ("unsignedExclusive", "__kk_range_endExclusive"),
        ] {
            let body = try findKIRFunctionBody(named: name, in: kir, interner: ctx.interner)
            #expect(body.filter {
                guard case let .call(symbol, callee, args, _, _, _, _, _) = $0 else { return false }
                return symbol == nil && ctx.interner.resolve(callee) == link && args.count == 1
            }.count == 1, "\(name)")
        }
    }

    @Test
    func declaredEndPropertyAndFunctionRetainSourceAndArtifactOwnership() throws {
        let declarations = """
            package kotlin.ranges
            class LongRange { val end: String get() = "member" }
            class CharRange
            val CharRange.end: String get() = "extension"
            fun CharRange.end(): String = "call"
            """
        let calls = """
            fun direct(r: LongRange): String = r.end
            fun safe(r: LongRange?): String? = r?.end
            fun ext(r: CharRange): String = r.end
            fun extSafe(r: CharRange?): String? = r?.end
            fun call(r: CharRange): String = r.end()
            class MatcherProbe { fun end(): Int = 7 }
            fun unrelated(r: MatcherProbe): Int = r.end()
            """
        func check(_ ctx: CompilationContext) throws {
            let sema = try #require(ctx.sema)
            let kir = try #require(ctx.kir)
            let interner = ctx.interner
            let member = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "LongRange", "end"].map(interner.intern)))
            let ext = try #require(sema.symbols.lookupAll(fqName: ["kotlin", "ranges", "end"].map(interner.intern)).first {
                sema.symbols.symbol($0)?.kind == .property
            })
            let function = try #require(sema.symbols.lookupAll(fqName: ["kotlin", "ranges", "end"].map(interner.intern)).first {
                sema.symbols.symbol($0)?.kind == .function
            })
            for (name, property) in [("direct", member), ("safe", member), ("ext", ext), ("extSafe", ext)] {
                let getter = sema.symbols.extensionPropertyGetterAccessor(for: property)
                    ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
                let body = try findKIRFunctionBody(named: name, in: kir, interner: interner)
                #expect(sema.symbols.isSourceBackedSymbol(property))
                #expect(body.filter {
                    guard case let .call(symbol, _, args, _, _, _, _, _) = $0 else { return false }
                    return symbol == getter && args.count == 1
                }.count == 1, "\(name)")
                #expect(!extractCallees(from: body, interner: interner).contains("__kk_range_last"), "\(name)")
            }
            let body = try findKIRFunctionBody(named: "call", in: kir, interner: interner)
            #expect(body.contains {
                guard case let .call(symbol, _, args, _, _, _, _, _) = $0 else { return false }
                return symbol == function && args.count == 1
            })
            let unrelated = try #require(sema.symbols.lookupByShortName(interner.intern("end")).first {
                sema.symbols.symbol($0)?.fqName.dropLast().last == interner.intern("MatcherProbe")
            })
            let otherBody = try findKIRFunctionBody(named: "unrelated", in: kir, interner: interner)
            #expect(otherBody.contains {
                guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
                return symbol == unrelated
            })
        }
        try check(kirContext(from: declarations + "\n" + calls, includeStdlib: false))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("RangeEndProject.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let options = CompilerOptions(
                moduleName: "RangeEndProject", inputs: [input], outputPath: library.path,
                emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package client
            import kotlin.ranges.LongRange
            import kotlin.ranges.CharRange
            import kotlin.ranges.end
            """ + "\n" + calls) { input in
            let ctx = makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try check(ctx)
        }
    }
}
