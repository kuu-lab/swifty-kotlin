
/// All runtime values in KSwiftK are stored in uniform 64-bit slots, so the
/// integer arithmetic / bitwise / shift builtins lowered by earlier passes
/// (`kk_op_add`, `kk_op_shl`, …) compute in 64 bits and never wrap at the
/// 32-bit boundary. Kotlin specifies that `Int` operations overflow using
/// two's-complement wraparound (e.g. `Int.MAX_VALUE + 1 == Int.MIN_VALUE`)
/// and that the shift operators use only the low five bits of the shift
/// distance (`1 shl 32 == 1`).
///
/// `UInt` shifts reuse the 32-bit `Int` variants (with `shr` mapped to the
/// logical `iushr`) followed by `kk_uint_narrow`, and `ULong` reuses the
/// 64-bit `Long` variants (again with `shr` mapped to `lushr`), because Kotlin
/// defines unsigned `shr` as a logical shift.
final class IntegerNarrowingPass: LoweringPass {
    static let name = "IntegerNarrowing"
    static let requiredStage: KIRStage = .propertyLowered
    static let producedStage: KIRStage = .integerNarrowed

    private typealias Operation = LeanBindings.IntegerNarrowing.Operation
    private typealias ResultKind = LeanBindings.IntegerNarrowing.ResultKind

    private static func resultKind(_ primitive: PrimitiveType) -> ResultKind {
        switch primitive {
        case .byte: .byte
        case .short: .short
        case .int: .int
        case .long: .long
        case .ubyte: .ubyte
        case .ushort: .ushort
        case .uint: .uint
        case .ulong: .ulong
        case .char: .char
        default: .other
        }
    }

    private static let operations: [String: Operation] = [
        "kk_op_add": .add, "kk_op_sub": .sub,
        "kk_op_mul": .arithmetic, "kk_op_div": .arithmetic, "kk_op_mod": .arithmetic,
        "kk_op_floor_div": .arithmetic, "kk_op_floor_mod": .arithmetic,
        "kk_bitwise_and": .arithmetic, "kk_bitwise_or": .arithmetic, "kk_bitwise_xor": .arithmetic,
        "kk_op_uminus": .arithmetic, "kk_op_inv": .inv,
        "kk_op_shl": .shl, "kk_op_shr": .shr, "kk_op_ushr": .ushr,
    ]

    private static func shiftCallee(_ shift: LeanBindings.IntegerNarrowing.ShiftCallee) -> String {
        switch shift {
        case .ishl: "kk_op_ishl"
        case .ishr: "kk_op_ishr"
        case .iushr: "kk_op_iushr"
        case .lshl: "kk_op_lshl"
        case .lshr: "kk_op_lshr"
        case .lushr: "kk_op_lushr"
        }
    }

    private static func wrapperCallee(_ wrapper: LeanBindings.IntegerNarrowing.Wrapper) -> String {
        switch wrapper {
        case .intNarrow: "kk_int_narrow"
        case .uintNarrow: "kk_uint_narrow"
        case .intToUByte: "kk_int_to_ubyte"
        case .intToUShort: "kk_int_to_ushort"
        case .intToChar: "kk_int_to_char"
        }
    }

    func shouldRun(module: KIRModule, ctx: KIRContext) -> Bool {
        guard ctx.sema != nil else { return false }
        module.ensureFeaturesScanned()
        if !module.features.isDisjoint(with: [.hasBinaryOp, .hasUnaryOp]) {
            return true
        }
        let usedCallees = module.usedCallees
        return Self.operations.keys.contains { usedCallees.contains(ctx.interner.intern($0)) }
    }

    func run(module: KIRModule, ctx: KIRContext) throws {
        guard let types = ctx.sema?.types else {
            module.recordLowering(Self.name)
            return
        }
        guard let selectPlan = LeanParser.integerNarrowingPlan else {
            throw CompilerPipelineError.invalidInput("Lean integer narrowing planner is unavailable.")
        }
        let interner = ctx.interner
        let arena = module.arena
        let operations = Dictionary(
            uniqueKeysWithValues: Self.operations.map { (interner.intern($0.key), $0.value) }
        )

        module.arena.transformFunctions { function in
            // No relevant raw call means no type, symbol or planner query.
            // Keep the existing path for malformed location sidecars and all
            // matching calls, including those with no result.
            if function.instructionLocations.count == function.body.count,
               !function.body.contains(where: { instruction in
                   guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
                   return operations[callee] != nil
               }) {
                return function
            }
            var updated = function
            var newBody = KIRLoweringEmitContext()
            newBody.instructions.reserveCapacity(function.body.count)
            for (index, instruction) in function.body.enumerated() {
                newBody.currentSourceRange = index < function.instructionLocations.count
                    ? function.instructionLocations[index]
                    : nil
                guard case let .call(symbol, callee, arguments, result, canThrow, thrownResult, isSuperCall, qualifiedSuperType) = instruction,
                      let operation = operations[callee],
                      symbol.map({ selected in
                          ctx.sema?.symbols.isUnlinkedOrdinaryTopLevelSourceFunction(selected, named: callee) == true
                              && arena.function(for: selected) != nil
                      }) != true,
                      let result, let resultType = arena.exprType(result),
                      case let .primitive(primitive, _) = types.kind(of: resultType)
                else {
                    newBody.append(instruction)
                    continue
                }
                let plan = selectPlan(operation, Self.resultKind(primitive))
                guard plan.shift != nil || plan.wrapper != nil else {
                    newBody.append(instruction)
                    continue
                }

                let operationCallee = plan.shift.map { interner.intern(Self.shiftCallee($0)) } ?? callee
                let operationSymbol = plan.shift == nil ? symbol : nil
                let wrapper = plan.wrapper.map { interner.intern(Self.wrapperCallee($0)) }
                let rawResult = wrapper.map { _ in arena.appendTemporary(type: resultType) } ?? result
                newBody.append(.call(
                    symbol: operationSymbol, callee: operationCallee, arguments: arguments, result: rawResult,
                    canThrow: canThrow, thrownResult: thrownResult,
                    isSuperCall: isSuperCall, qualifiedSuperType: qualifiedSuperType
                ))
                if let wrapper {
                    newBody.append(.call(callee: wrapper, arguments: [rawResult], result: result, canThrow: false))
                }
            }
            updated.replaceBody(newBody)
            return updated
        }
        module.recordLowering(Self.name)
    }
}
