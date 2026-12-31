@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {

    @Test
    func arrayOpCastAcceptsArraysAndRejectsOtherValues() throws {
        guard nodePath() != nil else { return }
        let program = StopgapProgram(interner: interner)
        let arrayToken = program.nominalToken("kotlin.Array")
        let nullableArrayToken = program.constant(
            .intLiteral((WasmRuntimeHelpers.stableNominalTypeID("kotlin.Array") << 9) | 0x100 | 6)
        )
        let component = program.constant(.intLiteral(0))
        let null = program.constant(.intLiteral(WasmModuleContext.WasmLayout.nullSentinel))

        func makeArray(taggedAs typeName: String?) -> KIRExprID {
            let array = program.call("kk_array_new", [program.constant(.intLiteral(1))])
            _ = program.call("kk_array_set", [
                array, program.constant(.intLiteral(0)), program.constant(.intLiteral(7)),
            ])
            guard let typeName else { return array }
            let id = program.constant(.intLiteral(WasmRuntimeHelpers.stableNominalTypeID(typeName)))
            return program.call("kk_array_tag_type", [array, id])
        }

        for array in [makeArray(taggedAs: "kotlin.Array"), makeArray(taggedAs: nil)] {
            let cast = program.callCatching("kk_array_op_cast", [array, arrayToken, component])
            program.print(cast.thrown)
            program.print(program.call("kk_array_get_inbounds", [cast.result, program.constant(.intLiteral(0))]))
        }
        program.print(program.callCatching("kk_array_op_cast", [null, nullableArrayToken, component]).thrown)
        for rejected in [
            null,
            program.string("text"),
            makeArray(taggedAs: "kotlin.IntArray"),
            program.call("__kk_array_list_new_checked", [program.constant(.intLiteral(0))]),
        ] {
            program.printThrowable(program.callCatching("kk_array_op_cast", [rejected, arrayToken, component]).thrown)
        }
        let accepted = program.call("kk_array_op_safe_cast", [makeArray(taggedAs: nil), arrayToken, component])
        program.print(program.call("kk_array_get_inbounds", [accepted, program.constant(.intLiteral(0))]))
        let list = program.call("__kk_array_list_new_checked", [program.constant(.intLiteral(0))])
        program.print(program.call("kk_array_op_safe_cast", [list, arrayToken, component]))

        let lines = try run(program)
        #expect(lines.count == 11, "\(lines)")
        #expect(Array(lines.prefix(5)) == ["0", "7", "0", "7", "0"], "\(lines)")
        #expect(lines.dropFirst(5).first?.contains("NullPointerException") == true, "\(lines)")
        #expect(lines.dropFirst(6).prefix(3).allSatisfy { $0.contains("ClassCastException") }, "\(lines)")
        #expect(Array(lines.suffix(2)) == ["7", "null"], "\(lines)")
    }

    @Test
    func checkedArrayListRejectsNegativeCapacity() throws {
        guard nodePath() != nil else { return }
        let program = StopgapProgram(interner: interner)
        let negative = program.callCatching("__kk_array_list_new_checked", [program.constant(.intLiteral(-1))])
        program.printThrowable(negative.thrown)
        for capacity: Int64 in [0, 4] {
            let list = program.callCatching(
                "__kk_array_list_new_checked", [program.constant(.intLiteral(capacity))]
            )
            program.print(list.thrown)
            program.print(program.call("__kk_list_size", [list.result]))
            _ = program.call("__kk_mutable_list_add", [list.result, program.constant(.intLiteral(9))])
            program.print(program.call("__kk_list_size", [list.result]))
        }

        let lines = try run(program)
        #expect(lines == [
            "java.lang.IllegalArgumentException: Illegal Capacity: -1",
            "0", "0", "1", "0", "0", "1",
        ])
    }

    @Test
    func captureStackTraceReturnsItsThrowable() throws {
        guard nodePath() != nil else { return }
        let program = StopgapProgram(interner: interner)
        let cause = program.call("__kk_illegal_state_exception_new_message", [program.string("inner")])
        let outer = program.call(
            "__kk_runtime_exception_new_message_cause", [program.string("outer"), cause]
        )
        let captured = program.call("__kk_throwable_captureStackTrace", [outer])
        program.printThrowable(captured)
        program.printThrowable(program.call("__kk_throwable_cause", [captured]))

        let lines = try run(program)
        #expect(lines == [
            "java.lang.RuntimeException: outer",
            "java.lang.IllegalStateException: inner",
        ])
    }

    @Test
    func newSameComponentArrayKeepsTheTagAndStartsNull() throws {
        guard nodePath() != nil else { return }
        let program = StopgapProgram(interner: interner)
        let typeID = program.constant(
            .intLiteral(WasmRuntimeHelpers.stableNominalTypeID("kotlin.Array"))
        )
        let source = program.call("kk_array_tag_type", [
            program.call("kk_array_new", [program.constant(.intLiteral(0))]), typeID,
        ])
        let copy = program.call("__kk_array_new_same_component", [source, program.constant(.intLiteral(2))])
        program.print(program.call("kk_object_type_id", [copy]))
        program.print(typeID)
        program.print(program.call("kk_array_get_inbounds", [copy, program.constant(.intLiteral(1))]))
        program.print(program.call(
            "__kk_array_new_same_component", [source, program.constant(.intLiteral(-1))]
        ))

        let lines = try run(program)
        #expect(lines.count == 4, "\(lines)")
        #expect(lines.first == lines.dropFirst().first, "\(lines)")
        #expect(Array(lines.suffix(2)) == ["null", "null"], "\(lines)")
    }

    @Test
    func vtableRegistrationIgnoresANullReceiver() throws {
        guard nodePath() != nil else { return }
        let program = StopgapProgram(interner: interner)
        let slot = program.constant(.intLiteral(0))
        let function = program.constant(.intLiteral(26))
        program.print(program.string("before"))
        for receiver: Int64 in [0, WasmModuleContext.WasmLayout.nullSentinel] {
            _ = program.call(
                "__kk_object_register_vtable_method", [program.constant(.intLiteral(receiver)), slot, function]
            )
            program.print(program.string("after"))
            program.print(program.string("again"))
        }

        let lines = try run(program)
        #expect(lines == ["before", "after", "again", "after", "again"])
    }

    @Test
    func arrayTagTypeIgnoresANullReceiver() throws {
        guard nodePath() != nil else { return }
        let program = StopgapProgram(interner: interner)
        let typeID = program.constant(
            .intLiteral(WasmRuntimeHelpers.stableNominalTypeID("kotlin.Array"))
        )
        for receiver: Int64 in [0, WasmModuleContext.WasmLayout.nullSentinel] {
            program.print(program.call("kk_array_tag_type", [program.constant(.intLiteral(receiver)), typeID]))
        }

        let lines = try run(program)
        #expect(lines == ["0", "null"])
    }

    private func run(_ program: StopgapProgram) throws -> [String] {
        let main = makeFunction(
            symbol: SymbolID(rawValue: 1), name: "main", params: [], body: program.body + [.returnUnit]
        )
        let declaration = program.arena.appendDecl(.function(main))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: program.arena
        )
        let diagnostics = DiagnosticEngine()
        let wasm = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: SymbolID(rawValue: 1), target: .wasmWASI, diagnostics: diagnostics
        )
        #expect(!diagnostics.hasError)
        #expect(wasm.stubbedCallees.isEmpty)
        let result = try runUnderNode(wasm.bytes)
        let execution = try #require(result)
        #expect(execution.status == 0, "\(execution.stderr)")
        return execution.stdout.split(separator: "\n").map(String.init)
    }
}

