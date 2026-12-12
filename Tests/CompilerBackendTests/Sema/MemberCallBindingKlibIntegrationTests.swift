#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct MemberCallBindingKlibIntegrationTests {
    @Test
    func prefersImportedMemberWhenSourceAndKlibDeclarationsCoexist() throws {
        let librarySource = """
            package memberbinding

            interface Catalog<T> {
                fun append(value: T): Int
            }
            """
        let libraryBase = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).path
        let libraryPath = libraryBase + ".kklib"
        defer { try? FileManager.default.removeItem(atPath: libraryPath) }
        try withTemporaryFile(contents: librarySource) { librarySourcePath in
            let library = CompilerTestSupport.makeCompilationContext(
                inputs: [librarySourcePath],
                moduleName: "MemberBindingLibrary",
                emit: .library,
                outputPath: libraryBase,
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            try CompilerTestSupport.runToKIR(library)
            try LoweringPhase().run(library)
            try CodegenPhase().run(library)

            try withTemporaryFile(contents: """
                package memberbinding

                interface Catalog<T> {
                    fun append(value: Marker): Int
                }

                class Marker
                fun use(catalog: Catalog<Int>, value: Int) {}
                """) { sourcePath in
                let context = CompilerTestSupport.makeCompilationContext(
                    inputs: [sourcePath],
                    moduleName: "MemberBindingConsumer",
                    searchPaths: [libraryPath],
                    includeStdlib: false,
                    allowDefaultStdlibLibrary: false
                )
                try CompilerTestSupport.runSema(context)
                #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.diagnostics.diagnostics)")
                let sema = try #require(context.sema)
                let ownerName = ["memberbinding", "Catalog"].map(context.interner.intern)
                let ownerIDs = sema.symbols.lookupAll(fqName: ownerName).filter { ownerID in
                    sema.symbols.symbol(ownerID)?.kind == .interface
                }
                let maybeSourceOwner = ownerIDs.first(where: { (ownerID: SymbolID) -> Bool in
                    sema.symbols.symbol(ownerID)?.declSite != nil
                })
                let sourceOwner = try #require(maybeSourceOwner)
                #expect(ownerIDs.contains { sema.symbols.symbol($0)?.declSite == nil })

                let memberIDs = sema.symbols.lookupAll(
                    fqName: ownerName + [context.interner.intern("append")]
                ).filter { candidate in
                    sema.symbols.functionSignature(for: candidate)?.parameterTypes.count == 1
                }
                let importedCandidates = memberIDs.filter { (candidate: SymbolID) -> Bool in
                    sema.symbols.symbol(candidate)?.declSite == nil
                }
                let sourceCandidates = memberIDs.filter { (candidate: SymbolID) -> Bool in
                    sema.symbols.symbol(candidate)?.declSite != nil
                }
                #expect(!importedCandidates.isEmpty)
                #expect(!sourceCandidates.isEmpty)
                let expected = try #require(importedCandidates.min { $0.rawValue < $1.rawValue })
                let expectedSource = try #require(sourceCandidates.min { $0.rawValue < $1.rawValue })
                let markerID = try #require(sema.symbols.lookupAll(fqName: [
                    context.interner.intern("memberbinding"), context.interner.intern("Marker")
                ]).first)
                let markerType = sema.types.make(.classType(ClassType(classSymbol: markerID)))
                let ownerTypeArguments: [TypeArg] = [.invariant(sema.types.intType)]
                let receiverType = sema.types.make(.classType(ClassType(
                    classSymbol: sourceOwner,
                    args: ownerTypeArguments
                )))
                let importedSelection = LeanMemberCallBindingPlanner.select(
                    rootOwner: sourceOwner,
                    nullableReceiver: false,
                    nonNullReceiverType: receiverType,
                    argumentTypes: [sema.types.intType],
                    calleeName: context.interner.intern("append"),
                    sema: sema,
                    interner: context.interner,
                    ownerTypeArguments: ownerTypeArguments
                )
                let sourceSelection = LeanMemberCallBindingPlanner.select(
                    rootOwner: sourceOwner,
                    nullableReceiver: false,
                    nonNullReceiverType: receiverType,
                    argumentTypes: [markerType],
                    calleeName: context.interner.intern("append"),
                    sema: sema,
                    interner: context.interner,
                    ownerTypeArguments: ownerTypeArguments
                )

                #expect(importedSelection == expected)
                #expect(sourceSelection == expectedSource)
            }
        }
    }
}
#endif
