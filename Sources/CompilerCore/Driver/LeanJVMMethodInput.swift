package enum LeanJVMMethodInput {
    package struct HandlerRange: Equatable {
        package let protectedInstructions: Range<Int>
        package let handlerInstruction: Int
        package let catchType: String?
    }

    package struct Layout {
        package let descriptor: String
        package let receiverSlot: Int?
        package let parameterSlots: [Int]
        package let maxLocals: Int
        package let handlers: [HandlerRange]
    }

    package static func validate(_ function: JVMFunction, owner: String) -> Layout? {
        // Match the emitter's fallback ACC_STATIC bit when access has not been set.
        let defaultAccess: UInt16 = function.isAbstract ? 0x0401 : 0x0009
        let isInstance = (function.access ?? defaultAccess) & 0x0008 == 0
        var input = JVMMethodInputEncoder()
        input.append(owner)
        input.append(function.reference.name)
        input.append(isInstance)
        input.append(function.isConstructor)
        input.append(function.isSuspend)
        input.append(function.isAbstract)
        input.append(function.reference.parameters) { $0.append($1.descriptor) }
        input.append(function.reference.result.descriptor)
        input.append(function.parameterCount)
        input.append(function.locals) { $0.append($1) }
        input.appendOptional(function.inlineContinuation) { $0.append($1) }
        input.append(function.instructions) { $0.append($1) }
        input.append(function.handlers) { encoder, handler in
            encoder.append(handler.start)
            encoder.append(handler.end)
            encoder.append(handler.handler)
            encoder.appendOptional(handler.type) { $0.append($1) }
        }

        let parameterCount = function.reference.parameters.count
        let physicalDescriptor = function.reference.descriptor
        var descriptor = JVMMethodInputEncoder()
        descriptor.append(physicalDescriptor)
        let bodyOffset = input.words.count + descriptor.words.count
        let outputCount = bodyOffset + 1 + parameterCount + 3 * function.handlers.count
        guard let output = LeanParser.roundTripJVMMethodInput(input.words, outputCount: outputCount),
              output.prefix(input.words.count).elementsEqual(input.words),
              output[input.words.count..<bodyOffset].elementsEqual(descriptor.words)
        else { return nil }

        let result = output.dropFirst(bodyOffset)
        let parameterSlots = result.dropFirst().prefix(parameterCount).compactMap { Int(exactly: $0) }
        guard parameterSlots.count == parameterCount,
              let maxLocals = Int(exactly: result[result.startIndex])
        else { return nil }
        var handlers: [HandlerRange] = []
        var index = result.startIndex + 1 + parameterCount
        let instructionCount = function.instructions.count
        for handler in function.handlers {
            guard let start = Int(exactly: result[index]), let end = Int(exactly: result[index + 1]),
                  let target = Int(exactly: result[index + 2]),
                  start <= end, end < instructionCount, target < instructionCount
            else { return nil }
            handlers.append(HandlerRange(protectedInstructions: start..<end, handlerInstruction: target, catchType: handler.type))
            index += 3
        }
        return Layout(
            descriptor: physicalDescriptor, receiverSlot: isInstance ? 0 : nil, parameterSlots: parameterSlots,
            maxLocals: maxLocals, handlers: handlers
        )
    }
}

private struct JVMMethodInputEncoder {
    var words: [UInt64] = []

    mutating func append(_ value: Int) { words.append(UInt64(bitPattern: Int64(value))) }
    mutating func append(_ value: Bool) { append(value ? 1 : 0) }

    mutating func append(_ text: String) {
        append(text.utf8.count)
        words.append(contentsOf: text.utf8.lazy.map(UInt64.init))
    }

    mutating func append<Element>(_ items: [Element], encode: (inout Self, Element) -> Void) {
        append(items.count)
        for item in items { encode(&self, item) }
    }

    mutating func appendOptional<Element>(_ item: Element?, encode: (inout Self, Element) -> Void) {
        append(item != nil)
        if let item { encode(&self, item) }
    }

    mutating func append(_ type: JVMValueType) {
        append(type.descriptor)
        switch type {
        case .uint: append("uint")
        case .ulong: append("ulong")
        case .ubyte: append("ubyte")
        case .ushort: append("ushort")
        case .string: append("string")
        case let .unsignedArray(element, nullable):
            append(nullable ? element.rawValue + "Array?" : element.rawValue + "Array")
        case let .reference(_, nullable, platform):
            append(platform ? (nullable ? "platform?" : "platform") : "reference" + (nullable ? "?" : ""))
        default: append("")
        }
    }

    mutating func append(_ value: JVMValue) {
        append(value.slot)
        append(value.type)
    }

