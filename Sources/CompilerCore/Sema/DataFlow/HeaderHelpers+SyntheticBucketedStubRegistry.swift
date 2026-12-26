import Foundation

private struct SyntheticStubRegistryEntry {
    let name: String
    let register: (DataFlowSemaPhase, SymbolTable, TypeSystem, StringInterner) -> Void
}

struct SyntheticDelegateStubRegistryContext {
    let kotlinPkg: [InternedString]
    let bundledIndex: BundledDeclarationIndex
    let importedStdlibTopLevelFunctionExtension: ((BundledMemberKey) -> Bool)?
    let nativeSourceIndex: BundledDeclarationIndex
    let skipStats: SyntheticStubSkipStatsCollector
    let projectsCoroutineContextIsActive: Bool
    let isJVMTarget: Bool
}

private struct SyntheticDelegateStubRegistryEntry {
    let name: String
    let register: (
        DataFlowSemaPhase,
        SymbolTable,
        TypeSystem,
        StringInterner,
        SyntheticDelegateStubRegistryContext
    ) -> Void
}

private func delegateStubRegistryEntries() -> [SyntheticDelegateStubRegistryEntry] {
    [
        SyntheticDelegateStubRegistryEntry(name: "Any") { phase, symbols, types, interner, context in
            phase.registerSyntheticAnyStub(symbols: symbols, types: types, interner: interner, kotlinPkg: context.kotlinPkg)
        },
        SyntheticDelegateStubRegistryEntry(name: "PropertyInterfaces") { phase, symbols, types, interner, context in
            phase.registerSyntheticPropertyInterfaceStubs(
                symbols: symbols,
                types: types,
                interner: interner,
                bundledIndex: context.bundledIndex
            )
        },
        SyntheticDelegateStubRegistryEntry(name: "Collections") { phase, symbols, types, interner, context in
            phase.registerSyntheticCollectionStubs(
                symbols: symbols,
                types: types,
                interner: interner,
                bundledIndex: context.bundledIndex,
                importedStdlibTopLevelFunctionExtension: context.importedStdlibTopLevelFunctionExtension,
                skipStats: context.skipStats,
                isJVMTarget: context.isJVMTarget
            )
        },
        SyntheticDelegateStubRegistryEntry(name: "KClassBootstrapProperties") { phase, symbols, types, interner, context in
            phase.registerBootstrapKClassConstructors(
                symbols: symbols, types: types, interner: interner, bundledIndex: context.bundledIndex
            )
        },
        SyntheticDelegateStubRegistryEntry(name: "KFunctionParametersPatch") { phase, symbols, types, interner, _ in
            phase.patchKFunctionParametersType(symbols: symbols, types: types, interner: interner)
        },
        SyntheticDelegateStubRegistryEntry(name: "KTypeParameterUpperBoundsPatch") { phase, symbols, types, interner, _ in
        },
        SyntheticDelegateStubRegistryEntry(name: "Comparable") { phase, symbols, types, interner, _ in
            if types.comparableInterfaceSymbol == nil {
                phase.registerSyntheticComparableStub(symbols: symbols, types: types, interner: interner)
            }
        },
        SyntheticDelegateStubRegistryEntry(name: "String") { phase, symbols, types, interner, context in
            phase.registerSyntheticStringStubs(symbols: symbols, types: types, interner: interner, isJVMTarget: context.isJVMTarget)
        },
        SyntheticDelegateStubRegistryEntry(name: "Char") { phase, symbols, types, interner, _ in
            phase.registerSyntheticCharStubs(symbols: symbols, types: types, interner: interner)
        },
        SyntheticDelegateStubRegistryEntry(name: "PrimitiveCompanionAnchors") { phase, symbols, types, interner, _ in
            phase.registerSyntheticPrimitiveCompanionAnchors(symbols: symbols, interner: interner)
        },
        SyntheticDelegateStubRegistryEntry(name: "Coroutine") { phase, symbols, types, interner, context in
            phase.registerSyntheticCoroutineStubs(
                symbols: symbols,
                types: types,
                interner: interner,
                bundledIndex: context.bundledIndex,
                projectsCoroutineContextIsActive: context.projectsCoroutineContextIsActive
            )
        },
        SyntheticDelegateStubRegistryEntry(name: "Exception") { phase, symbols, types, interner, context in
            phase.registerSyntheticExceptionStubs(
                symbols: symbols,
                types: types,
                interner: interner,
                kotlinPkg: context.kotlinPkg,
                nativeSourceIndex: context.nativeSourceIndex
            )
        },
        SyntheticDelegateStubRegistryEntry(name: "Duration") { phase, symbols, types, interner, _ in
            phase.registerSyntheticDurationStubs(symbols: symbols, interner: interner)
        },
        SyntheticDelegateStubRegistryEntry(name: "InstantRuntimeBridges") { phase, symbols, types, interner, context in
            phase.registerSyntheticInstantStubs(
                symbols: symbols, types: types, interner: interner, bundledIndex: context.bundledIndex
            )
        },
        SyntheticDelegateStubRegistryEntry(name: "ExperimentalTimeAnchors") { phase, symbols, types, interner, context in
            phase.registerSyntheticExperimentalTimeStubs(symbols: symbols, types: types, interner: interner, bundledIndex: context.bundledIndex)
        },
        SyntheticDelegateStubRegistryEntry(name: "NativePlatformFallbacks") { phase, symbols, types, interner, context in
            phase.registerSyntheticNativePlatformStubs(
                symbols: symbols,
                types: types,
                interner: interner,
                bundledIndex: context.bundledIndex
            )
        },
        SyntheticDelegateStubRegistryEntry(name: "FunctionTypes") { phase, symbols, types, interner, _ in
            phase.registerSyntheticFunctionTypes(symbols: symbols, types: types, interner: interner)
        },
        SyntheticDelegateStubRegistryEntry(name: "KPropertyFunctionSupertypePatch") { phase, symbols, types, interner, context in
            guard !context.bundledIndex.contains(
                ownerFQName: context.kotlinPkg + [interner.intern("reflect"), interner.intern("KProperty0")],
                name: interner.intern("get"),
                arity: 0
            ) else { return }
            phase.patchKPropertyFunctionSupertypes(symbols: symbols, types: types, interner: interner)
        },
        SyntheticDelegateStubRegistryEntry(name: "KMutableProperty0FunctionSupertypePatch") { phase, symbols, types, interner, context in
            guard !context.bundledIndex.contains(
                ownerFQName: context.kotlinPkg + [interner.intern("reflect"), interner.intern("KProperty0")],
                name: interner.intern("get"),
                arity: 0
            ) else { return }
            phase.patchKMutableProperty0FunctionSupertype(symbols: symbols, types: types, interner: interner)
        },
        SyntheticDelegateStubRegistryEntry(name: "KMutableProperty1FunctionSupertypePatch") { phase, symbols, types, interner, context in
            guard !context.bundledIndex.contains(
                ownerFQName: context.kotlinPkg + [interner.intern("reflect"), interner.intern("KProperty0")],
                name: interner.intern("get"),
                arity: 0
            ) else { return }
            phase.patchKMutableProperty1FunctionSupertype(symbols: symbols, types: types, interner: interner)
        },
        SyntheticDelegateStubRegistryEntry(name: "JavaIOStream") { phase, symbols, types, interner, context in
            phase.registerSyntheticJavaIOStreamStubs(
                symbols: symbols, types: types, interner: interner,
                isJVMTarget: context.isJVMTarget, bundledIndex: context.bundledIndex
            )
        },
        SyntheticDelegateStubRegistryEntry(name: "Coercion") { phase, symbols, types, interner, context in
            phase.registerSyntheticCoercionStubs(
                symbols: symbols,
                types: types,
                interner: interner,
                nativeSourceIndex: context.nativeSourceIndex
            )
        },
        SyntheticDelegateStubRegistryEntry(name: "ExtendedStdlibBuckets") { phase, symbols, types, interner, context in
            phase.registerSyntheticBucketedExtendedStdlibStubs(symbols: symbols, types: types, interner: interner, isJVMTarget: context.isJVMTarget)
        },
    ]
}

