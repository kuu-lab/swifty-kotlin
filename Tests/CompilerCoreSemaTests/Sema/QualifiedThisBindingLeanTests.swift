#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct QualifiedThisBindingLeanTests {
    @Test
    func bridgePreservesPriorityAndRefinesOnlyTheSelectedReceiver() throws {
        let symbols: [SymbolID?] = [
            nil, SymbolID(rawValue: 0), SymbolID(rawValue: 1), .invalid, SymbolID(rawValue: .min),
        ]
        for receiverParameter in symbols {
            for extensionReceiver in symbols {
                for objectSingleton in symbols {
                    let expected = receiverParameter ?? extensionReceiver ?? objectSingleton
                    for localReceiver in symbols {
                        let actual = try #require(LeanParser.qualifiedThisBinding(
                            receiverParameter: receiverParameter,
                            extensionReceiver: extensionReceiver,
                            objectSingleton: objectSingleton,
                            localReceiver: localReceiver
                        ))
                        #expect(actual.symbol == expected)
                        #expect(actual.useLocalType == (expected != nil && expected == localReceiver))
                    }
                }
            }
        }
    }

    @Test
    func qualifiedExtensionThisUsesTheMatchingLocalSmartCast() throws {
        let ctx = try semaContext(from: """
            fun Any.asString(): String? =
                if (this@asString is String) this@asString else null
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let label = ctx.interner.intern("asString")
        let function = try #require(sema.symbols.lookupAll(fqName: [label]).first)
        let receiver = SyntheticSymbolScheme.receiverParameterSymbol(for: function)
        let references = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .thisRef(referenceLabel, _) = expression, referenceLabel == label else {
                return nil
            }
            return ExprID(rawValue: Int32(index))
        }
        #expect(references.count == 2)
        for reference in references {
            #expect(sema.bindings.identifierSymbol(for: reference) == receiver)
        }
        #expect(Set(references.compactMap { sema.bindings.exprType(for: $0) }) == [
            sema.types.anyType, sema.types.stringType,
        ])
    }

    @Test
    func qualifiedObjectThisBindsTheSingletonInSuperclassArguments() throws {
        let ctx = try semaContext(from: """
            open class Base(val value: String)
            object Host {
                fun value(): String = "host"
                class Nested : Base(this@Host.value())
            }
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let label = ctx.interner.intern("Host")
        let object = try #require(sema.symbols.lookupAll(fqName: [label]).first)
        #expect(sema.symbols.symbol(object)?.kind == .object)
        let reference = try #require(ast.arena.exprs.firstIndex {
            if case let .thisRef(referenceLabel, _) = $0 { return referenceLabel == label }
            return false
        })
        #expect(sema.bindings.identifierSymbol(for: ExprID(rawValue: Int32(reference))) == object)
    }
}
#endif
