#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

import CompilerCore

extension NativeEmitter {
    struct EmissionBuilderState {
        let builder: LLVMCAPIBindings.LLVMBuilderRef
        let int64Type: LLVMCAPIBindings.LLVMTypeRef
        let zeroValue: LLVMCAPIBindings.LLVMValueRef
        let context: LLVMCAPIBindings.LLVMContextRef?
        let module: LLVMCAPIBindings.LLVMModuleRef?
        let typeLowering: LLVMTypeLowering?
        let entryBlock: LLVMCAPIBindings.LLVMBasicBlockRef?
        let allocaBuilder: LLVMCAPIBindings.LLVMBuilderRef?

        init(
            builder: LLVMCAPIBindings.LLVMBuilderRef,
            int64Type: LLVMCAPIBindings.LLVMTypeRef,
            zeroValue: LLVMCAPIBindings.LLVMValueRef,
            context: LLVMCAPIBindings.LLVMContextRef? = nil,
            module: LLVMCAPIBindings.LLVMModuleRef? = nil,
            typeLowering: LLVMTypeLowering? = nil,
            entryBlock: LLVMCAPIBindings.LLVMBasicBlockRef? = nil,
            allocaBuilder: LLVMCAPIBindings.LLVMBuilderRef? = nil
        ) {
            self.builder = builder
            self.int64Type = int64Type
            self.zeroValue = zeroValue
            self.context = context
            self.module = module
            self.typeLowering = typeLowering
            self.entryBlock = entryBlock
            self.allocaBuilder = allocaBuilder
        }

    }