private func extendedStdlibRegistryEntries(isJVMTarget: Bool) -> [SyntheticStubRegistryEntry] {
    [
        SyntheticStubRegistryEntry(name: "Enum") { phase, symbols, types, interner in
            phase.registerSyntheticEnumStubs(symbols: symbols, types: types, interner: interner)
        },
        SyntheticStubRegistryEntry(name: "Atomic") { phase, symbols, types, interner in
            phase.registerSyntheticAtomicResidualStubs(symbols: symbols, types: types, interner: interner, isJVMTarget: isJVMTarget)
        },
        SyntheticStubRegistryEntry(name: "KotlinAnnotation") { phase, symbols, types, interner in
            phase.registerSyntheticKotlinAnnotationStubs(symbols: symbols, types: types, interner: interner)
        },
        SyntheticStubRegistryEntry(name: "NativeInterop") { phase, symbols, types, interner in
            phase.registerSyntheticNativeInteropStubs(symbols: symbols, types: types, interner: interner)
        },
        SyntheticStubRegistryEntry(name: "CoroutineIntrinsics") { phase, symbols, types, interner in
            phase.registerSyntheticCoroutineIntrinsicsStubs(symbols: symbols, types: types, interner: interner)
        },
        SyntheticStubRegistryEntry(name: "NativeRefRuntime") { phase, symbols, types, interner in
            phase.registerSyntheticNativeRefRuntimeStubs(symbols: symbols, types: types, interner: interner)
        },
        SyntheticStubRegistryEntry(name: "NativeConcurrent") { phase, symbols, types, interner in
            phase.registerSyntheticNativeConcurrentStubs(symbols: symbols, types: types, interner: interner)
        },
        SyntheticStubRegistryEntry(name: "ExperimentalMarker") { phase, symbols, _, interner in
            phase.registerSyntheticExperimentalMarkerStubs(symbols: symbols, interner: interner)
        },
    ]
}

