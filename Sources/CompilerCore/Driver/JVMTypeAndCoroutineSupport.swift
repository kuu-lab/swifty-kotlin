import Foundation

extension JVMClasspathIndex {
    func importedValueCarrier(for type: JVMValueType) -> JVMValueType? {
        guard let name = type.referenceName, let info = classes[name], info.isKotlinFileFacade == false,
              let unbox = info.methods.first(where: { $0.name == "unbox-impl" && !$0.isStatic && $0.parameters.isEmpty }),
              unbox.result != .unit,
              info.methods.contains(where: {
                  $0.name == "box-impl" && $0.isStatic && $0.descriptor == "(" + unbox.result.descriptor + ")L" + name + ";"
              }) else { return nil }
        return unbox.result
    }
}

extension JVMFunctionBuilder {
    func foreignResultType(_ physical: JVMValueType, resolved logical: JVMValueType) -> JVMValueType {
        if !context.options.stdlibOnly,
           physical == .long,
           logical.referenceName == "kotlin/time/Duration" {
            return physical
        }
        if context.jvmImports?.importedValueCarrier(for: logical)?.descriptor == physical.descriptor {
            return physical
        }
        return logical
    }
}

extension JVMProgramBuilder {
    func inlineSuspendBody(_ source: JVMFunction, exported: Bool) -> JVMFunction {
        var body = source
        let params = Array(source.locals.prefix(source.parameterCount))
        let slot = params.map { $0.slot + $0.type.width }.max() ?? 0
        let continuation = JVMValue(slot: slot, type: .reference("kotlin/coroutines/Continuation", nullable: false))
        func shift(_ value: JVMValue) -> JVMValue { JVMValue(slot: value.slot >= slot ? value.slot + 1 : value.slot, type: value.type) }
        body.locals = params + [continuation] + source.locals.dropFirst(source.parameterCount).map(shift)
        body.instructions = source.instructions.map { $0.mappingValues(shift) }
        body.parameterCount += 1
        body.inlineContinuation = continuation
        body.reference = source.reference.suspendABI
        if !exported {
            body.reference = JVMFunctionReference(name: source.reference.name + "$$forInline", parameters: body.reference.parameters, result: body.reference.result, owner: source.reference.owner, ownerIsInterface: source.reference.ownerIsInterface)
            body.access = ((source.access ?? 9) & 8) | 2 | 0x1000
            body.isPrivate = true; body.isSynthetic = true
        }
        if let signature = source.genericSignature, let end = signature.lastIndex(of: ")") {
            let logical = String(signature[signature.index(after: end)...])
            let boxed: [String: String] = ["V": "Lkotlin/Unit;", "B": "Ljava/lang/Byte;", "S": "Ljava/lang/Short;", "C": "Ljava/lang/Character;", "I": "Ljava/lang/Integer;", "J": "Ljava/lang/Long;", "F": "Ljava/lang/Float;", "D": "Ljava/lang/Double;", "Z": "Ljava/lang/Boolean;"]
            let unsignedNames = ["UInt", "ULong", "UByte", "UShort"].flatMap { ["kotlin/" + $0, "kotlin/" + $0 + "Array"] }
            let unsigned: String?
            if case let .named(name, _, _) = source.kotlinResult, unsignedNames.contains(name) { unsigned = "L" + name + ";" } else { unsigned = nil }
            body.genericSignature = String(signature[..<end]) + "Lkotlin/coroutines/Continuation<-" + (unsigned ?? boxed[logical] ?? logical) + ">;)Ljava/lang/Object;"
        }
        return body
    }
}

extension JVMProgramBuilder {
    func nullableInlineSuspendAdapters(_ representation: JVMSuspendValueResult) -> [JVMFunction] {
        let name = representation.boxed.referenceName!, owner = representation.adapterOwner ?? representation.boxed.referenceName!, object: JVMValueType = .reference("java/lang/Object", nullable: true)
        let input = JVMValue(slot: 0, type: object), check = JVMValue(slot: 1, type: .boolean), null = JVMValue(slot: 2, type: representation.boxed)
        let box = JVMValue(slot: 3, type: representation.boxed), raw = JVMValue(slot: 4, type: representation.underlying)
        let prefix: [JVMInstruction] = [.constant(.null, null), .referenceCompare(.equal, input, null, check), .jumpIfFalse(check, 0), .returnValue(null), .label(0)]
        let unbox = JVMForeignMethod(owner: name, name: "unbox-impl", descriptor: "()" + raw.type.descriptor, parameters: [], result: raw.type, isStatic: false, isInterface: false, isAbstract: false)
        let boxing = JVMForeignMethod(owner: name, name: "box-impl", descriptor: "(" + raw.type.descriptor + ")L" + name + ";", parameters: [raw.type], result: box.type, isStatic: true, isInterface: false, isAbstract: false)
        return [
            rawFunction(owner, name: "$unboxSuspend$inline", parameters: [object], result: object, access: 0x1009, locals: [input, check, null, box, raw], instructions: prefix + [.copy(input, box), .foreignCall(unbox, receiver: box, arguments: [], result: raw), .returnValue(raw)]),
            rawFunction(owner, name: "$boxSuspend$inline", parameters: [object], result: box.type, access: 0x1009, locals: [input, check, null, box, raw], instructions: prefix + [.copy(input, raw), .foreignCall(boxing, receiver: nil, arguments: [raw], result: box), .returnValue(box)])
        ]
    }
}

