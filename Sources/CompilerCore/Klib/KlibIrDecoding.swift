import Foundation

/// Field numbers follow `KotlinIr.proto`; required fields
/// that are absent surface as ``KlibFormatError/corruptProto(_:)``.
///
/// `body`/`initializer`/`default_value` fields are indices into the
/// file's `bodies.knb` row, `type`/`class_type`/`operand` into `types.knt`,
/// `name`/`origin_name`/`label`/`description` into `strings.knt`, and every
/// `symbol`/`classifier`/`super` int64 is a `BinarySymbolData` code.

private enum KlibIrDecodeError {
    static func missing(_ field: String) -> KlibFormatError {
        .corruptProto("missing required field \(field)")
    }

    static func badSymbol(_ field: String) -> KlibFormatError {
        .corruptProto("invalid symbol code in \(field)")
    }
}

private extension ProtoFields {
    func symbol(_ field: Int, name: String) throws -> KlibSymbolRef {
        guard let code = int64(field) else { throw KlibIrDecodeError.missing(name) }
        guard let ref = KlibSymbolRef(code) else { throw KlibIrDecodeError.badSymbol(name) }
        return ref
    }

    func optionalSymbol(_ field: Int) throws -> KlibSymbolRef? {
        guard let code = int64(field) else { return nil }
        guard let ref = KlibSymbolRef(code) else { throw KlibIrDecodeError.badSymbol("symbol") }
        return ref
    }

    func symbolList(_ field: Int) throws -> [KlibSymbolRef] {
        try int64List(field).map { code in
            guard let ref = KlibSymbolRef(code) else { throw KlibIrDecodeError.badSymbol("symbol list") }
            return ref
        }
    }

    func nameAndType(_ field: Int, name: String) throws -> KlibNameAndType {
        guard let code = int64(field) else { throw KlibIrDecodeError.missing(name) }
        let pair = KlibBinaryEncoding.decodeNameAndType(code)
        return KlibNameAndType(nameIndex: pair.nameIndex, typeIndex: pair.typeIndex)
    }

    func globalCoordinates(_ field: Int) -> KlibCoordinates? {
        guard has(field), let code = int64(field) else { return nil }
        return KlibBinaryEncoding.decodeCoordinates(code, usesZigZag: false)
    }

    func localCoordinates(_ field: Int) -> KlibCoordinates? {
        guard has(field), let code = int64(field) else { return nil }
        return KlibBinaryEncoding.decodeCoordinates(code, usesZigZag: true)
    }

    func decoded<T>(_ field: Int, _ decode: (ProtoFields) throws -> T) throws -> T? {
        guard let proto = try message(field) else { return nil }
        return try decode(proto)
    }

    func required<T>(_ field: Int, name: String, _ decode: (ProtoFields) throws -> T) throws -> T {
        guard let value = try decoded(field, decode) else {
            throw KlibIrDecodeError.missing(name)
        }
        return value
    }

    func decodedList<T>(_ field: Int, _ decode: (ProtoFields) throws -> T) throws -> [T] {
        try messages(field).map(decode)
    }

    func nullableExpressionList(
        _ field: Int, _ decode: (ProtoFields) throws -> KlibIrExpression
    ) throws -> [KlibIrExpression?] {
        try wireValues(field).map { value in
            guard case .bytes(let bytes) = value else { return nil }
            let proto = try ProtoFields(bytes)
            return try proto.decoded(1, decode)
        }
    }
}

