extension JVMFunctionBuilder {
    func enumStaticMethod(for selected: SymbolID) -> JVMForeignMethod? {
        let sema = program.sema
        guard let parent = sema.symbols.parentSymbol(for: selected),
              let member = sema.symbols.symbol(selected),
              sema.symbols.generatedEnumStaticFunction(
                  for: parent, named: member.name, types: sema.types, interner: context.interner
              ) == selected,
              let owner = try? program.className(parent)
        else { return nil }
        let name = context.interner.resolve(member.name)
        let parameters: [JVMValueType] = name == "valueOf" ? [.string] : []
        let result = JVMValueType.reference(name == "valueOf" ? owner : "[L" + owner + ";", nullable: false)
        return JVMForeignMethod(
            owner: owner, name: name, descriptor: "(" + parameters.map(\.descriptor).joined() + ")" + result.descriptor,
            parameters: parameters, result: result, isStatic: true, isInterface: false, isAbstract: false
        )
    }

    func isEnumFunctionReference(_ symbol: SymbolID) -> Bool {
        let symbols = program.sema.symbols
        guard let declaration = symbols.symbol(symbol),
              ["values", "valueOf"].contains(context.interner.resolve(declaration.name)),
              let parent = symbols.parentSymbol(for: symbol)
        else { return false }
        if symbols.symbol(parent)?.kind == .enumClass {
            return enumStaticMethod(for: symbol) != nil
        }
        guard let owner = symbols.parentSymbol(for: parent),
              symbols.symbol(owner)?.kind == .enumClass
        else { return false }
        return symbols.companionObjectSymbol(for: owner) == parent
    }

    private func enumStaticCall(_ id: ExprID, args: [CallArgument]) throws -> JVMIntrinsicResult? {
        let sema = program.sema
        guard let binding = sema.bindings.callBinding(for: id) else { return nil }
        if sema.wellKnownSymbols.enumIntrinsic(for: binding.chosenCallee) == .enumValueOf,
           args.count == 1, let type = binding.substitutedTypeArguments.first,
           case let .classType(actual) = sema.types.kind(of: program.specialized(type)),
           actual.nullability == .nonNull, sema.symbols.symbol(actual.classSymbol)?.kind == .enumClass
        {
            let owner = try program.className(actual.classSymbol)
            return JVMIntrinsicResult(value: try jdkCall(
                owner, "valueOf", [.string], .reference(owner, nullable: false),
                arguments: [requireValue(args[0].expr)], resolved: program.expressionType(id)
            ))
        }
        guard let method = enumStaticMethod(for: binding.chosenCallee) else { return nil }
        guard args.count == method.parameters.count, !args.contains(where: \.isSpread)
        else { throw fail("Unsupported JVM enum static call.", id) }
        return JVMIntrinsicResult(value: try jdkCall(
            method.owner, method.name, method.parameters, method.result,
            arguments: args.map { try requireValue($0.expr) }, resolved: program.expressionType(id)
        ))
    }

    func implicitEnumProperty(_ id: ExprID) throws -> JVMValue? {
        let sema = program.sema
        guard let selected = sema.bindings.identifierSymbol(for: id) ?? sema.bindings.callBinding(for: id)?.chosenCallee,
              let property = sema.symbols.symbol(sema.symbols.propertySymbol(forAccessor: selected) ?? selected),
              property.kind == .property,
              let parent = sema.symbols.parentSymbol(for: property.id) else { return nil }
        let name = context.interner.resolve(property.name)
        if name == "entries", property.flags.contains(.static), let plan = program.classes[parent], plan.isEnum {
            return try jdkCall(plan.name, "getEntries", [], program.enumEntriesField(plan).type)
        }
        guard name == "name" || name == "ordinal",
              let declaringType = sema.symbols.symbol(parent),
              declaringType.fqName.map(context.interner.resolve) == ["kotlin", "Enum"]
                || (declaringType.kind == .enumClass && property.flags.contains(.synthetic)) else { return nil }
        let implicit = sema.bindings.implicitReceiverOuterReceiver(for: id).flatMap { contextualReceivers[$0] }
        let enumOwner = "java/lang/Enum"
        guard let receiver = implicit ?? [extensionValue, beforeDelegation ? nil : thisValue].compactMap({ $0 }).first(where: { isMemberReceiver($0, owner: enumOwner) }) else {
            throw fail("JVM enum property requires an initialized receiver.", id)
        }
        return try jdkCall(enumOwner, name, [], name == "name" ? .string : .int, receiver: receiver)
    }

