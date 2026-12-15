@testable import CompilerCore
import Testing

extension KIRInterpreterTests {
    private enum Operand {
        case word(Int64)
        case text(String)
        case unit
        case null

        func literal(_ interner: StringInterner) -> KIRExprKind {
            switch self {
            case let .word(bits): .longLiteral(bits)
            case let .text(value): .stringLiteral(interner.intern(value))
            case .unit: .unit
            case .null: .null
            }
        }
    }

    private func compare(_ name: String, _ operands: [Operand]) -> KIRInterpreterOutcome {
        let interner = StringInterner()
        let types = TypeSystem()
        let sema = SemaModule(
            symbols: SymbolTable(), types: types, bindings: BindingTable(), diagnostics: DiagnosticEngine()
        )
        let arena = KIRArena()
        var body: [KIRInstruction] = []
        let arguments = operands.map { operand in
            let literal = operand.literal(interner)
            let id = arena.appendExpr(literal)
            body.append(.constValue(result: id, value: literal))
            return id
        }
        let result = arena.appendTemporary()
        let text = arena.appendTemporary()
        let booleanTag = arena.appendExpr(.intLiteral(2))
        body.append(.call(callee: interner.intern(name), arguments: arguments, result: result, canThrow: false))
        body.append(.call(
            callee: interner.intern("kk_any_to_string"), arguments: [result, booleanTag], result: text, canThrow: false
        ))
        body.append(.call(
            callee: interner.intern("__kk_println_raw"), arguments: [text], result: nil, canThrow: false
        ))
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

    @Test
    func interpreterEqualityPreservesBoxedWidthAndSignedZero() {
        let cases: [(suffix: String, nan: Int64, otherNaN: Int64, negativeZero: Int64)] = [
            ("float", 0x7F80_0001, 0x1_FFC0_0002, 0x8000_0000),
            ("double", 0x7FF0_0000_0000_0001, -0x0007_FFFF_FFFF_FFFE, .min),
        ]
        for (suffix, nan, otherNaN, negativeZero) in cases {
            for name in ["kk_\(suffix)_equals", "kk_nullable_\(suffix)_equals"] {
                #expect(compare(name, [.word(nan), .word(otherNaN)]) == .completed(stdout: "true\n"))
                #expect(compare(name, [.word(negativeZero), .word(0)]) == .completed(stdout: "false\n"))
                #expect(compare(name, [.word(nan), .word(0)]) == .completed(stdout: "false\n"))
            }
        }
        #expect(compare("kk_float_equals", [.word(1), .word(0x1_0000_0001)]) == .completed(stdout: "true\n"))
        #expect(compare("kk_double_equals", [.word(1), .word(0x1_0000_0001)]) == .completed(stdout: "false\n"))
        #expect(compare("kk_nullable_double_equals", [.null, .null]) == .completed(stdout: "true\n"))
        #expect(compare("kk_nullable_float_equals", [.null, .text("peer")]) == .completed(stdout: "false\n"))
    }

    @Test
    func interpreterEqualityPreservesPeerFlagsAndHostValues() {
        let cases: [(peer: Int64, lhs: Operand, rhs: Operand, equal: Bool)] = [
            (0, .null, .null, false),
            (1, .null, .null, true),
            (-1, .null, .null, true),
            (0, .word(.min), .word(.min), true),
            (1, .word(.min), .null, false),
            (1, .text("caf\u{E9}"), .text("cafe\u{301}"), true),
            (0, .unit, .unit, true),
            (0, .word(1), .text("1"), false),
            (2, .word(.min), .word(0), true),
            (2, .word(0x7FF8_0000_0000_0001), .word(0x7FF8_0000_0000_0001), false),
            (3, .word(0x8000_0000), .word(0), true),
            (3, .word(0x7F80_0001), .word(0x7F80_0001), false),
            (4, .null, .null, true),
            (4, .word(.min), .word(0), true),
            (4, .word(.min), .null, false),
            (5, .null, .null, true),
            (5, .word(0x8000_0000), .word(0), true),
            (5, .word(0x7FC0_0000), .word(0x7FC0_0000), false),
            (.max, .word(0x8000_0000), .word(0), true),
        ]
        for (peer, lhs, rhs, equal) in cases {
            let operands = [lhs, rhs, .word(peer)]
            #expect(compare("kk_nullable_primitive_eq", operands) == .completed(stdout: "\(equal)\n"))
            #expect(compare("kk_nullable_primitive_ne", operands) == .completed(stdout: "\(!equal)\n"))
        }
    }

    @Test
    func interpreterEqualityPreservesOperandBails() {
        #expect(compare("kk_double_equals", [.word(0)]) == .fallback(
            reason: "kk_double_equals: expected integer operand"
        ))
        #expect(compare("kk_float_equals", [.word(0), .word(0), .unit]) == .completed(stdout: "true\n"))
        #expect(compare("kk_nullable_double_equals", [.null]) == .fallback(
            reason: "kk_nullable_double_equals: arity"
        ))
        #expect(compare("kk_nullable_primitive_ne", [.null, .null, .text("1")]) == .fallback(
            reason: "kk_nullable_primitive_ne: arity"
        ))
        #expect(compare("kk_nullable_primitive_eq", [.word(0), .null, .word(2)]) == .fallback(
            reason: "kk_nullable_primitive_eq: expected integer operand"
        ))
        #expect(compare("kk_nullable_primitive_ne", [.word(0), .null, .word(.max)]) == .fallback(
            reason: "kk_nullable_primitive_ne: expected integer operand"
        ))
        #expect(compare("kk_nullable_primitive_eq", [.text("lhs"), .null, .word(5)]) == .completed(stdout: "false\n"))
    }
}
