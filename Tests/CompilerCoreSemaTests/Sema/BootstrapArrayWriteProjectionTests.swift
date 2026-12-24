@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct BootstrapArrayWriteProjectionTests {
    @Test(arguments: [
        ("Array<out String>", "\"value\""),
        ("Array<out String?>", "null"),
        ("Array<*>", "\"value\""),
        ("Array<in String>", "7"),
    ])
    func rawArraySetterRejectsValuesOutsideItsWriteProjection(
        arrayType: String,
        value: String
    ) throws {
        let ctx = makeContextFromSource("""
        fun write(values: \(arrayType)) { values[0] = \(value) }
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0473"])
    }

    @Test
    func validWritesAndLexicalOperatorKeepTheirUsualResolution() throws {
        let ctx = makeContextFromSource("""
        fun invariant(a: Array<String>) { a[0] = "value" }
        fun contravariant(a: Array<in String>) { a[0] = "value" }
        fun primitive(a: IntArray) { a[0] = 7 }
        fun bottom(a: Array<out String>, absent: Nothing) { a[0] = absent }
        operator fun Array<out String>.set(index: Long, value: String) {}
        fun lexical(a: Array<out String>) { a[0L] = "local operator" }
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let target = try #require(ctx.symbol("set"))
        let hasLexicalBinding = firstExprID(in: ast) { id, expr in
            guard case .indexedAssign = expr else { return false }
            return sema.bindings.callBinding(for: id)?.chosenCallee == target
        } != nil
        #expect(hasLexicalBinding)
    }

    @Test
    func projectedArrayCannotUseIntrinsicCompoundWriteBack() throws {
        let ctx = makeContextFromSource("""
        fun changesSlot(values: Array<out Int>) { values[0] += 1 }
        fun incrementsSlot(values: Array<out Int>) { values[0]++ }
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.count == 2)
        #expect(ctx.errorDiagnostics.allSatisfy {
            $0.message.contains("set")
        })
    }

    @Test
    func projectedArrayPreservesInPlaceAndLexicalCompoundOperators() throws {
        let ctx = makeContextFromSource("""
        class Counter(var value: Int) {
            operator fun plusAssign(amount: Int) { value += amount }
            operator fun plus(amount: Int): Counter = Counter(value + amount)
        }
        fun inPlace(values: Array<out Counter>) { values[0] += 1 }
        operator fun Array<out Int>.set(index: Int, value: Int) {}
        fun lexical(values: Array<out Int>) { values[0] += 1 }
        fun writable(values: IntArray) { values[0] += 1 }
        """, includeStdlib: false)
        try runToKIR(ctx)
        #expect(ctx.errorDiagnostics.isEmpty)
        let kir = try #require(ctx.kir)
        let inPlace = try findKIRFunctionBody(named: "inPlace", in: kir, interner: ctx.interner)
        let lexical = try findKIRFunctionBody(named: "lexical", in: kir, interner: ctx.interner)
        let writable = try findKIRFunctionBody(named: "writable", in: kir, interner: ctx.interner)
        func calls(_ body: [KIRInstruction], _ name: String) -> Bool {
            body.contains { instruction in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
                return ctx.interner.resolve(callee) == name
            }
        }
        #expect(calls(inPlace, "plusAssign"))
        #expect(!calls(inPlace, "kk_array_set"))
        #expect(calls(lexical, "set"))
        #expect(!calls(lexical, "kk_array_set"))
        #expect(calls(writable, "kk_array_set"))
    }
}
