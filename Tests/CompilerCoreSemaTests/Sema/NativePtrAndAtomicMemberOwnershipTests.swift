@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Test
func nativeConcurrentHandleRequiresItsDeclaration() throws {
    let ctx = makeContextFromSource("""
    import kotlin.native.internal.NativePtr
    fun keep(value: NativePtr) = value
    """, includeStdlib: false, allowDefaultStdlibLibrary: false)
    try runSema(ctx)
    #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-UNRESOLVED-IMPORT" })
    let sema = try #require(ctx.sema)
    let path = ["kotlin", "native", "internal", "NativePtr"].map(ctx.interner.intern)
    #expect(sema.symbols.lookupAll(fqName: path).isEmpty)
    #expect(sema.symbols.lookup(fqName: ["kotlinx", "cinterop", "NativePtr"].map(ctx.interner.intern)) != nil)
}

@Test
func nativeConcurrentHandleUsesItsSourceNominal() throws {
    let path = "native-handle-client.kt"
    let ctx = try makeCompilationContext(inputs: [path], bundledStdlibFiles: ["kotlin/native/internal/NativePtr.kt"])
    let user = """
    @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
    import kotlin.native.internal.NativePtr as ConcurrentHandle
    import kotlinx.cinterop.NativePtr as CInteropHandle
    fun keepConcurrent(value: ConcurrentHandle): ConcurrentHandle = value
    fun keepInterop(value: CInteropHandle): CInteropHandle = value
    """
    _ = ctx.sourceManager.addFile(path: path, contents: Data(user.utf8))
    try runToKIR(ctx)
    #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    let sema = try #require(ctx.sema)
    let concurrentName = ["kotlin", "native", "internal", "NativePtr"].map(ctx.interner.intern)
    let owners = sema.symbols.lookupAll(fqName: concurrentName)
    #expect(owners.count == 1)
    let handle = try #require(owners.first.flatMap(sema.symbols.symbol))
    #expect(handle.kind == .class)
    let file = try #require(handle.declSite?.start.file)
    #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
    #expect(handle.fqName == concurrentName)
    #expect(!handle.flags.contains(.synthetic))
    #expect(sema.types.nominalTypeParameterSymbols(for: handle.id).isEmpty)
    #expect(sema.symbols.annotations(for: handle.id).allSatisfy { $0.annotationFQName == "kotlin.Metadata" })
    let constructors = sema.symbols.lookupAll(fqName: concurrentName + [ctx.interner.intern("<init>")])
    try #require(constructors.count == 1)
    let constructor = try #require(constructors.first)
    #expect(sema.symbols.symbol(constructor)?.visibility == .private)
    #expect(sema.symbols.parentSymbol(for: constructor) == handle.id)
    let cinterop = try #require(sema.symbols.lookup(fqName: ["kotlinx", "cinterop", "NativePtr"].map(ctx.interner.intern)))
    #expect(cinterop != handle.id)
    let concurrentType = sema.types.make(.classType(ClassType(classSymbol: handle.id, nullability: .nonNull)))
    #expect(sema.symbols.functionSignature(for: constructor)?.returnType == concurrentType)
    let interopType = sema.types.make(.classType(ClassType(classSymbol: cinterop, nullability: .nonNull)))
    for (function, type) in [("keepConcurrent", concurrentType), ("keepInterop", interopType)] {
        let id = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(function)]))
        let signature = try #require(sema.symbols.functionSignature(for: id))
        #expect(signature.parameterTypes == [type])
        #expect(signature.returnType == type)
    }
}

#if canImport(Testing)

