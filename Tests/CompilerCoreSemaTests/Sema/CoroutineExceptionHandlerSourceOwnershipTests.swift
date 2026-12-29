@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CoroutineExceptionHandlerSourceOwnershipTests {
    @Test
    func bootstrapContextAndContinuationNominalTypesRetainTheirShapes() throws {
        let previousIndex = BundledSyntheticStubRegistration.bundledIndex
        let previousTypes = BundledSyntheticStubRegistration.types
        let previousSkippedCount = BundledSyntheticStubRegistration.skippedCount
        defer {
            BundledSyntheticStubRegistration.bundledIndex = previousIndex
            BundledSyntheticStubRegistration.types = previousTypes
            BundledSyntheticStubRegistration.skippedCount = previousSkippedCount
        }
        for hasSourceEmpty in [false, true] {
            let phase = DataFlowSemaPhase()
            let symbols = SymbolTable()
            let types = TypeSystem()
            let interner = StringInterner()
            types.symbolTable = symbols
            let emptyPath = ["kotlin", "coroutines", "EmptyCoroutineContext"].map(interner.intern)
            let index = hasSourceEmpty ? BundledDeclarationIndex(keys: [
                BundledMemberKey(ownerFQName: emptyPath, name: interner.intern("fold"), arity: 2),
            ]) : .empty
            BundledSyntheticStubRegistration.bundledIndex = index
            BundledSyntheticStubRegistration.types = types
            BundledSyntheticStubRegistration.skippedCount = 0
            var context = SyntheticCoroutineRegistryContext(
                symbols: symbols, types: types, interner: interner,
                bundledIndex: index, projectsCoroutineContextIsActive: false
            )
            phase.registerCoroutinePackageTree(context: &context)
            phase.registerChannelAndFlowPackages(context: &context)
            phase.registerCoreCoroutineTypes(context: &context)
            phase.registerCoroutineNominalTypes(context: &context)
            var previousTypesInOrder: [TypeID] = []
            for _ in 0 ..< 2 {
                phase.registerContinuationStubs(context: &context)
                phase.registerCoroutineContextHierarchy(context: &context)
                phase.registerCoroutineContextElements(context: &context)
                phase.registerEmptyCoroutineContextStub(context: &context)
                let rootCancellation = try #require(context.rootCancellationSymbol)
                let coroutineContext = try #require(context.coroutineContextSymbol)
                let element = try #require(context.coroutineContextElementSymbol)
                let handler = try #require(context.coroutineExceptionHandlerSymbol)
                let key = try #require(symbols.companionObjectSymbol(for: handler))
                #expect(symbols.parentSymbol(for: key) == handler)
                #expect(symbols.directSupertypes(for: handler) == [element, coroutineContext])
                var ids = [rootCancellation, coroutineContext, element, handler, key]
                if hasSourceEmpty {
                    #expect(symbols.lookupAll(fqName: emptyPath).isEmpty)
                } else {
                    let empty = try #require(symbols.lookup(fqName: emptyPath))
                    #expect(symbols.directSupertypes(for: empty) == [coroutineContext])
                    ids.append(empty)
                }
                var actualTypes: [TypeID] = []
                for id in ids {
                    let type = try #require(symbols.propertyType(for: id))
                    #expect(type == types.make(.classType(ClassType(
                        classSymbol: id, args: [], nullability: .nonNull
                    ))))
                    actualTypes.append(type)
                }
                #expect(Set(actualTypes).count == (hasSourceEmpty ? 5 : 6))
                #expect(context.rootCancellationType == actualTypes[0])
                #expect(context.coroutineContextType == actualTypes[1])
                #expect(context.coroutineExceptionHandlerType == actualTypes[3])
                if !previousTypesInOrder.isEmpty {
                    #expect(actualTypes == previousTypesInOrder)
                }
                previousTypesInOrder = actualTypes
            }
        }
    }

    @Test func noStdlibDoesNotInventInternalExceptionHandler() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "coroutines", "handleCoroutineException"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }

    @Test func sourceHandlerPreservesNamedArgumentsAndRuntimeABI() throws {
        let ctx = makeContextFromSource("""
        import kotlin.coroutines.CoroutineContext
        import kotlinx.coroutines.InternalCoroutinesApi
        import kotlinx.coroutines.handleCoroutineException

        @OptIn(InternalCoroutinesApi::class)
        fun report(ctx: CoroutineContext, error: Throwable) {
            handleCoroutineException(context = ctx, exception = error)
        }
        """)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["__bundled_kotlinx/coroutines/Annotations.kt",
                     "__bundled_kotlin/internal/Annotations.kt",
                     "__bundled_kotlinx/coroutines/CoroutineExceptionHandlerApi.kt"] {
            let source = try #require(sources.first { $0.path == path })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "coroutines", "handleCoroutineException"].map(ctx.interner.intern)
        let declarations = sema.symbols.lookupAll(fqName: fqName)
        #expect(declarations.count == 1)
        let symbol = try #require(declarations.first)
        #expect(!sema.symbols.isSyntheticStubSymbol(symbol))
        let file = try #require(sema.symbols.sourceFileID(for: symbol))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        let signature = try #require(sema.symbols.functionSignature(for: symbol))
        #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve)
                == ["context", "exception"])
        #expect(signature.returnType == sema.types.unitType)
        #expect(sema.symbols.externalLinkName(for: symbol) == "kk_handle_coroutine_exception")
    }
}
