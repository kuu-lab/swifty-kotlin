@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct PairComponentRoutingTests {
    @Test(arguments: [false, true])
    func memberDestructuringRetainsComponentsWithOrWithoutSelectedBinding(removeBinding: Bool) throws {
        let ctx = try semaContext(from: """
            class Entry(val a: Int, val b: Int) {
                operator fun component1(): Int = a
                operator fun component2(): Int = b
            }
            fun probe(entry: Entry): Int {
                val (a, b) = entry
                return a + b
            }
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let records = sema.bindings.destructuringComponentCallees
        try #require(records.count == 1)
        let (expr, selections) = try #require(records.first)
        try #require(selections.count == 2)
        if removeBinding {
            let originalType = sema.bindings.exprType(for: expr)
            sema.bindings.removeExprBindings(expr)
            if let originalType {
                sema.bindings.bindExprType(expr, type: originalType)
            }
            #expect(sema.bindings.destructuringComponentCallees[expr] == nil)
        }
        try BuildKIRPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
        let body = try findKIRFunctionBody(named: "probe", in: try #require(ctx.kir), interner: ctx.interner)
        let targets = body.compactMap { instruction -> SymbolID? in
            switch instruction {
            case let .call(symbol, _, _, _, _, _, _, _),
                 let .virtualCall(symbol, _, _, _, _, _, _, _):
                return symbol
            default:
                return nil
            }
        }
        for selected in selections.values {
            #expect(targets.filter { $0 == selected }.count == 1)
        }
    }

    @Test
    func pairAndUserDestructuringRetainResolvedComponents() throws {
        let ctx = try loweringContext(from: """
            class Local(val a: Int, val b: Int) {
                operator fun component1(): Int = a + 10
                operator fun component2(): Int = b + 20
            }
            fun pairProbe(p: Pair<Int, Int>): Int {
                val (a, b) = p
                return a + b + p.component1() + p.component2()
            }
            fun loopProbe(ps: List<Pair<Int, Int>>): Int {
                var sum = 0
                for ((a, b) in ps) sum += a + b
                return sum
            }
            fun userProbe(p: Local): Int {
                val (a, b) = p
                return a + b
            }
            """, includeStdlib: true)
        let module = try #require(ctx.kir)
        for probe in ["pairProbe", "loopProbe", "userProbe"] {
            let body = try findKIRFunctionBody(named: probe, in: module, interner: ctx.interner)
            for component in 1...2 {
                let name = "component\(component)"
                let canonical = component == 1 ? "__kk_pair_first" : "__kk_pair_second"
                var found = false
                for instruction in body {
                    let target: (SymbolID?, InternedString)
                    switch instruction {
                    case let .call(symbol, callee, _, _, _, _, _, _),
                         let .virtualCall(symbol, callee, _, _, _, _, _, _):
                        target = (symbol, callee)
                    default:
                        continue
                    }
                    let callee = ctx.interner.resolve(target.1)
                    if callee == name || callee.hasPrefix("kk_fn_" + name + "_") {
                        found = true
                        #expect(target.0 != nil && target.0 != .invalid, "Unresolved component target in \(probe)")
                    } else if probe != "userProbe" && callee == canonical {
                        found = true
                    }
                }
                #expect(found, "Expected resolved \(name) access in \(probe)")
            }
        }
    }
}