extension JVMProgramBuilder {
    func lowerNominalAccess(_ input: JVMProgram) throws -> JVMProgram {
        var program = input, additions: [String: [JVMFunction]] = [:], bridges: [String: JVMFunctionReference] = [:]
        let all = [program.internalClassName: program.functions].merging(Dictionary(uniqueKeysWithValues: program.classes.map { ($0.name, $0.functions) }), uniquingKeysWith: { $1 })
        func privateFunction(_ owner: String, _ name: String, _ descriptor: String) -> JVMFunction? {
            all[owner]?.first { $0.reference.name == name && $0.reference.descriptor == descriptor && ($0.isPrivate || ($0.access ?? 0) & 2 != 0) }
        }
        func accessor(_ method: JVMForeignMethod) throws -> JVMFunctionReference {
            let key = method.owner + method.name + method.descriptor
            if let old = bridges[key] { return old }
            let params = (method.isStatic ? [] : [JVMValueType.reference(method.owner, nullable: false)]) + method.parameters
            guard params.reduce(0, { $0 + $1.width }) <= 255 else { throw JVMFrontendError(message: "JVM synthetic private access exceeds the parameter slot limit.") }
            var slot = 0, locals: [JVMValue] = []
            for type in params { locals.append(JVMValue(slot: slot, type: type)); slot += type.width }
            let result = method.result == .unit ? nil : JVMValue(slot: slot, type: method.result)
            let receiver = method.isStatic ? nil : locals[0], args = method.isStatic ? locals : Array(locals.dropFirst())
            if let result { locals.append(result) }
            let name = "$access" + String(bridges.count)
            let interface = program.classes.first { $0.name == method.owner }?.isInterface == true
            let ref = JVMFunctionReference(name: name, parameters: params, result: method.result, owner: method.owner, ownerIsInterface: interface, isSuspend: method.isSuspend)
            var target = method; target.isSpecial = !method.isStatic
            var f = rawFunction(method.owner, name: name, parameters: params, result: method.result, access: 0x1009, locals: locals, instructions: [.foreignCall(target, receiver: receiver, arguments: args, result: result), .returnValue(result)])
            f.isSuspend = method.isSuspend
            additions[method.owner, default: []].append(f); bridges[key] = ref
            return ref
        }
        func fieldAccessor(_ field: JVMField, setter: Bool) -> JVMFunctionReference {
            let key = field.owner + "." + field.name + (setter ? "$set" : "$get")
            if let old = bridges[key] { return old }
            let isStatic = field.access & 8 != 0
            let object = JVMValue(slot: 0, type: .reference(field.owner, nullable: false)), value = JVMValue(slot: isStatic ? 0 : 1, type: field.type)
            let name = "$access" + String(bridges.count), params = (isStatic ? [] : [object.type]) + (setter ? [field.type] : []), result: JVMValueType = setter ? .unit : field.type
            let instructions: [JVMInstruction] = setter ? [isStatic ? .putStatic(field, value) : .putField(field, object, value), .returnValue(nil)] : [isStatic ? .getStatic(field, value) : .getField(field, object, value), .returnValue(value)]
            let ref = JVMFunctionReference(name: name, parameters: params, result: result, owner: field.owner)
            additions[field.owner, default: []].append(rawFunction(field.owner, name: name, parameters: params, result: result, access: 0x1009, locals: (isStatic ? [] : [object]) + [value], instructions: instructions))
            bridges[key] = ref; return ref
        }
        func transform(_ source: JVMFunction, owner: String) throws -> JVMFunction {
            var function = source, code: [JVMInstruction] = []
            for instruction in source.instructions {
                switch instruction {
                case let .getStatic(field, value) where field.owner != owner && field.access & 2 != 0:
                    code.append(.call(fieldAccessor(field, setter: false), [], value))
                case let .putStatic(field, value) where field.owner != owner && field.access & 2 != 0:
                    code.append(.call(fieldAccessor(field, setter: true), [value], nil))
                case let .getField(field, object, value) where field.owner != owner && field.access & 2 != 0:
                    code.append(.call(fieldAccessor(field, setter: false), [object], value))
                case let .putField(field, object, value) where field.owner != owner && field.access & 2 != 0:
                    code.append(.call(fieldAccessor(field, setter: true), [object, value], nil))
                case let .foreignCall(method, receiver, arguments, result) where method.owner != owner && privateFunction(method.owner, method.name, method.descriptor) != nil:
                    if method.isConstructor {
                        let marker: JVMValueType = .reference("kotlin/jvm/internal/DefaultConstructorMarker", nullable: true)
                        let key = method.owner + method.name + method.descriptor
                        let params = method.parameters + [marker]
                        guard params.reduce(1, { $0 + $1.width }) <= 255 else { throw JVMFrontendError(message: "JVM private constructor access exceeds the parameter slot limit.") }
                        if bridges[key] == nil {
                            let own = JVMValue(slot: 0, type: .reference(method.owner, nullable: false))
                            var slot = 1, locals = [own]
                            for type in params { locals.append(JVMValue(slot: slot, type: type)); slot += type.width }
                            let bridge = rawFunction(method.owner, name: "<init>", parameters: params, result: .unit, access: 0x1001, locals: locals, instructions: [.foreignCall(method, receiver: own, arguments: Array(locals.dropFirst().dropLast()), result: nil), .returnValue(nil)], constructor: true)
                            additions[method.owner, default: []].append(bridge)
                            bridges[key] = bridge.reference
                        }
                        let null = JVMValue(slot: function.locals.last.map { $0.slot + $0.type.width } ?? 0, type: marker)
                        function.locals.append(null); code.append(.constant(.null, null))
                        let target = JVMForeignMethod(owner: method.owner, name: "<init>", descriptor: "(" + params.map(\.descriptor).joined() + ")V", parameters: params, result: method.result, isStatic: false, isInterface: false, isAbstract: false)
                        code.append(.foreignCall(target, receiver: receiver, arguments: arguments + [null], result: result))
                    } else { code.append(.call(try accessor(method), (receiver.map { [$0] } ?? []) + arguments, result)) }
                case let .call(ref, args, result) where (ref.owner ?? owner) != owner && privateFunction(ref.owner ?? owner, ref.name, ref.descriptor) != nil:
                    var method = JVMForeignMethod(owner: ref.owner!, name: ref.name, descriptor: ref.descriptor, parameters: ref.parameters, result: ref.result, isStatic: true, isInterface: ref.ownerIsInterface, isAbstract: false)
                    method.isSuspend = ref.isSuspend
                    code.append(.call(try accessor(method), args, result))
                default: code.append(instruction)
                }
            }
            function.instructions = code; return function
        }
        program.functions = try program.functions.map { try transform($0, owner: program.internalClassName) }
        for i in program.classes.indices { program.classes[i].functions = try program.classes[i].functions.map { try transform($0, owner: program.classes[i].name) } }
        program.functions += additions[program.internalClassName] ?? []
        for i in program.classes.indices {
            for function in additions[program.classes[i].name] ?? [] where !program.classes[i].functions.contains(where: { $0.reference.name == function.reference.name && $0.reference.descriptor == function.reference.descriptor }) { program.classes[i].functions.append(function) }
        }
        if all.values.joined().contains(where: { $0.reference.parameters.contains(where: { $0.referenceName == "kotlin/jvm/internal/DefaultConstructorMarker" }) }) || classes.values.contains(where: { $0.modifiers.contains(.sealed) }) || !bridges.isEmpty || classes.values.contains(where: { $0.constructors.contains(where: { $0.1.valueParams.contains(where: \.hasDefaultValue) }) }) {
            if program.classes.contains(where: { $0.name == "kotlin/jvm/internal/DefaultConstructorMarker" }) {
                guard context.options.stdlibOnly else { throw JVMFrontendError(message: "Generated JVM constructor marker clashes with a source class.") }
            } else if context.jvmImports?.classes["kotlin/jvm/internal/DefaultConstructorMarker"] == nil {
                program.classes.append(rawClass("kotlin/jvm/internal/DefaultConstructorMarker", access: 0x31, isRuntimeFallback: true))
            }
        }
        return program
    }
}

