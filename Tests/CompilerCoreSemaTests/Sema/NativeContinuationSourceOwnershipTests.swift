@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NativeContinuationSourceOwnershipTests {
    @Test(arguments: NativeStdlibOwnershipMode.sourceBackedCases)
    func callbacksAndFunctionOverridesComeFromDeclarations(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlin.native.concurrent.*
        import kotlinx.cinterop.*

        fun exercise(invoker: CPointer<CFunction<(COpaquePointer?) -> Unit>>) {
            val zero = Continuation0(block = {}, invoker = invoker)
            val one = Continuation1<String>({ _ -> }, invoker)
            val two = Continuation2<Int, String>({ _, _ -> }, invoker, singleShot = true)
            val f0: Function0<Unit> = zero
            val f1: Function1<String, Unit> = one
            val f2: Function2<Int, String, Unit> = two
            f0.invoke()
            f1.invoke("one")
            f2.invoke(2, "two")
            zero.dispose()
            one.dispose()
        }
        """)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let types = sema.types
        let exercise = try #require(ctx.symbol("exercise"))
        let invoker = try #require(symbols.functionSignature(for: exercise)?.parameterTypes.first)
        for arity in 0 ... 2 {
            let name = "kotlin.native.concurrent.Continuation\(arity)"
            func declaration(_ suffix: String) throws -> SymbolID {
                let path = (name + suffix).split(separator: ".").map { ctx.interner.intern(String($0)) }
                let ids = symbols.lookupAll(fqName: path).filter { symbols.symbol($0)?.kind != .package }
                try #require(ids.count == 1, "\(name)\(suffix)")
                let id = try #require(ids.first)
                let info = try #require(symbols.symbol(id))
                if mode == .artifact, suffix.isEmpty {
                    #expect(info.flags.contains(.importedLibrary))
                    #expect(symbols.isImportedStdlibSymbol(id))
                } else {
                    #expect(mode.matchesOrigin(of: id, in: ctx))
                }
                #expect(info.visibility == .public)
                return id
            }
            let owner = try declaration("")
            #expect(symbols.symbol(owner)?.kind == .class)
            let params = types.nominalTypeParameterSymbols(for: owner)
            #expect(params.count == arity)
            #expect(symbols.annotations(for: owner).contains {
                $0.annotationFQName == "kotlin.Deprecated"
                    && $0.arguments.joined().contains("This API is deprecated without replacement")
            })
            let constructor = try declaration(".<init>")
            let signature = try #require(symbols.functionSignature(for: constructor))
            #expect(signature.valueParameterSymbols.compactMap {
                symbols.symbol($0).map { ctx.interner.resolve($0.name) }
            } == ["block", "invoker", "singleShot"])
            #expect(signature.valueParameterHasDefaultValues == [false, false, true])
            try #require(signature.parameterTypes.count == 3)
            #expect(signature.parameterTypes[1] == invoker)
            #expect(signature.parameterTypes[2] == types.booleanType)
            guard case let .functionType(block) = types.kind(of: signature.parameterTypes[0]) else {
                Issue.record("Expected a block for \(name)")
                continue
            }
            #expect(block.params.count == arity)
            #expect(block.returnType == types.unitType)
            let invoke = try declaration(".invoke")
            let info = try #require(symbols.symbol(invoke))
            #expect(info.flags.contains(.operatorFunction))
            #expect(info.flags.contains(.overrideMember))
            let call = try #require(symbols.functionSignature(for: invoke))
            #expect(call.parameterTypes == block.params)
            #expect(call.returnType == types.unitType)
            let dispose = try declaration(".dispose")
            let close = try #require(symbols.functionSignature(for: dispose))
            #expect(close.parameterTypes.isEmpty)
            #expect(close.returnType == types.unitType)
            for member in [constructor, invoke, dispose] {
                #expect(symbols.parentSymbol(for: member) == owner)
            }
        }
    }
}
