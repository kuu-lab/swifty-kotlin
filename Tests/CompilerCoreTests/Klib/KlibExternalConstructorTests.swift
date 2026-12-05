@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct KlibExternalConstructorTests {
    @Test
    func selectsArgumentStorageInSerializationOrder() {
        #expect(LeanParser.klibConstructorArgumentStorage(hasCurrent: true, hasPre240: false) == .current)
        #expect(LeanParser.klibConstructorArgumentStorage(hasCurrent: true, hasPre240: true) == .current)
        #expect(LeanParser.klibConstructorArgumentStorage(hasCurrent: false, hasPre240: true) == .pre240)
        #expect(LeanParser.klibConstructorArgumentStorage(hasCurrent: false, hasPre240: false) == .regular)
    }

    @Test
    func selectsOnlyAnApplicableSingleton() {
        typealias Compatibility = LeanParser.KlibConstructorCompatibility
        let arities: [Int?] = [nil, 1, 2, 2, 2]
        let rows: [[Compatibility]] = [[], [.subtype], [.unknown, .mismatch], [.subtype, .unknown], [.mismatch, .subtype]]
        let result = LeanParser.klibExternalConstructorOverload(
            argumentCount: 2, candidateCount: arities.count,
            arity: { arities[$0] },
            compatibility: { candidate, argument in
                #expect(arities[candidate] == 2)
                return rows[candidate][argument]
            }
        )
        #expect(result == 3)
        #expect(LeanParser.klibExternalConstructorOverload(
            argumentCount: 0, candidateCount: 1, arity: { _ in 0 },
            compatibility: { _, _ in .mismatch }
        ) == 0)
        #expect(LeanParser.klibExternalConstructorOverload(
            argumentCount: 0, candidateCount: 1, arity: { _ in nil },
            compatibility: { _, _ in .unknown }
        ) == nil)
        #expect(LeanParser.klibExternalConstructorOverload(
            argumentCount: 1, candidateCount: 2, arity: { _ in 1 },
            compatibility: { candidate, _ in candidate == 0 ? .subtype : .unknown }
        ) == nil)
    }

    @Test
    func lowersExternalCallsFromSeparateNativeKlibs() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Kotlin2_4_21/ExternalConstructors")
        let paths = ["calls", "declarations"].map { fixtures.appendingPathComponent("\($0).klib").path }
        try withTemporaryFile(contents: "fun main() {}") { source in
            let ctx = makeCompilationContext(inputs: [source], searchPaths: paths, includeStdlib: false)
            try runToKIR(ctx)
            #expect(ctx.errorDiagnostics.isEmpty)
            #expect(ctx.diagnosticsWithCode("KSWIFTK-LIB-0029").isEmpty)
            let sema = try #require(ctx.sema)
            let kir = try #require(ctx.kir)
            #expect(sema.klibModules.map(\.uniqueName) == ["klibexternal-declarations", "klibexternal-calls"])

            func constructors(_ name: String) -> [SymbolID] {
                sema.symbols.lookupAll(fqName: ["klibexternal", "declarations", name, "<init>"].map(ctx.interner.intern))
            }

            func emittedConstructor(_ from: String) throws -> SymbolID {
                let function = try #require(sema.symbols.lookup(
                    fqName: ["klibexternal", "calls", from].map(ctx.interner.intern)
                ))
                let body = try #require(kir.arena.function(for: function)).body
                let targets = body.compactMap { instruction -> SymbolID? in
                    guard case .call(let symbol, let callee, _, _, _, _, _, _) = instruction,
                          ctx.interner.resolve(callee) == "<init>" else { return nil }
                    return symbol
                }
                #expect(targets.count == 1, "Expected one constructor call in \(from)")
                return try #require(targets.first)
            }

            let unique = constructors("Unique")
            #expect(unique.count == 3)
            let int = try emittedConstructor("makeInt")
            let string = try emittedConstructor("makeString")
            #expect(unique.contains(int))
            #expect(unique.contains(string))
            #expect(sema.symbols.functionSignature(for: int)?.parameterTypes == [sema.types.intType])
            #expect(sema.symbols.functionSignature(for: string)?.parameterTypes == [sema.types.stringType])

            let ambiguous = constructors("Ambiguous")
            let caller = try #require(sema.symbols.lookup(
                fqName: ["klibexternal", "calls", "makeAmbiguous"].map(ctx.interner.intern)
            ))
            let argument = try #require(sema.symbols.functionSignature(for: caller)?.parameterTypes.first)
            let applicable = ambiguous.filter {
                guard let parameters = sema.symbols.functionSignature(for: $0)?.parameterTypes,
                      parameters.count == 1 else { return false }
                return sema.types.isSubtype(argument, parameters[0])
            }
            #expect(applicable.count == 2)
            let fallback = try #require(ambiguous.first)
            #expect(!applicable.contains(fallback))
            #expect(try emittedConstructor("makeAmbiguous") == fallback)
        }
    }
}