extension JVMProgramBuilder {
    func valueSemantics(_ plan: JVMClassPlan, existing: [JVMFunction]) throws -> [JVMFunction] {
        guard let property = plan.properties.first(where: { $0.2.name == context.interner.resolve(plan.declaration!.primaryConstructorParams[0].name) })?.2, let field = property.field else { throw JVMFrontendError(message: "Missing JVM value-class storage.") }
        var functions: [JVMFunction] = []
        let ownType: JVMValueType = .reference(plan.name, nullable: false), any: JVMValueType = .reference("java/lang/Object", nullable: true)
        for planned in LeanJVMValueSemanticsPlanner.plans(existing: existing, fieldType: field.type) {
            let name = planned.method.name
            let b = try nominalBuilder(plan, name: name, parameters: planned.hasAnyParameter ? [any] : [], result: planned.resultKind.valueType)
            let own = b.thisValue!, stored = try b.value(field.type)
            b.instructions.append(.getField(field, own, stored))
            if planned.method == .equals {
                guard case let .equality(equalityPolicy) = planned.policy else {
                    preconditionFailure("Lean equality plan did not contain an equality policy.")
                }
                let check = try b.value(.boolean), no = b.label(), other = b.locals[1]
                b.instructions += [.instanceOf(other, plan.name, check), .jumpIfFalse(check, no)]
                let cast = try b.convert(other, to: ownType), right = try b.value(field.type)
                b.instructions.append(.getField(field, cast, right))
                switch equalityPolicy {
                case .floatCompare, .doubleCompare:
                    let type: JVMValueType = equalityPolicy == .floatCompare ? .float : .double
                    let comparison = try b.jdkCall(equalityPolicy == .floatCompare ? "java/lang/Float" : "java/lang/Double", "compare", [type, type], .int, arguments: [stored, right])!
                    b.instructions.append(.binary(.equal, comparison, try b.constant(.int(0), .int), check))
                case .direct:
                    b.instructions.append(.binary(.equal, stored, right, check))
                }
                b.instructions.append(.returnValue(check)); b.mark(no)
                b.instructions += [.constant(.boolean(false), check), .returnValue(check)]
            } else if planned.method == .hashCode {
                guard case let .hash(hashPolicy) = planned.policy else {
                    preconditionFailure("Lean hash plan did not contain a hash policy.")
                }
                let hash: JVMValue
                switch hashPolicy {
                case .primitiveArray:
                    hash = try b.jdkCall("java/util/Arrays", "hashCode", [field.type], .int, arguments: [stored])!
                case .objectArray:
                    hash = try b.jdkCall("java/util/Arrays", "hashCode", [.reference("[Ljava/lang/Object;", nullable: true)], .int, arguments: [stored])!
                case .primitiveSigned, .primitiveUnsigned:
                    hash = try b.jdkCall(JVMClasspathIndex.boxed(field.type).referenceName!, hashPolicy == .primitiveSigned ? "hashCode" : "hashCode-impl", [field.type], .int, arguments: [stored])!
                case .objects:
                    hash = try b.jdkCall("java/util/Objects", "hashCode", [any], .int, arguments: [stored])!
                }
                b.instructions.append(.returnValue(hash))
            } else {
                guard case let .render(renderPolicy) = planned.policy else {
                    preconditionFailure("Lean render plan did not contain a render policy.")
                }
                let text = try b.constructJDK("java/lang/StringBuilder")
                let displayName = context.options.stdlibOnly ? String(plan.name.split(separator: "/").last!.split(separator: "$", omittingEmptySubsequences: false).last!) : context.interner.resolve(plan.declaration!.name)
                let prefix = displayName + "(" + field.name + "="
                _ = try b.jdkCall("java/lang/StringBuilder", "append", [.string], text.type, receiver: text, arguments: [b.constant(.string(prefix), .string)])
                if renderPolicy == .primitiveArray || renderPolicy == .objectArray {
                    let parameter: JVMValueType = renderPolicy == .objectArray ? .reference("[Ljava/lang/Object;", nullable: true) : field.type
                    let rendered = try b.jdkCall("java/util/Arrays", "toString", [parameter], .string, arguments: [stored])!
                    _ = try b.jdkCall("java/lang/StringBuilder", "append", [.string], text.type, receiver: text, arguments: [rendered])
                } else {
                    guard let parameter = renderPolicy.appendParameter else {
                        preconditionFailure("Lean render policy did not provide a StringBuilder append parameter.")
                    }
                    _ = try b.jdkCall("java/lang/StringBuilder", "append", [parameter], text.type, receiver: text, arguments: [stored])
                }
                _ = try b.jdkCall("java/lang/StringBuilder", "append", [.string], text.type, receiver: text, arguments: [b.constant(.string(")"), .string)])
                b.instructions.append(.returnValue(try b.jdkCall("java/lang/StringBuilder", "toString", [], .string, receiver: text)))
            }
            var f = b.finish()
            f.access = planned.access
            f.isSynthetic = !planned.nonSynthetic
            f.kotlinParameters = planned.hasAnyParameter ? [.named("kotlin/Any", [], nullable: planned.kotlinParameterNullable)] : []
            f.kotlinResult = .named("kotlin/" + planned.resultKind.kotlinName, [], nullable: false)
            f.parameterNames = planned.parameterNamedOther ? ["other"] : []
            f.javaParameters = planned.javaParameterMetadata ? f.parameterNames.map { JVMMethodParameter($0) } : []
            f.isOperator = planned.isOperator
            functions.append(f)
        }
        return functions
    }
}

