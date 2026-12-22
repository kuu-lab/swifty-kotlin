@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ArrayIsEmptyResolutionTests {
    @Test
    func bindsArrayIsEmptyToBundledExtensionsOrUnsignedMembers() throws {
        let extensions = [
            "Array<out Number>", "BooleanArray", "ByteArray", "CharArray", "DoubleArray",
            "FloatArray", "IntArray", "LongArray", "ShortArray",
        ]
        let members = ["UByteArray", "UShortArray", "UIntArray", "ULongArray"]
        let source = """
        @file:OptIn(kotlin.ExperimentalUnsignedTypes::class)

        \((extensions + members).enumerated().map { index, receiver in
            "fun test\(index)(value: \(receiver)): Boolean = value.isEmpty()"
        }.joined(separator: "\n"))
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "isEmpty", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
        #expect(calls.count == extensions.count + members.count)

        var extensionCalls = 0
        var memberOwners: Set<String> = []
        for call in calls {
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(callee))
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            #expect(!sema.symbols.isSyntheticStubSymbol(callee))
            #expect(sema.bindings.exprType(for: call) == sema.types.booleanType)
            let path = symbol.fqName.map(ctx.interner.resolve)
            if path == ["kotlin", "collections", "isEmpty"] {
                extensionCalls += 1
            } else {
                let owner = try #require(sema.symbols.parentSymbol(for: callee).flatMap(sema.symbols.symbol))
                #expect(path == ["kotlin", ctx.interner.resolve(owner.name), "isEmpty"])
                memberOwners.insert(ctx.interner.resolve(owner.name))
            }
        }
        #expect(extensionCalls == extensions.count)
        #expect(memberOwners == Set(members))
    }
}
