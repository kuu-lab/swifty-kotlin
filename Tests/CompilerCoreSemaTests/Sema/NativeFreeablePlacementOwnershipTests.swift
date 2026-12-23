@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct NativeFreeablePlacementOwnershipTests {
    @Test(arguments: [false, true])
    func sourceOwnerPreservesParentAndFreeOverloads(hasBundledSource: Bool) throws {
        let path = "freeable-placement.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let caller = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*

        fun asPlacement(scope: NativeFreeablePlacement): NativePlacement = scope
        fun releaseNative(scope: NativeFreeablePlacement, value: NativePtr) = scope.free(ptr = value)
        fun releasePointer(scope: NativeFreeablePlacement, value: CPointer<IntVar>?) = scope.free(ptr = value)
        """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(caller.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            let source = try Data(contentsOf: root.appendingPathComponent(
                "Sources/CompilerCore/Stdlib/kotlinx/cinterop/NativeFreeablePlacement.kt"
            ))
            _ = ctx.sourceManager.addFile(path: "freeable-placement-bundled.kt", contents: source, origin: .bundledStdlib)
        }
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
        let sema = try #require(ctx.sema)
        let pkg = ["kotlinx", "cinterop"].map(ctx.interner.intern)
        let parent = try #require(sema.symbols.lookupNominal(fqName: pkg + [ctx.interner.intern("NativePlacement")]))
        let name = pkg + [ctx.interner.intern("NativeFreeablePlacement")]
        let interfaces = sema.symbols.lookupAll(fqName: name).filter { sema.symbols.symbol($0)?.kind == .interface }
        #expect(interfaces.count == 1)
        let placement = try #require(interfaces.first)
        #expect(sema.symbols.isSourceBackedSymbol(placement) == hasBundledSource)
        #expect(sema.types.isNominalSubtypeSymbol(placement, of: parent))
        let free = ctx.interner.intern("free")
        let chosen = Set(sema.bindings.callBindings.values.compactMap { binding in
            sema.symbols.symbol(binding.chosenCallee)?.name == free ? binding.chosenCallee : nil
        })
        #expect(chosen.count == 2)
        var parameterClasses: Set<SymbolID> = []
        for callee in chosen {
            #expect(sema.symbols.parentSymbol(for: callee) == placement)
            let signature = try #require(sema.symbols.functionSignature(for: callee))
            #expect(signature.parameterTypes.count == 1)
            let parameter = try #require(signature.parameterTypes.first)
            if case let .classType(type) = sema.types.kind(of: parameter) {
                parameterClasses.insert(type.classSymbol)
                let name = sema.symbols.symbol(type.classSymbol)?.name
                #expect(type.nullability == (name == ctx.interner.intern("CPointer") ? .nullable : .nonNull))
            } else {
                Issue.record("Expected a nominal pointer parameter")
            }
        }
        let expectedClasses = Set(["NativePtr", "CPointer"].compactMap {
            sema.symbols.lookupNominal(fqName: pkg + [ctx.interner.intern($0)])
        })
        #expect(expectedClasses.count == 2)
        #expect(parameterClasses == expectedClasses)
        let module = try #require(ctx.kir)
        for caller in ["releaseNative", "releasePointer"] {
            let instructions = try findKIRFunctionBody(named: caller, in: module, interner: ctx.interner)
            #expect(instructions.contains { instruction in
                guard case let .call(callee?, _, arguments, _, _, _, _, _) = instruction else { return false }
                return chosen.contains(callee) && arguments.count == 2
            })
        }
    }
}
