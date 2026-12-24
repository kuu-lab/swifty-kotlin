@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CPointerWideSourceOwnershipTests {
    @Test(arguments: NativeStdlibOwnershipMode.allCases)
    func namedWideDecodersPreserveConcreteReceiverAndABI(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.IntVar
            import kotlinx.cinterop.UShortVar
            import kotlinx.cinterop.toKStringFromUtf16
            import kotlinx.cinterop.toKStringFromUtf32
            fun decode16(pointer: CPointer<UShortVar>): String = pointer.toKStringFromUtf16()
            fun decode32(pointer: CPointer<IntVar>): String = pointer.toKStringFromUtf32()
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let pointer = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
        for (member, elementName) in [("toKStringFromUtf16", "UShortVar"), ("toKStringFromUtf32", "IntVar")] {
            let calls = memberCallExprIDs(named: member, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let declaration = try #require(symbols.symbol(callee))
            let signature = try #require(symbols.functionSignature(for: callee))
            #expect(declaration.fqName == ["kotlinx", "cinterop", member].map(ctx.interner.intern))
            #expect(mode.matchesOrigin(of: callee, in: ctx))
            #expect(symbols.externalLinkName(for: callee) == "kk_cpointer_\(member)")
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.returnType == sema.types.stringType)
            #expect(!signature.canThrow)
            let receiver = try #require(signature.receiverType)
            let element = try #require(ctx.symbol("kotlinx.cinterop.\(elementName)"))
            guard case let .classType(receiverClass) = sema.types.kind(of: receiver),
                  case let .invariant(elementType)? = receiverClass.args.first,
                  case let .classType(elementClass) = sema.types.kind(of: elementType) else {
                Issue.record("Expected concrete CPointer receiver for \(member)")
                continue
            }
            #expect(receiverClass.classSymbol == pointer)
            #expect(receiverClass.args.count == 1)
            #expect(elementClass.classSymbol == element)
            #expect(elementClass.args.isEmpty)
        }
    }
}