    mutating func append(_ reference: JVMFunctionReference) {
        appendOptional(reference.owner) { $0.append($1) }
        append(reference.name)
        append(reference.parameters) { $0.append($1) }
        append(reference.result)
        append(reference.ownerIsInterface)
        append(reference.isSuspend)
        append(reference.suspendDefaultMasks)
    }

    mutating func append(_ method: JVMForeignMethod) {
        append(method.owner)
        append(method.name)
        append(method.descriptor)
        append(method.parameters) { $0.append($1) }
        append(method.result)
        append(method.isStatic)
        append(method.isInterface)
        append(method.isSpecial)
        append(method.isSuspend)
        append(method.takesReceiverAsArgument)
    }

    mutating func append(_ field: JVMField) {
        append(field.owner)
        append(field.name)
        append(field.type)
    }

    mutating func append(_ constant: JVMConstant) {
        switch constant {
        case let .int(value): append("int"); append(Int(value))
        case let .long(value): append("long"); words.append(UInt64(bitPattern: value))
        case let .float(value): append("float"); words.append(UInt64(value.bitPattern))
        case let .double(value): append("double"); words.append(value.bitPattern)
        case let .boolean(value): append("boolean"); append(value)
        case let .string(value): append("string"); append(value)
        case .null: append("null")
        }
    }

    mutating func append(_ instruction: JVMInstruction) {
        // The Lean contract checks local and label operands. Other emission
        // operands travel with the instruction as a length-delimited payload.
        var payload = JVMMethodInputEncoder()
        let opcode: String
        switch instruction {
        case let .constant(constant, _): opcode = "constant"; payload.append(constant)
        case let .callableSignature(owner, name, descriptor, _):
            opcode = "callableSignature"
            payload.append(owner)
            payload.append(name)
            payload.append(descriptor)
        case let .classLiteral(name, _): opcode = "classLiteral"; payload.append(name)
        case let .reifiedOperation(kind, name, _, _):
            opcode = "reifiedOperation"; payload.append(kind); payload.append(name)
        case .copy: opcode = "copy"
        case let .binary(op, _, _, _): opcode = "binary"; payload.append(String(describing: op))
        case let .referenceCompare(op, _, _, _): opcode = "referenceCompare"; payload.append(String(describing: op))
        case let .unary(op, _, _): opcode = "unary"; payload.append(String(describing: op))
        case let .call(reference, _, result):
            opcode = "call"; payload.append(reference); payload.append(result != nil)
        case let .invokeDynamic(name, descriptor, _, samDescriptor, implementation, instantiatedDescriptor, _):
            opcode = "invokeDynamic"
            payload.append(name)
            payload.append(descriptor)
            payload.append(samDescriptor)
            payload.append(implementation)
            payload.append(instantiatedDescriptor)
        case let .allocate(name, _): opcode = "allocate"; payload.append(name)
        case let .initializeClass(name): opcode = "initializeClass"; payload.append(name)
        case .abandonAllocations: opcode = "abandonAllocations"
        case let .foreignCall(method, receiver, _, result):
            opcode = "foreignCall"
            payload.append(method)
            payload.append(receiver != nil)
            payload.append(result != nil)
        case let .getStatic(field, _): opcode = "getStatic"; payload.append(field)
        case let .putStatic(field, _): opcode = "putStatic"; payload.append(field)
        case let .getField(field, _, _): opcode = "getField"; payload.append(field)
        case let .putField(field, _, _): opcode = "putField"; payload.append(field)
        case let .newArray(type, _, _): opcode = "newArray"; payload.append(type)
        case .arrayLength: opcode = "arrayLength"
        case .arrayGet: opcode = "arrayGet"
        case .arraySet: opcode = "arraySet"
        case let .instanceOf(_, name, _): opcode = "instanceOf"; payload.append(name)
        case .throwValue: opcode = "throwValue"
        case let .monitor(_, enter): opcode = "monitor"; payload.append(enter)
        case .regionBoundary: opcode = "regionBoundary"
        case let .inlineFinallyMarker(depth, start):
            opcode = "inlineFinallyMarker"; payload.append(depth); payload.append(start)
        case .exceptionHandler: opcode = "exceptionHandler"
        case let .print(_, newline): opcode = "print"; payload.append(newline)
        case .label: opcode = "label"
        case .jump: opcode = "jump"
        case .jumpIfFalse: opcode = "jumpIfFalse"
        case let .defaultArgument(_, bit, _): opcode = "defaultArgument"; payload.append(Int(bit))
        case .returnValue: opcode = "returnValue"
        }
        append(opcode)
        appendOptional(instruction.labelNumber) { $0.append($1) }
        var operands: [JVMValue] = []
        _ = instruction.mappingValues { value in
            operands.append(value)
            return value
        }
        append(operands) { $0.append($1) }
        append(payload.words.count)
        words.append(contentsOf: payload.words)
    }
}
