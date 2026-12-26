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
            import kotlinx.cinterop.ShortVar
            import kotlinx.cinterop.toKString
            import kotlinx.cinterop.toKStringFromUtf16
            import kotlinx.cinterop.toKStringFromUtf32
            fun decode16(pointer: CPointer<UShortVar>): String = pointer.toKStringFromUtf16()
            fun decode32(pointer: CPointer<IntVar>): String = pointer.toKStringFromUtf32()
            fun decodeShort(pointer: CPointer<ShortVar>): String = pointer.toKString()
            fun decodeUShort(pointer: CPointer<UShortVar>): String = pointer.toKString()
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let pointer = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
        let rows = [
            ("toKStringFromUtf16", "UShortVar", "kk_cpointer_toKStringFromUtf16"),
            ("toKStringFromUtf32", "IntVar", "kk_cpointer_toKStringFromUtf32"),
            ("toKString", "ShortVar", "kk_cpointer_toKStringFromUtf16"),
            ("toKString", "UShortVar", "kk_cpointer_toKStringFromUtf16"),
        ]
        for (member, elementName, link) in rows {
            let element = try #require(ctx.symbol("kotlinx.cinterop.\(elementName)"))
            let calls = memberCallExprIDs(named: member, in: ast, interner: ctx.interner)
                .filter { id in
                    guard isUserSourceExpr(id, in: ctx),
                          case let .memberCall(receiver, _, _, _, _)? = ast.arena.expr(id),
                          let receiverType = sema.bindings.exprType(for: receiver),
                          case let .classType(receiverClass) = sema.types.kind(of: receiverType),
                          case let .invariant(argument)? = receiverClass.args.first,
                          case let .classType(elementClass) = sema.types.kind(of: argument) else {
                        return false
                    }
                    return elementClass.classSymbol == element
                }
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let declaration = try #require(symbols.symbol(callee))
            let signature = try #require(symbols.functionSignature(for: callee))
            #expect(declaration.fqName == ["kotlinx", "cinterop", member].map(ctx.interner.intern))
            #expect(mode.matchesOrigin(of: callee, in: ctx))
            #expect(symbols.externalLinkName(for: callee) == link)
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.returnType == sema.types.stringType)
            #expect(!signature.canThrow)
            let receiver = try #require(signature.receiverType)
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
