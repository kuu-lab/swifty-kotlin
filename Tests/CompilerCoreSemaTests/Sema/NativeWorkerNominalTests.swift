@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import TestStdlibCache

@Suite
struct NativeWorkerNominalTests {
    @Test(arguments: [false, true])
    func workerAndItsCompanionHaveBundledNominalMetadata(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let context = try semaContext(
            from: ["""
                @file:OptIn(kotlin.native.concurrent.ObsoleteWorkersApi::class)
                import kotlin.native.concurrent.Worker

                fun implicitCompanion(): Worker = Worker.start()
                fun explicitCompanion(companion: Worker.Companion): Worker = companion.start(name = "worker")
                fun terminated(worker: Worker): Boolean = worker.isTerminated
                """],
            includeStdlib: true,
            allowDefaultStdlibLibrary: useArtifact
        )
        #expect(context.errorDiagnostics.isEmpty, "\(context.errorDiagnostics)")
        #expect(!context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("kotlin.native.concurrent.Worker")
        })
        let sema = try #require(context.sema)
        let symbols = sema.symbols
        let workerName = ["kotlin", "native", "concurrent", "Worker"].map(context.interner.intern)
        let worker = try #require(symbols.lookup(fqName: workerName))
        let companion = try #require(symbols.companionObjectSymbol(for: worker))
        #expect(symbols.symbol(worker)?.kind == .class)
        #expect(symbols.symbol(worker)?.flags.contains(.valueType) == true)
        #expect(symbols.valueClassUnderlyingType(for: worker) == sema.types.intType)
        #expect(symbols.symbol(companion)?.kind == .object)
        #expect(symbols.symbol(companion)?.fqName == workerName + [context.interner.intern("Companion")])
        #expect(symbols.parentSymbol(for: companion) == worker)
        let propertyName = workerName + [context.interner.intern("isTerminated")]
        let properties = symbols.lookupAll(fqName: propertyName).filter { symbols.symbol($0)?.kind == .property }
        #expect(properties.count == 1)
        let property = try #require(properties.first)
        #expect(symbols.propertyType(for: property) == sema.types.booleanType)
        if !useArtifact {
            #expect(!symbols.isSyntheticStubSymbol(property))
            #expect(symbols.isSourceBackedSymbol(property))
            let bridgeName = ["kotlin", "native", "concurrent", "__kkWorkerIsTerminated"].map(context.interner.intern)
            let bridge = try #require(symbols.lookup(fqName: bridgeName))
            let signature = try #require(symbols.functionSignature(for: bridge))
            #expect(symbols.symbol(bridge)?.visibility == .private)
            #expect(symbols.externalLinkName(for: bridge) == "kk_worker_is_terminated")
            #expect(signature.returnType == sema.types.intType)
            #expect(signature.parameterTypes.isEmpty)
            try checkHandleConstructors(in: context, source: true)
        }
        if useArtifact {
            #expect(symbols.isImportedStdlibSymbol(property))
            #expect(symbols.isImportedStdlibSymbol(worker))
            #expect(symbols.isImportedStdlibSymbol(companion))
        } else {
            let workerFile = try #require(symbols.symbol(worker)?.declSite?.start.file)
            let companionFile = try #require(symbols.symbol(companion)?.declSite?.start.file)
            #expect(workerFile == companionFile)
            #expect(context.sourceManager.origin(of: workerFile) == .bundledStdlib)
        }
    }

    @Test
    func noStdlibKeepsSyntheticWorkerAndCompanion() throws {
        let context = try semaContext(
            from: """
                @file:OptIn(kotlin.native.concurrent.ObsoleteWorkersApi::class)
                import kotlin.native.concurrent.Worker
                fun keepWorker(worker: Worker): Worker = worker
                fun keepCompanion(companion: Worker.Companion): Worker.Companion = companion
                fun terminated(worker: Worker): Boolean = worker.isTerminated
                """,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        #expect(context.errorDiagnostics.isEmpty, "\(context.errorDiagnostics)")
        let sema = try #require(context.sema)
        let symbols = sema.symbols
        let name = ["kotlin", "native", "concurrent", "Worker"].map(context.interner.intern)
        let worker = try #require(symbols.lookup(fqName: name))
        let companion = try #require(symbols.companionObjectSymbol(for: worker))
        #expect(!symbols.isSourceBackedSymbol(worker))
        #expect(!symbols.isSourceBackedSymbol(companion))
        #expect(symbols.valueClassUnderlyingType(for: worker) == sema.types.intType)
        let property = try #require(symbols.lookup(fqName: name + [context.interner.intern("isTerminated")]))
        #expect(symbols.isSyntheticStubSymbol(property))
        #expect(symbols.propertyType(for: property) == sema.types.booleanType)
        try checkHandleConstructors(in: context, source: false)

    }
    private func checkHandleConstructors(in context: CompilationContext, source: Bool) throws {
        let sema = try #require(context.sema)
        for name in ["Worker", "Future"] {
            let fqName = ["kotlin", "native", "concurrent", name, "<init>"].map(context.interner.intern)
            let matching = sema.symbols.lookupAll(fqName: fqName).filter {
                sema.symbols.symbol($0)?.kind == .constructor &&
                    sema.symbols.functionSignature(for: $0)?.parameterTypes == [sema.types.intType]
            }
            #expect(matching.count == 1)
            let constructor = try #require(matching.first)
            #expect(sema.symbols.isSyntheticStubSymbol(constructor) != source)
            #expect(sema.symbols.symbol(constructor)?.visibility == .internal)
        }
    }

}