@Suite(.serialized)
struct AtomicNativePtrMemberScopeTests {
    @Test
    func declaredMembersBeatExtensionsAndImportedAliasesRemainVisible() throws {
        let ctx = try semaContext(from: """
        @file:OptIn(
            kotlin.concurrent.atomics.ExperimentalAtomicApi::class,
            kotlinx.cinterop.ExperimentalForeignApi::class
        )
        package probe
        import kotlin.concurrent.atomics.AtomicNativePtr
        import kotlin.concurrent.atomics.load as legacyLoad
        import kotlin.concurrent.atomics.store as legacyStore
        import kotlin.concurrent.atomics.exchange as legacyExchange
        import kotlin.concurrent.atomics.getAndSet as legacyGetAndSet
        import kotlin.concurrent.atomics.compareAndSet as legacyCompareAndSet
        import kotlin.concurrent.atomics.compareAndExchange as legacyCompareAndExchange
        import kotlin.concurrent.atomics.toString as legacyToString
        import kotlin.concurrent.atomics.fetchAndUpdate
        import kotlin.concurrent.atomics.update as importedUpdate
        import kotlin.concurrent.atomics.updateAndFetch
        import kotlinx.cinterop.NativePtr

        fun AtomicNativePtr.load(): String = "shadow"

        fun members(value: AtomicNativePtr, expected: NativePtr, next: NativePtr) {
            val loaded: NativePtr = value.load()
            value.store(newValue = next)
            val exchanged: NativePtr = value.exchange(newValue = next)
            val previous: NativePtr = value.getAndSet(newValue = loaded)
            val swapped: Boolean = value.compareAndSet(newValue = next, expectedValue = expected)
            val observed: NativePtr = value.compareAndExchange(newValue = expected, expectedValue = previous)
            val text: String = value.toString()
        }

        fun aliases(value: AtomicNativePtr, expected: NativePtr, next: NativePtr) {
            val loaded: NativePtr = value.legacyLoad()
            value.legacyStore(newValue = next)
            val exchanged: NativePtr = value.legacyExchange(newValue = next)
            val previous: NativePtr = value.legacyGetAndSet(newValue = loaded)
            val swapped: Boolean = value.legacyCompareAndSet(newValue = next, expectedValue = expected)
            val observed: NativePtr = value.legacyCompareAndExchange(newValue = expected, expectedValue = previous)
            val text: String = value.legacyToString()
        }

        fun updates(value: AtomicNativePtr) {
            val old: NativePtr = value.fetchAndUpdate { current -> current }
            value.importedUpdate { current -> current }
            val next: NativePtr = value.updateAndFetch { current -> current }
        }
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let pkg = ["kotlin", "concurrent", "atomics"].map(ctx.interner.intern)
        let ownerFQName = pkg + [ctx.interner.intern("AtomicNativePtr")]
        let owner = try #require(sema.symbols.lookup(fqName: ownerFQName))

        func chosenCallee(_ name: String) throws -> SymbolID {
            let call = ast.arena.exprs.indices.lazy.compactMap { index -> ExprID? in
                let expr = ExprID(rawValue: Int32(index))
                guard case let .memberCall(_, callee, _, _, range) = ast.arena.expr(expr),
                      ctx.sourceManager.origin(of: range.start.file) == .user,
                      callee == ctx.interner.intern(name)
                else { return nil }
                return expr
            }.first
            return try #require(call.flatMap { sema.bindings.callBinding(for: $0)?.chosenCallee })
        }

        for (name, alias) in [
            ("load", "legacyLoad"), ("store", "legacyStore"), ("exchange", "legacyExchange"),
            ("getAndSet", "legacyGetAndSet"), ("compareAndSet", "legacyCompareAndSet"),
            ("compareAndExchange", "legacyCompareAndExchange"), ("toString", "legacyToString"),
        ] {
            let member = try chosenCallee(name)
            #expect(sema.symbols.parentSymbol(for: member) == owner)
            #expect(sema.symbols.symbol(member)?.fqName == ownerFQName + [ctx.interner.intern(name)])
            #expect(sema.symbols.isSourceBackedSymbol(member))
            let wrapper = try chosenCallee(alias)
            #expect(wrapper != member)
            #expect(sema.symbols.symbol(wrapper)?.fqName == pkg + [ctx.interner.intern(name)])
            #expect(sema.symbols.isSourceBackedSymbol(wrapper))
        }

        for (visibleName, declaration) in [
            ("fetchAndUpdate", "fetchAndUpdate"),
            ("importedUpdate", "update"),
            ("updateAndFetch", "updateAndFetch"),
        ] {
            let extensionSymbol = try chosenCallee(visibleName)
            #expect(sema.symbols.symbol(extensionSymbol)?.fqName == pkg + [ctx.interner.intern(declaration)])
            #expect(sema.symbols.isSourceBackedSymbol(extensionSymbol))
        }
    }

    @Test
    func trueUpdateExtensionsRequireImportAndMemberParameterLabelsAreChecked() throws {
        let ctx = try semaContext(from: ["""
        @file:OptIn(
            kotlin.concurrent.atomics.ExperimentalAtomicApi::class,
            kotlinx.cinterop.ExperimentalForeignApi::class
        )
        package probe
        import kotlin.concurrent.atomics.AtomicNativePtr
        import kotlinx.cinterop.NativePtr

        fun missingImports(value: AtomicNativePtr) {
            value.fetchAndUpdate { current -> current }
            value.update { current -> current }
            value.updateAndFetch { current -> current }
        }
        fun wrongLabel(value: AtomicNativePtr, replacement: NativePtr) {
            value.store(value = replacement)
        }
        """, """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        package probe
        import kotlin.concurrent.atomics.AtomicNativePtr
        import kotlinx.cinterop.NativePtr
        fun noOptIn(value: AtomicNativePtr): NativePtr = value.load()
        """], expecting: [
            .error("KSWIFTK-SEMA-0024", containing: "'fetchAndUpdate'"),
            .error("KSWIFTK-SEMA-0024", containing: "'update'"),
            .error("KSWIFTK-SEMA-0024", containing: "'updateAndFetch'"),
            .error("KSWIFTK-SEMA-0002"),
            .error("KSWIFTK-SEMA-OPT-IN", containing: "ExperimentalAtomicApi", count: 2),
        ], includeStdlib: true)
        for name in ["fetchAndUpdate", "update", "updateAndFetch"] {
            #expect(ctx.errorDiagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0024" && $0.message.contains(name)
            })
        }
        #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
    }
}
#endif
