@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import TestStdlibCache
import Foundation

@Suite
struct NativeWorkerNominalTests {
    @Test
    func nativeConcurrentBootstrapKeepsNominalRegistrationOrder() throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols

        let previousIndex = BundledSyntheticStubRegistration.bundledIndex
        let previousTypes = BundledSyntheticStubRegistration.types
        let previousSkippedCount = BundledSyntheticStubRegistration.skippedCount
        defer {
            BundledSyntheticStubRegistration.bundledIndex = previousIndex
            BundledSyntheticStubRegistration.types = previousTypes
            BundledSyntheticStubRegistration.skippedCount = previousSkippedCount
        }
        BundledSyntheticStubRegistration.bundledIndex = .empty
        BundledSyntheticStubRegistration.types = types
        BundledSyntheticStubRegistration.skippedCount = 0

        let paths = [
            ["kotlin", "native", "internal", "NativePtr"],
            ["kotlin", "native", "concurrent", "Continuation0"],
            ["kotlin", "native", "concurrent", "Continuation1"],
            ["kotlin", "native", "concurrent", "Continuation2"],
            ["kotlin", "native", "concurrent", "Worker"],
            ["kotlin", "native", "concurrent", "Future"],
            ["kotlin", "native", "concurrent", "ObsoleteWorkersApi"],
        ]
        var previousIDs: [SymbolID] = []
        for _ in 0 ..< 2 {
            phase.registerSyntheticNativeConcurrentStubs(symbols: symbols, types: types, interner: interner)
            var ids: [SymbolID] = []
            for path in paths {
                let candidates = symbols.lookupAll(fqName: path.map(interner.intern))
                try #require(candidates.count == 1)
                let id = try #require(candidates.first)
                let info = try #require(symbols.symbol(id))
                #expect(info.kind == (path.last == "ObsoleteWorkersApi" ? .annotationClass : .class))
                #expect(info.flags.contains(.synthetic))
                ids.append(id)
            }
            #expect(ids.map(\.rawValue) == ids.map(\.rawValue).sorted())
            if !previousIDs.isEmpty {
                #expect(ids == previousIDs)
            }
            previousIDs = ids
            for arity in 0 ..< 3 {
                #expect(types.nominalTypeParameterSymbols(for: ids[arity + 1]).count == arity)
            }
            #expect(symbols.valueClassUnderlyingType(for: ids[4]) == types.intType)
            #expect(symbols.valueClassUnderlyingType(for: ids[5]) == types.intType)
            for absent in ["FreezingException", "ThreadLocal"] {
                let path = ["kotlin", "native", "concurrent", absent].map(interner.intern)
                #expect(symbols.lookupAll(fqName: path).isEmpty)
            }
        }
    }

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
        let propertyPath = name + [context.interner.intern("isTerminated")]
        let properties = symbols.lookupAll(fqName: propertyPath)
        try #require(properties.count == 1)
        let property = try #require(properties.first)
        let propertyInfo = try #require(symbols.symbol(property))
        #expect(propertyInfo.kind == .property)
        #expect(propertyInfo.visibility == .public)
        #expect(propertyInfo.fqName == propertyPath)
        #expect(propertyInfo.flags.contains(.synthetic))
        #expect(symbols.parentSymbol(for: property) == worker)
        #expect(symbols.isSyntheticStubSymbol(property))
        #expect(symbols.propertyType(for: property) == sema.types.booleanType)
        #expect(symbols.externalLinkName(for: property)?.isEmpty == false)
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