extension DataFlowSemaPhase {
    func registerSyntheticDelegateRegistryStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        context: SyntheticDelegateStubRegistryContext
    ) {
        let stubTrace = ProcessInfo.processInfo.environment["KSWIFTK_DEBUG_STUB_TRACE"] == "1"
        for entry in delegateStubRegistryEntries() {
            if stubTrace {
                FileHandle.standardError.write(Data("STUBENTRY \(entry.name)\n".utf8))
            }
            entry.register(self, symbols, types, interner, context)
        }
        if stubTrace {
            FileHandle.standardError.write(Data("STUBEND delegate\n".utf8))
        }
    }

    func registerSyntheticBucketedExtendedStdlibStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        isJVMTarget: Bool
    ) {
        let stubTrace = ProcessInfo.processInfo.environment["KSWIFTK_DEBUG_STUB_TRACE"] == "1"
        for entry in extendedStdlibRegistryEntries(isJVMTarget: isJVMTarget) {
            if stubTrace {
                FileHandle.standardError.write(Data("STUBENTRY ext.\(entry.name)\n".utf8))
            }
            entry.register(self, symbols, types, interner)
        }
        if stubTrace {
            FileHandle.standardError.write(Data("STUBENTRY ext.MemoryModelEnumMembers\n".utf8))
        }
        registerSyntheticMemoryModelEnumMembers(
            symbols: symbols,
            types: types,
            interner: interner
        )
        if stubTrace {
            FileHandle.standardError.write(Data("STUBEND ext\n".utf8))
        }
    }
}