    func loadStatic(_ field: JVMField) throws -> JVMValue {
        let result = try value(field.type)
        instructions.append(.getStatic(field, result))
        return result
    }
    func loadUnit() throws -> JVMValue {
        try loadStatic(JVMField(owner: "kotlin/Unit", name: "INSTANCE",
                                type: .reference("kotlin/Unit", nullable: false), access: 0x19))
    }
    func singleton(_ plan: JVMClassPlan) throws -> JVMValue {
        try loadStatic(program.singletonField(plan))
    }
    func primitiveCompanionValue(for ownerSymbol: SymbolID) throws -> JVMValue? {
        guard let owner = program.sema.symbols.symbol(ownerSymbol) else { return nil }
        let objectOwner: String
        switch owner.fqName.map({ context.interner.resolve($0) }) {
        case ["kotlin", "Float"]: objectOwner = "kotlin/jvm/internal/FloatCompanionObject"
        case ["kotlin", "Double"]: objectOwner = "kotlin/jvm/internal/DoubleCompanionObject"
        default: return nil
        }
        let type = JVMValueType.reference(objectOwner, nullable: false)
        return try loadStatic(JVMField(owner: objectOwner, name: "INSTANCE", type: type, access: 0x19))
    }

    func importedCompanionValue(for ownerSymbol: SymbolID) throws -> JVMValue? {
        let symbols = program.sema.symbols
        guard let companion = symbols.companionObjectSymbol(for: ownerSymbol),
              let companionSymbol = symbols.symbol(companion) else { return nil }
        let fieldName = context.interner.resolve(companionSymbol.name)
        let owner = try program.className(ownerSymbol), companionName = try program.className(companion)
        guard let imported = context.jvmImports?.classes[owner],
              let field = imported.fields.first(where: { $0.name == fieldName && $0.isPublic && $0.isStatic && $0.descriptor == "L\(companionName);" }) else { return nil }
        let type = JVMValueType.reference(companionName, nullable: false)
        return try loadStatic(JVMField(owner: owner, name: field.name, type: type, access: field.access))
    }
    func externalCompanionValue(for ownerSymbol: SymbolID) throws -> JVMValue? {
        if let imported = try importedCompanionValue(for: ownerSymbol) { return imported }
        guard let field = try program.catalogCompanionField(for: ownerSymbol) else { return nil }
        return try loadStatic(field)
    }
    func importedSingleton(_ name: String) throws -> JVMValue? {
        guard let imports = context.jvmImports, let info = imports.classes[name] else { return nil }
        let descriptor = "L\(name);"
        let fieldOwner: JVMClassInfo
        let fieldName: String
        if let marker = name.lastIndex(of: "$"), let outer = imports.classes[String(name[..<marker])],
           imports.kotlinMetadata(info)?.isCompanion == true || name.hasSuffix("$Companion") {
            fieldOwner = outer
            fieldName = String(name[name.index(after: marker)...])
        } else {
            fieldOwner = info
            fieldName = "INSTANCE"
        }
        guard let field = fieldOwner.fields.first(where: { $0.name == fieldName && $0.isPublic && $0.isStatic && $0.descriptor == descriptor }) else { return nil }
        let type = JVMValueType.reference(name, nullable: false)
        return try loadStatic(JVMField(owner: fieldOwner.name, name: field.name, type: type, access: field.access))
    }
    func nominalValue(_ id: ExprID) throws -> JVMValue? {
        if let scalar = try scalarConstant(id) { return scalar }
        guard let symbol = program.sema.bindings.identifierSymbol(for: id) else { return nil }
        if let unitClassSymbol = program.sema.types.unitClassSymbol, symbol == unitClassSymbol {
            program.functionArities.insert(0)
            return try loadUnit()
        }
        if let entry = program.sema.symbols.symbol(symbol) {
            let fqName = entry.fqName
            let knownNames = KnownCompilerNames(interner: context.interner)
            let path = fqName.map { context.interner.resolve($0) }
            let field: JVMField?
            if path == ["kotlin", "Float"] || path == ["kotlin", "Float", "Companion"] {
                let owner = "kotlin/jvm/internal/FloatCompanionObject"
                field = JVMField(owner: owner, name: "INSTANCE", type: .reference(owner, nullable: false), access: 0x19)
            } else if path == ["kotlin", "Double"] || path == ["kotlin", "Double", "Companion"] {
                let owner = "kotlin/jvm/internal/DoubleCompanionObject"
                field = JVMField(owner: owner, name: "INSTANCE", type: .reference(owner, nullable: false), access: 0x19)
            } else if path == ["kotlin", "String"] || path == ["kotlin", "String", "Companion"] {
                let owner = "kotlin/jvm/internal/StringCompanionObject"
                field = JVMField(owner: owner, name: "INSTANCE", type: .reference(owner, nullable: false), access: 0x19)
            } else if fqName == knownNames.kotlinRegexFQName || fqName == knownNames.kotlinTextRegexCompanionFQName {
                field = JVMField(owner: "kotlin/text/Regex", name: "Companion", type: .reference("kotlin/text/Regex$Companion", nullable: false), access: 0x19)
            } else if fqName == knownNames.kotlinTimeDurationFQName || path == ["kotlin", "time", "Duration", "Companion"] {
                field = JVMField(owner: "kotlin/time/Duration", name: "Companion", type: .reference("kotlin/time/Duration$Companion", nullable: false), access: 0x19)
            } else if fqName == knownNames.kotlinCoroutinesContinuationInterceptorFQName || fqName == knownNames.kotlinCoroutinesContinuationInterceptorKeyFQName {
                field = JVMField(owner: "kotlin/coroutines/ContinuationInterceptor", name: "Key", type: .reference("kotlin/coroutines/ContinuationInterceptor$Key", nullable: false), access: 0x19)
            } else if entry.kind == .field && fqName.count == 4 && fqName.starts(with: knownNames.kotlinTextRegexOptionFQName) {
                field = JVMField(owner: "kotlin/text/RegexOption", name: context.interner.resolve(fqName[3]), type: .reference("kotlin/text/RegexOption", nullable: false), access: 0x4019)
            } else if let parent = program.sema.symbols.enumOwnerSymbol(for: entry),
                      let file = program.sema.symbols.symbol(parent)?.declSite?.start.file,
                      context.jvmStdlibDeclarationFiles.contains(file),
                      let name = try? program.className(parent) {
                field = JVMField(owner: name, name: context.interner.resolve(entry.name), type: .reference(name, nullable: false), access: 0x4019)
            } else if entry.kind == .field && fqName.count == 4 && fqName.starts(with: knownNames.kotlinTimeDurationUnitFQName) {
                field = JVMField(owner: "kotlin/time/DurationUnit", name: context.interner.resolve(fqName[3]), type: .reference("kotlin/time/DurationUnit", nullable: false), access: 0x4019)
            } else { field = nil }
            if let field { return try loadStatic(field) }
        }
        if program.sema.symbols.symbol(symbol)?.fqName == KnownCompilerNames(interner: context.interner).kotlinPropertiesDelegatesFQName {
            let field = JVMField(owner: "kotlin/properties/Delegates", name: "INSTANCE", type: .reference("kotlin/properties/Delegates", nullable: false), access: 0x19)
            return try loadStatic(field)
        }
        if let entry = program.sema.symbols.symbol(symbol), entry.kind == .field, let parent = program.sema.symbols.parentSymbol(for: symbol), (try? program.className(parent)) == "kotlin/LazyThreadSafetyMode" {
            let field = JVMField(owner: "kotlin/LazyThreadSafetyMode", name: context.interner.resolve(entry.name), type: .reference("kotlin/LazyThreadSafetyMode", nullable: false), access: 0x4019)
            return try loadStatic(field)
        }
        if let plan = program.classes[symbol], plan.isObject { return try singleton(plan) }
        if let companion = program.sema.symbols.companionObjectSymbol(for: symbol), let plan = program.classes[companion], plan.isObject { return try singleton(plan) }
        if let result = try externalCompanionValue(for: symbol) { return result }
        if let parent = program.sema.symbols.parentSymbol(for: symbol),
           program.sema.symbols.companionObjectSymbol(for: parent) == symbol,
           let result = try externalCompanionValue(for: parent) { return result }
        if program.sema.symbols.symbol(symbol)?.kind == .object,
           let owner = try? program.className(symbol), let imported = context.jvmImports?.classes[owner],
           let singleton = imported.fields.first(where: {
               $0.name == "INSTANCE" && $0.isPublic && $0.isStatic && $0.descriptor == "L\(owner);"
           }) {
            let type = JVMValueType.reference(owner, nullable: false)
            return try loadStatic(JVMField(owner: owner, name: singleton.name, type: type, access: singleton.access))
        }
        if let entry = program.sema.symbols.symbol(symbol), entry.kind == .field,
           let parent = program.sema.symbols.parentSymbol(for: symbol), let plan = program.classes[parent], plan.isEnum,
           plan.declaration!.enumEntries.contains(where: { $0.name == entry.name }) {
            return try loadStatic(program.enumField(plan, name: context.interner.resolve(entry.name)))
        }
        if let entry = program.sema.symbols.symbol(symbol), entry.kind == .field,
           let parent = program.sema.symbols.parentSymbol(for: symbol),
           program.sema.symbols.symbol(parent)?.kind == .enumClass,
           let owner = try? program.className(parent),
           let imported = context.jvmImports?.classes[owner], imported.flags & 0x4000 != 0 {
            let field = JVMField(owner: owner, name: context.interner.resolve(entry.name), type: .reference(owner, nullable: false), access: 0x4019)
            return try loadStatic(field)
        }
        return nil
    }

