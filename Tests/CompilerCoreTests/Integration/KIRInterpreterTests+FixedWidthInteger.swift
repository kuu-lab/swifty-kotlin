@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension KIRInterpreterTests {
    @Test
    func fixedWidthIntegerBuiltinsExecuteKotlinSource() throws {
        let context = makeContextFromSource("""
        fun main() {
            val dividend = -23
            val divisor = 5
            val result = dividend / divisor
            if (result != -4) {
                val zero = 0
                result / zero
            }
        }
        """, emit: .library, includeStdlib: false)
        try runToLowering(context)
        assertExpectedDiagnostics([], in: context)
        #expect(KIRInterpreter.run(context: context) == .completed(stdout: ""))
    }

    @Test
    func fixedWidthIntegerBuiltinsPreserveInterpreterValues() {
        let cases: [(String, [Int64], Int64)] = [
            ("kk_op_add", [.max, 1], .min),
            ("__kk_int_range_induction_add", [.max, 1], .min),
            ("kk_op_sub", [.min, 1], .max),
            ("kk_op_mul", [.max, 2], -2),
            ("kk_op_div", [.min, -1], .min),
            ("kk_op_div", [-7, 3], -2),
            ("kk_op_mod", [.min, -1], 0),
            ("kk_op_rem", [.min, -1], 0),
            ("kk_op_mod", [-7, 3], -1),
            ("kk_op_rem", [7, -3], 1),
            ("kk_bitwise_and", [-1, .min], .min),
            ("kk_bitwise_or", [.min, 42], .min + 42),
            ("kk_bitwise_xor", [.min, -1], .max),
            ("kk_op_ishl", [1, 31], Int64(Int32.min)),
            ("kk_op_ishl", [1, 32], 1),
            ("kk_op_ishl", [1, -1], Int64(Int32.min)),
            ("kk_op_ishr", [0x8000_0000, 33], -0x4000_0000),
            ("kk_op_ishr", [0x1_0000_0000, -1], 0),
            ("kk_op_ishr", [0x8000_0000, 32], Int64(Int32.min)),
            ("kk_int_narrow", [0x1_FFFF_FFFF], -1),
            ("kk_uint_narrow", [0x1_FFFF_FFFF], 0xFFFF_FFFF),
        ]
        let outcome = executeIntegerBuiltins(cases.map { name, operands, _ in
            (name, operands.map(KIRExprKind.longLiteral))
        })
        #expect(outcome == .completed(stdout: cases.map { "\($0.2)\n" }.joined()))
    }

    @Test
    func fixedWidthIntegerBuiltinsPreserveInterpreterBail() {
        for name in ["kk_op_div", "kk_op_mod", "kk_op_rem"] {
            let outcome = executeIntegerBuiltins([(name, [.longLiteral(7), .longLiteral(0)])])
            #expect(outcome == .fallback(reason: "division by zero"))
        }
        let invalid: [(String, [KIRExprKind])] = [
            ("kk_op_div", [.longLiteral(7)]),
            ("kk_op_ishr", [.longLiteral(7)]),
            ("kk_uint_narrow", []),
            ("kk_op_mul", [.longLiteral(7), .null]),
        ]
        for (name, operands) in invalid {
            let outcome = executeIntegerBuiltins([(name, operands)])
            #expect(outcome == .fallback(reason: "\(name): expected integer operand"))
        }
    }

    private func executeIntegerBuiltins(_ calls: [(String, [KIRExprKind])]) -> KIRInterpreterOutcome {
        let interner = StringInterner()
        let types = TypeSystem()
        let sema = SemaModule(
            symbols: SymbolTable(),
            types: types,
            bindings: BindingTable(),
            diagnostics: DiagnosticEngine()
        )
        let arena = KIRArena()
        let longTag = arena.appendExpr(.intLiteral(8))
        let result = arena.appendExpr(.temporary(0))
        let text = arena.appendExpr(.temporary(1))
        var body: [KIRInstruction] = []
        func call(_ name: String, _ arguments: [KIRExprID], result: KIRExprID? = nil) {
            body.append(.call(callee: interner.intern(name), arguments: arguments, result: result, canThrow: false))
        }
        for (name, operands) in calls {
            call(name, operands.map { arena.appendExpr($0) }, result: result)
            call("kk_any_to_string", [result, longTag], result: text)
            call("__kk_println_raw", [text])
        }
        body.append(.returnUnit)
        let entry = SymbolID(rawValue: 1)
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: entry,
            name: interner.intern("main"),
            params: [],
            returnType: types.unitType,
            body: body,
            isSuspend: false,
            isInline: false
        )))
        let kir = KIRModule(files: [], arena: arena)
        return KIRInterpreterEngine(kir: kir, sema: sema, interner: interner).execute(entry: entry)
    }
}