private final class StopgapProgram {
    let arena = KIRArena()
    let interner: StringInterner
    private(set) var body: [KIRInstruction] = []

    init(interner: StringInterner) {
        self.interner = interner
    }

    func constant(_ kind: KIRExprKind) -> KIRExprID {
        let id = arena.appendExpr(kind)
        body.append(.constValue(result: id, value: kind))
        return id
    }

    func string(_ text: String) -> KIRExprID {
        constant(.stringLiteral(interner.intern(text)))
    }

    func nominalToken(_ typeName: String) -> KIRExprID {
        constant(.intLiteral((WasmRuntimeHelpers.stableNominalTypeID(typeName) << 9) | 6))
    }

    func call(_ callee: String, _ arguments: [KIRExprID]) -> KIRExprID {
        let result = arena.appendExpr(.unit)
        body.append(.call(callee: interner.intern(callee), arguments: arguments, result: result, canThrow: false))
        return result
    }

    func callCatching(_ callee: String, _ arguments: [KIRExprID]) -> (result: KIRExprID, thrown: KIRExprID) {
        let result = arena.appendExpr(.unit)
        let thrown = arena.appendExpr(.unit)
        body.append(.call(
            symbol: nil, callee: interner.intern(callee), arguments: arguments,
            result: result, canThrow: true, thrownResult: thrown
        ))
        return (result, thrown)
    }

    func printThrowable(_ value: KIRExprID) {
        print(call("__kk_throwable_toString", [value]))
    }

    func print(_ value: KIRExprID) {
        body.append(.call(callee: interner.intern("__kk_println_any"), arguments: [value], result: nil, canThrow: false))
    }
}