    // swiftlint:disable cyclomatic_complexity
    func lowerBuiltinCall(
        calleeName: String,
        argumentValues: [LLVMCAPIBindings.LLVMValueRef],
        argumentTypes: [TypeID?] = [],
        resultType: TypeID? = nil,
        state: EmissionBuilderState,
        instructionIndex: Int
    ) -> (handled: Bool, value: LLVMCAPIBindings.LLVMValueRef?) {
        let lhs = argumentValues.count > 0 ? argumentValues[0] : state.zeroValue
        let rhs = argumentValues.count > 1 ? argumentValues[1] : state.zeroValue
        let stringAggregateBridge = StringAggregateBridgeContext(
            emitter: self,
            state: state,
            typeSystem: typeSystem
        )

        func boolCondition(
            from value: LLVMCAPIBindings.LLVMValueRef,
            name: String
        ) -> LLVMCAPIBindings.LLVMValueRef? {
            bindings.buildICmpNotEqual(state.builder, lhs: value, rhs: state.zeroValue, name: name)
        }

        func narrowTo32(_ value: LLVMCAPIBindings.LLVMValueRef?, name: String) -> LLVMCAPIBindings.LLVMValueRef? {
            guard let value,
                  let thirtyTwo = bindings.constInt(state.int64Type, value: 32),
                  let widened = bindings.buildShl(state.builder, lhs: value, rhs: thirtyTwo, name: "\(name)_w_\(instructionIndex)")
            else {
                return nil
            }
            return bindings.buildAShr(state.builder, lhs: widened, rhs: thirtyTwo, name: "\(name)_\(instructionIndex)")
        }

        /// Required for `==`/`!=` on generic `K` that is instantiated with
        /// `String`, because the inlined function body ends up comparing flat
        /// `{ i8*, i64, i64, i64 }` values and LLVM cannot `icmp` a struct.
        func emitStringAggregateEquality(
            lhsValue: LLVMCAPIBindings.LLVMValueRef,
            lhsType: TypeID?,
            rhsValue: LLVMCAPIBindings.LLVMValueRef,
            rhsType: TypeID?,
            invert: Bool
        ) -> LLVMCAPIBindings.LLVMValueRef? {
            guard stringAggregateBridge.isStringAggregateType(lhsType) || stringAggregateBridge.isStringAggregateType(rhsType),
                  let lhsFields = stringAggregateBridge.stringAggregateFields(lhsValue, suffix: "eq_lhs_\(instructionIndex)"),
                  let rhsFields = stringAggregateBridge.stringAggregateFields(rhsValue, suffix: "eq_rhs_\(instructionIndex)")
            else {
                return nil
            }
            let parameterTypes: [LLVMCAPIBindings.LLVMTypeRef?] = [
                state.typeLowering?.dataPointerType, state.int64Type, state.int64Type, state.int64Type,
                state.typeLowering?.dataPointerType, state.int64Type, state.int64Type, state.int64Type,
            ]
            guard let equalsFunction = stringAggregateBridge.declareExternalFunction(
                named: "__kk_string_equals_flat",
                parameterTypes: parameterTypes,
                returnType: state.int64Type
            ),
                  let eqResult = bindings.buildCall(
                      state.builder,
                      functionType: equalsFunction.type,
                      callee: equalsFunction.value,
                      arguments: lhsFields + rhsFields,
                      name: "string_eq_\(instructionIndex)"
                  )
            else {
                return nil
            }
            guard invert else { return eqResult }
            guard let one = bindings.constInt(state.int64Type, value: 1),
                  let inverted = bindings.buildXor(state.builder, lhs: eqResult, rhs: one, name: "string_ne_\(instructionIndex)")
            else {
                return nil
            }
            return inverted
        }

        let lowered: LLVMCAPIBindings.LLVMValueRef?
        switch calleeName {
        case "__kk_string_struct_get_length", "kk_string_struct_get_length", "length":
            guard argumentValues.count == 1,
                  state.typeLowering != nil
            else {
                return (false, nil)
            }
            let firstType = argumentTypes.first.flatMap { $0 }
            if calleeName == "length",
               let firstType,
               !stringAggregateBridge.isStringAggregateType(firstType)
            {
                return (false, nil)
            }
            // `firstType` only reflects the Kotlin-level type (String → .stringStruct);
            // it says nothing about how this particular KIR expression was materialized.
            // Values that pass through a boxed/erased path (e.g. a HOF lambda parameter
            // sourced from a collection element) are raw Int64 handles even though their
            // semantic type is .stringStruct. Extracting a struct field from such a value
            // crashes LLVM, so confirm the actual LLVM value is an aggregate before doing so.
            if let firstType,
               let typeSystem,
               case .stringStruct = typeSystem.kind(of: firstType),
               bindings.isAggregateStructValue(lhs)
            {
                lowered = bindings.buildExtractValue(
                    state.builder,
                    aggregate: lhs,
                    index: 1,
                    name: "string_length_\(instructionIndex)"
                )
            } else if let bridged = stringAggregateBridge.bridgeRuntimeRawToStringAggregate(
                lhs,
                suffix: "string_length_raw_\(instructionIndex)"
            ) {
                lowered = bindings.buildExtractValue(
                    state.builder,
                    aggregate: bridged,
                    index: 1,
                    name: "string_length_raw_\(instructionIndex)"
                )
            } else {
                return (false, nil)
            }
        case "kk_op_add":
            lowered = bindings.buildAdd(state.builder, lhs: lhs, rhs: rhs, name: "add_\(instructionIndex)")
        case "__kk_int_range_induction_add":
            lowered = bindings.buildAdd(state.builder, lhs: lhs, rhs: rhs, name: "range_induction_add_\(instructionIndex)")
        case "kk_op_sub":
            lowered = bindings.buildSub(state.builder, lhs: lhs, rhs: rhs, name: "sub_\(instructionIndex)")
        case "kk_op_mul":
            lowered = bindings.buildMul(state.builder, lhs: lhs, rhs: rhs, name: "mul_\(instructionIndex)")
        // kk_op_udiv/kk_op_urem are intentionally NOT lowered as native LLVM
        // UDiv/URem here (unlike kk_op_uge/ugt/ule/ult below): LLVM's udiv/urem
        // by zero is undefined behavior (traps at the hardware level), but
        // Kotlin division/remainder must throw a catchable ArithmeticException
        // on zero divisor (PEC-NUM-0002 / KSP-466). Falling through to the
        // generic external-call path below routes these to the throwing
        // Sources/Runtime/RuntimeNumericCompat.swift implementations, exactly
        // like kk_op_div/kk_op_mod (which are likewise absent from this switch).
        // The flooring kk_op_floor_div/kk_op_lfloor_div/kk_op_floor_mod/
        // kk_op_lfloor_mod (Int/Long/Byte/Short `floorDiv`/`mod`) take the same
        // runtime route for the same reason.
        case "kk_op_eq":
            if let stringEq = emitStringAggregateEquality(
                lhsValue: lhs, lhsType: argumentTypes.indices.contains(0) ? argumentTypes[0] : nil,
                rhsValue: rhs, rhsType: argumentTypes.indices.contains(1) ? argumentTypes[1] : nil,
                invert: false
            ) {
                lowered = stringEq
            } else if let compared = bindings.buildICmpEqual(state.builder, lhs: lhs, rhs: rhs, name: "eq_\(instructionIndex)") {
                lowered = bindings.buildZExt(state.builder, value: compared, type: state.int64Type, name: "eq64_\(instructionIndex)")
            } else {
                lowered = nil
            }
        case "kk_op_ne":
            if let stringNe = emitStringAggregateEquality(
                lhsValue: lhs, lhsType: argumentTypes.indices.contains(0) ? argumentTypes[0] : nil,
                rhsValue: rhs, rhsType: argumentTypes.indices.contains(1) ? argumentTypes[1] : nil,
                invert: true
            ) {
                lowered = stringNe
            } else if let compared = bindings.buildICmpNotEqual(state.builder, lhs: lhs, rhs: rhs, name: "ne_\(instructionIndex)") {
                lowered = bindings.buildZExt(state.builder, value: compared, type: state.int64Type, name: "ne64_\(instructionIndex)")
            } else {
                lowered = nil
            }
        case "kk_op_lt":
            if let compared = bindings.buildICmpSignedLessThan(state.builder, lhs: lhs, rhs: rhs, name: "lt_\(instructionIndex)") {
                lowered = bindings.buildZExt(state.builder, value: compared, type: state.int64Type, name: "lt64_\(instructionIndex)")
            } else {
                lowered = nil
            }
        case "kk_op_le":
            if let compared = bindings.buildICmpSignedLessOrEqual(state.builder, lhs: lhs, rhs: rhs, name: "le_\(instructionIndex)") {
                lowered = bindings.buildZExt(state.builder, value: compared, type: state.int64Type, name: "le64_\(instructionIndex)")
            } else {
                lowered = nil
            }
        case "__kk_int_range_induction_le":
            if let compared = bindings.buildICmpSignedLessOrEqual(state.builder, lhs: lhs, rhs: rhs, name: "range_induction_le_\(instructionIndex)") {
                lowered = bindings.buildZExt(state.builder, value: compared, type: state.int64Type, name: "range_induction_le64_\(instructionIndex)")
            } else {
                lowered = nil
            }
        case "kk_op_gt":
            if let compared = bindings.buildICmpSignedGreaterThan(state.builder, lhs: lhs, rhs: rhs, name: "gt_\(instructionIndex)") {
                lowered = bindings.buildZExt(state.builder, value: compared, type: state.int64Type, name: "gt64_\(instructionIndex)")
            } else {
                lowered = nil
            }
        case "kk_op_ge":
            if let compared = bindings.buildICmpSignedGreaterOrEqual(state.builder, lhs: lhs, rhs: rhs, name: "ge_\(instructionIndex)") {
                lowered = bindings.buildZExt(state.builder, value: compared, type: state.int64Type, name: "ge64_\(instructionIndex)")
            } else {
                lowered = nil
            }
        case "kk_op_ult":
            if let compared = bindings.buildICmpUnsignedLessThan(state.builder, lhs: lhs, rhs: rhs, name: "ult_\(instructionIndex)") {
                lowered = bindings.buildZExt(state.builder, value: compared, type: state.int64Type, name: "ult64_\(instructionIndex)")
            } else {
                lowered = nil
            }
        case "kk_op_ule":
            if let compared = bindings.buildICmpUnsignedLessOrEqual(state.builder, lhs: lhs, rhs: rhs, name: "ule_\(instructionIndex)") {
                lowered = bindings.buildZExt(state.builder, value: compared, type: state.int64Type, name: "ule64_\(instructionIndex)")
            } else {
                lowered = nil
            }
        case "kk_op_ugt":
            if let compared = bindings.buildICmpUnsignedGreaterThan(state.builder, lhs: lhs, rhs: rhs, name: "ugt_\(instructionIndex)") {
                lowered = bindings.buildZExt(state.builder, value: compared, type: state.int64Type, name: "ugt64_\(instructionIndex)")
            } else {
                lowered = nil
            }
        case "kk_op_uge":
            if let compared = bindings.buildICmpUnsignedGreaterOrEqual(state.builder, lhs: lhs, rhs: rhs, name: "uge_\(instructionIndex)") {
                lowered = bindings.buildZExt(state.builder, value: compared, type: state.int64Type, name: "uge64_\(instructionIndex)")
            } else {
                lowered = nil
            }
        case "kk_op_and":
            if let lhsBool = boolCondition(from: lhs, name: "and_lhs_\(instructionIndex)"),
               let rhsBool = boolCondition(from: rhs, name: "and_rhs_\(instructionIndex)"),
               let lhsInt = bindings.buildZExt(state.builder, value: lhsBool, type: state.int64Type, name: "and_lhs64_\(instructionIndex)"),
               let rhsInt = bindings.buildZExt(state.builder, value: rhsBool, type: state.int64Type, name: "and_rhs64_\(instructionIndex)")
            {
                lowered = bindings.buildMul(state.builder, lhs: lhsInt, rhs: rhsInt, name: "and64_\(instructionIndex)")
            } else {
                lowered = nil
            }
        case "kk_op_or":
            if let lhsBool = boolCondition(from: lhs, name: "or_lhs_\(instructionIndex)"),
               let rhsBool = boolCondition(from: rhs, name: "or_rhs_\(instructionIndex)"),
               let lhsInt = bindings.buildZExt(state.builder, value: lhsBool, type: state.int64Type, name: "or_lhs64_\(instructionIndex)"),
               let rhsInt = bindings.buildZExt(state.builder, value: rhsBool, type: state.int64Type, name: "or_rhs64_\(instructionIndex)"),
               let sum = bindings.buildAdd(state.builder, lhs: lhsInt, rhs: rhsInt, name: "or_sum_\(instructionIndex)"),
               let nonZero = bindings.buildICmpNotEqual(state.builder, lhs: sum, rhs: state.zeroValue, name: "or_nonzero_\(instructionIndex)")
            {
                lowered = bindings.buildZExt(state.builder, value: nonZero, type: state.int64Type, name: "or64_\(instructionIndex)")
            } else {
                lowered = nil
            }
        case "kk_bitwise_and":
            lowered = bindings.buildAnd(state.builder, lhs: lhs, rhs: rhs, name: "bitand_\(instructionIndex)")
        case "kk_bitwise_or":
            lowered = bindings.buildOr(state.builder, lhs: lhs, rhs: rhs, name: "bitor_\(instructionIndex)")
        case "kk_bitwise_xor":
            lowered = bindings.buildXor(state.builder, lhs: lhs, rhs: rhs, name: "bitxor_\(instructionIndex)")
        case "kk_op_shl":
            lowered = bindings.buildShl(state.builder, lhs: lhs, rhs: rhs, name: "shl_\(instructionIndex)")
        case "kk_op_shr":
            lowered = bindings.buildAShr(state.builder, lhs: lhs, rhs: rhs, name: "shr_\(instructionIndex)")
        case "kk_op_ushr":
            lowered = bindings.buildLShr(state.builder, lhs: lhs, rhs: rhs, name: "ushr_\(instructionIndex)")
        case "kk_int_narrow":
            lowered = narrowTo32(lhs, name: "narrow")
        case "kk_uint_narrow":
            if let mask = bindings.constInt(state.int64Type, value: 0xFFFF_FFFF) {
                lowered = bindings.buildAnd(state.builder, lhs: lhs, rhs: mask,
                                            name: "uint_narrow_\(instructionIndex)")
            } else {
                lowered = nil
            }
        case "kk_op_ishl":
            if let mask = bindings.constInt(state.int64Type, value: 31),
               let amount = bindings.buildAnd(state.builder, lhs: rhs, rhs: mask, name: "ishl_amt_\(instructionIndex)"),
               let shifted = bindings.buildShl(state.builder, lhs: lhs, rhs: amount, name: "ishl_s_\(instructionIndex)")
            {
                lowered = narrowTo32(shifted, name: "ishl")
            } else {
                lowered = nil
            }
        case "kk_op_ishr":
            if let mask = bindings.constInt(state.int64Type, value: 31),
               let amount = bindings.buildAnd(state.builder, lhs: rhs, rhs: mask, name: "ishr_amt_\(instructionIndex)"),
               let signExtended = narrowTo32(lhs, name: "ishr_in")
            {
                lowered = bindings.buildAShr(state.builder, lhs: signExtended, rhs: amount, name: "ishr_\(instructionIndex)")
            } else {
                lowered = nil
            }
        case "kk_op_iushr":
            if let mask = bindings.constInt(state.int64Type, value: 31),
               let lowMask = bindings.constInt(state.int64Type, value: 0xFFFF_FFFF),
               let amount = bindings.buildAnd(state.builder, lhs: rhs, rhs: mask, name: "iushr_amt_\(instructionIndex)"),
               let zeroExtended = bindings.buildAnd(state.builder, lhs: lhs, rhs: lowMask, name: "iushr_in_\(instructionIndex)"),
               let shifted = bindings.buildLShr(state.builder, lhs: zeroExtended, rhs: amount, name: "iushr_s_\(instructionIndex)")
            {
                lowered = narrowTo32(shifted, name: "iushr")
            } else {
                lowered = nil
            }
        case "kk_op_lshl":
            if let mask = bindings.constInt(state.int64Type, value: 63),
               let amount = bindings.buildAnd(state.builder, lhs: rhs, rhs: mask, name: "lshl_amt_\(instructionIndex)")
            {
                lowered = bindings.buildShl(state.builder, lhs: lhs, rhs: amount, name: "lshl_\(instructionIndex)")
            } else {
                lowered = nil
            }
        case "kk_op_lshr":
            if let mask = bindings.constInt(state.int64Type, value: 63),
               let amount = bindings.buildAnd(state.builder, lhs: rhs, rhs: mask, name: "lshr_amt_\(instructionIndex)")
            {
                lowered = bindings.buildAShr(state.builder, lhs: lhs, rhs: amount, name: "lshr_\(instructionIndex)")
            } else {
                lowered = nil
            }
        case "kk_op_lushr":
            if let mask = bindings.constInt(state.int64Type, value: 63),
               let amount = bindings.buildAnd(state.builder, lhs: rhs, rhs: mask, name: "lushr_amt_\(instructionIndex)")
            {
                lowered = bindings.buildLShr(state.builder, lhs: lhs, rhs: amount, name: "lushr_\(instructionIndex)")
            } else {
                lowered = nil
            }
        case "kk_op_inv":
            lowered = bindings.buildNot(state.builder, value: lhs, name: "inv_\(instructionIndex)")
        case "kk_op_elvis":
            let lhsType = argumentTypes.indices.contains(0) ? argumentTypes[0] : nil
            let rhsType = argumentTypes.indices.contains(1) ? argumentTypes[1] : nil
            let lhsIsString = stringAggregateBridge.isStringAggregateType(lhsType)
            let rhsIsString = stringAggregateBridge.isStringAggregateType(rhsType)
            let resultIsString = stringAggregateBridge.isStringAggregateType(resultType)
            if resultIsString {
                let lhsValue: LLVMCAPIBindings.LLVMValueRef?
                if lhsIsString {
                    lhsValue = lhs
                } else {
                    lhsValue = stringAggregateBridge.bridgeRuntimeRawToStringAggregate(lhs, suffix: "elvis_\(instructionIndex)_lhs")
                }
                guard let typeLowering = state.typeLowering,
                      let lhsValue,
                      let lhsData = bindings.buildExtractValue(
                          state.builder,
                          aggregate: lhsValue,
                          index: 0,
                          name: "elvis_str_data_\(instructionIndex)"
                      ),
                      let nullData = bindings.constPointerNull(typeLowering.dataPointerType),
                      let isNull = bindings.buildICmpEqual(
                          state.builder,
                          lhs: lhsData,
                          rhs: nullData,
                          name: "elvis_string_isnull_\(instructionIndex)"
                      )
                else {
                    lowered = nil
                    break
                }
                let rhsValue: LLVMCAPIBindings.LLVMValueRef?
                if rhsIsString {
                    rhsValue = rhs
                } else {
                    rhsValue = stringAggregateBridge.bridgeRuntimeRawToStringAggregate(rhs, suffix: "elvis_\(instructionIndex)_rhs")
                }
                if let rhsValue {
                    lowered = bindings.buildSelect(
                        state.builder,
                        condition: isNull,
                        thenValue: rhsValue,
                        elseValue: lhsValue,
                        name: "elvis_\(instructionIndex)"
                    )
                } else {
                    lowered = nil
                }
            } else {
                let lhsValue: LLVMCAPIBindings.LLVMValueRef?
                if lhsIsString {
                    lhsValue = stringAggregateBridge.bridgeStringAggregateToRuntimeRaw(lhs, suffix: "elvis_\(instructionIndex)_lhs")
                } else {
                    lhsValue = lhs
                }
                let sentinel = bindings.constInt(state.int64Type, value: UInt64(bitPattern: Int64.min), signExtend: true) ?? state.zeroValue
                guard let lhsValue,
                      let isNull = bindings.buildICmpEqual(
                    state.builder,
                    lhs: lhsValue,
                    rhs: sentinel,
                    name: "elvis_isnull_\(instructionIndex)"
                ) else {
                    lowered = nil
                    break
                }
                let rhsValue: LLVMCAPIBindings.LLVMValueRef?
                if rhsIsString {
                    rhsValue = stringAggregateBridge.bridgeStringAggregateToRuntimeRaw(rhs, suffix: "elvis_\(instructionIndex)_rhs")
                } else {
                    rhsValue = rhs
                }
                if let rhsValue {
                    lowered = bindings.buildSelect(
                        state.builder,
                        condition: isNull,
                        thenValue: rhsValue,
                        elseValue: lhsValue,
                        name: "elvis_\(instructionIndex)"
                    )
                } else {
                    lowered = nil
                }
            }
        default:
            return (false, nil)
        }
        return (true, lowered)
    }

