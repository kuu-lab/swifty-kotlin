extension DataFlowSemaPhase {
    func registerSyntheticCoroutineStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        bundledIndex: BundledDeclarationIndex = .empty,
        projectsCoroutineContextIsActive: Bool = false,
        jvmImports: (any JVMSemaClasspathAttachment)? = nil,
        isWasmTarget: Bool = false
    ) {
        var context = SyntheticCoroutineRegistryContext(
            symbols: symbols,
            types: types,
            interner: interner,
            bundledIndex: bundledIndex,
            projectsCoroutineContextIsActive: projectsCoroutineContextIsActive,
            jvmImports: jvmImports
        )
        registerCoroutinePackageTree(context: &context)
        registerRestrictsSuspensionResidual(context: &context)
        registerChannelAndFlowPackages(context: &context)
        registerCoreCoroutineTypes(context: &context)
        registerCoroutineNominalTypes(context: &context)
        registerContinuationStubs(context: &context)
        registerFlowCollectMember(context: &context)
        registerSuspendCoroutineUninterceptedOrReturn(context: &context)
        registerCancellationExceptionConstructors(context: &context)
        registerCoroutineLauncherStubs(context: &context)
        registerCoroutineContextHierarchy(context: &context)
        registerCoroutineContextElements(context: &context, isWasmTarget: isWasmTarget)
        registerCoroutineBuilderStubs(context: &context)
        registerCoroutineIntrinsicFunctions(context: &context)
        registerCoroutineContextPlusOperators(context: &context)
        registerCoroutineJobChannelStubs(context: &context)
        registerEmptyCoroutineContextStub(context: &context)
        registerCoroutineTestStubs(context: &context)
        // The Native declarations are excluded from Wasm, where common Sync
        // and Select source still needs these types for semantic analysis.
        if isWasmTarget {
            registerCoroutineSyncStubs(context: &context)
        }
    }

}


struct SyntheticCoroutineRegistryContext {
    let symbols: SymbolTable
    let types: TypeSystem
    let interner: StringInterner
    let bundledIndex: BundledDeclarationIndex
    let projectsCoroutineContextIsActive: Bool
    var jvmImports: (any JVMSemaClasspathAttachment)? = nil

    var kotlinPkg: [InternedString] = []
    var kotlinCoroutinesPkg: [InternedString] = []
    var kotlinCoroutinesIntrinsicsPkg: [InternedString] = []
    var cancellationPkg: [InternedString] = []
    var coroutinesPkg: [InternedString] = []
    var kotlinCoroutinesCancellationPkg: [InternedString] = []
    var channelsPkg: [InternedString] = []
    var flowPkg: [InternedString] = []

    var kotlinCoroutineContextSymbol: SymbolID!
    var kotlinCoroutineContextType: TypeID!
    var kotlinResultSymbol: SymbolID!
    var continuationSymbol: SymbolID!
    var continuationTypeParameterSymbol: SymbolID!
    var continuationTType: TypeID!
    var continuationType: TypeID!
    var continuationInterceptorSymbol: SymbolID!
    var continuationInterceptorType: TypeID!
    var continuationFactoryTypeParamSymbol: SymbolID!
    var continuationFactoryTType: TypeID!

    var throwableSymbol: SymbolID!
    var throwableType: TypeID!
    var exceptionSymbol: SymbolID!
    var exceptionType: TypeID!
    var coroutineScopeSymbol: SymbolID!
    var coroutineScopeType: TypeID!
    var jobSymbol: SymbolID!
    var jobType: TypeID!
    var deferredSymbol: SymbolID!
    var deferredType: TypeID!
    var flowInterfaceSymbol: SymbolID!
    var flowTypeParamSymbol: SymbolID!
    var flowRawType: TypeID!
    var dispatcherSymbol: SymbolID!
    var dispatcherType: TypeID!
    var channelSymbol: SymbolID!
    var channelType: TypeID!
    var channelIteratorSymbol: SymbolID!
    var channelIteratorType: TypeID!
    var coroutineStartSymbol: SymbolID!
    var coroutineStartType: TypeID!
    var cancellationSymbol: SymbolID!
    var cancellationType: TypeID!
    var cancellationIsSourceBacked = false
    var illegalStateExceptionSymbol: SymbolID?
    var rootCancellationSymbol: SymbolID!
    var rootCancellationType: TypeID!
    var coroutineSuspendedType: TypeID!
    var hasBundledSuspendIntrinsic = false

    var coroutineContextSymbol: SymbolID!
    var coroutineContextType: TypeID!
    var coroutineContextFQName: [InternedString] = []
    var coroutineContextElementSymbol: SymbolID!
    var coroutineContextKeySymbol: SymbolID!

    var coroutineExceptionHandlerSymbol: SymbolID!
    var coroutineExceptionHandlerType: TypeID!
    var flowBuilderLambdaType: TypeID!
}
