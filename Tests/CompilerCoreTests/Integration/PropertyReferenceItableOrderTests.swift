#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct PropertyReferenceItableOrderTests {
    @Test
    func interfaceMethodsAreRegisteredInSlotOrder() throws {
        let source = """
        class Box(var count: Int, var name: String)
        var top: Int = 1
        var label: String = "x"
        fun main() {
            val box = Box(1, "a")
            val a = box::count
            val b = box::name
            val c = Box::count
            val d = Box::name
            val e = ::top
            val f = ::label
        }
        """
        let ctx = try loweringContext(from: source)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)

        var slotsByInterface: [[KIRExprID]: [Int64]] = [:]
        for instruction in body {
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  ctx.interner.resolve(callee) == "kk_object_register_itable_method",
                  case let .intLiteral(slot)? = module.arena.expr(arguments[2])
            else { continue }
            slotsByInterface[[arguments[0], arguments[1]], default: []].append(slot)
        }

        #expect(slotsByInterface.values.count { $0.count > 1 } >= 6)
        #expect(slotsByInterface.values.allSatisfy { $0 == $0.sorted() }, "\(Array(slotsByInterface.values))")
    }
}
#endif