    // swiftlint:enable cyclomatic_complexity

    func emitConstantValue(
        _ expression: KIRExprKind,
        expectedType: TypeID? = nil,
        state: EmissionBuilderState,
        parameterValues: [SymbolID: LLVMCAPIBindings.LLVMValueRef],
        internalFunctions: [SymbolID: LLVMFunction],
        globalVariables: [SymbolID: LLVMCAPIBindings.LLVMValueRef] = [:],
        nameCounter: GeneratedNameCounter,
        declareExternalFunction: (String, Int, Bool) -> LLVMFunction?,
        declareExternalSymbolFunction: (SymbolID) -> LLVMFunction?,
        interner: StringInterner
    ) -> LLVMCAPIBindings.LLVMValueRef {
        let stringAggregateBridge = StringAggregateBridgeContext(
            emitter: self,
            state: state,
            typeSystem: typeSystem
        )

        func nullStringAggregateIfExpected() -> LLVMCAPIBindings.LLVMValueRef? {
            guard let expectedType,
                  let typeLowering = state.typeLowering,
                  let typeSystem,
                  case .stringStruct = typeSystem.kind(of: expectedType)
            else {
                return nil
            }
            return buildNullStringAggregate(
                builder: state.builder,
                lowering: typeLowering,
                name: nameCounter.nextName("null_string_")
            )
        }

        func bridgeRuntimeRawToStringAggregateIfNeeded(
            _ raw: LLVMCAPIBindings.LLVMValueRef,
            suffix: String
        ) -> LLVMCAPIBindings.LLVMValueRef? {
            guard let expectedType, stringAggregateBridge.isStringAggregateType(expectedType) else {
                return raw
            }
            return stringAggregateBridge.bridgeRuntimeRawToStringAggregate(raw, suffix: suffix)
        }

        switch expression {
        case let .intLiteral(number):
            if number == 0,
               let nullString = nullStringAggregateIfExpected()
            {
                return nullString
            }
            return bindings.constInt(state.int64Type, value: UInt64(bitPattern: number), signExtend: true) ?? state.zeroValue
        case let .longLiteral(number):
            return bindings.constInt(state.int64Type, value: UInt64(bitPattern: number), signExtend: true) ?? state.zeroValue
        case let .uintLiteral(number):
            return bindings.constInt(state.int64Type, value: number, signExtend: false) ?? state.zeroValue
        case let .ulongLiteral(number):
            return bindings.constInt(state.int64Type, value: number, signExtend: false) ?? state.zeroValue
        case let .floatLiteral(value):
            var f = Float(value)
            var bits: UInt32 = 0
            memcpy(&bits, &f, MemoryLayout<UInt32>.size)
            return bindings.constInt(state.int64Type, value: UInt64(bits)) ?? state.zeroValue
        case let .doubleLiteral(value):
            var d = value
            var bits: UInt64 = 0
            memcpy(&bits, &d, MemoryLayout<UInt64>.size)
            return bindings.constInt(state.int64Type, value: bits) ?? state.zeroValue
        case let .charLiteral(scalar):
            return bindings.constInt(state.int64Type, value: UInt64(scalar)) ?? state.zeroValue
        case let .boolLiteral(value):
            return bindings.constInt(state.int64Type, value: value ? 1 : 0) ?? state.zeroValue
        case let .stringLiteral(interned):
            let text = interner.resolve(interned)
            let globalStringPointerName = nameCounter.nextName("str_lit_")
            guard let globalStringPointer = bindings.buildGlobalStringPtrNullSafe(
                state.builder,
                context: state.context,
                module: state.module,
                value: text,
                name: globalStringPointerName
            ) else {
                return state.zeroValue
            }
            guard let pointerAsInt = bindings.buildPtrToInt(
                state.builder,
                value: globalStringPointer,
                type: state.int64Type,
                name: nameCounter.nextName("str_ptr_")
            ) else {
                return state.zeroValue
            }
            let lengthValue = bindings.constInt(state.int64Type, value: UInt64(text.utf8.count)) ?? state.zeroValue
            guard let stringFromUTF8 = declareExternalFunction(
                "__kk_string_literal_from_utf8",
                2,
                false
            ) else {
                return state.zeroValue
            }
            let raw = bindings.buildCall(
                state.builder,
                functionType: stringFromUTF8.type,
                callee: stringFromUTF8.value,
                arguments: [pointerAsInt, lengthValue],
                name: nameCounter.nextName("str_literal_")
            ) ?? state.zeroValue
            return bridgeRuntimeRawToStringAggregateIfNeeded(
                raw, suffix: nameCounter.nextName("literal_")
            ) ?? raw
        case let .externSymbolAddress(symbolName):
            let symbolStr = interner.resolve(symbolName)
            if let externFn = declareExternalFunction(symbolStr, 4, false) {
                return bindings.buildPtrToInt(
                    state.builder,
                    value: externFn.value,
                    type: state.int64Type,
                    name: "extern_addr_\(symbolStr)"
                ) ?? state.zeroValue
            }
            return state.zeroValue
        case let .symbolRef(symbol):
            var hasInternalFunction = internalFunctions[symbol] != nil
            var hasGlobal = globalVariables[symbol] != nil
            var hasExternalFunction = true
            while true {
                let plan = LeanNativeSymbolRefResolutionPlanner.authoritativePlan(
                    hasParameter: parameterValues[symbol] != nil,
                    hasInternalFunction: hasInternalFunction,
                    hasGlobal: hasGlobal,
                    hasExternalFunction: hasExternalFunction
                )
                switch plan.candidate {
                case .parameter:
                    return parameterValues[symbol] ?? state.zeroValue
                case .internalFunction:
                    if let internalFunction = internalFunctions[symbol],
                       let functionPointer = bindings.buildPtrToInt(
                           state.builder,
                           value: internalFunction.value,
                           type: state.int64Type,
                           name: nameCounter.nextName("fn_ptr_")
                       )
                    {
                        return functionPointer
                    }
                    if plan.failureAction == .continueSearch {
                        hasInternalFunction = false
                        continue
                    }
                    return state.zeroValue
                case .global:
                    guard let globalPtr = globalVariables[symbol],
                          let loaded = bindings.buildLoad(
                              state.builder,
                              type: state.int64Type,
                              pointer: globalPtr,
                              name: nameCounter.nextName("global_load_")
                          )
                    else {
                        if plan.failureAction == .continueSearch {
                            hasGlobal = false
                            continue
                        }
                        return state.zeroValue
                    }
                    return bridgeRuntimeRawToStringAggregateIfNeeded(
                        loaded,
                        suffix: nameCounter.nextName("global_")
                    ) ?? loaded
                case .externalFunction:
                    if let externFn = declareExternalSymbolFunction(symbol),
                       let functionPointer = bindings.buildPtrToInt(
                           state.builder,
                           value: externFn.value,
                           type: state.int64Type,
                           name: nameCounter.nextName("extern_fn_ptr_")
                       )
                    {
                        return functionPointer
                    }
                    if plan.failureAction == .continueSearch {
                        hasExternalFunction = false
                        continue
                    }
                    return state.zeroValue
                case .zero:
                    return state.zeroValue
                }
            }
        case let .temporary(raw):
            return bindings.constInt(
                state.int64Type,
                value: UInt64(bitPattern: Int64(raw)),
                signExtend: true
            ) ?? state.zeroValue
        case .null:
            if let nullString = nullStringAggregateIfExpected() {
                return nullString
            }
            return bindings.constInt(
                state.int64Type,
                value: UInt64(bitPattern: Int64.min),
                signExtend: true
            ) ?? state.zeroValue
        case .unit:
            return state.zeroValue
        }
    }
}
