import CompilerCore

extension NativeEmitter {
    struct LLVMTypeLowering {
        let int64Type: LLVMCAPIBindings.LLVMTypeRef
        let dataPointerType: LLVMCAPIBindings.LLVMTypeRef
        let stringStructType: LLVMCAPIBindings.LLVMTypeRef
    }

    func makeLLVMTypeLowering(
        context: LLVMCAPIBindings.LLVMContextRef,
        int64Type: LLVMCAPIBindings.LLVMTypeRef
    ) -> LLVMTypeLowering? {
        guard let int8Type = bindings.int8Type(context: context),
              let dataPointerType = bindings.pointerType(int8Type, addressSpace: 0)
        else {
            return nil
        }
        var aggregateElements = [LLVMCAPIBindings.LLVMTypeRef](
            repeating: int64Type, count: 4
        )
        aggregateElements[LeanPhysicalTypeLowering.authoritativeFieldIndex(.data)] = dataPointerType
        guard let stringStructType = bindings.structType(
            context: context,
            elements: aggregateElements
        )
        else {
            return nil
        }
        return LLVMTypeLowering(
            int64Type: int64Type,
            dataPointerType: dataPointerType,
            stringStructType: stringStructType
        )
    }

    func loweredLLVMType(
        for type: TypeID?,
        lowering: LLVMTypeLowering?,
        defaultType: LLVMCAPIBindings.LLVMTypeRef
    ) -> LLVMCAPIBindings.LLVMTypeRef {
        guard let type,
              let lowering,
              let typeSystem
        else {
            return defaultType
        }
        let isStringStruct = if case .stringStruct = typeSystem.kind(of: type) {
            true
        } else {
            false
        }
        return switch LeanPhysicalTypeLowering.authoritativeRepr(isStringStruct: isStringStruct) {
        case .stringStructAggregate:
            lowering.stringStructType
        case .int64Scalar:
            lowering.int64Type
        }
    }

    func zeroLLVMValue(
        for type: TypeID?,
        lowering: LLVMTypeLowering?,
        int64Type: LLVMCAPIBindings.LLVMTypeRef,
        context: LLVMCAPIBindings.LLVMContextRef? = nil
    ) -> LLVMCAPIBindings.LLVMValueRef? {
        guard let type,
              let lowering,
              let typeSystem
        else {
            return bindings.constInt(int64Type, value: 0)
        }
        let isStringStruct = if case .stringStruct = typeSystem.kind(of: type) {
            true
        } else {
            false
        }
        if LeanPhysicalTypeLowering.usesIntegerZero(isStringStruct: isStringStruct) {
            return bindings.constInt(int64Type, value: 0)
        }
        return constNullStringAggregate(context: context, lowering: lowering)
    }

    func constNullStringAggregate(
        context: LLVMCAPIBindings.LLVMContextRef?,
        lowering: LLVMTypeLowering
    ) -> LLVMCAPIBindings.LLVMValueRef? {
        guard let nullData = bindings.constPointerNull(lowering.dataPointerType),
              let zero = bindings.constInt(lowering.int64Type, value: 0)
        else {
            return nil
        }
        return bindings.constStruct(context: context, values: [nullData, zero, zero, zero])
    }

    func buildStringAggregate(
        builder: LLVMCAPIBindings.LLVMBuilderRef?,
        lowering: LLVMTypeLowering,
        data: LLVMCAPIBindings.LLVMValueRef?,
        length: LLVMCAPIBindings.LLVMValueRef?,
        byteCount: LLVMCAPIBindings.LLVMValueRef?,
        hash: LLVMCAPIBindings.LLVMValueRef?,
        name: String
    ) -> LLVMCAPIBindings.LLVMValueRef? {
        guard var aggregate = bindings.getUndef(type: lowering.stringStructType) else {
            return nil
        }
        aggregate = bindings.buildInsertValue(builder, aggregate: aggregate, element: data, index: UInt32(LeanPhysicalTypeLowering.authoritativeFieldIndex(.data)), name: "\(name)_data") ?? aggregate
        aggregate = bindings.buildInsertValue(builder, aggregate: aggregate, element: length, index: UInt32(LeanPhysicalTypeLowering.authoritativeFieldIndex(.length)), name: "\(name)_length") ?? aggregate
        aggregate = bindings.buildInsertValue(builder, aggregate: aggregate, element: byteCount, index: UInt32(LeanPhysicalTypeLowering.authoritativeFieldIndex(.byteCount)), name: "\(name)_byte_count") ?? aggregate
        aggregate = bindings.buildInsertValue(builder, aggregate: aggregate, element: hash, index: UInt32(LeanPhysicalTypeLowering.authoritativeFieldIndex(.hash)), name: "\(name)_hash") ?? aggregate
        return aggregate
    }

    func buildNullStringAggregate(
        builder: LLVMCAPIBindings.LLVMBuilderRef?,
        lowering: LLVMTypeLowering,
        name: String
    ) -> LLVMCAPIBindings.LLVMValueRef? {
        guard let nullData = bindings.constPointerNull(lowering.dataPointerType),
              let zero = bindings.constInt(lowering.int64Type, value: 0)
        else {
            return nil
        }
        return buildStringAggregate(
            builder: builder,
            lowering: lowering,
            data: nullData,
            length: zero,
            byteCount: zero,
            hash: zero,
            name: name
        )
    }
}
