extension JVMProgramBuilder {
    func lowerUnsignedConversions(_ input: JVMProgram) throws -> JVMProgram {
        var output = input
        func transform(_ source: JVMFunction) throws -> JVMFunction {
            var f = source
            var code: [JVMInstruction] = []
            var slot = f.locals.map { $0.slot + $0.type.width }.max() ?? 0
            var next = f.instructions.compactMap(\.labelNumber).max().map { $0 + 1 } ?? 0
            let hasInlineContinuation = source.inlineContinuation != nil

            func value(_ type: JVMValueType) -> JVMValue {
                let local = JVMValue(slot: slot, type: type)
                slot += type.width
                f.locals.append(local)
                return local
            }
            func label() -> Int {
                defer { next += 1 }
                return next
            }
            func convert(_ from: JVMValue, _ to: JVMValue) {
                guard LeanJVMUnsignedConversionPolicy.needsNullCheck(from: from.type, to: to.type) else {
                    code.append(.copy(from, to))
                    return
                }
                let null = value(.reference("java/lang/Object", nullable: true))
                let check = value(.boolean)
                let nonnull = label()
                let end = label()
                code += [
                    .constant(.null, null),
                    .referenceCompare(.equal, from, null, check),
                    .jumpIfFalse(check, nonnull),
                    .constant(.null, to),
                    .jump(end),
                    .label(nonnull),
                    .copy(from, to),
                    .label(end),
                ]
            }
            func temporary(_ use: LeanJVMUnsignedConversionPolicy.Use, _ operand: JVMValue) -> JVMValue? {
                LeanJVMUnsignedConversionPolicy.temporaryType(
                    for: use, valueType: operand.type, hasInlineContinuation: hasInlineContinuation
                ).map(value)
            }

            for instruction in source.instructions {
                switch instruction {
                case let .copy(from, to):
                    convert(from, to)
                case let .foreignCall(method, receiver, args, result?):
                    guard let raw = temporary(.call(declaredResult: method.result, isSuspend: method.isSuspend), result) else {
                        code.append(instruction)
                        continue
                    }
                    code.append(.foreignCall(method, receiver: receiver, arguments: args, result: raw))
                    convert(raw, result)
                case let .call(ref, args, result?):
                    guard let raw = temporary(.call(declaredResult: ref.result, isSuspend: ref.isSuspend), result) else {
                        code.append(instruction)
                        continue
                    }
                    code.append(.call(ref, args, raw))
                    convert(raw, result)
                case let .arrayGet(array, index, result):
                    guard let raw = temporary(.arrayLoad, result) else {
                        code.append(instruction)
                        continue
                    }
                    code.append(.arrayGet(array, index, raw))
                    convert(raw, result)
                case let .arraySet(array, index, source):
                    guard let boxed = temporary(.arrayStore(arrayType: array.type), source) else {
                        code.append(instruction)
                        continue
                    }
                    convert(source, boxed)
                    code.append(.arraySet(array, index, boxed))
                case let .print(source?, newline):
                    guard let boxed = temporary(.print, source) else {
                        code.append(instruction)
                        continue
                    }
                    convert(source, boxed)
                    code.append(.print(boxed, newline: newline))
                case let .returnValue(source?):
                    guard let boxed = temporary(.returnValue, source) else {
                        code.append(instruction)
                        continue
                    }
                    convert(source, boxed)
                    code.append(.returnValue(boxed))
                default:
                    code.append(instruction)
                }
            }
            guard slot <= 65535 else { throw JVMFrontendError(message: "JVM unsigned conversion local slot limit exceeded.") }
            f.instructions = code
            return f
        }
        output.functions = try output.functions.map(transform)
        for i in output.classes.indices { output.classes[i].functions = try output.classes[i].functions.map(transform) }
        return output
    }
}