extension JVMProgramBuilder {
    func specialized(_ id: TypeID, visiting: Set<SymbolID> = []) -> TypeID {
        specialized(id, mapping: inlineTypeArguments, visiting: visiting)
    }
    func specialized(_ id: TypeID, mapping: [SymbolID: TypeID], visiting: Set<SymbolID> = []) -> TypeID {
        guard !mapping.isEmpty else { return id }
        switch sema.types.kind(of: id) {
        case let .typeParam(t):
            guard !visiting.contains(t.symbol), let replacement = mapping[t.symbol], replacement != id else { return id }
            let actual = specialized(replacement, mapping: mapping, visiting: visiting.union([t.symbol]))
            return t.nullability == .nullable ? sema.types.makeNullable(actual) : actual
        case let .intersection(parts): return sema.types.make(.intersection(parts.map { specialized($0, mapping: mapping, visiting: visiting) }))
        case let .classType(t):
            return sema.types.make(.classType(ClassType(classSymbol: t.classSymbol, args: t.args.map { arg in arg.mapTypes { specialized($0, mapping: mapping, visiting: visiting) } }, nullability: t.nullability)))
        case let .functionType(f):
            return sema.types.make(.functionType(FunctionType(contextReceivers: f.contextReceivers.map { specialized($0, mapping: mapping, visiting: visiting) }, receiver: f.receiver.map { specialized($0, mapping: mapping, visiting: visiting) }, params: f.params.map { specialized($0, mapping: mapping, visiting: visiting) }, returnType: specialized(f.returnType, mapping: mapping, visiting: visiting), isSuspend: f.isSuspend, isCallableReference: f.isCallableReference, nullability: f.nullability, throws: f.throws.map { specialized($0, mapping: mapping, visiting: visiting) })))
        default: return id
        }
    }
    func validReifiedArgument(_ id: TypeID) -> Bool {
        let result = reifiedTypeLeaf(specialized(id), specializeElement: { specialized($0) })
        return result.step != .reject
    }

