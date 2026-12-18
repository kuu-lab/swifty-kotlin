@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct KlibExternalConstructorTests {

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
