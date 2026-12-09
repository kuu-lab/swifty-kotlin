import Foundation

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