    func isReifiedParameter(_ id: TypeID) -> Bool {
        if case let .typeParam(t) = sema.types.kind(of: id) { return sema.symbols.symbol(t.symbol)?.flags.contains(.reifiedTypeParameter) == true }
        return false
    }

    func reifiedUse(_ id: TypeID) -> String? {
        let actual = specialized(id)
        let result = reifiedTypeLeaf(actual, specializeElement: { $0 })
        guard result.step == .useParameter,
              case let .typeParam(parameter) = sema.types.kind(of: result.type),
              let symbol = sema.symbols.symbol(parameter.symbol)
        else { return nil }
        let name = context.interner.resolve(symbol.name)
        let suffix = sema.types.nullability(of: actual) == .nullable ? "?" : ""
        return String(repeating: "[", count: result.arrayDepth) + name + suffix
    }

    private func reifiedTypeLeaf(
        _ root: TypeID,
        specializeElement: (TypeID) -> TypeID
    ) -> (step: LeanParser.JVMReifiedTypeStep, type: TypeID, arrayDepth: Int) {
        var type = root
        var arrayDepth = 0
        while true {
            let (shape, element) = reifiedTypeShape(type)
            let step = LeanParser.jvmReifiedTypeStep(for: shape)
            guard step == .visitElement else { return (step, type, arrayDepth) }
            guard let element else {
                preconditionFailure("A reified array traversal requires an element type.")
            }
            type = specializeElement(element)
            arrayDepth += 1
        }
    }

    private func reifiedTypeShape(_ type: TypeID) -> (LeanParser.JVMReifiedTypeShape, TypeID?) {
        switch sema.types.kind(of: type) {
        case .typeParam:
            return (isReifiedParameter(type) ? .reifiedParameter : .plainParameter, nil)
        case let .classType(classType) where (try? className(classType.classSymbol)) == "kotlin/Array":
            switch classType.args.first {
            case nil: return (.arrayWithoutArgument, nil)
            case let .invariant(element)?: return (.invariantArray, element)
            case let .out(element)?: return (.outArray, element)
            case let .in(element)?: return (.inArray, element)
            case .star?: return (.starArray, nil)
            }
        default:
            return (.concrete, nil)
        }
    }
}