@Suite
struct NativeThreadLocalSourceOwnershipTests {
    @Test func noStdlibDoesNotInventThreadLocalAnnotation() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "native", "concurrent", "ThreadLocal"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }

    @Test func sourceAnnotationStillMarksKIRThreadLocalStorage() throws {
        let ctx = makeContextFromSource("""
        package fixture
        import kotlin.native.concurrent.ThreadLocal

        @ThreadLocal
        var isolated: Any? = null
        var ordinary: Any? = null
        """)
        let source = try #require(BundledStdlib.collectBundledStdlibSources().first {
            $0.path == "__bundled_kotlin/native/concurrent/Annotations.kt"
        })
        _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "native", "concurrent", "ThreadLocal"].map(ctx.interner.intern)
        let annotations = sema.symbols.lookupAll(fqName: fqName)
        #expect(annotations.count == 1)
        let annotation = try #require(annotations.first)
        let declaration = try #require(sema.symbols.symbol(annotation))
        #expect(declaration.kind == .annotationClass)
        #expect(!declaration.flags.contains(.synthetic))
        let file = try #require(sema.symbols.sourceFileID(for: annotation))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)

        let isolated = try #require(sema.symbols.lookup(fqName: ["fixture", "isolated"].map(ctx.interner.intern)))
        let ordinary = try #require(sema.symbols.lookup(fqName: ["fixture", "ordinary"].map(ctx.interner.intern)))
        let kir = try #require(ctx.kir)
        let globals = kir.arena.declarations.compactMap { declaration -> KIRGlobal? in
            guard case let .global(global) = declaration else { return nil }
            return global
        }
        #expect(globals.first { $0.symbol == isolated }?.isThreadLocal == true)
        #expect(globals.first { $0.symbol == ordinary }?.isThreadLocal == false)
    }
}

extension NativeWorkerNominalTests {
    @Test
    func syntheticContinuationMembersKeepNonDefaultParametersAndNoLink() throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        let packagePath = phase.ensurePackage(path: ["kotlin", "native", "concurrent"], symbols: symbols, interner: interner)
        let packageID = try #require(symbols.lookup(fqName: packagePath))
        var previousIDs: [SymbolID] = []
        for _ in 0 ..< 2 {
            phase.registerNativeConcurrentContinuationTypes(
                packageFQName: packagePath, pkgSymbol: packageID,
                symbols: symbols, types: types, interner: interner
            )
            var ids: [SymbolID] = []
            for arity in 0 ..< 3 {
                let ownerPath = packagePath + [interner.intern("Continuation\(arity)")]
                let owner = try #require(symbols.lookup(fqName: ownerPath))
                let typeParameters = types.nominalTypeParameterSymbols(for: owner)
                try #require(typeParameters.count == arity)
                let ownerType = try #require(symbols.propertyType(for: owner))
                for name in ["dispose", "invoke"] {
                    let path = ownerPath + [interner.intern(name)]
                    let candidates = symbols.lookupAll(fqName: path)
                    try #require(candidates.count == 1)
                    let member = try #require(candidates.first)
                    let info = try #require(symbols.symbol(member))
                    let signature = try #require(symbols.functionSignature(for: member))
                    let count = name == "invoke" ? arity : 0
                    #expect(info.kind == .function)
                    let expectedFlags: SymbolFlags = name == "invoke"
                        ? [.synthetic, .operatorFunction, .overrideMember, .openType]
                        : [.synthetic]
                    #expect(info.flags == expectedFlags)
                    #expect(symbols.externalLinkName(for: member) == nil)
                    #expect(symbols.parentSymbol(for: member) == owner)
                    #expect(signature.receiverType == ownerType)
                    #expect(signature.returnType == types.unitType)
                    #expect(!signature.isSuspend)
                    #expect(signature.typeParameterSymbols == typeParameters)
                    #expect(signature.classTypeParameterCount == arity)
                    #expect(signature.valueParameterHasDefaultValues == Array(repeating: false, count: count))
                    #expect(signature.valueParameterIsVararg == Array(repeating: false, count: count))
                    try #require(signature.parameterTypes.count == count)
                    try #require(signature.valueParameterSymbols.count == count)
                    for (index, param) in signature.valueParameterSymbols.enumerated() {
                        let parameterType = types.make(.typeParam(TypeParamType(
                            symbol: typeParameters[index], nullability: .nonNull
                        )))
                        let parameter = try #require(symbols.symbol(param))
                        #expect(parameter.kind == .valueParameter)
                        #expect(parameter.name == interner.intern("p\(index + 1)"))
                        #expect(parameter.visibility == .private)
                        #expect(parameter.flags == [.synthetic])
                        #expect(symbols.parentSymbol(for: param) == member)
                        #expect(symbols.propertyType(for: param) == parameterType)
                        #expect(signature.parameterTypes[index] == parameterType)
                    }
                    ids.append(member)
                }
            }
            #expect(Set(ids).count == 6)
            if !previousIDs.isEmpty {
                #expect(ids == previousIDs)
            }
            previousIDs = ids
        }
    }
}
