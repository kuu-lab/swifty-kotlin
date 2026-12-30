@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FQNArgumentSnapshotTests {
    @Test
    func ordinaryQualifiedCallsFreezeMutableOperandsBeforeLaterArguments() throws {
        let context = try kirContext(from: """
        package fixture
        fun combine(a: Int, b: Int): Int = a * 10 + b
        fun withDefault(a: Int, b: Int, c: Int = 3): Int = a * 100 + b * 10 + c
        class PairBox(val a: Int, val b: Int)
        fun selected(): Int { var x = 1; return fixture.combine(x, if (true) { x = 2; x } else 0) }
        fun ordinary(): Int { var x = 1; return combine(x, if (true) { x = 2; x } else 0) }
        fun named(): Int { var x = 1; return fixture.combine(b = x, a = if (true) { x = 2; x } else 0) }
        fun defaulted(): Int { var x = 1; return fixture.withDefault(x, if (true) { x = 2; x } else 0) }
        fun stable(): Int { var x = 1; return fixture.combine(x, 2) }
        fun immutable(): Int { val x = 1; return fixture.combine(x, 2) }
        fun captured(): Int {
            var x = 1
            val mutate: () -> Int = { x = 2; x }
            return fixture.combine(x, mutate())
        }
        fun constructor(): Int { val p = fixture.PairBox(1, 2); return p.a * 10 + p.b }
        """, includeStdlib: false)
        let module = try #require(context.kir)
        let sema = try #require(context.sema)
        let interner = context.interner
        let combine = try #require(sema.symbols.lookup(fqName: ["fixture", "combine"].map(interner.intern)))
        let withDefault = try #require(sema.symbols.lookup(fqName: ["fixture", "withDefault"].map(interner.intern)))
        let qualified = sema.bindings.callBindings.filter { sema.bindings.isFQNTopLevelCallExpr($0.key) }.map(\.value)
        #expect(qualified.contains { $0.chosenCallee == combine && $0.parameterMapping == [0: 1, 1: 0] })
        #expect(qualified.contains { $0.chosenCallee == withDefault && $0.parameterMapping == [0: 0, 1: 1] })
        #expect(sema.symbols.isUnlinkedOrdinaryTopLevelSourceFunction(combine, named: interner.intern("combine")))
        #expect(sema.symbols.isUnlinkedOrdinaryTopLevelSourceFunction(withDefault, named: interner.intern("withDefault")))

        func initialSlot(in body: [KIRInstruction]) throws -> KIRExprID {
            try #require(body.compactMap { instruction -> KIRExprID? in
                if case let .constValue(result, .intLiteral(1)) = instruction { return result }
                return nil
            }.first)
        }
        for (name, operandIndex) in [("selected", 0), ("ordinary", 0), ("named", 1), ("defaulted", 0)] {
            let function = try findKIRFunction(named: name, in: module, interner: interner)
            let body = function.body
            let local = try initialSlot(in: body)
            let call = try #require(kirCalls(in: body).first {
                name == "defaulted" ? $0.callee == interner.intern("withDefault$default") : $0.symbol == combine
            })
            try #require(call.arguments.indices.contains(operandIndex))
            let snapshot = call.arguments[operandIndex]
            #expect(snapshot != local)
            let read = try #require(body.firstIndex { $0 == .copy(from: local, to: snapshot) })
            let overwrite = try #require(body.firstIndex { instruction in
                if case let .copy(_, to) = instruction { return to == local }
                return false
            })
            #expect(read < overwrite)
            #expect(overwrite < call.index)
            #expect(function.instructionLocations.count == body.count)
            if name == "defaulted" {
                #expect(call.arguments.count == 4)
                #expect(module.arena.expr(call.arguments[3]) == .intLiteral(4))
            } else {
                #expect(call.arguments.count == 2)
            }
        }
        for name in ["stable", "immutable"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: interner)
            let local = try initialSlot(in: body)
            let call = try #require(kirCalls(to: combine, in: body).first)
            #expect(call.arguments.first == local)
        }

        let captured = try findKIRFunctionBody(named: "captured", in: module, interner: interner)
        let capturedCall = try #require(kirCalls(to: combine, in: captured).first)
        let captureRead = try #require(kirCalls(in: captured).last { $0.callee == interner.intern("kk_array_get_inbounds") })
        let captureValue = try #require(captureRead.result)
        let first = try #require(capturedCall.arguments.first)
        #expect(first == captureValue || captured.contains(.copy(from: captureValue, to: first)))
        #expect(captureRead.index < capturedCall.index)
        let constructor = try findKIRFunctionBody(named: "constructor", in: module, interner: interner)
        let constructorCall = try #require(kirCalls(in: constructor).first { call in
            call.symbol.flatMap(sema.symbols.symbol)?.kind == .constructor
        })
        #expect(constructorCall.arguments.count == 3)
        let constructorSymbol = try #require(constructorCall.symbol)
        #expect(qualified.contains { $0.chosenCallee == constructorSymbol })
        #expect(!sema.symbols.isUnlinkedOrdinaryTopLevelSourceFunction(constructorSymbol, named: constructorCall.callee))
    }
}