extension JVMProgramBuilder {
    func lowerValueCoroutineReturns(_ input: JVMProgram) throws -> JVMProgram {
        var output = input
        func adapt(_ source: JVMFunction) -> JVMFunction {
            let representation = source.suspendValueResult
            let plan = JVMValueCoroutineReturnPlan.authoritative(
                isAbstract: source.isAbstract,
                initialBoxNullable: representation?.boxed.isNullable
            )
            guard plan != .preserve, let representation else { return source }
            var function = source, code: [JVMInstruction] = []
            var slot = source.locals.map { $0.slot + $0.type.width }.max() ?? 0
            var next = source.instructions.compactMap(\.labelNumber).max().map { $0 + 1 } ?? 0
            func value(_ type: JVMValueType) -> JVMValue { let v = JVMValue(slot: slot, type: type); slot += type.width; function.locals.append(v); return v }
            func label() -> Int { defer { next += 1 }; return next }
            let object: JVMValueType = .reference("java/lang/Object", nullable: true)
            let marker = value(object), check = value(.boolean), boxed = value(representation.boxed), raw = value(representation.underlying)
            let getMarker = JVMForeignMethod(owner: "kotlin/coroutines/intrinsics/IntrinsicsKt", name: "getCOROUTINE_SUSPENDED", descriptor: "()Ljava/lang/Object;", parameters: [], result: object, isStatic: true, isInterface: false, isAbstract: false)
            let unbox = JVMForeignMethod(owner: representation.boxed.referenceName!, name: "unbox-impl", descriptor: "()" + representation.underlying.descriptor, parameters: [], result: representation.underlying, isStatic: false, isInterface: false, isAbstract: false)
            for instruction in source.instructions {
                guard case let .returnValue(result?) = instruction else { code.append(instruction); continue }
                let convert = label()
                code += [.foreignCall(getMarker, receiver: nil, arguments: [], result: marker), .referenceCompare(.equal, result, marker, check), .jumpIfFalse(check, convert), .returnValue(result), .label(convert)]
                if plan == .markerThenNullThenUnbox {
                    let nonnull = label(), null = value(object)
                    code += [.constant(.null, null), .referenceCompare(.equal, result, null, check), .jumpIfFalse(check, nonnull), .returnValue(result), .label(nonnull)]
                }
                code += [.copy(result, boxed), .foreignCall(unbox, receiver: boxed, arguments: [], result: raw), .returnValue(raw)]
            }
            function.instructions = code
            return function
        }
        output.functions = output.functions.map(adapt)
        for i in output.classes.indices { output.classes[i].functions = output.classes[i].functions.map(adapt) }
        return output
    }
}

enum JVMValueCoroutineReturnPlan: UInt8 {
    case preserve = 0
    case markerThenUnbox = 1
    case markerThenNullThenUnbox = 2

    private static let binding = JVMValueCoroutineReturnPlanScalar(resolve: LeanParser.resolveFeatureSymbol)

    static func authoritative(isAbstract: Bool, initialBoxNullable: Bool?) -> Self {
        let input = JVMValueCoroutineReturnPlanInput(
            isAbstract: isAbstract ? 1 : 0,
            hasInitialBox: initialBoxNullable == nil ? 0 : 1,
            boxIsNullable: initialBoxNullable == true ? 1 : 0
        )
        return requireLeanResult(binding?.call(input).flatMap { Self(rawValue: $0.plan) })
    }
}

private func valueSignatureTypes(_ signature: String) -> [String] {
    let characters = Array(signature)
    var types: [String] = [], index = 0
    while index < characters.count {
        let start = index
        if characters[index] == "*" { types.append("*"); index += 1; continue }
        while index < characters.count && ["[", "+", "-"].contains(characters[index]) { index += 1 }
        guard index < characters.count else { return [] }
        if characters[index] == "L" || characters[index] == "T" {
            var depth = 0
            repeat {
                let c = characters[index]; index += 1
                if c == "<" { depth += 1 }; if c == ">" { depth -= 1 }
                if c == ";" && depth == 0 { break }
            } while index < characters.count
        } else { index += 1 }
        types.append(String(characters[start..<index]))
    }
    return types
}