    func nominalCall(_ id: ExprID, receiver: ExprID?, name: String?, args: [CallArgument]) throws -> JVMIntrinsicResult? {
        if let annotation = try annotationConstruction(args, id: id) { return annotation }
        if let result = try enumStaticCall(id, args: args) { return result }
        if let binding = program.sema.bindings.callBinding(for: id),
           let method = program.methods[binding.chosenCallee], method.name == "copy", program.sema.symbols.symbol(binding.chosenCallee)?.flags.contains(.synthetic) == true,
           let plan = program.classes.values.first(where: { $0.name == method.owner && $0.modifiers.contains(.data) }) {
            let object = try receiver.map(requireValue) ?? instance(id)
            let props = try program.dataProperties(plan)
            var ordered: [Int: JVMValue] = [:]
            for (i, argument) in args.enumerated() {
                guard !argument.isSpread, let target = binding.parameterMapping[i], props.indices.contains(target) else { throw fail("Unsupported JVM copy arguments.", id) }
                ordered[target] = try requireValue(argument.expr)
            }
            let maskLayout = LeanDefaultMaskLayoutPlanner.authoritativeLayout(paramCount: props.count, indices: props.count)
            var values: [JVMValue] = [], masks = Array(repeating: UInt32(0), count: maskLayout.wordCount)
            for (i, property) in props.enumerated() {
                if let supplied = ordered[i] { values.append(try convert(supplied, to: property.type)) }
                else {
                    let position = maskLayout.positions[i]
                    masks[position.word] |= UInt32(1) << UInt32(position.bit)
                    values.append(try zero(property.type))
                }
            }
            if masks.contains(where: { $0 != 0 }) {
                let layout = try program.dataCopyDefaultLayout(owner: plan.name, parameters: method.parameters, propertyCount: props.count)
                let arguments = [object] + values + (try maskArguments(masks, constructor: false))
                return JVMIntrinsicResult(value: try jdkCall(plan.name, "copy$default", layout.parameters, method.result, arguments: arguments, resolved: program.expressionType(id)))
            }
            return JVMIntrinsicResult(value: try jdkCall(plan.name, "copy", method.parameters, method.result, receiver: object, arguments: values, resolved: program.expressionType(id)))
        }
        guard let receiver, let name else { return nil }
        let receiverSymbol = program.sema.bindings.identifierSymbol(for: receiver)
        let enumPlan = receiverSymbol.flatMap { program.classes[$0] }
        if name == "entries", args.isEmpty, let symbol = receiverSymbol,
           program.sema.symbols.symbol(symbol)?.kind == .enumClass,
           let selected = program.sema.bindings.identifierSymbol(for: id) ?? program.sema.bindings.callBinding(for: id)?.chosenCallee,
           let property = program.sema.symbols.symbol(program.sema.symbols.propertySymbol(forAccessor: selected) ?? selected),
           property.kind == .property, property.flags.contains([.synthetic, .static]),
           program.sema.symbols.parentSymbol(for: property.id) == symbol
        {
            let owner = try program.className(symbol)
            guard enumPlan?.isEnum == true || context.jvmImports?.classes[owner]?.methods.contains(where: {
                $0.name == "getEntries" && $0.isStatic && $0.descriptor == "()Lkotlin/enums/EnumEntries;"
            }) == true else { return nil }
            return JVMIntrinsicResult(value: try jdkCall(
                owner, "getEntries", [], .reference("kotlin/enums/EnumEntries", nullable: false),
                resolved: program.expressionType(id)
            ))
        }
        if let plan = enumPlan, plan.isEnum, name == "serializer", args.isEmpty {
            let serializerSymbol = program.sema.serializationClasses[plan.symbol]?.companionSerializerMethod
            let isStaticEnumSerializer = serializerSymbol.map {
                program.sema.symbols.symbol($0)?.flags.contains(.static) == true
                    && program.sema.symbols.parentSymbol(for: $0) == plan.symbol
            } ?? false
            if isStaticEnumSerializer {
                let result = try program.expressionType(id)
                return JVMIntrinsicResult(value: try jdkCall(plan.name, "serializer", [], result, arguments: []))
            }
        }
        if let semantic = program.sema.bindings.exprType(for: receiver), case let .classType(t) = program.sema.types.kind(of: semantic), program.sema.symbols.symbol(t.classSymbol)?.kind == .enumClass {
            if !arena.isExplicitCall(id), args.isEmpty, ["name", "ordinal"].contains(name) { return JVMIntrinsicResult(value: try jdkCall("java/lang/Enum", name, [], name == "name" ? .string : .int, receiver: requireValue(receiver))) }
            if name == "compareTo", args.count == 1 { return JVMIntrinsicResult(value: try jdkCall("java/lang/Enum", "compareTo", [.reference("java/lang/Enum", nullable: false)], .int, receiver: requireValue(receiver), arguments: [requireValue(args[0].expr)])) }
        }
        return nil
    }

