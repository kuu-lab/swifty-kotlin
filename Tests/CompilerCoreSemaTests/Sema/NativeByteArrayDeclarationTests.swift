@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NativeByteArrayDeclarationTests {
    @Test(arguments: NativeStdlibOwnershipMode.allCases)
    func byteArrayAccessorsKeepTheirDeclarationAndABI(mode: NativeStdlibOwnershipMode) throws {
        let names = ["Byte", "Short", "Int", "Long", "UByte", "UShort", "UInt", "ULong", "Char", "Float", "Double"]
        let body = names.map {
            "    array.set\($0)At(index = 0, value = array.get\($0)At(index = 0))"
        }.joined(separator: "\n")
        let source = """
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class, kotlin.ExperimentalUnsignedTypes::class)
        import kotlin.native.*
        fun probe(array: ByteArray) {
        \(body)
        }
        """
        let ctx = try mode.context(for: source)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let valueTypes = [
            sema.types.byteType, sema.types.shortType, sema.types.intType, sema.types.longType,
            sema.types.ubyteType, sema.types.ushortType, sema.types.uintType, sema.types.ulongType,
            sema.types.charType, sema.types.floatType, sema.types.doubleType,
        ]
        for (name, valueType) in zip(names, valueTypes) {
            for setter in [false, true] {
                let member = (setter ? "set" : "get") + name + "At"
                let calls = memberCallExprIDs(named: member, in: ast, interner: ctx.interner)
                    .filter { isUserSourceExpr($0, in: ctx) }
                #expect(calls.count == 1)
                let call = try #require(calls.first)
                let binding = try #require(sema.bindings.callBinding(for: call))
                let callee = binding.chosenCallee
                let declaration = try #require(symbols.symbol(callee))
                let signature = try #require(symbols.functionSignature(for: callee))
                #expect(declaration.fqName == ["kotlin", "native", member].map(ctx.interner.intern))
                #expect(mode.matchesOrigin(of: callee, in: ctx))
                #expect(symbols.externalLinkName(for: callee) == "kk_native_byteArray_\(member)")
                #expect(signature.receiverType != nil)
                #expect(signature.parameterTypes == (setter ? [sema.types.intType, valueType] : [sema.types.intType]))
                #expect(signature.returnType == (setter ? sema.types.unitType : valueType))
                #expect(!signature.canThrow)
                if mode != .none {
                    #expect(symbols.annotations(for: callee).contains {
                        $0.annotationFQName == "kotlin.internal.KsSymbolName"
                    })
                }
            }
        }
    }
}