func adaptedValueSignature(_ function: JVMFunction, reference: JVMFunctionReference, receiverOffset: Int,
                           values: [String: (underlying: String, input: String, parameters: [String])]) -> String? {
    guard let signature = function.genericSignature, let open = signature.firstIndex(of: "("), let close = signature.firstIndex(of: ")") else { return nil }
    let parameters = valueSignatureTypes(String(signature[signature.index(after: open)..<close]))
    guard parameters.count == function.reference.parameters.count,
          reference.parameters.count == parameters.count + receiverOffset else { return nil }
    func adapted(_ source: String, from: JVMValueType, to: JVMValueType, input: Bool = false) -> String {
        guard from.descriptor != to.descriptor else { return source }
        guard let name = from.referenceName, let info = values[name], !info.underlying.hasPrefix("T"), !info.underlying.hasPrefix("[") else { return to.descriptor }
        var result = input ? info.input : info.underlying
        if let start = source.firstIndex(of: "<"), let end = source.lastIndex(of: ">") {
            let arguments = valueSignatureTypes(String(source[source.index(after: start)..<end]))
            var substitutions: [String: String] = [:]
            for (parameter, argument) in zip(info.parameters, arguments) {
                let unprojected = argument.first == "+" || argument.first == "-" ? String(argument.dropFirst()) : argument
                substitutions["T" + parameter + ";"] = unprojected == "*" ? "Ljava/lang/Object;" : unprojected
            }
            func substitute(_ field: String) -> String {
                if field.first == "T" { return substitutions[field] ?? field }
                if let first = field.first, ["[", "+", "-"].contains(first) { return String(first) + substitute(String(field.dropFirst())) }
                guard let open = field.firstIndex(of: "<"), let close = field.lastIndex(of: ">") else { return field }
                let arguments = valueSignatureTypes(String(field[field.index(after: open)..<close]))
                return String(field[...open]) + arguments.map(substitute).joined() + String(field[close...])
            }
            result = substitute(result)
        }
        // Kotlin suppresses declaration-site covariance for final concrete arguments.
        for name in ["String", "Integer", "Long", "Float", "Double", "Boolean", "Byte", "Short", "Character"] {
            result = result.replacingOccurrences(of: "+Ljava/lang/" + name + ";", with: "Ljava/lang/" + name + ";")
        }
        return result
    }
    var physical = Array(reference.parameters.prefix(receiverOffset)).map(\.descriptor)
    if receiverOffset == 1, let owner = reference.owner, let info = values[owner], !info.underlying.hasPrefix("T"), !info.underlying.hasPrefix("[") {
        physical[0] = info.input
    }
    for (i, parameter) in parameters.enumerated() {
        physical.append(adapted(parameter, from: function.reference.parameters[i], to: reference.parameters[i + receiverOffset], input: true))
    }
    let result = adapted(String(signature[signature.index(after: close)...]), from: function.reference.result, to: reference.result)
    return String(signature[..<open]) + "(" + physical.joined() + ")" + result
}

struct LeanJVMNominalCaptureStoragePlan {
    enum CandidateKind: UInt64 {
        case local = 0
        case valueParameter = 1
        case other = 2
    }

    enum Storage: UInt64 {
        case direct = 0
        case delegatedObjectArray = 1
        case elementArrayCell = 2
    }

    struct Facts: Equatable {
        let hasSymbolInfo: Bool
        let kind: CandidateKind
        let hasCapturedLocalType: Bool
        let hasPropertyType: Bool
        let elementIsUnit: Bool
        let mutable: Bool
        let delegated: Bool
        let contractInitialized: Bool
        let semanticIsFunctionType: Bool
        let lateinit: Bool
    }

    struct Row: Equatable {
        let included: Bool
        let captureIndex: Int
        let storage: Storage
        let boxesUnit: Bool
        let mutable: Bool
        let deferredInitialization: Bool
        let attachesFunctionType: Bool
        let attachesDelegateSymbol: Bool
        let attachesLateName: Bool
        let usesCapturedLocalType: Bool
    }

    private static let inputWidth = 10
    private static let outputWidth = 10

    static func plan(_ candidates: [Facts]) -> [Row] {
        var words: [UInt64] = []
        for candidate in candidates {
            words.append(candidate.hasSymbolInfo ? 1 : 0)
            words.append(candidate.kind.rawValue)
            words.append(candidate.hasCapturedLocalType ? 1 : 0)
            words.append(candidate.hasPropertyType ? 1 : 0)
            words.append(candidate.elementIsUnit ? 1 : 0)
            words.append(candidate.mutable ? 1 : 0)
            words.append(candidate.delegated ? 1 : 0)
            words.append(candidate.contractInitialized ? 1 : 0)
            words.append(candidate.semanticIsFunctionType ? 1 : 0)
            words.append(candidate.lateinit ? 1 : 0)
        }
        let result = requireLeanResult(LeanParser.runScan(JVMNominalCaptureStorageInput(words: words)))
        precondition(result.valid == 1, "Lean JVM nominal capture planner rejected its input encoding")
        precondition(result.rows.count == candidates.count * outputWidth, "Lean JVM nominal capture planner returned an incomplete layout")
        return (0 ..< candidates.count).map { index in
            let offset = index * outputWidth
            let storage = requireLeanResult(Storage(rawValue: result.rows[offset + 2]))
            return Row(
                included: result.rows[offset + 0] == 1,
                captureIndex: Int(result.rows[offset + 1]),
                storage: storage,
                boxesUnit: result.rows[offset + 3] == 1,
                mutable: result.rows[offset + 4] == 1,
                deferredInitialization: result.rows[offset + 5] == 1,
                attachesFunctionType: result.rows[offset + 6] == 1,
                attachesDelegateSymbol: result.rows[offset + 7] == 1,
                attachesLateName: result.rows[offset + 8] == 1,
                usesCapturedLocalType: result.rows[offset + 9] == 1
            )
        }
    }