    func destructuring(_ id: ExprID, names: [InternedString?], mutable: Bool, initializer: ExprID) throws {
        let object = try requireValue(initializer)
        try destructuring(
            id,
            names: names,
            mutable: mutable,
            object: object,
            receiverType: program.sema.bindings.exprType(for: initializer)
        )
    }

    func destructuring(
        _ id: ExprID,
        names: [InternedString?],
        mutable: Bool,
        object: JVMValue,
        receiverType: TypeID?
    ) throws {
        for (i, name) in names.enumerated() {
            guard let name else { continue }
            let declaredStorage = try program.sema.bindings.typedForDestructuringEntry(for: id, index: i).map {
                try localStorageType($0.declared)
            }
            let symbol = program.sema.bindings.destructuringComponentCallee(for: id, index: i)
            let method = symbol.flatMap {
                program.methods[$0] ?? context.jvmImports?.method(for: $0) ?? program.textLibraryMethods[$0]?.method
            }
            let result: JVMValue
            if let symbol, let expectedResult = declaredStorage ?? method?.result,
               let inlined = try inlineBoundCall(
                   [], binding: CallBinding(chosenCallee: symbol, substitutedTypeArguments: [], parameterMapping: [:]),
                   receiverValue: object, id: id, expectedResult: expectedResult
               )?.value {
                result = inlined
            } else if let method {
                if method.owner == "kotlin/text/MatchResult$Destructured" { result = try textMatchComponent(object, index: i) }
                else if let symbol, program.textLibraryMethods[symbol]?.extensionReceiver != nil {
                    guard let receiverType = method.parameters.first else { throw fail("JVM destructuring extension has no receiver parameter.", id) }
                    let receiver = try convert(object, to: receiverType)
                    result = try jdkCall(method.owner, method.name, method.parameters, method.result, arguments: [receiver])!
                } else { result = try jdkCall(method.owner, method.name, [], method.result, receiver: object, interface: method.isInterface)! }
            } else if let receiverType,
                      case let .classType(type) = program.sema.types.kind(of: program.specialized(receiverType)),
                      (try? program.className(type.classSymbol)) == "kotlin/collections/IndexedValue",
                      type.args.indices.contains(0), i < 2 {
                let indexedValue = try convert(object, to: .reference("kotlin/collections/IndexedValue", nullable: false))
                let objectType: JVMValueType = .reference("java/lang/Object", nullable: true)
                let erased: JVMValueType
                let resolved: JVMValueType
                if i == 0 {
                    erased = .int
                    resolved = .int
                } else {
                    erased = objectType
                    if let declaredStorage {
                        resolved = declaredStorage
                    } else {
                        switch type.args[0] {
                        case let .invariant(argument), let .out(argument), let .in(argument): resolved = try program.type(argument)
                        case .star: resolved = objectType
                        }
                    }
                }
                result = try jdkCall("kotlin/collections/IndexedValue", "component\(i + 1)", [], erased, receiver: indexedValue, resolved: resolved)!
            } else { throw fail("JVM destructuring requires registered components.", id) }
            let stored = try declaredStorage.map { try convert(result, to: $0) } ?? result
            var local = Local(value: stored, mutable: mutable)
            if mutable {
                let cell = try value(.reference("[" + stored.type.descriptor, nullable: false))
                instructions.append(.newArray(stored.type, count: try constant(.int(1), .int), result: cell))
                instructions.append(.arraySet(cell, try constant(.int(0), .int), stored)); local.cell = cell
            }
            scopes[scopes.count - 1][name] = local
        }
    }

