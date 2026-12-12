#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension ConstructorThisReceiverResolutionTests {
    @Test
    func compatibleExtensionReceiverWinsBeforeItsCompanion() throws {
        let ctx = try semaContext(from: """
        interface Input
        open class Target(input: Input)
        class Preferred : Input {
            companion object : Input
        }
        fun Preferred.test() {
            object : Target(this) {}
        }
        """, includeStdlib: false)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let thisIndex = try #require(ast.arena.exprs.firstIndex { expression in
            if case .thisRef(label: nil, _) = expression { return true }
            return false
        })
        let type = try #require(sema.bindings.exprType(for: ExprID(rawValue: Int32(thisIndex))))
        let preferred = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Preferred")]))

        if case let .classType(receiver) = sema.types.kind(of: type) {
            #expect(receiver.classSymbol == preferred)
        } else {
            Issue.record("Expected the extension receiver type for the constructor argument.")
        }
    }

    @Test
    func leanTowerPreservesReceiverSlotsAcrossDuplicatesAndMissingSources() {
        func type(_ value: Int32) -> TypeID { TypeID(rawValue: value) }

        let sources: [(type: TypeID?, companionType: TypeID?)] = [
            (nil, nil),
            (type(2), type(3)),
            (type(2), type(4)),
            (type(5), type(5)),
            (type(0), type(6)),
            (type(7), type(8)),
            (nil, nil),
            (type(9), type(8)),
            (type(3), type(10)),
        ]
        let offsets = LeanParser.constructorThisReceiverOffsets(
            sources: sources, implicitStackCount: 3, errorType: type(0)
        )
        #expect(offsets == [2, 3, 6, 14, 15, 10])
    }

    @Test
    func leanChoosesFirstCompatibleReceiver() throws {
        let empty: Int? = try #require(LeanParser.firstCompatibleConstructorThisReceiver([]))
        #expect(empty == nil)

        for pattern in 0 ..< 256 {
            let compatibility: [UInt8] = (0 ..< 8).map { pattern & (1 << $0) == 0 ? 0 : 1 }
            let selection: Int? = try #require(LeanParser.firstCompatibleConstructorThisReceiver(compatibility))
            #expect(selection == compatibility.firstIndex(of: 1))
        }
    }
}
#endif
