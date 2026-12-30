import Foundation

enum JVMSerialKind: UInt8, CaseIterable {
    case boolean = 1, byte = 2, short = 3, char = 4, int = 5, long = 6, float = 7, double = 8, string = 9

    var stem: String {
        switch self {
        case .boolean: "Boolean"
        case .byte: "Byte"
        case .short: "Short"
        case .char: "Char"
        case .int: "Int"
        case .long: "Long"
        case .float: "Float"
        case .double: "Double"
        case .string: "String"
        }
    }

    var primitive: JVMValueType {
        switch self {
        case .boolean: .boolean
        case .byte: .byte
        case .short: .short
        case .char: .char
        case .int: .int
        case .long: .long
        case .float: .float
        case .double: .double
        case .string: .string
        }
    }

    var nullableType: JVMValueType {
        .reference(primitive.boxName ?? "java/lang/String", nullable: true)
    }

    var serializerClass: String { "kotlinx/serialization/internal/" + stem + "Serializer" }
}

enum JVMSerialDefault {
    case null
    case constant(JVMConstant)
}

struct JVMSerialElement {
    let propertyName: String
    let serialName: String
    let kind: JVMSerialKind
    let isNullable: Bool
    let defaultValue: JVMSerialDefault?

    var storageType: JVMValueType { isNullable ? kind.nullableType : kind.primitive }
}

struct JVMSerializationPlan {
    let serialName: String
    let elements: [JVMSerialElement]
    let serializerSymbol: SymbolID
    let companionSymbol: SymbolID
    let companionIsSynthetic: Bool

    var leanMasks: (all: Int32, optional: Int32, required: Int32) {
        let flags = elements.map { $0.defaultValue != nil }
        let plan = requireLeanResult(LeanParser.serializerMask(count: elements.count, flags: flags))
        return (Int32(bitPattern: UInt32(truncatingIfNeeded: plan.all)),
                Int32(bitPattern: UInt32(truncatingIfNeeded: plan.optional)),
                Int32(bitPattern: UInt32(truncatingIfNeeded: plan.required)))
    }
}

/// Owns JVM generation for the authoritative serialization records supplied
/// by KotlinxSerializationPlugin's Sema lifecycle.
struct JVMSerializationGeneration: JVMGeneratedDeclarationContribution {
    unowned let program: JVMProgramBuilder

    private var context: CompilationContext { program.context }
    private var sema: SemaModule { program.sema }
    private var ast: ASTModule { program.ast }

    static let serialDescriptorType = JVMValueType.reference("kotlinx/serialization/descriptors/SerialDescriptor", nullable: false)
    static let kSerializerType = JVMValueType.reference("kotlinx/serialization/KSerializer", nullable: false)
    static let encoderType = JVMValueType.reference("kotlinx/serialization/encoding/Encoder", nullable: false)
    static let decoderType = JVMValueType.reference("kotlinx/serialization/encoding/Decoder", nullable: false)
    static let compositeEncoderType = JVMValueType.reference("kotlinx/serialization/encoding/CompositeEncoder", nullable: false)
    static let compositeDecoderType = JVMValueType.reference("kotlinx/serialization/encoding/CompositeDecoder", nullable: false)
    static let serializationStrategyType = JVMValueType.reference("kotlinx/serialization/SerializationStrategy", nullable: false)
    static let deserializationStrategyType = JVMValueType.reference("kotlinx/serialization/DeserializationStrategy", nullable: false)
    static let generatedSerializerName = "kotlinx/serialization/internal/GeneratedSerializer"
    static let generatedDescriptorName = "kotlinx/serialization/internal/PluginGeneratedSerialDescriptor"
    static let anyOrNull = JVMValueType.reference("java/lang/Object", nullable: true)

    func serializerClassName(_ plan: JVMClassPlan) -> String { plan.name + "$$serializer" }

    private func serialFQName(_ symbol: SemanticSymbol) -> String {
        symbol.fqName.map(context.interner.resolve).joined(separator: ".")
    }

