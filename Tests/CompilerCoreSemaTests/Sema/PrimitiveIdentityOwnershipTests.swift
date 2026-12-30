@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct PrimitiveIdentityOwnershipTests {
    @Test(arguments: ["Byte", "Short", "Int", "Long", "Float", "Double", "Char", "UByte", "UShort", "UInt", "ULong"])
    func sameTypeConversionsUseOnlyNominalMembersWithoutStdlib(owner: String) throws {
        let name = "to\(owner)"
        let ctx = try semaContext(from: """
            package receiverprobe
            class Empty
            class Other
            fun Other.\(name)(): \(owner) = this.\(name)()
            fun \(owner).direct(): \(owner) = \(name)()
            fun \(owner).nested(): Empty.() -> \(owner) = { \(name)() }
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let nominal = try #require(sema.symbols.lookupAll(fqName: ["kotlin", owner, name].map(ctx.interner.intern)).first)
        let signature = try #require(sema.symbols.functionSignature(for: nominal))
        #expect(signature.receiverType == signature.returnType)
        #expect(sema.symbols.symbol(nominal)?.flags.contains(.compilerDefinedMember) == true)
        #expect(!sema.symbols.lookupAll(fqName: ["kotlin", name].map(ctx.interner.intern)).contains {
            sema.symbols.functionSignature(for: $0)?.receiverType == signature.receiverType
        })
        let calls = sema.bindings.callBindings.filter { id, binding in
            guard case .call? = ast.arena.expr(id) else { return false }
            return binding.chosenCallee == nominal
        }
        #expect(calls.count == 2)
    }
}
