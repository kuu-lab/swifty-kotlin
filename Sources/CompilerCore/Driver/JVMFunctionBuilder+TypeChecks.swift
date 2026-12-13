extension JVMFunctionBuilder {
    func checkedCast(_ source: ExprID, safe: Bool, id: ExprID) throws -> JVMValue {
        let raw = try requireValue(source)
        let object = try convert(raw, to: .reference("java/lang/Object", nullable: true))
        let type = try program.expressionType(id)
        let semantic = program.sema.bindings.castTargetType(for: id)
        let reifiedName = semantic.flatMap { program.reifiedUse($0) }
        let collection = semantic.flatMap { mutableCollectionKind($0) }
        let collectionSelection = collection.flatMap { LeanParser.JVMMutableCollectionSelection(kind: $0) } ?? .none
        let referenceTargetName = JVMClasspathIndex.boxed(type).referenceName
        let selection = LeanParser.jvmCastSelection(JVMCastSelectionInput(
            safe: safe ? 1 : 0,
            hasSemanticTarget: semantic == nil ? 0 : 1,
            runtimeTokenAvailable: semantic.map { runtimeReifiedTokenAvailable($0) } == true ? 1 : 0,
            inlineReifiedAvailable: reifiedName == nil ? 0 : 1,
            mutableCollection: collectionSelection.rawValue,
            targetNullable: type.isNullable ? 1 : 0,
            objectNullable: object.type.isNullable ? 1 : 0,
            referenceTargetSupported: referenceTargetName == nil ? 0 : 1
        ))

        switch selection.route {
        case .runtimeToken:
            guard let semantic, let token = try runtimeReifiedToken(semantic) else {
                preconditionFailure("Lean selected a missing JVM runtime reified token")
            }
            return try runtimeCast(object, token: token, safe: safe, type: type)
        case .inlineReified:
            guard let reifiedName else {
                preconditionFailure("Lean selected a missing JVM inline reified operation")
            }
            let result = try value(type)
            instructions.append(.reifiedOperation(Int(selection.inlineOperation), reifiedName, object, result))
            return result
        case .mutableUnsafeNullable:
            guard let collection else {
                preconditionFailure("Lean selected a missing JVM mutable collection cast")
            }
            let result = try value(type), nonNull = label(), end = label()
            let null = try constant(.null, object.type), check = try value(.boolean)
            instructions.append(.referenceCompare(.equal, object, null, check))
            instructions.append(.jumpIfFalse(check, nonNull))
            instructions.append(.constant(.null, result)); jump(end)
            mark(nonNull)
            let checked = try jdkCall("kotlin/jvm/internal/TypeIntrinsics", "as" + collection, [object.type], type, arguments: [object])!
            instructions.append(.copy(checked, result)); mark(end)
            return result
        case .mutableUnsafeNonNull:
            guard let collection else {
                preconditionFailure("Lean selected a missing JVM mutable collection cast")
            }
            _ = try jdkCall("java/util/Objects", "requireNonNull", [object.type], object.type, arguments: [object])
            return try jdkCall("kotlin/jvm/internal/TypeIntrinsics", "as" + collection, [object.type], type, arguments: [object])!
        case .mutableSafe:
            guard let collection else {
                preconditionFailure("Lean selected a missing JVM mutable collection cast")
            }
            let result = try value(type), no = label(), end = label()
            let check = try mutableCollectionCheck(object, kind: collection)
            instructions.append(.jumpIfFalse(check, no))
            instructions.append(.copy(try convert(object, to: type), result)); jump(end)
            mark(no); instructions.append(.constant(.null, result)); mark(end)
            return result
        case .referenceUnsafeNullError:
            // `as` against a null value throws an NPE naming the Kotlin target
            // type; the shared conversion's bare requireNonNull lacks it.
            guard let semantic else {
                preconditionFailure("Lean selected a Kotlin null-cast error without a semantic target")
            }
            let nonNull = label(), result = try value(type)
            let null = try constant(.null, object.type), check = try value(.boolean)
            instructions.append(.referenceCompare(.equal, object, null, check))
            instructions.append(.jumpIfFalse(check, nonNull))
            let message = try constant(.string("null cannot be cast to non-null type " + castTargetKotlinName(semantic)), .string)
            instructions.append(.throwValue(try constructJDK("java/lang/NullPointerException", parameters: [.string], arguments: [message])))
            terminated = true
            mark(nonNull)
            instructions.append(.copy(try convert(object, to: type), result))
            return result
        case .referenceUnsafeConvert:
            return try convert(object, to: type)
        case .referenceSafeInstanceOf:
            guard let name = referenceTargetName else {
                preconditionFailure("Lean selected a missing JVM safe-cast reference target")
            }
            let result = try value(type), check = try value(.boolean), no = label(), end = label()
            instructions.append(.instanceOf(object, name, check)); instructions.append(.jumpIfFalse(check, no))
            instructions.append(.copy(try convert(object, to: type), result)); jump(end)
            mark(no); instructions.append(.constant(.null, result)); mark(end)
            return result
        case .unsupportedSafeCast:
            throw fail("Unsupported JVM safe cast.", id)
        }
    }
    func instanceCheck(_ source: ExprID, negated: Bool, id: ExprID) throws -> JVMValue {
        guard let semantic = program.sema.bindings.isCheckTargetType(for: id) else { throw fail("Missing JVM runtime type check.", id) }
        return try instanceCheckValue(requireValue(source), semantic: semantic, negated: negated, id: id)
    }
    func instanceCheckValue(_ raw: JVMValue, semantic: TypeID, negated: Bool, id: ExprID) throws -> JVMValue {
        let actual = program.specialized(semantic)
        let collection = mutableCollectionKind(actual)
        let collectionSelection = collection.flatMap { LeanParser.JVMMutableCollectionSelection(kind: $0) } ?? .none
        let nullableTarget: UInt8 = program.sema.types.nullability(of: actual) != .nonNull ? 1 : 0
        var input = JVMInstanceCheckSelectionInput(
            runtimeTokenAvailable: runtimeReifiedTokenAvailable(semantic) ? 1 : 0,
            inlineReifiedAvailable: program.reifiedUse(semantic) == nil ? 0 : 1,
            mutableCollection: collectionSelection.rawValue,
            referenceFactsKnown: 0,
            referenceTargetSupported: 0,
            nullableTarget: nullableTarget
        )
        var selection = LeanParser.jvmInstanceCheckSelection(input)
        var referenceTargetName: String?
        if selection.route == .needReferenceFacts {
            let type = JVMClasspathIndex.boxed(try program.type(actual))
            referenceTargetName = type.referenceName
            input = JVMInstanceCheckSelectionInput(
                runtimeTokenAvailable: input.runtimeTokenAvailable,
                inlineReifiedAvailable: input.inlineReifiedAvailable,
                mutableCollection: input.mutableCollection,
                referenceFactsKnown: 1,
                referenceTargetSupported: referenceTargetName == nil ? 0 : 1,
                nullableTarget: input.nullableTarget
            )
            selection = LeanParser.jvmInstanceCheckSelection(input)
        }

        switch selection.route {
        case .runtimeToken:
            guard let token = try runtimeReifiedToken(semantic) else {
                preconditionFailure("Lean selected a missing JVM runtime reified token")
            }
            let result = try runtimeInstanceCheck(convert(raw, to: .reference("java/lang/Object", nullable: true)), token: token)
            if negated { instructions.append(.unary(.not, result, result)) }
            return result
        case .inlineReified:
            guard let name = program.reifiedUse(semantic) else {
                preconditionFailure("Lean selected a missing JVM inline reified operation")
            }
            let object = try convert(raw, to: .reference("java/lang/Object", nullable: true)), result = try value(.boolean)
            instructions.append(.reifiedOperation(3, name, object, result))
            if negated { instructions.append(.unary(.not, result, result)) }
            return result
        case .mutableCollectionCheck, .referenceInstanceOf:
            guard let name = referenceTargetName else {
                preconditionFailure("Lean selected a missing JVM runtime type-check target")
            }
            let object = try convert(raw, to: .reference("java/lang/Object", nullable: true))
            let result = try value(.boolean)
            if selection.route == .mutableCollectionCheck {
                guard let collection else {
                    preconditionFailure("Lean selected a missing JVM mutable collection type check")
                }
                instructions.append(.copy(try mutableCollectionCheck(object, kind: collection), result))
            } else {
                instructions.append(.instanceOf(object, name, result))
            }
            if selection.nullIsInstance {
                let null = try constant(.null, .reference("java/lang/Object", nullable: true)), check = try value(.boolean)
                let end = label()
                instructions.append(.referenceCompare(.notEqual, object, null, check)); instructions.append(.jumpIfFalse(check, end))
                let done = label(); jump(done)
                mark(end); instructions.append(.constant(.boolean(true), result)); mark(done)
            }
            if negated { instructions.append(.unary(.not, result, result)) }
            return result
        case .unsupported:
            throw fail("Unsupported JVM runtime type check.", id)
        case .needReferenceFacts:
            preconditionFailure("Lean JVM instance-check selection did not receive reference facts")
        }
    }

    // Pure shape probe for the runtime reified-token priority fact. The
    // materializing runtimeReifiedToken implementation stays emission-only;
    // this probe must not allocate values or instructions while Lean chooses
    // the route.
    private func runtimeReifiedTokenAvailable(_ semantic: TypeID) -> Bool {
        let actual = program.specialized(semantic)
        switch program.sema.types.kind(of: actual) {
        case let .typeParam(t):
            return reifiedRuntimeTokens[t.symbol] != nil
        case let .classType(t) where (try? program.className(t.classSymbol)) == "kotlin/Array":
            guard let arg = t.args.first else { return false }
            let element: TypeID
            switch arg {
            case let .invariant(type), let .out(type): element = type
            default: return false
            }
            return runtimeReifiedTokenAvailable(element)
        default:
            return false
        }
    }

    func castTargetKotlinName(_ semantic: TypeID) -> String {
        switch program.sema.types.kind(of: program.specialized(semantic)) {
        case let .classType(type):
            return program.sema.symbols.symbol(type.classSymbol)?.fqName.map(context.interner.resolve).joined(separator: ".") ?? "kotlin.Any"
        case let .primitive(primitive, _): return "kotlin." + primitive.kotlinName
        case .stringStruct: return "kotlin.String"
        case let .typeParam(parameter):
            return program.sema.symbols.symbol(parameter.symbol).map { context.interner.resolve($0.name) } ?? "T"
        case let .functionType(function):
            return "kotlin.Function" + String(function.params.count + (function.receiver == nil ? 0 : 1))
        case .unit: return "kotlin.Unit"
        default: return "kotlin.Any"
        }
    }

    func mutableCollectionKind(_ semantic: TypeID) -> String? {
        // TypeIntrinsics implements these checks using erased JDK interfaces
        // after checking Kotlin's mutability markers; do not call itself.
        guard !(context.options.stdlibOnly && program.facadeName == "kotlin/jvm/internal/TypeIntrinsics"),
              case let .classType(type) = program.sema.types.kind(of: program.specialized(semantic)),
              let symbol = program.sema.symbols.symbol(type.classSymbol) else { return nil }
        let knownNames = KnownCompilerNames(interner: context.interner)
        guard symbol.fqName.count == 3, symbol.fqName.starts(with: knownNames.kotlinCollectionsPackage),
              ["MutableIterable", "MutableIterator", "MutableCollection", "MutableList", "MutableSet", "MutableMap"].contains(context.interner.resolve(symbol.fqName[2]))
        else { return nil }
        return context.interner.resolve(symbol.fqName[2])
    }

    func mutableCollectionCheck(_ object: JVMValue, kind: String) throws -> JVMValue {
        try jdkCall("kotlin/jvm/internal/TypeIntrinsics", "is" + kind, [object.type], .boolean, arguments: [object])!
    }
}
