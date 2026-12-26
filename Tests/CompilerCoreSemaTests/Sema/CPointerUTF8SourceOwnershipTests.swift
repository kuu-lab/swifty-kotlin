@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CPointerUTF8SourceOwnershipTests {
    @Test(arguments: NativeStdlibOwnershipMode.allCases)
    func utf8ExtensionKeepsDeclaredReceiverAndABI(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.ByteVar
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.toKString
            fun decode(pointer: CPointer<ByteVar>): String = pointer.toKString()
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let symbolTable = sema.symbols
        let calls = memberCallExprIDs(named: "toKString", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 1)
        let call = try #require(calls.first)
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let declaration = try #require(symbolTable.symbol(callee))
        let signature = try #require(symbolTable.functionSignature(for: callee))
        #expect(declaration.fqName == ["kotlinx", "cinterop", "toKString"].map(ctx.interner.intern))
        #expect(mode.matchesOrigin(of: callee, in: ctx))
        #expect(symbolTable.externalLinkName(for: callee) == "kk_cpointer_toKString")
        #expect(signature.parameterTypes.isEmpty)
        #expect(signature.returnType == sema.types.stringType)
        #expect(!signature.canThrow)
        let receiver = try #require(signature.receiverType)
        let pointer = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
        guard case let .classType(receiverClass) = sema.types.kind(of: receiver) else {
            Issue.record("Expected a concrete CPointer extension receiver")
            return
        }
        #expect(receiverClass.classSymbol == pointer)
        #expect(receiverClass.args.count == 1)
        let byteVar = try #require(ctx.symbol("kotlinx.cinterop.ByteVarOf"))
        guard case let .invariant(element)? = receiverClass.args.first,
              case let .classType(elementClass) = sema.types.kind(of: element) else {
            Issue.record("Expected concrete ByteVarOf<Byte> receiver argument")
            return
        }
        #expect(elementClass.classSymbol == byteVar)
        #expect(elementClass.args == [.invariant(sema.types.byteType)])
    }
}