    func whenExpression(_ id: ExprID, subject: ExprID?, branches: [WhenBranch], fallback: ExprID?, discarded: Bool) throws -> JVMValue? {
        let snapshot = try subject.map(requireValue), type = try program.expressionType(id)
        let savedEvaluatedOperands = evaluatedOperands
        if let subject, let snapshot { evaluatedOperands[subject] = snapshot }
        defer { evaluatedOperands = savedEvaluatedOperands }
        let result = discarded || type == .unit ? nil : try value(type), end = label()
        scopes.append([:]); defer { scopes.removeLast() }
        if let name = arena.whenSubjectVarName(for: id), let snapshot { scopes[scopes.count - 1][name] = Local(value: snapshot, mutable: false) }
        var hasEnd = false, canTestNext = true
        func branchBody(_ body: ExprID) throws {
            let source = try expression(body, discarded: discarded)
            if !terminated {
                if let result, let source { instructions.append(.copy(try convert(source, from: body, to: result.type), result)) }
                jump(end); hasEnd = true
            }
        }
        for branch in branches {
            let selected = label(), next = label()
            var selectedReachable = branch.conditions.isEmpty && branch.guard_ != nil
            for condition in branch.conditions {
                let check: JVMValue
                if case let .isCheck(_, target, negated, _) = arena.expr(condition), let snapshot {
                    guard let semantic = program.sema.bindings.isCheckTargetType(for: condition) else { throw fail("Missing JVM when type test.", condition) }
                    check = try instanceCheckValue(snapshot, semantic: semantic, negated: negated, id: condition)
                    _ = target
                } else {
                    let tested = try expression(condition)
                    if terminated { canTestNext = false; break }
                    guard let tested else { throw fail("JVM when condition requires a value.", condition) }
                    let isMembershipCondition: Bool
                    switch arena.expr(condition) {
                    case .inExpr(_, _, _), .notInExpr(_, _, _): isMembershipCondition = true
                    default: isMembershipCondition = false
                    }
                    if let snapshot, !isMembershipCondition {
                        check = try value(.boolean)
                        if snapshot.type.referenceName != nil || tested.type.referenceName != nil {
                            instructions.append(.binary(.equal, try convert(snapshot, to: .reference("java/lang/Object", nullable: true)), try convert(tested, to: .reference("java/lang/Object", nullable: true)), check))
                        } else { instructions.append(.binary(.equal, snapshot, try convert(tested, to: snapshot.type), check)) }
                    } else {
                        guard tested.type == .boolean || snapshot == nil else { throw fail("JVM membership when conditions must produce Boolean.", condition) }
                        check = tested
                    }
                }
                let alternative = label()
                instructions.append(.jumpIfFalse(check, alternative)); jump(selected); selectedReachable = true; mark(alternative)
            }
            if canTestNext, !branch.conditions.isEmpty { jump(next) }
            if selectedReachable {
                mark(selected)
                if let guardExpr = branch.guard_ {
                    let guardValue = try expression(guardExpr)
                    if !terminated {
                        guard let guardValue, guardValue.type == .boolean else {
                            throw fail("JVM when branch guard must produce Boolean.", guardExpr)
                        }
                        instructions.append(.jumpIfFalse(guardValue, next))
                    }
                }
                if !terminated { try branchBody(branch.body) }
            }
            if !canTestNext { break }
            mark(next)
        }
        if canTestNext, let fallback { try branchBody(fallback) }
        else if canTestNext, result != nil {
            let error = try constructJDK("java/lang/IllegalStateException", parameters: [.string], arguments: [constant(.string("No matching when branch"), .string)])
            instructions.append(.throwValue(error)); terminated = true
        } else if canTestNext { jump(end); hasEnd = true }
        if hasEnd { mark(end) }
        return result
    }
}