package enum KlibIrDecoding {
    private static let maxNestingDepth = 128

    private static func checkNesting(_ depth: Int) throws {
        guard depth < maxNestingDepth else {
            throw KlibFormatError.corruptProto("IR nesting depth exceeded")
        }
    }

    // Each recursive decoder edge advances its own path. Repeated siblings
    // share the parent depth, not a global budget or mutable counter.
    private static func nested<T>(
        _ depth: Int, _ decode: @escaping (ProtoFields, Int) throws -> T
    ) -> (ProtoFields) throws -> T {
        { try decode($0, depth + 1) }
    }

    package static func fileEntry(_ proto: ProtoFields) throws -> KlibFileEntry {
        KlibFileEntry(
            nameIndex: proto.int32(4),
            nameOld: proto.string(1),
        )
    }

    package static func file(_ proto: ProtoFields) throws -> KlibIrFile {
        try KlibIrFile(
            declarationIds: proto.int32List(1),
            fileEntryId: proto.int32(7),
            fqName: proto.int32List(3),
        )
    }

    package static func idSignature(_ proto: ProtoFields) throws -> KlibIdSignature {
        func lastWire(_ field: Int) -> UInt8 {
            switch proto.wireValues(field).last {
            case .varint: return 0
            case .fixed64: return 1
            case .bytes: return 2
            case .fixed32: return 5
            case nil: return .max
            }
        }

        let input = KlibIdSignatureVariantInput(
            commonWire: lastWire(1),
            fileLocalWire: lastWire(2),
            accessorWire: lastWire(3),
            scopedLocalWire: lastWire(4),
            compositeWire: lastWire(5),
            localWire: lastWire(6),
            fileWire: lastWire(7)
        )
        guard let variant = LeanParser.bindings?.scalars.klibIdSignatureVariant.call(input) else {
            throw KlibFormatError.corruptProto("Lean IdSignature variant selector unavailable")
        }
        let field = Int(variant.field)

        func selectedMessage() throws -> ProtoFields {
            guard let message = try proto.message(field) else {
                throw KlibFormatError.corruptProto("invalid Lean IdSignature variant field \(field)")
            }
            return message
        }

        switch field {
        case 0:
            throw KlibFormatError.corruptProto("IdSignature has no id_sig set")
        case 1:
            let common = try selectedMessage()
            let packageFqName = try common.int32List(1)
            let declarationFqName = try common.int32List(2)
            // Kotlin 2.4 writes member_uniq_id as fixed64 in field 6.
            let scalars = try idSignatureScalars(
                fixedMemberId: common.fixed64(6), varintMemberId: common.varint(3), flags: common.varint(4)
            )
            return .common(
                packageFqName: packageFqName,
                declarationFqName: declarationFqName,
                memberId: scalars.hasMemberId ? Int64(bitPattern: scalars.memberId) : nil,
                flags: Int64(bitPattern: scalars.flags),
                debugInfo: common.int32(5)
            )
        case 2:
            let privateSignature = try selectedMessage()
            return .fileLocal(
                container: try requiredInt32(privateSignature, 1, "private_sig.container"),
                localId: try requiredInt64(privateSignature, 2, "private_sig.local_id")
            )
        case 3:
            let accessor = try selectedMessage()
            let propertySignature = try requiredInt32(accessor, 1, "accessor_sig.property_signature")
            let name = try requiredInt32(accessor, 2, "accessor_sig.name")
            let hashId = try requiredInt64(accessor, 3, "accessor_sig.accessor_hash_id")
            let scalars = try idSignatureScalars(flags: accessor.varint(4))
            return .accessor(
                propertySignature: propertySignature,
                name: name,
                hashId: hashId,
                flags: Int64(bitPattern: scalars.flags),
                debugInfo: accessor.int32(5)
            )
        case 4:
            return .scopedLocal(try requiredInt32(proto, field, "scoped_local_sig"))
        case 5:
            let composite = try selectedMessage()
            return .composite(
                container: try requiredInt32(composite, 1, "composite_sig.container_sig"),
                inner: try requiredInt32(composite, 2, "composite_sig.inner_sig")
            )
        case 6:
            let local = try selectedMessage()
            return .local(fqName: try local.int32List(1), hash: local.int64(2))
        case 7:
            // A length-delimited file marker still validates its nested message.
            _ = try proto.message(field)
            return .file
        default:
            throw KlibFormatError.corruptProto("invalid Lean IdSignature variant field \(field)")
        }
    }

    private static func idSignatureScalars(
        fixedMemberId: UInt64? = nil, varintMemberId: UInt64? = nil, flags: UInt64?
    ) throws -> KlibIdSignatureScalarsResult {
        let input = KlibIdSignatureScalarsInput(
            hasFixedMemberId: fixedMemberId != nil,
            fixedMemberId: fixedMemberId ?? 0,
            hasVarintMemberId: varintMemberId != nil,
            varintMemberId: varintMemberId ?? 0,
            hasFlags: flags != nil,
            flags: flags ?? 0
        )
        guard let result = LeanParser.runWordBatch([input])?.first else {
            throw KlibFormatError.corruptProto("Lean IdSignature scalar resolver unavailable")
        }
        return result
    }

    package static func type(_ proto: ProtoFields) throws -> KlibIrType {
        try type(proto, depth: 0)
    }

    private static func type(_ proto: ProtoFields, depth: Int) throws -> KlibIrType {
        try checkNesting(depth)
        if let legacy = try proto.message(1) {
            return .legacySimple(
                classifier: try legacy.symbol(2, name: "legacySimple.classifier"),
                hasQuestionMark: try requiredBool(legacy, 3, "legacySimple.has_question_mark"),
                arguments: try legacy.int64List(4).map(KlibBinaryEncoding.decodeTypeProjection),
                annotations: try legacy.decodedList(1, nested(depth, annotation))
            )
        }
        if let dynamic = try proto.message(2) {
            return .dynamic(annotations: try dynamic.decodedList(1, nested(depth, annotation)))
        }
        if let error = try proto.message(3) {
            return .error(annotations: try error.decodedList(1, nested(depth, annotation)))
        }
        if let dnn = try proto.message(4) {
            return .definitelyNotNull(types: try dnn.int32List(1))
        }
        if let simple = try proto.message(5) {
            return .simple(
                classifier: try simple.symbol(2, name: "simple.classifier"),
                nullability: simple.int32(3).flatMap { KlibTypeNullability(rawValue: Int($0)) } ?? .notSpecified,
                arguments: try simple.int64List(4).map(KlibBinaryEncoding.decodeTypeProjection),
                annotations: try simple.decodedList(1, nested(depth, annotation))
            )
        }
        throw KlibFormatError.corruptProto("IrType has no kind set")
    }

    static func annotation(_ proto: ProtoFields) throws -> KlibAnnotation {
        try annotation(proto, depth: 0)
    }

    private static func annotation(_ proto: ProtoFields, depth: Int) throws -> KlibAnnotation {
        try checkNesting(depth)
        _ = try requiredInt32(proto, 2, "annotation.constructor_type_arguments_count")
        return try KlibAnnotation(
            symbol: proto.symbol(1, name: "annotation.symbol"),
            arguments: proto.decodedList(5, nested(depth, expression)),
            localCoordinates: proto.localCoordinates(7)
        )
    }

    static func memberAccess(_ proto: ProtoFields) throws -> KlibMemberAccess {
        try memberAccess(proto, depth: 0)
    }

    private static func memberAccess(_ proto: ProtoFields, depth: Int) throws -> KlibMemberAccess {
        try checkNesting(depth)
        return try KlibMemberAccess(
            dispatchReceiver: proto.decoded(1, nested(depth, expression)),
            extensionReceiver: proto.decoded(2, nested(depth, expression)),
            regularArguments: proto.nullableExpressionList(3, nested(depth, expression)),
            argumentsPre240: proto.nullableExpressionList(6, nested(depth, expression)),
            arguments: []
        )
    }

    private static func declarationBase(_ proto: ProtoFields, depth: Int) throws -> KlibDeclBase {
        try checkNesting(depth)
        _ = try requiredInt32(proto, 2, "declaration.origin_name")
        return try KlibDeclBase(
            symbol: proto.symbol(1, name: "declaration.symbol"),
            flags: KlibIrFlags(raw: proto.int64(4).map { UInt64(bitPattern: $0) } ?? 0),
            annotations: proto.decodedList(5, nested(depth, annotation))
        )
    }

    private static func functionBase(_ proto: ProtoFields, depth: Int) throws -> KlibFunctionBase {
        try checkNesting(depth)
        return try KlibFunctionBase(
            base: proto.required(1, name: "function.base", nested(depth, declarationBase)),
            nameType: proto.nameAndType(2, name: "function.name_type"),
            typeParameters: proto.decodedList(3, nested(depth, typeParameter)),
            dispatchReceiver: proto.decoded(4, nested(depth, valueParameter)),
            contextParameters: proto.decodedList(9, nested(depth, valueParameter)),
            extensionReceiver: proto.decoded(5, nested(depth, valueParameter)),
            regularParameters: proto.decodedList(6, nested(depth, valueParameter)),
            bodyIndex: proto.int32(7),
        )
    }

    private static func anonymousInit(_ proto: ProtoFields, depth: Int) throws -> KlibAnonymousInit {
        try checkNesting(depth)
        _ = try proto.required(1, name: "anonymous_init.base", nested(depth, declarationBase))
        return try KlibAnonymousInit(
            bodyIndex: requiredInt32(proto, 2, "anonymous_init.body")
        )
    }

    private static func `class`(_ proto: ProtoFields, depth: Int) throws -> KlibClass {
        try checkNesting(depth)
        return try KlibClass(
            base: proto.required(1, name: "class.base", nested(depth, declarationBase)),
            nameIndex: requiredInt32(proto, 2, "class.name"),
            typeParameters: proto.decodedList(4, nested(depth, typeParameter)),
            declarations: proto.decodedList(5, nested(depth, declaration)),
            superTypes: proto.int32List(6),
            inlineClassRepresentation: proto.decoded(7, inlineClassRepresentation),
            sealedSubclasses: proto.symbolList(8)
        )
    }

    private static func inlineClassRepresentation(_ proto: ProtoFields) throws -> KlibInlineClassRepresentation {
        try KlibInlineClassRepresentation(
            underlyingPropertyType: requiredInt32(proto, 2, "inline_class_representation.underlying_property_type")
        )
    }

    private static func constructor(_ proto: ProtoFields, depth: Int) throws -> KlibConstructor {
        try checkNesting(depth)
        return try KlibConstructor(
            base: proto.required(1, name: "constructor.base", nested(depth, functionBase))
        )
    }

    private static func enumEntry(_ proto: ProtoFields, depth: Int) throws -> KlibEnumEntry {
        try checkNesting(depth)
        return try KlibEnumEntry(
            base: proto.required(1, name: "enum_entry.base", nested(depth, declarationBase)),
            nameIndex: requiredInt32(proto, 2, "enum_entry.name"),
        )
    }

    private static func field(_ proto: ProtoFields, depth: Int) throws -> KlibField {
        try checkNesting(depth)
        return try KlibField(
            base: proto.required(1, name: "field.base", nested(depth, declarationBase)),
            nameType: proto.nameAndType(2, name: "field.name_type"),
            initializerIndex: proto.int32(3)
        )
    }

    static func function(_ proto: ProtoFields) throws -> KlibFunction {
        try function(proto, depth: 0)
    }

    private static func function(_ proto: ProtoFields, depth: Int) throws -> KlibFunction {
        try checkNesting(depth)
        return try KlibFunction(
            base: proto.required(1, name: "function.base", nested(depth, functionBase)),
            overridden: proto.symbolList(2),
        )
    }

    private static func localDelegatedProperty(_ proto: ProtoFields, depth: Int) throws -> KlibLocalDelegatedProperty {
        try checkNesting(depth)
        _ = try proto.required(1, name: "local_delegated_property.base", nested(depth, declarationBase))
        return try KlibLocalDelegatedProperty(
            nameType: proto.nameAndType(2, name: "localDelegatedProperty.name_type"),
            delegate: proto.decoded(3, nested(depth, variable)),
            getter: proto.decoded(4, nested(depth, function)),
            setter: proto.decoded(5, nested(depth, function))
        )
    }

    private static func property(_ proto: ProtoFields, depth: Int) throws -> KlibProperty {
        try checkNesting(depth)
        return try KlibProperty(
            base: proto.required(1, name: "property.base", nested(depth, declarationBase)),
            nameIndex: requiredInt32(proto, 2, "property.name"),
            backingField: proto.decoded(3, nested(depth, field)),
            getter: proto.decoded(4, nested(depth, function)),
            setter: proto.decoded(5, nested(depth, function))
        )
    }

    private static func variable(_ proto: ProtoFields, depth: Int) throws -> KlibVariable {
        try checkNesting(depth)
        return try KlibVariable(
            base: proto.required(1, name: "variable.base", nested(depth, declarationBase)),
            nameType: proto.nameAndType(2, name: "variable.name_type"),
            initializer: proto.decoded(3, nested(depth, expression))
        )
    }

    private static func valueParameter(_ proto: ProtoFields, depth: Int) throws -> KlibValueParameter {
        try checkNesting(depth)
        return try KlibValueParameter(
            base: proto.required(1, name: "value_parameter.base", nested(depth, declarationBase)),
            nameType: proto.nameAndType(2, name: "valueParameter.name_type"),
            varargElementType: proto.int32(3),
            defaultValueIndex: proto.int32(4)
        )
    }

    private static func typeParameter(_ proto: ProtoFields, depth: Int) throws -> KlibTypeParameter {
        try checkNesting(depth)
        return try KlibTypeParameter(
            base: proto.required(1, name: "type_parameter.base", nested(depth, declarationBase)),
            nameIndex: requiredInt32(proto, 2, "type_parameter.name"),
            superTypes: proto.int32List(3)
        )
    }

    private static func typeAlias(_ proto: ProtoFields, depth: Int) throws -> KlibTypeAlias {
        try checkNesting(depth)
        return try KlibTypeAlias(
            base: proto.required(1, name: "type_alias.base", nested(depth, declarationBase)),
            nameType: proto.nameAndType(2, name: "typeAlias.name_type")
        )
    }

    package static func declaration(_ proto: ProtoFields) throws -> KlibIrDeclaration {
        try declaration(proto, depth: 0)
    }

    private static func declaration(_ proto: ProtoFields, depth: Int) throws -> KlibIrDeclaration {
        try checkNesting(depth)
        if let value = try proto.message(1) { return .anonymousInit(try anonymousInit(value, depth: depth + 1)) }
        if let value = try proto.message(2) { return .class(try `class`(value, depth: depth + 1)) }
        if let value = try proto.message(3) { return .constructor(try constructor(value, depth: depth + 1)) }
        if let value = try proto.message(4) { return .enumEntry(try enumEntry(value, depth: depth + 1)) }
        if let value = try proto.message(5) { return .field(try field(value, depth: depth + 1)) }
        if let value = try proto.message(6) { return .function(try function(value, depth: depth + 1)) }
        if let value = try proto.message(7) { return .property(try property(value, depth: depth + 1)) }
        if let value = try proto.message(8) { return .typeParameter(try typeParameter(value, depth: depth + 1)) }
        if let value = try proto.message(9) { return .variable(try variable(value, depth: depth + 1)) }
        if let value = try proto.message(10) { return .valueParameter(try valueParameter(value, depth: depth + 1)) }
        if let value = try proto.message(11) { return .localDelegatedProperty(try localDelegatedProperty(value, depth: depth + 1)) }
        if let value = try proto.message(12) { return .typeAlias(try typeAlias(value, depth: depth + 1)) }
        throw KlibFormatError.corruptProto("IrDeclaration has no declarator set")
    }

    private static func optionalExpression(_ proto: ProtoFields, field: Int, depth: Int) throws -> KlibIrExpression? {
        try checkNesting(depth)
        return try proto.decoded(field, nested(depth, expression))
    }

    private static func expressionList(_ proto: ProtoFields, field: Int, depth: Int) throws -> [KlibIrExpression] {
        try checkNesting(depth)
        return try proto.decodedList(field, nested(depth, expression))
    }

    private static func statementList(_ proto: ProtoFields, field: Int, depth: Int) throws -> [KlibIrStatement] {
        try checkNesting(depth)
        return try proto.decodedList(field, nested(depth, statement))
    }

    private static func callMemberAccess(
        _ proto: ProtoFields,
        memberAccessField: Int,
        argumentField: Int,
        depth: Int
    ) throws -> KlibMemberAccess {
        try checkNesting(depth)
        var access = try proto.decoded(memberAccessField, nested(depth, memberAccess)) ?? KlibMemberAccess(
            dispatchReceiver: nil, extensionReceiver: nil,
            regularArguments: [], argumentsPre240: [], arguments: []
        )
        access.arguments = try expressionList(proto, field: argumentField, depth: depth + 1)
        return access
    }

    private static func const(_ proto: ProtoFields) throws -> KlibIrExpressionKind {
        if proto.has(1) { return .constNull }
        if let v = proto.bool(2) { return .constBool(v) }
        if let v = proto.int32(3) { return .constChar(v) }
        if let v = proto.int32(4) { return .constByte(v) }
        if let v = proto.int32(5) { return .constShort(v) }
        if let v = proto.int32(6) { return .constInt(v) }
        if let v = proto.int64(7) { return .constLong(v) }
        if let v = proto.fixed32(8) { return .constFloat(v) }
        if let v = proto.fixed64(9) { return .constDouble(v) }
        if let v = proto.int32(10) { return .constString(v) }
        throw KlibFormatError.corruptProto("IrConst has no value set")
    }

    private static func fieldAccess(_ proto: ProtoFields, depth: Int) throws -> KlibFieldAccess {
        try checkNesting(depth)
        return try KlibFieldAccess(
            symbol: proto.symbol(1, name: "field_access.symbol"),
            receiver: proto.decoded(3, nested(depth, expression))
        )
    }

    private static func loop(_ proto: ProtoFields, depth: Int) throws -> KlibLoop {
        try checkNesting(depth)
        return try KlibLoop(
            loopId: requiredInt32(proto, 1, "loop.loop_id"),
            condition: proto.required(2, name: "loop.condition", nested(depth, expression)),
            body: proto.decoded(4, nested(depth, expression))
        )
    }

    private static func varargElement(_ proto: ProtoFields, depth: Int) throws -> KlibVarargElement {
        try checkNesting(depth)
        if let expr = try proto.message(1) {
            return .expression(try expression(expr, depth: depth + 1))
        }
        if let spread = try proto.message(2) {
            return .spread(
                expression: try spread.required(1, name: "spread_element.expression", nested(depth, expression)),
                globalCoordinates: spread.globalCoordinates(2),
                localCoordinates: spread.localCoordinates(3)
            )
        }
        throw KlibFormatError.corruptProto("IrVarargElement has no value set")
    }

    private static let modernOperationField: [Int: Int] = [
        1: 10, 2: 22, 3: 8, 4: 19, 5: 21, 6: 5, 7: 23, 8: 26, 9: 25, 10: 27,
        11: 39, 12: 18, 13: 20, 14: 15, 15: 17, 16: 6, 17: 28, 18: 40,
        19: 12, 20: 16, 21: 7, 22: 29, 23: 30, 24: 31, 25: 14, 26: 32,
        27: 13, 28: 24, 29: 33, 30: 34, 31: 35, 32: 9, 33: 36, 34: 37,
        35: 38, 36: 11, 37: 43, 38: 41, 39: 42,
    ]

    private static func legacyOperation(_ proto: ProtoFields, depth: Int) throws -> KlibIrExpressionKind {
        try checkNesting(depth)
        for legacyField in 1 ... 39 {
            guard let modernField = modernOperationField[legacyField],
                  case .bytes = proto.wireValues(legacyField).last else { continue }
            return try expression(proto.retagged(legacyField, as: modernField), depth: depth + 1).kind
        }
        throw KlibFormatError.corruptProto("IrOperationPre_2_4_0 has no operation set")
    }

    private static func protoMessageLoop(_ proto: ProtoFields, depth: Int) throws -> KlibLoop {
        try checkNesting(depth)
        return try proto.required(1, name: "loop", nested(depth, loop))
    }

    private static func protoSetterFunction(_ proto: ProtoFields, depth: Int) throws -> KlibFunction? {
        try checkNesting(depth)
        return try proto.decoded(4, nested(depth, function))
    }

    private static func inlinedFunctionBlock(_ value: ProtoFields, depth: Int) throws -> KlibIrExpressionKind {
        try checkNesting(depth)
        let block = try requiredMessage(value, 3, "inlined_function_block.base")
        return .inlinedFunctionBlock(
            symbol: try value.optionalSymbol(1),
            fileEntry: try value.decoded(2, fileEntry),
            fileEntryId: value.int32(6),
            statements: try statementList(block, field: 1, depth: depth + 1),
            originName: block.int32(2),
            startOffset: try requiredInt32(value, 4, "inlined_function_block.start_offset"),
            endOffset: try requiredInt32(value, 5, "inlined_function_block.end_offset")
        )
    }

    /// `IrExpression`: the 2.4+ `operation` oneof occupies fields 5..44;
    /// field 1 carries the legacy `IrOperationPre_2_4_0` for older klibs.
    package static func expression(_ proto: ProtoFields) throws -> KlibIrExpression {
        try expression(proto, depth: 0)
    }

    private static func expression(_ proto: ProtoFields, depth: Int) throws -> KlibIrExpression {
        try checkNesting(depth)
        let typeIndex = proto.int32(2) ?? -1
        let global = proto.globalCoordinates(3)
        let local = proto.localCoordinates(4)
        let kind: KlibIrExpressionKind

        if !(5 ... 44).contains(where: { proto.has($0) }), let legacy = try proto.message(1) {
            kind = try legacyOperation(legacy, depth: depth + 1)
        } else if let value = try proto.message(5) {
            kind = try const(value)
        } else if let value = try proto.message(6) {
            kind = .getValue(symbol: try value.symbol(1, name: "get_value.symbol"), originName: value.int32(2))
        } else if let value = try proto.message(7) {
            guard let setExpr = try value.message(2) else { throw KlibIrDecodeError.missing("set_value.value") }
            kind = .setValue(symbol: try value.symbol(1, name: "set_value.symbol"), value: try expression(setExpr, depth: depth + 1), originName: value.int32(3))
        } else if let value = try proto.message(8) {
            kind = .call(
                symbol: try value.symbol(1, name: "call.symbol"),
                memberAccess: try callMemberAccess(value, memberAccessField: 2, argumentField: 5, depth: depth + 1),
                super: try value.optionalSymbol(3),
                originName: value.int32(4)
            )
        } else if let value = try proto.message(9) {
            kind = .constructorCall(
                symbol: try value.symbol(1, name: "constructor_call.symbol"),
                constructorTypeArgumentsCount: try requiredInt32(value, 2, "constructor_call.constructor_type_arguments_count"),
                memberAccess: try callMemberAccess(value, memberAccessField: 3, argumentField: 5, depth: depth + 1),
                originName: value.int32(4)
            )
        } else if let value = try proto.message(10) {
            kind = .block(statements: try statementList(value, field: 1, depth: depth + 1), originName: value.int32(2))
        } else if let value = try proto.message(11) {
            let block = try requiredMessage(value, 2, "returnable_block.base")
            kind = .returnableBlock(
                symbol: try value.symbol(1, name: "returnable_block.symbol"),
                statements: try statementList(block, field: 1, depth: depth + 1),
                originName: block.int32(2)
            )
        } else if let value = try proto.message(12) {
            guard let returnExpr = try value.message(2) else { throw KlibIrDecodeError.missing("return.value") }
            kind = .return(target: try value.symbol(1, name: "return.return_target"), value: try expression(returnExpr, depth: depth + 1))
        } else if let value = try proto.message(13) {
            kind = .when(branches: try statementList(value, field: 1, depth: depth + 1), originName: value.int32(2))
        } else if let value = try proto.message(14) {
            kind = .typeOp(
                operator: try requiredEnum(value, 1, "type_op.operator", KlibTypeOperator.self),
                operandType: try requiredInt32(value, 2, "type_op.operand"),
                argument: try value.required(3, name: "type_op.argument", nested(depth, expression))
            )
        } else if let value = try proto.message(15) {
            kind = .getField(
                access: try value.required(1, name: "field_access", nested(depth, fieldAccess)),
                originName: value.int32(2)
            )
        } else if let value = try proto.message(16) {
            guard let setExpr = try value.message(2) else { throw KlibIrDecodeError.missing("set_field.value") }
            kind = .setField(
                access: try value.required(1, name: "field_access", nested(depth, fieldAccess)),
                value: try expression(setExpr, depth: depth + 1),
                originName: value.int32(3)
            )
        } else if let value = try proto.message(17) {
            kind = .getObject(symbol: try value.symbol(1, name: "get_object.symbol"))
        } else if let value = try proto.message(18) {
            kind = .getClass(argument: try value.required(1, name: "get_class.argument", nested(depth, expression)))
        } else if let value = try proto.message(19) {
            kind = .classReference(
                classSymbol: try value.symbol(1, name: "class_reference.class_symbol"),
                classType: try requiredInt32(value, 2, "class_reference.class_type")
            )
        } else if let value = try proto.message(20) {
            kind = .getEnumValue(symbol: try value.symbol(1, name: "get_enum_value.symbol"))
        } else if let value = try proto.message(21) {
            kind = .composite(statements: try statementList(value, field: 1, depth: depth + 1), originName: value.int32(2))
        } else if let value = try proto.message(22) {
            kind = .break(loopId: try requiredInt32(value, 1, "break.loop_id"), label: value.int32(2))
        } else if let value = try proto.message(23) {
            kind = .continue(loopId: try requiredInt32(value, 1, "continue.loop_id"), label: value.int32(2))
        } else if let value = try proto.message(24) {
            kind = .while(loop: try protoMessageLoop(value, depth: depth + 1))
        } else if let value = try proto.message(25) {
            kind = .doWhile(loop: try protoMessageLoop(value, depth: depth + 1))
        } else if let value = try proto.message(26) {
            kind = .delegatingConstructorCall(
                symbol: try value.symbol(1, name: "delegating_constructor_call.symbol"),
                memberAccess: try callMemberAccess(value, memberAccessField: 2, argumentField: 3, depth: depth + 1)
            )
        } else if let value = try proto.message(27) {
            kind = .enumConstructorCall(
                symbol: try value.symbol(1, name: "enum_constructor_call.symbol"),
                memberAccess: try callMemberAccess(value, memberAccessField: 2, argumentField: 3, depth: depth + 1)
            )
        } else if let value = try proto.message(28) {
            kind = .instanceInitializerCall(symbol: try value.symbol(1, name: "instance_initializer_call.symbol"))
        } else if let value = try proto.message(29) {
            kind = .stringConcat(arguments: try expressionList(value, field: 1, depth: depth + 1))
        } else if let value = try proto.message(30) {
            kind = .throw(value: try value.required(1, name: "throw.value", nested(depth, expression)))
        } else if let value = try proto.message(31) {
            kind = .try(
                result: try value.required(1, name: "try.result", nested(depth, expression)),
                catches: try statementList(value, field: 2, depth: depth + 1),
                finally: try optionalExpression(value, field: 3, depth: depth + 1)
            )
        } else if let value = try proto.message(32) {
            kind = .vararg(
                elementType: try requiredInt32(value, 1, "vararg.element_type"),
                elements: try value.decodedList(2, nested(depth, varargElement))
            )
        } else if let value = try proto.message(33) {
            kind = .dynamicMember(memberName: try requiredInt32(value, 1, "dynamic_member.member_name"), receiver: try value.required(2, name: "dynamic_member.receiver", nested(depth, expression)))
        } else if let value = try proto.message(34) {
            kind = .dynamicOperator(
                operator: try requiredEnum(value, 1, "dynamic_operator.operator", KlibDynamicOperator.self),
                receiver: try value.required(2, name: "dynamic_operator.receiver", nested(depth, expression)),
                arguments: try expressionList(value, field: 3, depth: depth + 1)
            )
        } else if let value = try proto.message(35) {
            kind = .localDelegatedPropertyReference(
                delegate: try value.optionalSymbol(1),
                getter: try value.optionalSymbol(2),
                setter: try value.optionalSymbol(3),
                symbol: try value.symbol(4, name: "local_delegated_property_reference.symbol"),
                originName: value.int32(5)
            )
        } else if let value = try proto.message(36) {
            kind = .functionExpression(function: try value.required(1, name: "function_expression.function", nested(depth, function)), originName: try requiredInt32(value, 2, "function_expression.origin_name"))
        } else if let value = try proto.message(37) {
            kind = .errorExpression(description: try requiredInt32(value, 1, "error_expression.description"))
        } else if let value = try proto.message(38) {
            kind = .errorCallExpression(
                description: try requiredInt32(value, 1, "error_call_expression.description"),
                receiver: try optionalExpression(value, field: 2, depth: depth + 1),
                valueArguments: try expressionList(value, field: 3, depth: depth + 1)
            )
        } else if let value = try proto.message(39) {
            kind = .functionReference(
                symbol: try value.symbol(1, name: "function_reference.symbol"),
                memberAccess: try callMemberAccess(value, memberAccessField: 3, argumentField: 5, depth: depth + 1),
                reflectionTarget: try value.optionalSymbol(4),
                originName: value.int32(2)
            )
        } else if let value = try proto.message(40) {
            kind = .propertyReference(
                field: try value.optionalSymbol(1),
                getter: try value.optionalSymbol(2),
                setter: try value.optionalSymbol(3),
                symbol: try value.symbol(6, name: "property_reference.symbol"),
                memberAccess: try callMemberAccess(value, memberAccessField: 5, argumentField: 7, depth: depth + 1),
                originName: value.int32(4)
            )
        } else if let value = try proto.message(41) {
            guard let invokeProto = try value.message(4) else { throw KlibIrDecodeError.missing("rich_function_reference.invoke_function") }
            kind = .richFunctionReference(
                boundValues: try expressionList(value, field: 1, depth: depth + 1),
                reflectionTarget: try value.optionalSymbol(2),
                overriddenFunction: try value.symbol(3, name: "rich_function_reference.overridden_function_symbol"),
                invokeFunction: try function(invokeProto, depth: depth + 1),
                flags: value.int64(5).map { UInt64(bitPattern: $0) } ?? 0,
                originName: value.int32(6)
            )
        } else if let value = try proto.message(42) {
            guard let getterProto = try value.message(3) else { throw KlibIrDecodeError.missing("rich_property_reference.getter_function") }
            kind = .richPropertyReference(
                boundValues: try expressionList(value, field: 1, depth: depth + 1),
                reflectionTarget: try value.optionalSymbol(2),
                getterFunction: try function(getterProto, depth: depth + 1),
                setterFunction: try protoSetterFunction(value, depth: depth + 1),
                originName: value.int32(5)
            )
        } else if let value = try proto.message(43) {
            kind = try inlinedFunctionBlock(value, depth: depth + 1)
        } else if proto.has(44) {
            kind = .missingExpression
        } else {
            throw KlibFormatError.corruptProto("IrExpression has no operation set")
        }

        return KlibIrExpression(kind: kind, typeIndex: typeIndex, globalCoordinates: global, localCoordinates: local)
    }

    package static func statement(_ proto: ProtoFields) throws -> KlibIrStatement {
        try statement(proto, depth: 0)
    }

    private static func statement(_ proto: ProtoFields, depth: Int) throws -> KlibIrStatement {
        try checkNesting(depth)
        let kind: KlibIrStatementKind

        if let value = try proto.message(2) {
            kind = .declaration(try declaration(value, depth: depth + 1))
        } else if let value = try proto.message(3) {
            kind = .expression(try expression(value, depth: depth + 1))
        } else if let value = try proto.message(4) {
            kind = .blockBody(statements: try statementList(value, field: 1, depth: depth + 1))
        } else if let value = try proto.message(5) {
            guard let condition = try value.message(1),
                  let result = try value.message(2)
            else { throw KlibIrDecodeError.missing("branch.condition/result") }
            kind = .branch(condition: try expression(condition, depth: depth + 1), result: try expression(result, depth: depth + 1))
        } else if let value = try proto.message(6) {
            guard let parameter = try value.message(1),
                  let result = try value.message(2)
            else { throw KlibIrDecodeError.missing("catch.catch_parameter/result") }
            kind = .catch(KlibIrCatch(parameter: try variable(parameter, depth: depth + 1), result: try expression(result, depth: depth + 1)))
        } else if let value = try proto.message(7) {
            kind = .syntheticBody(try requiredEnum(value, 1, "synthetic_body.kind", KlibSyntheticBodyKind.self))
        } else {
            throw KlibFormatError.corruptProto("IrStatement has no statement set")
        }

        return KlibIrStatement(kind: kind)
    }

    private static func requiredInt32(_ proto: ProtoFields, _ field: Int, _ name: String) throws -> Int32 {
        guard let value = proto.int32(field) else { throw KlibIrDecodeError.missing(name) }
        return value
    }

    private static func requiredInt64(_ proto: ProtoFields, _ field: Int, _ name: String) throws -> Int64 {
        guard let value = proto.int64(field) else { throw KlibIrDecodeError.missing(name) }
        return value
    }

    private static func requiredBool(_ proto: ProtoFields, _ field: Int, _ name: String) throws -> Bool {
        guard let value = proto.bool(field) else { throw KlibIrDecodeError.missing(name) }
        return value
    }

    private static func requiredMessage(_ proto: ProtoFields, _ field: Int, _ name: String) throws -> ProtoFields {
        guard let value = try proto.message(field) else { throw KlibIrDecodeError.missing(name) }
        return value
    }

    private static func requiredEnum<T: RawRepresentable>(
        _ proto: ProtoFields, _ field: Int, _ name: String, _ type: T.Type
    ) throws -> T where T.RawValue == Int {
        let raw = try requiredInt32(proto, field, name)
        guard let value = type.init(rawValue: Int(raw)) else {
            throw KlibFormatError.corruptProto("unknown \(name): \(raw)")
        }
        return value
    }
}