    static func storageTypes(element: JVMValueType, storage: Storage) -> (field: JVMValueType, cell: JVMValueType?) {
        switch storage {
        case .direct:
            return (element, nil)
        case .delegatedObjectArray:
            let type = JVMValueType.reference("[Ljava/lang/Object;", nullable: false)
            return (type, type)
        case .elementArrayCell:
            let type = JVMValueType.reference("[" + element.descriptor, nullable: false)
            return (type, type)
        }
    }
}

enum LeanJVMUnsignedConversionPolicy {
    enum Use {
        case call(declaredResult: JVMValueType, isSuspend: Bool)
        case arrayLoad
        case arrayStore(arrayType: JVMValueType)
        case print
        case returnValue
    }

    private enum Temporary: UInt8 {
        case unchanged = 0
        case declaredResult = 1
        case boxedArray = 2
        case nullableObject = 3
    }

    private static let copyBinding = JVMUnsignedCopyScalar(resolve: LeanParser.resolveFeatureSymbol)
    private static let temporaryBinding = JVMUnsignedTemporaryScalar(resolve: LeanParser.resolveFeatureSymbol)

    static func needsNullCheck(from source: JVMValueType, to target: JVMValueType) -> Bool {
        let input = JVMUnsignedCopyInput(
            typesDiffer: source != target ? 1 : 0,
            targetNullable: target.isNullable ? 1 : 0,
            sourceReference: source.referenceName != nil ? 1 : 0,
            targetReference: target.referenceName != nil ? 1 : 0,
            sourceNullableUnsignedArray: isNullableUnsignedArray(source) ? 1 : 0,
            targetNullableUnsignedArray: isNullableUnsignedArray(target) ? 1 : 0
        )
        switch copyBinding?.call(input)?.nullCheck {
        case 0: return false
        case 1: return true
        default: preconditionFailure("Lean did not return a valid JVM unsigned copy decision.")
        }
    }

    static func temporaryType(
        for use: Use, valueType: JVMValueType, hasInlineContinuation: Bool
    ) -> JVMValueType? {
        let operation: UInt8
        var declaredResult: JVMValueType?
        var calleeSuspend = false
        var arrayHasUnsignedName = false
        switch use {
        case let .call(result, isSuspend):
            operation = 0
            declaredResult = result
            calleeSuspend = isSuspend
        case .arrayLoad:
            operation = 1
        case let .arrayStore(arrayType):
            operation = 2
            arrayHasUnsignedName = arrayType.unsignedName != nil
        case .print:
            operation = 3
        case .returnValue:
            operation = 4
        }

        let input = JVMUnsignedTemporaryInput(
            use: operation,
            nullableUnsignedArray: isNullableUnsignedArray(valueType) ? 1 : 0,
            typesDiffer: declaredResult.map { $0 != valueType } == true ? 1 : 0,
            calleeSuspend: calleeSuspend ? 1 : 0,
            inlineContinuation: hasInlineContinuation ? 1 : 0,
            arrayHasUnsignedName: arrayHasUnsignedName ? 1 : 0
        )
        guard let result = temporaryBinding?.call(input), let temporary = Temporary(rawValue: result.tag) else {
            preconditionFailure("Lean did not return a valid JVM unsigned temporary decision.")
        }
        switch temporary {
        case .unchanged:
            return nil
        case .declaredResult:
            guard let declaredResult else {
                preconditionFailure("Lean requested a JVM call result for an instruction without a callee.")
            }
            return declaredResult
        case .boxedArray:
            return JVMClasspathIndex.boxed(valueType)
        case .nullableObject:
            return .reference("java/lang/Object", nullable: true)
        }
    }

    private static func isNullableUnsignedArray(_ type: JVMValueType) -> Bool {
        if case .unsignedArray(_, true) = type { return true }
        return false
    }
}
