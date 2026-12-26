@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Test(arguments: [false, true], [false, true])
func nativeNullPointerUsesSourceOrPreservedFallback(hasSource: Bool, hasNominalSource: Bool) throws {
    let ctx = makeCompilationContext(inputs: ["native-null-client.kt"], includeStdlib: false)
    let user = """
    @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
    import kotlinx.cinterop.NativePtr
    import kotlinx.cinterop.nativeNullPtr
    fun nativeNull(): NativePtr = nativeNullPtr()
    fun zeroBits(): Long = nativeNullPtr().toLong()
    """
    _ = ctx.sourceManager.addFile(path: "native-null-client.kt", contents: Data(user.utf8))
    try addNativePointerFixtures(to: ctx, factory: hasSource, nominal: hasNominalSource)
    try runToKIR(ctx)
    #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    let sema = try #require(ctx.sema)
    let candidates = sema.symbols.lookupAll(fqName: ["kotlinx", "cinterop", "nativeNullPtr"].map(ctx.interner.intern))
    let conversions = candidates.filter { sema.symbols.externalLinkName(for: $0) == "kk_native_null_ptr" }
    #expect(conversions.count == 1)
    let selected = try #require(conversions.first.flatMap(sema.symbols.symbol))
    #expect((selected.declSite != nil) == hasSource)
    let signature = try #require(sema.symbols.functionSignature(for: selected.id))
    let nativePtr = try #require(sema.symbols.lookup(fqName: ["kotlinx", "cinterop", "NativePtr"].map(ctx.interner.intern)))
    #expect(signature.returnType == sema.types.make(.classType(ClassType(classSymbol: nativePtr, nullability: .nonNull))))
    #expect(signature.parameterTypes.isEmpty)
    #expect(sema.symbols.isSourceBackedSymbol(nativePtr) == hasNominalSource)
    let memberFQName = ["kotlinx", "cinterop", "NativePtr", "toLong"].map(ctx.interner.intern)
    let member = try #require(sema.symbols.lookup(fqName: memberFQName))
    #expect(sema.symbols.lookupAll(fqName: memberFQName).count == 1)
    #expect(sema.symbols.parentSymbol(for: member) == nativePtr)
    #expect(sema.symbols.isSourceBackedSymbol(member) == hasNominalSource)
    #expect(sema.symbols.isSyntheticStubSymbol(member) != hasNominalSource)
    let memberSignature = try #require(sema.symbols.functionSignature(for: member))
    #expect(memberSignature.receiverType == signature.returnType)
    #expect(memberSignature.parameterTypes.isEmpty)
    #expect(memberSignature.returnType == sema.types.longType)
    #expect(!memberSignature.canThrow)
    #expect(sema.symbols.externalLinkName(for: member) == "kk_native_ptr_toLong")
    let constructors = sema.symbols.lookupAll(fqName: Array(memberFQName.dropLast()) + [ctx.interner.intern("<init>")])
    #expect(constructors.allSatisfy { sema.symbols.symbol($0)?.visibility == .private })
    #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
    let module = try #require(ctx.kir)
    let dump = module.dump(interner: ctx.interner, symbols: sema.symbols)
    let calls = dump.split(separator: "\n").filter { $0.contains("call kk_native_null_ptr ") }
    #expect(calls.count == 2)
    #expect(calls.allSatisfy { $0.contains("args=[]") && $0.contains("thrown=false") })
    #expect(dump.contains("call kk_native_ptr_toLong "))
}

@Test(arguments: NativeStdlibOwnershipMode.allCases)
func nativePointerAddressUsesExactOrdinaryMember(mode: NativeStdlibOwnershipMode) throws {
    let ctx = try mode.context(for: """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.NativePtr
        fun address(pointer: NativePtr): Long = pointer.toLong()
        fun other(value: Int): Long = value.toLong()
        fun ref(pointer: NativePtr): Long {
            val convert: (NativePtr) -> Long = NativePtr::toLong
            return convert(pointer)
        }
        """)
    let ast = try #require(ctx.ast)
    let sema = try #require(ctx.sema)
    let pkg = ["kotlinx", "cinterop"].map(ctx.interner.intern)
    let ownerFQName = pkg + [ctx.interner.intern("NativePtr")]
    let owner = try #require(sema.symbols.lookupNominal(fqName: ownerFQName))
    let name = ctx.interner.intern("toLong")
    let members = sema.symbols.lookupAll(fqName: ownerFQName + [name])
    let member = try #require(members.count == 1 ? members.first : nil)
    #expect(mode.matchesOrigin(of: member, in: ctx))
    #expect(sema.symbols.parentSymbol(for: member) == owner)
    #expect(sema.symbols.externalLinkName(for: member) == "kk_native_ptr_toLong")
    let signature = try #require(sema.symbols.functionSignature(for: member))
    #expect(signature.receiverType == sema.types.make(.classType(ClassType(
        classSymbol: owner, args: [], nullability: .nonNull
    ))))
    #expect(signature.parameterTypes.isEmpty)
    #expect(signature.returnType == sema.types.longType)
    #expect(!signature.canThrow)
    let calls = memberCallExprIDs(named: "toLong", in: ast, interner: ctx.interner)
        .filter { isUserSourceExpr($0, in: ctx) }
    #expect(calls.count == 2)
    let selected = calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }
    #expect(selected.count == 2)
    #expect(selected.filter { $0 == member }.count == 1)
    #expect(!ctx.diagnostics.diagnostics.contains {
        $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("kotlinx.cinterop.NativePtr")
    })
}

private func addNativePointerFixtures(to ctx: CompilationContext, factory: Bool, nominal: Bool) throws {
    guard factory || nominal else { return }
    let annotation = "package kotlin.internal; internal annotation class KsSymbolName(val name: String)"
    _ = ctx.sourceManager.addFile(path: "pointer-annotation.kt", contents: Data(annotation.utf8), origin: .bundledStdlib)
    let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
        path.deletingLastPathComponent()
    }
    if factory {
        let url = root.appendingPathComponent("Sources/CompilerCore/Stdlib/kotlinx/cinterop/NativeNullPointer.kt")
        let source = try Data(contentsOf: url)
        _ = ctx.sourceManager.addFile(path: "pointer-source.kt", contents: source, origin: .bundledStdlib)
    }
    if nominal {
        let url = root.appendingPathComponent("Sources/CompilerCore/Stdlib/kotlinx/cinterop/NativePtr.kt")
        let source = try Data(contentsOf: url)
        _ = ctx.sourceManager.addFile(path: "native-pointer-nominal.kt", contents: source, origin: .bundledStdlib)
    }
}

@Test(arguments: [false, true])
func nativePointerCannotBeConstructedOrExtended(hasNominalSource: Bool) throws {
    let ctx = makeCompilationContext(inputs: ["invalid-native-ptr.kt"], includeStdlib: false)
    let source = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.NativePtr
        fun direct(): NativePtr = NativePtr()
        class Derived: NativePtr()
        """
    _ = ctx.sourceManager.addFile(path: "invalid-native-ptr.kt", contents: Data(source.utf8))
    try addNativePointerFixtures(to: ctx, factory: false, nominal: hasNominalSource)
    do { try runSema(ctx) } catch { /* inspect collected diagnostics */ }
    let codes = Set(ctx.diagnostics.diagnostics.map(\.code))
    #expect(codes.contains(hasNominalSource ? "KSWIFTK-SEMA-0040" : "KSWIFTK-SEMA-0023"))
    #expect(codes.contains("KSWIFTK-SEMA-FINAL"))
}
