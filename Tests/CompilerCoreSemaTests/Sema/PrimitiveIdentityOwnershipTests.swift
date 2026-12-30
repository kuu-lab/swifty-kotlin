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

    @Test(arguments: ["Byte", "Short", "Int", "Long", "Float", "Double", "Char", "UByte", "UShort", "UInt", "ULong"], [false, true])
    func explicitLabeledAndReferenceIdentityWithAliasedExtensions(owner: String, authoredConversions: Bool) throws {
        let name = "to\(owner)"
        let conversionSources = authoredConversions ? [
            "kotlin/internal/Annotations.kt",
            "native/IntUnsignedConversions.kt",
            "native/LongUnsignedConversions.kt",
            "native/SignedFloatingConversions.kt",
            "native/SignedIntegerConversions.kt",
            "native/SignedWidthConversions.kt",
            "native/SmallSignedConversions.kt",
            "native/UByteConversions.kt",
            "native/UIntConversions.kt",
            "native/UShortConversions.kt",
            "native/UnsignedConversions.kt",
        ] : []
        let ctx = try semaContext(from: [
            """
            package aliases
            class Other
            fun Other.\(name)(): String = "other"
            fun \(owner).\(name)(): String = "alias"
            """,
            """
            package receiverprobe
            import aliases.Other
            import aliases.\(name) as alternate
            class Empty
            fun \(owner).explicit(): \(owner) = this.\(name)()
            fun \(owner).implicit(): \(owner) = \(name)()
            fun \(owner).nested(): Empty.() -> \(owner) = { \(name)() }
            fun \(owner).labeled(): Empty.() -> \(owner) = { this@labeled.\(name)() }
            fun \(owner).bound(): () -> \(owner) = this::\(name)
            fun unbound(): (\(owner)) -> \(owner) = \(owner)::\(name)
            fun \(owner).visibleAlias(): String = this.alternate()
            fun otherAlias(): String = Other().alternate()
            """,
        ], includeStdlib: false, bundledStdlibFiles: conversionSources)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let nominal = try #require(sema.symbols.lookupAll(fqName: ["kotlin", owner, name].map(ctx.interner.intern)).first)
        let signature = try #require(sema.symbols.functionSignature(for: nominal))
        let ownerType = try #require(signature.receiverType)
        #expect(signature.returnType == ownerType)
        #expect(sema.symbols.symbol(nominal)?.flags.contains(.compilerDefinedMember) == true)
        #expect(!sema.symbols.lookupAll(fqName: ["kotlin", name].map(ctx.interner.intern)).contains {
            sema.symbols.functionSignature(for: $0)?.receiverType == ownerType
        })

        let aliases = sema.symbols.lookupAll(fqName: ["aliases", name].map(ctx.interner.intern))
        #expect(aliases.count == 2)
        let ownerAlias = try #require(aliases.first {
            sema.symbols.functionSignature(for: $0)?.receiverType == ownerType
        })
        let otherAlias = try #require(aliases.first { $0 != ownerAlias })
        var nominalCalls = 0
        var aliasCalls: [SymbolID: Int] = [:]
        var boundReferences = 0
        var unboundReferences = 0

        for (index, expression) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            switch expression {
            case .call, .memberCall:
                guard let selected = sema.bindings.callBindings[id]?.chosenCallee else { continue }
                if selected == nominal {
                    nominalCalls += 1
                    #expect(sema.bindings.exprType(for: id) == ownerType)
                } else if selected == ownerAlias || selected == otherAlias {
                    aliasCalls[selected, default: 0] += 1
                    #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                }
            case .callableRef:
                let selected = try #require(sema.bindings.callableReferenceBinding(for: id)?.chosenCallee
                    ?? sema.bindings.identifierSymbol(for: id))
                #expect(selected == nominal)
                guard case let .functionType(function) = sema.types.kind(of: try #require(sema.bindings.exprType(for: id))) else {
                    Issue.record("Expected a typed identity callable reference")
                    continue
                }
                #expect(function.returnType == ownerType)
                if sema.bindings.isUnboundCallableRef(id) {
                    unboundReferences += 1
                    #expect(function.params == [ownerType])
                } else {
                    boundReferences += 1
                    #expect(function.params.isEmpty)
                }
            default:
                continue
            }
        }

        #expect(nominalCalls == 4)
        #expect(aliasCalls == [ownerAlias: 1, otherAlias: 1])
        #expect(boundReferences == 1)
        #expect(unboundReferences == 1)
    }
}