    private func resolvedSerialName(_ annotations: [MetadataAnnotationRecord], default name: String) -> String? {
        guard let annotation = annotations.first(where: { $0.annotationFQName == KnownCompilerAnnotation.serializationSerialName.qualifiedName }) else { return name }
        guard annotation.arguments.count == 1 else { return nil }
        var argument = annotation.arguments[0].trimmingCharacters(in: .whitespacesAndNewlines)
        if argument.hasPrefix("value") {
            let rest = argument.dropFirst("value".count).trimmingCharacters(in: .whitespacesAndNewlines)
            guard rest.hasPrefix("=") else { return nil }
            argument = rest.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard argument.count >= 2, argument.hasPrefix("\""), argument.hasSuffix("\"") else { return nil }
        let body = String(argument.dropFirst().dropLast())
        let scalars = Array(body.unicodeScalars)
        for (index, scalar) in scalars.enumerated() {
            if scalar == "\"" || scalar == "\\" || scalar.value < 0x20 || scalar.value == 0x7F { return nil }
            if scalar == "$", index + 1 < scalars.count { return nil }
        }
        return body
    }

    private func hasUnsupportedSerializationAnnotation(_ annotations: [MetadataAnnotationRecord]) -> Bool {
        annotations.contains {
            $0.annotationFQName.hasPrefix("kotlinx.serialization.")
                && $0.annotationFQName != KnownCompilerAnnotation.serializationSerialName.qualifiedName
                && !($0.annotationFQName == "kotlinx.serialization.Serializable" && $0.arguments.isEmpty)
        }
    }

    private func serializationTypeInput(_ type: TypeID) -> (tag: UInt8, nullability: Nullability) {
        switch sema.types.kind(of: type) {
        case let .stringStruct(nullability):
            return (13, nullability)
        case let .primitive(primitive, nullability):
            let tag: UInt8 = switch primitive {
            case .boolean: 1
            case .char: 2
            case .int: 3
            case .long: 4
            case .float: 5
            case .double: 6
            case .uint: 7
            case .ulong: 8
            case .ubyte: 9
            case .ushort: 10
            case .byte: 11
            case .short: 12
            }
            return (tag, nullability)
        default:
            return (0, .nonNull)
        }
    }

    private enum SerializationLiteralTag {
        static let absent: UInt8 = 0
        static let unsupported: UInt8 = 10
        static let null: UInt8 = 11
    }

    private func serializationLiteralInput(_ expression: Expr?) -> (tag: UInt8, bits: UInt64) {
        switch expression {
        case .nullLiteral: return (SerializationLiteralTag.null, 0)
        case let .boolLiteral(value, _): return (JVMSerialKind.boolean.rawValue, value ? 1 : 0)
        case let .stringLiteral(value, _): return (JVMSerialKind.string.rawValue, UInt64(UInt32(bitPattern: value.rawValue)))
        case let .charLiteral(value, _): return (JVMSerialKind.char.rawValue, UInt64(value))
        case let .intLiteral(value, _): return (JVMSerialKind.int.rawValue, UInt64(bitPattern: value))
        case let .longLiteral(value, _): return (JVMSerialKind.long.rawValue, UInt64(bitPattern: value))
        case let .floatLiteral(value, _): return (JVMSerialKind.float.rawValue, UInt64(Float(value).bitPattern))
        case let .doubleLiteral(value, _): return (JVMSerialKind.double.rawValue, value.bitPattern)
        default: return (SerializationLiteralTag.unsupported, 0)
        }
    }

    private func serializationField(
        _ type: TypeID, hasDefault: Bool, defaultExpression: ExprID?
    ) -> (kind: JVMSerialKind, nullable: Bool, defaultValue: JVMSerialDefault?)? {
        let typeInput = serializationTypeInput(type)
        let nullability: UInt8 = switch typeInput.nullability {
        case .nonNull: 0
        case .nullable: 1
        case .platformType: 2
        }

        let literal: (tag: UInt8, bits: UInt64)
        var negated = false
        if hasDefault {
            let expression = defaultExpression.flatMap(ast.arena.expr)
            if case let .unaryExpr(.unaryMinus, operand, _) = expression {
                literal = serializationLiteralInput(ast.arena.expr(operand))
                negated = true
            } else {
                literal = serializationLiteralInput(expression)
            }
        } else {
            literal = (SerializationLiteralTag.absent, 0)
        }

        let decision = requireLeanResult(LeanParser.runWordBatch([JVMSerializerDefaultsInput(
            typeTag: typeInput.tag, nullability: nullability, literalTag: literal.tag,
            negated: negated, bits: literal.bits
        )])?.first)
        guard let kind = JVMSerialKind(rawValue: decision.kind) else { return nil }

        let defaultValue: JVMSerialDefault?
        switch decision.defaultTag {
        case SerializationLiteralTag.absent:
            defaultValue = nil
        case SerializationLiteralTag.null:
            defaultValue = .null
        default:
            let bits = decision.bits
            switch JVMSerialKind(rawValue: decision.defaultTag) {
            case .boolean: defaultValue = .constant(.boolean(bits != 0))
            case .int: defaultValue = .constant(.int(Int32(truncatingIfNeeded: bits)))
            case .long: defaultValue = .constant(.long(Int64(bitPattern: bits)))
            case .float: defaultValue = .constant(.float(Float(bitPattern: UInt32(truncatingIfNeeded: bits))))
            case .double: defaultValue = .constant(.double(Double(bitPattern: bits)))
            case .string:
                let value = InternedString(rawValue: Int32(truncatingIfNeeded: bits))
                defaultValue = .constant(.string(context.interner.resolve(value)))
            default:
                preconditionFailure("Invalid Lean JVM serializer constant tag")
            }
        }
        return (kind, decision.nullable, defaultValue)
    }

    func serializationPlan(for plan: JVMClassPlan) -> JVMSerializationPlan? {
        let symbols = sema.symbols
        guard let info = sema.serializationClasses[plan.symbol],
              info.generatedSerializerClass != nil,
              let serializerSymbol = info.companionSerializerMethod,
              let companionSymbol = info.companionObjectSymbol,
              symbols.symbol(serializerSymbol)?.flags.contains(.synthetic) == true,
              symbols.parentSymbol(for: serializerSymbol) == companionSymbol,
              let declaration = plan.declaration,
              plan.object == nil, plan.interface == nil, plan.enumParent == nil,
              !plan.isEnum, !plan.isAnonymous, !plan.isLocalNominal, !plan.isInner,
              !plan.isValue, !plan.isJvmRecord, !plan.isAnnotation,
              declaration.modifiers.isDisjoint(with: [.abstract, .sealed, .enumModifier, .annotationClass, .inner]),
              declaration.typeParams.isEmpty,
              declaration.hasPrimaryConstructorSyntax || declaration.secondaryConstructors.isEmpty,
              !declaration.primaryConstructorModifiers.contains(.private),
              declaration.primaryConstructorParams.count <= 31,
              declaration.companionBlockObject == nil,
              let classSymbol = symbols.symbol(plan.symbol)
        else { return nil }
        let companionIsSynthetic = symbols.symbol(companionSymbol)?.flags.contains(.synthetic) == true
        guard companionIsSynthetic || program.classes[companionSymbol] != nil else { return nil }

        for parent in symbols.directSupertypes(for: plan.symbol) {
            guard let parentSymbol = symbols.symbol(parent) else { return nil }
            if parentSymbol.kind == .interface { continue }
            guard parentSymbol.kind == .class, serialFQName(parentSymbol) == "kotlin.Any" else { return nil }
        }

        let classAnnotations = symbols.annotations(for: plan.symbol)
        guard !hasUnsupportedSerializationAnnotation(classAnnotations) else { return nil }

        var propertiesByName: [String: SerializationPropertyInfo] = [:]
        for property in info.serializableProperties {
            guard let symbol = symbols.symbol(property.symbol) else { return nil }
            propertiesByName[context.interner.resolve(symbol.name)] = property
        }

        var elements: [JVMSerialElement] = []
        for parameter in declaration.primaryConstructorParams {
            let name = context.interner.resolve(parameter.name)
            guard parameter.isProperty, !parameter.isVararg,
                  let property = propertiesByName[name],
                  let propertyType = symbols.propertyType(for: property.symbol),
                  !hasUnsupportedSerializationAnnotation(symbols.annotations(for: property.symbol)),
                  let field = serializationField(
                      propertyType, hasDefault: parameter.hasDefaultValue, defaultExpression: parameter.defaultValue
                  )
            else { return nil }
            guard let serialName = resolvedSerialName(symbols.annotations(for: property.symbol), default: name) else { return nil }
            elements.append(JVMSerialElement(
                propertyName: name,
                serialName: serialName,
                kind: field.kind,
                isNullable: field.nullable,
                defaultValue: field.defaultValue
            ))
        }
        guard elements.count == propertiesByName.count else { return nil }

        let defaultClassSerialName = serialFQName(classSymbol)
        guard let classSerialName = resolvedSerialName(classAnnotations, default: defaultClassSerialName) else { return nil }

        return JVMSerializationPlan(
            serialName: classSerialName,
            elements: elements,
            serializerSymbol: serializerSymbol,
            companionSymbol: companionSymbol,
            companionIsSynthetic: companionIsSynthetic
        )
    }

    private func hasUnsupportedSerializableClass(named name: InternedString) -> Bool {
        sema.serializationClasses.keys.contains { symbol in
            guard let plan = program.classes[symbol], plan.declaration?.name == name else { return false }
            return serializationPlan(for: plan) == nil
        }
    }

    func prepare() throws {
        for plan in program.classes.values.sorted(by: { $0.name < $1.name }) {
            guard let serialization = serializationPlan(for: plan) else { continue }
            if serialization.companionIsSynthetic, program.classes[serialization.companionSymbol] == nil {
                let name = context.interner.intern("Companion")
                let range = plan.declaration!.range
                let object = ObjectDecl(range: range, name: name, modifiers: [.companion])
                let declaration = ClassDecl(range: range, name: name, modifiers: [])
                let companion = JVMClassPlan(
                    symbol: serialization.companionSymbol,
                    name: try program.className(serialization.companionSymbol),
                    declaration: declaration
                )
                companion.object = object
                companion.companionOwner = plan.symbol
                companion.outer = plan.symbol
                program.classes[serialization.companionSymbol] = companion
            }
            guard let companion = program.classes[serialization.companionSymbol] else { continue }
            program.methods[serialization.serializerSymbol] = JVMForeignMethod(
                owner: companion.name,
                name: "serializer",
                descriptor: "()" + Self.kSerializerType.descriptor,
                parameters: [],
                result: Self.kSerializerType,
                isStatic: false,
                isInterface: false,
                isAbstract: false
            )
        }
    }

    func members(for plan: JVMClassPlan) throws -> [JVMFunction] {
        if let serialization = serializationPlan(for: plan) {
            return [try writeSelfMethod(plan, serialization)]
        }
        guard plan.isObject, let owner = plan.companionOwner, let ownerPlan = program.classes[owner],
              let serialization = serializationPlan(for: ownerPlan),
              serialization.companionSymbol == plan.symbol else { return [] }
        return [try companionSerializerMethod(plan, ownerPlan)]
    }

    private func serializerClass(for plan: JVMClassPlan) throws -> JVMClass? {
        guard let serialization = serializationPlan(for: plan) else { return nil }
        let name = serializerClassName(plan)
        let helper = JVMClassPlan(symbol: plan.symbol, name: name, declaration: plan.declaration)
        let classType = JVMValueType.reference(plan.name, nullable: false)
        let instance = JVMField(owner: name, name: "INSTANCE", type: .reference(name, nullable: false), access: 0x19)
        let descriptor = JVMField(owner: name, name: "descriptor", type: Self.serialDescriptorType, access: 0x1A)

        var functions: [JVMFunction] = []
        functions.append(try serializerConstructor(helper))
        functions.append(try serializeMethod(helper, plan, descriptor: descriptor, classType: classType))
        functions.append(try deserializeMethod(helper, plan, serialization, descriptor: descriptor, classType: classType))
        functions.append(try descriptorGetter(helper, descriptor: descriptor))
        functions.append(try childSerializersMethod(helper, serialization))
        functions.append(try serializeBridge(helper, classType: classType))
        functions.append(try deserializeBridge(helper, classType: classType))
        functions.append(try serializerInitializer(helper, serialization, instance: instance, descriptor: descriptor))

        var result = JVMClass(
            name: name,
            superclass: "java/lang/Object",
            interfaces: [Self.generatedSerializerName],
            access: 0x0031,
            functions: functions,
            properties: []
        )
        result.extraFields = [instance, descriptor]
        result.emitMetadata = false
        result.outerName = plan.name
        result.innerName = "$serializer"
        result.genericSignature = "Ljava/lang/Object;L" + Self.generatedSerializerName + "<L" + plan.name + ";>;"
        return result
    }

    private func serialFinish(_ builder: JVMFunctionBuilder, access: UInt16, constructor: Bool = false) -> JVMFunction {
        var function = builder.finish(constructor: constructor)
        function.access = access
        function.isSynthetic = access & 0x1000 != 0
        return function
    }

    private func intConstant(_ b: JVMFunctionBuilder, _ value: Int) throws -> JVMValue {
        try b.constant(.int(Int32(value)), .int)
    }

    private func strategy(
        _ b: JVMFunctionBuilder,
        _ element: JVMSerialElement,
        as type: JVMValueType
    ) throws -> JVMValue {
        let objectType = JVMValueType.reference(element.kind.serializerClass, nullable: false)
        let field = JVMField(owner: element.kind.serializerClass, name: "INSTANCE", type: objectType, access: 0x19)
        let loaded = try b.loadStatic(field)
        return try b.convert(loaded, to: type)
    }

    private func serializerConstructor(_ helper: JVMClassPlan) throws -> JVMFunction {
        let b = try program.nominalBuilder(helper, name: "<init>")
        b.instructions += [.foreignCall(program.objectConstructor(), receiver: b.thisValue, arguments: [], result: nil), .returnValue(nil)]
        var function = serialFinish(b, access: 2, constructor: true)
        function.isPrivate = true
        return function
    }

    private func serializeMethod(_ helper: JVMClassPlan, _ plan: JVMClassPlan, descriptor: JVMField, classType: JVMValueType) throws -> JVMFunction {
        let b = try program.nominalBuilder(helper, name: "serialize", parameters: [Self.encoderType, classType], result: .unit)
        let encoder = b.locals[1], value = b.locals[2]
        let desc = try b.loadStatic(descriptor)
        let composite = try b.jdkCall("kotlinx/serialization/encoding/Encoder", "beginStructure", [Self.serialDescriptorType], Self.compositeEncoderType, receiver: encoder, arguments: [desc], interface: true)!
        _ = try b.jdkCall(plan.name, "write$Self", [classType, Self.compositeEncoderType, Self.serialDescriptorType], .unit, arguments: [value, composite, desc])
        _ = try b.jdkCall("kotlinx/serialization/encoding/CompositeEncoder", "endStructure", [Self.serialDescriptorType], .unit, receiver: composite, arguments: [desc], interface: true)
        b.instructions.append(.returnValue(nil))
        return serialFinish(b, access: 0x11)
    }

    private func serializeBridge(_ helper: JVMClassPlan, classType: JVMValueType) throws -> JVMFunction {
        let b = try program.nominalBuilder(helper, name: "serialize", parameters: [Self.encoderType, Self.anyOrNull], result: .unit)
        _ = try b.jdkCall(helper.name, "serialize", [Self.encoderType, classType], .unit, receiver: b.thisValue, arguments: [b.locals[1], b.locals[2]])
        b.instructions.append(.returnValue(nil))
        return serialFinish(b, access: 0x1041)
    }

    private func deserializeBridge(_ helper: JVMClassPlan, classType: JVMValueType) throws -> JVMFunction {
        let b = try program.nominalBuilder(helper, name: "deserialize", parameters: [Self.decoderType], result: Self.anyOrNull)
        let result = try b.jdkCall(helper.name, "deserialize", [Self.decoderType], classType, receiver: b.thisValue, arguments: [b.locals[1]])!
        b.instructions.append(.returnValue(try b.convert(result, to: Self.anyOrNull)))
        return serialFinish(b, access: 0x1041)
    }

    private func descriptorGetter(_ helper: JVMClassPlan, descriptor: JVMField) throws -> JVMFunction {
        let b = try program.nominalBuilder(helper, name: "getDescriptor", result: Self.serialDescriptorType)
        let value = try b.loadStatic(descriptor)
        b.instructions.append(.returnValue(value))
        return serialFinish(b, access: 0x11)
    }

    private func childSerializersMethod(_ helper: JVMClassPlan, _ serialization: JVMSerializationPlan) throws -> JVMFunction {
        let arrayType = JVMValueType.reference("[Lkotlinx/serialization/KSerializer;", nullable: false)
        let b = try program.nominalBuilder(helper, name: "childSerializers", result: arrayType)
        let array = try b.value(arrayType)
        b.instructions.append(.newArray(Self.kSerializerType, count: try intConstant(b, serialization.elements.count), result: array))
        for (index, element) in serialization.elements.enumerated() {
            var serializer = try strategy(b, element, as: Self.kSerializerType)
            if element.isNullable {
                serializer = try b.jdkCall(
                    "kotlinx/serialization/builtins/BuiltinSerializersKt",
                    "getNullable",
                    [Self.kSerializerType],
                    Self.kSerializerType,
                    arguments: [serializer]
                )!
            }
            b.instructions.append(.arraySet(array, try intConstant(b, index), serializer))
        }
        b.instructions.append(.returnValue(array))
        var function = serialFinish(b, access: 0x11)
        function.genericSignature = "()[Lkotlinx/serialization/KSerializer<*>;"
        return function
    }

    private func serializerInitializer(
        _ helper: JVMClassPlan,
        _ serialization: JVMSerializationPlan,
        instance: JVMField,
        descriptor: JVMField
    ) throws -> JVMFunction {
        let b = try program.nominalBuilder(helper, name: "<clinit>", staticBody: true)
        let object = try b.constructJDK(helper.name)
        b.instructions.append(.putStatic(instance, object))
        let generated = JVMValueType.reference(Self.generatedSerializerName, nullable: false)
        let name = try b.constant(.string(serialization.serialName), .string)
        let count = try intConstant(b, serialization.elements.count)
        let builder = try b.constructJDK(
            Self.generatedDescriptorName,
            parameters: [.string, generated, .int],
            arguments: [name, try b.convert(object, to: generated), count]
        )
        for element in serialization.elements {
            let elementName = try b.constant(.string(element.serialName), .string)
            let optional = try b.constant(.boolean(element.defaultValue != nil), .boolean)
            _ = try b.jdkCall(Self.generatedDescriptorName, "addElement", [.string, .boolean], .unit, receiver: builder, arguments: [elementName, optional])
        }
        b.instructions.append(.putStatic(descriptor, try b.convert(builder, to: Self.serialDescriptorType)))
        b.instructions.append(.returnValue(nil))
        return serialFinish(b, access: 8)
    }

    private func writeSelfMethod(_ plan: JVMClassPlan, _ serialization: JVMSerializationPlan) throws -> JVMFunction {
        let classType = JVMValueType.reference(plan.name, nullable: false)
        let b = try program.nominalBuilder(
            plan,
            name: "write$Self",
            parameters: [classType, Self.compositeEncoderType, Self.serialDescriptorType],
            result: .unit,
            staticBody: true
        )
        let this = b.locals[0], output = b.locals[1], desc = b.locals[2]
        for (index, element) in serialization.elements.enumerated() {
            guard let property = plan.properties.first(where: { $0.2.name == element.propertyName })?.2,
                  let field = property.field else {
                throw JVMFrontendError(message: "Missing JVM serializable property field: \(element.propertyName).", range: plan.declaration?.range)
            }
            let skip = b.label(), encode = b.label(), compare = b.label()
            let current = try b.value(field.type)
            b.instructions.append(.getField(field, this, current))
            let position = try intConstant(b, index)
            if let defaultValue = element.defaultValue {
                let forced = try b.jdkCall("kotlinx/serialization/encoding/CompositeEncoder", "shouldEncodeElementDefault", [Self.serialDescriptorType, .int], .boolean, receiver: output, arguments: [desc, position], interface: true)!
                b.instructions.append(.jumpIfFalse(forced, compare))
                b.jump(encode)
                b.mark(compare)
                let differs = try b.value(.boolean)
                switch defaultValue {
                case .null:
                    let null = try b.constant(.null, field.type)
                    b.instructions.append(.referenceCompare(.notEqual, current, null, differs))
                case let .constant(constant):
                    if element.kind == .string || element.isNullable {
                        let literal = try b.constant(constant, element.kind.primitive)
                        let equal = try b.jdkCall(
                            "java/util/Objects",
                            "equals",
                            [Self.anyOrNull, Self.anyOrNull],
                            .boolean,
                            arguments: [current, literal]
                        )!
                        b.instructions.append(.unary(.not, equal, differs))
                    } else {
                        let type = element.kind.primitive
                        let widens = type == .byte || type == .short || type == .char
                        let literal = try b.constant(constant, widens ? .int : type)
                        let widened = widens ? try b.convert(current, to: .int) : current
                        b.instructions.append(.binary(.notEqual, widened, literal, differs))
                    }
                }
                b.instructions.append(.jumpIfFalse(differs, skip))
                b.mark(encode)
            }
            if element.isNullable {
                let boxed = try b.convert(current, to: Self.anyOrNull)
                _ = try b.jdkCall(
                    "kotlinx/serialization/encoding/CompositeEncoder",
                    "encodeNullableSerializableElement",
                    [Self.serialDescriptorType, .int, Self.serializationStrategyType, Self.anyOrNull],
                    .unit,
                    receiver: output,
                    arguments: [desc, position, try strategy(b, element, as: Self.serializationStrategyType), boxed],
                    interface: true
                )
            } else {
                _ = try b.jdkCall(
                    "kotlinx/serialization/encoding/CompositeEncoder",
                    "encode" + element.kind.stem + "Element",
                    [Self.serialDescriptorType, .int, element.kind.primitive],
                    .unit,
                    receiver: output,
                    arguments: [desc, position, current],
                    interface: true
                )
            }
            b.mark(skip)
        }
        b.instructions.append(.returnValue(nil))
        return serialFinish(b, access: 0x1019)
    }

    private func decodeElement(
        _ b: JVMFunctionBuilder,
        composite: JVMValue,
        desc: JVMValue,
        index: Int,
        element: JVMSerialElement,
        into variable: JVMValue,
        seen: JVMValue
    ) throws {
        let position = try intConstant(b, index)
        let decoded: JVMValue
        if element.isNullable {
            let raw = try b.jdkCall(
                "kotlinx/serialization/encoding/CompositeDecoder",
                "decodeNullableSerializableElement",
                [Self.serialDescriptorType, .int, Self.deserializationStrategyType, Self.anyOrNull],
                Self.anyOrNull,
                receiver: composite,
                arguments: [desc, position, try strategy(b, element, as: Self.deserializationStrategyType), try b.convert(variable, to: Self.anyOrNull)],
                interface: true
            )!
            decoded = try b.convert(raw, to: element.storageType)
        } else {
            decoded = try b.jdkCall(
                "kotlinx/serialization/encoding/CompositeDecoder",
                "decode" + element.kind.stem + "Element",
                [Self.serialDescriptorType, .int],
                element.kind.primitive,
                receiver: composite,
                arguments: [desc, position],
                interface: true
            )!
        }
        b.instructions.append(.copy(decoded, variable))
        let bit = try b.constant(.int(Int32(1) << Int32(index)), .int)
        b.instructions.append(.binary(.bitwiseOr, seen, bit, seen))
    }

    private func deserializeMethod(
        _ helper: JVMClassPlan,
        _ plan: JVMClassPlan,
        _ serialization: JVMSerializationPlan,
        descriptor: JVMField,
        classType: JVMValueType
    ) throws -> JVMFunction {
        guard let primary = plan.constructors.first(where: { $0.2 }), let primaryMethod = program.methods[primary.0] else {
            throw JVMFrontendError(message: "Missing JVM primary constructor for serializable class.", range: plan.declaration?.range)
        }
        let b = try program.nominalBuilder(helper, name: "deserialize", parameters: [Self.decoderType], result: classType)
        let decoder = b.locals[1]
        let desc = try b.loadStatic(descriptor)
        let seen = try intConstant(b, 0)
        var variables: [JVMValue] = []
        for element in serialization.elements { variables.append(try b.zero(element.storageType)) }
        let composite = try b.jdkCall("kotlinx/serialization/encoding/Decoder", "beginStructure", [Self.serialDescriptorType], Self.compositeDecoderType, receiver: decoder, arguments: [desc], interface: true)!

        let sequential = try b.jdkCall("kotlinx/serialization/encoding/CompositeDecoder", "decodeSequentially", [], .boolean, receiver: composite, interface: true)!
        let loop = b.label(), done = b.label()
        b.instructions.append(.jumpIfFalse(sequential, loop))
        for (index, element) in serialization.elements.enumerated() {
            try decodeElement(b, composite: composite, desc: desc, index: index, element: element, into: variables[index], seen: seen)
        }
        b.jump(done)

        b.mark(loop)
        let head = b.label()
        b.mark(head)
        let current = try b.jdkCall("kotlinx/serialization/encoding/CompositeDecoder", "decodeElementIndex", [Self.serialDescriptorType], .int, receiver: composite, arguments: [desc], interface: true)!
        let terminator = try b.constant(.int(-1), .int)
        let finished = try b.value(.boolean)
        b.instructions.append(.binary(.equal, current, terminator, finished))
        let continuing = b.label()
        b.instructions.append(.jumpIfFalse(finished, continuing))
        b.jump(done)
        b.mark(continuing)
        for (index, element) in serialization.elements.enumerated() {
            let next = b.label()
            let matches = try b.value(.boolean)
            b.instructions.append(.binary(.equal, current, try intConstant(b, index), matches))
            b.instructions.append(.jumpIfFalse(matches, next))
            try decodeElement(b, composite: composite, desc: desc, index: index, element: element, into: variables[index], seen: seen)
            b.jump(head)
            b.mark(next)
        }
        let unknown = try b.constructJDK("kotlinx/serialization/UnknownFieldException", parameters: [.int], arguments: [current])
        b.instructions.append(.throwValue(unknown))
        b.mark(done)

        _ = try b.jdkCall("kotlinx/serialization/encoding/CompositeDecoder", "endStructure", [Self.serialDescriptorType], .unit, receiver: composite, arguments: [desc], interface: true)

        let masks = serialization.leanMasks
        let required = masks.required
        if required != 0 {
            let mask = try b.constant(.int(required), .int)
            let present = try b.value(.int)
            b.instructions.append(.binary(.bitwiseAnd, seen, mask, present))
            let missing = try b.value(.boolean)
            b.instructions.append(.binary(.notEqual, present, mask, missing))
            let complete = b.label()
            b.instructions.append(.jumpIfFalse(missing, complete))
            _ = try b.jdkCall("kotlinx/serialization/internal/PluginExceptionsKt", "throwMissingFieldException", [.int, .int, Self.serialDescriptorType], .unit, arguments: [seen, mask, desc])
            b.mark(complete)
        }

        let object = try b.value(classType)
        b.instructions.append(.allocate(plan.name, object))
        if masks.optional != 0 {
            let everything = try b.constant(.int(-1), .int)
            let absent = try b.value(.int)
            b.instructions.append(.binary(.bitwiseXor, seen, everything, absent))
            let optional = try b.constant(.int(masks.optional), .int)
            let defaults = try b.value(.int)
            b.instructions.append(.binary(.bitwiseAnd, absent, optional, defaults))
            let marker = JVMValueType.reference("kotlin/jvm/internal/DefaultConstructorMarker", nullable: true)
            let parameters = primaryMethod.parameters + [.int, marker]
            let target = JVMForeignMethod.constructor(of: plan.name, parameters: parameters)
            let null = try b.constant(.null, marker)
            b.instructions.append(.foreignCall(target, receiver: object, arguments: variables + [defaults, null], result: nil))
        } else {
            b.instructions.append(.foreignCall(primaryMethod, receiver: object, arguments: variables, result: nil))
        }
        b.instructions.append(.returnValue(object))
        return serialFinish(b, access: 0x11)
    }

    private func companionSerializerMethod(_ companion: JVMClassPlan, _ owner: JVMClassPlan) throws -> JVMFunction {
        guard let serialization = serializationPlan(for: owner) else {
            throw JVMFrontendError(message: "Missing JVM serialization plan.", range: owner.declaration?.range)
        }
        let b = try program.nominalBuilder(companion, name: "serializer", result: Self.kSerializerType)
        let instanceType = JVMValueType.reference(serializerClassName(owner), nullable: false)
        let field = JVMField(owner: serializerClassName(owner), name: "INSTANCE", type: instanceType, access: 0x19)
        let loaded = try b.loadStatic(field)
        let converted = try b.convert(loaded, to: Self.kSerializerType)
        b.instructions.append(.returnValue(converted))
        var function = serialFinish(b, access: 0x11)
        guard let signature = sema.symbols.functionSignature(for: serialization.serializerSymbol) else { return function }
        function = try program.describe(function, signature: signature, parameters: [])
        function.genericSignature = "()Lkotlinx/serialization/KSerializer<L" + owner.name + ";>;"
        return function
    }

    func nestedNames(for plan: JVMClassPlan) -> [String] {
        serializationPlan(for: plan) == nil ? [] : ["$serializer"]
    }

    func additionalClasses(for plan: JVMClassPlan) throws -> [JVMClass] {
        try serializerClass(for: plan).map { [$0] } ?? []
    }

    func enumMembers(for plan: JVMClassPlan) throws -> [JVMFunction] {
        try enumSerializerMethod(plan).map { [$0] } ?? []
    }

    func unsupportedLocalDiagnostic(named name: InternedString) -> String? {
        guard hasUnsupportedSerializableClass(named: name) else { return nil }
        return "The JVM backend does not generate a serializer for @Serializable class \(context.interner.resolve(name)); it supports non-generic classes whose serializable properties are all primary constructor properties of Boolean, Byte, Short, Char, Int, Long, Float, Double or String (nullable allowed) with literal defaults."
    }

    private func enumSerializerMethod(_ plan: JVMClassPlan) throws -> JVMFunction? {
        guard let serializerSymbol = sema.serializationClasses[plan.symbol]?.companionSerializerMethod,
              let serializerInfo = sema.symbols.symbol(serializerSymbol),
              serializerInfo.flags.contains(.static),
              sema.symbols.parentSymbol(for: serializerSymbol) == plan.symbol,
              let signature = sema.symbols.functionSignature(for: serializerSymbol)
        else { return nil }

        let serializerType = try program.functionReturnType(signature.returnType)
        let factoryFQName = ["kotlinx", "serialization", "internal", "createSimpleEnumSerializer"].map(context.interner.intern)
        let factorySymbol = sema.symbols.lookupAll(fqName: factoryFQName).first {
            sema.symbols.symbol($0)?.kind == .function
        }
        let factory: JVMForeignMethod
        if let factorySymbol, let reference = program.references[factorySymbol], let owner = reference.owner {
            factory = JVMForeignMethod(
                owner: owner,
                name: reference.name,
                descriptor: reference.descriptor,
                parameters: reference.parameters,
                result: reference.result,
                isStatic: true,
                isInterface: false,
                isAbstract: false
            )
        } else if let factorySymbol, let imported = context.jvmImports?.method(for: factorySymbol) ?? program.methods[factorySymbol] {
            factory = imported
        } else {
            let enumArray = JVMValueType.reference("[Ljava/lang/Enum;", nullable: false)
            factory = JVMForeignMethod(
                owner: "kotlinx/serialization/internal/EnumsKt",
                name: "createSimpleEnumSerializer",
                descriptor: "(Ljava/lang/String;[Ljava/lang/Enum;)Lkotlinx/serialization/KSerializer;",
                parameters: [.string, enumArray],
                result: serializerType,
                isStatic: true,
                isInterface: false,
                isAbstract: false
            )
        }

        let builder = try program.nominalBuilder(plan, name: "serializer", result: serializerType, staticBody: true)
        let values = try builder.jdkCall(plan.name, "values", [], program.enumValuesField(plan).type, arguments: [])
        guard let values else { throw JVMFrontendError(message: "Missing JVM enum values method.", range: plan.declaration?.range) }
        let serialName = sema.symbols.symbol(plan.symbol)!.fqName.map(context.interner.resolve).joined(separator: ".")
        let nameValue = try builder.constant(.string(serialName), .string)
        let result = try builder.value(serializerType)
        let arguments = [
            try builder.convert(nameValue, to: factory.parameters[0]),
            try builder.convert(values, to: factory.parameters[1]),
        ]
        builder.instructions.append(.foreignCall(factory, receiver: nil, arguments: arguments, result: result))
        builder.instructions.append(.returnValue(result))
        var function = builder.finish()
        function.access = 0x0009
        function.genericSignature = "()Lkotlinx/serialization/KSerializer<L" + plan.name + ";>;"
        return function
    }

}
