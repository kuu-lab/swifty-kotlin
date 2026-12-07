import Foundation

struct JVMKotlinClassMetadata {
    let classFlags: Int
    let companion: String?
    let typeParameters: [JVMTypeParameter]
    let functions: [JVMKotlinFunctionInfo]
    let properties: [JVMKotlinPropertyInfo]
    let typeAliases: [JVMKotlinTypeAliasInfo]
    let isPackage: Bool

    private var classKind: Int { (classFlags >> 6) & 7 }
    var isCompanion: Bool { classKind == 6 }
}

struct JVMKotlinFunctionInfo {
    let name: String
    let jvmName: String
    let descriptor: String?
    let flags: Int
    let typeParameters: [JVMTypeParameter]
    let receiver: JVMKotlinType?
    let parameters: [JVMKotlinParameterInfo]
    let result: JVMKotlinType

    var isPublic: Bool { (flags >> 1) & 7 == 3 }
    var isProtected: Bool { (flags >> 1) & 7 == 2 }
    var isAbstract: Bool { (flags >> 4) & 3 == 2 }
    var isOperator: Bool { flags & 256 != 0 }
    var isInfix: Bool { flags & 512 != 0 }
    var isSuspend: Bool { flags & 8192 != 0 }
}

struct JVMKotlinParameterInfo {
    let name: String
    let type: JVMKotlinType
    let varargType: JVMKotlinType?
    let hasDefault: Bool
}

struct JVMKotlinPropertyInfo {
    let flags: Int
    let getter: String?
    let setter: String?

    var isAbstract: Bool { (flags >> 4) & 3 == 2 }
}

struct JVMKotlinTypeAliasInfo {
    let name: String
    let typeParameters: [JVMTypeParameter]
    let underlyingType: JVMKotlinType?
    let expandedType: JVMKotlinType?
    let isPublic: Bool
    let isProtected: Bool
}

extension JVMKotlinClassMetadata {
    static func read(_ annotation: JVMAnnotation) throws -> Self? {
        func value(_ key: String) -> JVMAnnotationValue? {
            annotation.values.first { $0.0 == key }?.1
        }
        func strings(_ key: String) -> [String] {
            guard case let .array(values) = value(key) else { return [] }
            return values.compactMap { if case let .constant(.string(text)) = $0 { text } else { nil } }
        }
        let kind: Int
        if case let .constant(.int(raw)) = value("k") { kind = Int(raw) } else { kind = 1 }
        guard [1, 2, 5].contains(kind), !strings("d1").isEmpty else { return nil }
        var stream = JVMMetadataWire(bytes: decode(strings("d1"))[...])
        let stringTable = try JVMMetadataMessage(stream.lengthDelimited())
        let names = try resolveStrings(strings("d2"), table: stringTable)
        let message = try JVMMetadataMessage(stream.remaining)
        let decoder = try JVMKotlinMetadataTypes(names: names, table: message.message(30))
        let isClass = kind == 1
        let parameters = isClass ? try message.messages(5).map(decoder.typeParameter) : []
        let functions = try message.messages(isClass ? 9 : 3).compactMap { function -> JVMKotlinFunctionInfo? in
            guard function.fields[10] == nil, function.fields[11] == nil else { return nil }
            let scope = try function.message(30).map { try JVMKotlinMetadataTypes(names: names, table: $0) } ?? decoder
            let name = try scope.name(function.integer(2))
            let signature = try function.message(100)
            let flags = function.integer(9) ?? function.integer(1).map { ($0 & 63) | (($0 >> 8) << 6) } ?? 6
            let result = try scope.requiredType(function, field: 3, indexField: 7)
            return JVMKotlinFunctionInfo(
                name: name, jvmName: try signature?.integer(1).map(scope.name) ?? name,
                descriptor: try signature?.integer(2).map(scope.name), flags: flags,
                typeParameters: try function.messages(4).map(scope.typeParameter),
                receiver: try scope.type(function, field: 5, indexField: 8),
                parameters: try function.messages(6).map(scope.parameter), result: result
            )
        }
        let properties = try message.messages(isClass ? 10 : 4).compactMap { property -> JVMKotlinPropertyInfo? in
            guard property.fields[5] == nil, property.fields[10] == nil,
                  property.fields[12] == nil, property.fields[13] == nil else { return nil }
            let signature = try property.message(100)
            let getter = try signature?.message(3)?.integer(1).map(decoder.name)
            let setter = try signature?.message(4)?.integer(1).map(decoder.name)
            let flags = property.integer(11) ?? property.integer(1).map { ($0 & 63) | (($0 >> 8) << 6) } ?? 518
            return JVMKotlinPropertyInfo(flags: flags, getter: getter, setter: setter)
        }
        let typeAliases = try message.messages(isClass ? 11 : 5).compactMap { alias -> JVMKotlinTypeAliasInfo? in
            let name = try decoder.name(alias.integer(2))
            guard JVMProgramBuilder.isIdentifier(name) else { return nil }
            let typeParameters = try alias.messages(3).map(decoder.typeParameter)
            let underlyingType = try decoder.type(alias, field: 4, indexField: 5)
            let expandedType = try decoder.type(alias, field: 6, indexField: 7)
            guard underlyingType != nil || expandedType != nil else { return nil }
            let flags = alias.integer(1) ?? 6
            return JVMKotlinTypeAliasInfo(
                name: name, typeParameters: typeParameters,
                underlyingType: underlyingType, expandedType: expandedType,
                isPublic: (flags >> 1) & 7 == 3,
                isProtected: (flags >> 1) & 7 == 2
            )
        }
        return Self(classFlags: isClass ? message.integer(1) ?? 6 : 0,
                    companion: isClass ? try message.integer(4).map(decoder.name) : nil,
                    typeParameters: parameters, functions: functions, properties: properties,
                    typeAliases: typeAliases, isPackage: !isClass)
    }

    private static func decode(_ strings: [String]) -> [UInt8] {
        let units = strings.flatMap { $0.utf16 }
        guard let marker = units.first else { return [] }
        if marker == 0 { return units.dropFirst().map { UInt8(truncatingIfNeeded: $0) } }
        // The legacy encoding stores seven payload bits per code unit.
        var buffer: UInt16 = 0
        var bits = 0
        var result: [UInt8] = []
        for unit in units.dropFirst(marker == 0xFFFF ? 1 : 0) {
            buffer |= ((unit &- 1) & 0x7F) << bits
            bits += 7
            if bits >= 8 {
                result.append(UInt8(truncatingIfNeeded: buffer))
                buffer >>= 8
                bits -= 8
            }
        }
        return result
    }

    private static func resolveStrings(_ strings: [String], table: JVMMetadataMessage) throws -> [String] {
        // The predefined indices are part of Kotlin's JVM metadata format.
        let builtin = [
            "Any", "Nothing", "Unit", "Throwable", "Number", "Byte", "Double", "Float", "Int",
            "Long", "Short", "Boolean", "Char", "CharSequence", "String", "Comparable", "Enum",
            "Array", "ByteArray", "DoubleArray", "FloatArray", "IntArray", "LongArray", "ShortArray",
            "BooleanArray", "CharArray", "Cloneable", "Annotation", "collections/Iterable",
            "collections/MutableIterable", "collections/Collection", "collections/MutableCollection",
            "collections/List", "collections/MutableList", "collections/Set", "collections/MutableSet",
            "collections/Map", "collections/MutableMap", "collections/Map.Entry", "collections/MutableMap.MutableEntry",
            "collections/Iterator", "collections/MutableIterator", "collections/ListIterator", "collections/MutableListIterator",
        ]
        var names: [String] = []
        for record in try table.messages(1) {
            let count = record.integer(1) ?? 1
            guard count > 0, count <= strings.count - names.count else { throw JVMClassReader.Invalid() }
            let substring = try record.integers(4)
            let replacements = try record.integers(5)
            for _ in 0..<count {
                let source: String
                if let literal = record.bytes(6) { source = String(decoding: literal, as: UTF8.self) }
                else if let index = record.integer(2), builtin.indices.contains(index) { source = "kotlin/" + builtin[index] }
                else { source = strings[names.count] }
                var units = Array(source.utf16)
                if substring.count >= 2, substring[0] <= substring[1], substring[1] <= units.count {
                    units = Array(units[substring[0]..<substring[1]])
                }
                if replacements.count >= 2, let old = UInt16(exactly: replacements[0]),
                   let new = UInt16(exactly: replacements[1]) {
                    units = units.map { $0 == old ? new : $0 }
                }
                let operation = record.integer(3) ?? 0
                if operation == 2, units.count >= 2 { units = Array(units.dropFirst().dropLast()) }
                var resolved = String(decoding: units, as: UTF16.self)
                if operation == 1 || operation == 2 { resolved = resolved.replacingOccurrences(of: "$", with: ".") }
                names.append(resolved)
            }
        }
        names.append(contentsOf: strings.dropFirst(names.count))
        return names
    }
}

private struct JVMKotlinMetadataTypes {
    let names: [String]
    let entries: [JVMMetadataMessage]
    let firstNullable: Int

    init(names: [String], table: JVMMetadataMessage?) throws {
        self.names = names
        entries = try table?.messages(1) ?? []
        firstNullable = table?.integer(2) ?? Int.max
    }

    func name(_ index: Int?) throws -> String {
        guard let index, names.indices.contains(index) else { throw JVMClassReader.Invalid() }
        return names[index]
    }

    func requiredType(_ node: JVMMetadataMessage, field: Int, indexField: Int) throws -> JVMKotlinType {
        guard let type = try type(node, field: field, indexField: indexField) else { throw JVMClassReader.Invalid() }
        return type
    }

    func types(_ node: JVMMetadataMessage, field: Int, indexField: Int) throws -> [JVMKotlinType] {
        try node.messages(field).map { try expand(.inline($0)) }
            + node.integers(indexField).map { try expand(.indexed($0)) }
    }

    func type(_ node: JVMMetadataMessage, field: Int, indexField: Int) throws -> JVMKotlinType? {
        try Self.reference(node, field: field, indexField: indexField).map(expand)
    }

    private enum Reference {
        case inline(JVMMetadataMessage)
        case indexed(Int)
    }

    private static func reference(_ node: JVMMetadataMessage, field: Int, indexField: Int) throws -> Reference? {
        if let message = try node.message(field) { return .inline(message) }
        return node.integer(indexField).map(Reference.indexed)
    }

    private func expand(_ reference: Reference) throws -> JVMKotlinType {
        let expansion = Expansion(decoder: self)
        let root = expansion.encode(reference)
        guard LeanParser.expandJVMMetadataType(
            root: root, tableSize: entries.count, firstNullable: firstNullable,
            load: expansion.load, finish: expansion.finish
        ), let result = expansion.result else {
            throw JVMClassReader.Invalid()
        }
        return result
    }

    private enum Classifier {
        case parameter(Int)
        case parameterName(String)
        case named(String)
    }

    private func classifier(_ message: JVMMetadataMessage) throws -> Classifier {
        if let index = message.integer(7) { return .parameter(index) }
        if let index = message.integer(9) { return .parameterName(try name(index)) }
        return .named(try name(message.integer(6) ?? message.integer(12)))
    }

    private final class Expansion {
        private struct Frame {
            let reference: UInt64
            let message: JVMMetadataMessage
            let classifier: Classifier
            let arguments: [(variance: Int, hasType: Bool)]
            let hasUpper: Bool
            let childCount: Int
        }

        private let decoder: JVMKotlinMetadataTypes
        // Inline handles set the high bit; table indices occupy the other half of the reference space.
        private var inlineMessages: [UInt64: JVMMetadataMessage] = [:]
        private var nextInlineReference = UInt64.max
        private var frames: [Frame] = []
        private var values: [JVMKotlinType] = []

        var result: JVMKotlinType? {
            guard frames.isEmpty, values.count == 1 else { return nil }
            return values.first
        }

        init(decoder: JVMKotlinMetadataTypes) { self.decoder = decoder }

        func encode(_ reference: Reference) -> UInt64 {
            switch reference {
            case let .indexed(index):
                return UInt64(index)
            case let .inline(message):
                let reference = nextInlineReference
                nextInlineReference -= 1
                inlineMessages[reference] = message
                return reference
            }
        }

        func load(_ reference: UInt64) -> (nullable: Bool, children: [UInt64])? {
            let message: JVMMetadataMessage
            if let index = Int(exactly: reference) {
                message = decoder.entries[index]
            } else if let inline = inlineMessages.removeValue(forKey: reference) {
                message = inline
            } else {
                return nil
            }
            do {
                let classifier = try decoder.classifier(message)
                let arguments: [JVMMetadataMessage]
                if case .named = classifier { arguments = try message.messages(2) }
                else { arguments = [] }
                var children: [UInt64] = []
                let slots = try arguments.map { argument in
                    let reference = try JVMKotlinMetadataTypes.reference(argument, field: 2, indexField: 3)
                    if let reference { children.append(encode(reference)) }
                    return (variance: argument.integer(1) ?? 2, hasType: reference != nil)
                }
                let upper = message.integer(4) == nil
                    ? nil : try JVMKotlinMetadataTypes.reference(message, field: 5, indexField: 8)
                if let upper { children.append(encode(upper)) }
                frames.append(Frame(
                    reference: reference, message: message, classifier: classifier, arguments: slots,
                    hasUpper: upper != nil, childCount: children.count
                ))
                return (nullable: message.integer(3) == 1, children: children)
            } catch {
                return nil
            }
        }

        func finish(_ reference: UInt64, _ nullable: Bool) -> Bool {
            guard let frame = frames.popLast(), frame.reference == reference, values.count >= frame.childCount else {
                return false
            }
            var childIndex = values.count - frame.childCount
            let arguments = frame.arguments.map { slot in
                let type = slot.hasType ? values[childIndex] : nil
                if slot.hasType { childIndex += 1 }
                return JVMKotlinTypeArgument(type: type, variance: slot.variance)
            }
            let upper = frame.hasUpper ? values[childIndex] : nil
            guard let type = try? decoder.materialize(
                frame.message, classifier: frame.classifier, nullable: nullable, args: arguments, upper: upper
            ) else {
                return false
            }
            values.removeLast(frame.childCount)
            values.append(type)
            return true
        }
    }

    private func materialize(
        _ message: JVMMetadataMessage, classifier: Classifier, nullable: Bool,
        args: [JVMKotlinTypeArgument], upper: JVMKotlinType?
    ) throws -> JVMKotlinType {
        let type: JVMKotlinType
        switch classifier {
        case let .parameter(index):
            type = .parameter(index, nullable: nullable, definitelyNotNull: false)
        case let .parameterName(name):
            type = .named(name, [], nullable: nullable)
        case let .named(qualified):
            let binary = qualified.replacingOccurrences(of: ".", with: "$")
            let functionPrefix = "kotlin/Function"
            if qualified.hasPrefix(functionPrefix), Int(qualified.dropFirst(functionPrefix.count)) != nil,
               args.allSatisfy({ $0.type != nil }), let result = args.last?.type {
                let extensionType = try message.messages(100).contains { try name($0.integer(1)) == "kotlin/ExtensionFunctionType" }
                let composable = try message.messages(100).contains { try name($0.integer(1)) == "androidx/compose/runtime/Composable" }
                var parameters = args.dropLast().compactMap(\.type)
                var contextCount = 0
                for annotation in try message.messages(100) where try name(annotation.integer(1)) == "kotlin/ContextFunctionTypeParams" {
                    guard let zigzag = try annotation.message(2)?.message(2)?.integer(2), zigzag % 2 == 0 else { throw JVMClassReader.Invalid() }
                    contextCount = zigzag >> 1
                }
                guard contextCount <= parameters.count else { throw JVMClassReader.Invalid() }
                let context = Array(parameters.prefix(contextCount))
                parameters.removeFirst(contextCount)
                let receiver = extensionType && !parameters.isEmpty ? parameters.removeFirst() : nil
                let isSuspend = (message.integer(1) ?? 0) & 1 != 0
                if isSuspend, case .named("kotlin/coroutines/Continuation", let arguments, _) = parameters.last,
                   let suspendResult = arguments.first?.type {
                    parameters.removeLast()
                    type = .function(parameters, suspendResult, receiver: receiver, nullable: nullable, isSuspend: true, context: context, isComposable: composable)
                } else {
                    type = .function(parameters, result, receiver: receiver, nullable: nullable, context: context, isComposable: composable)
                }
            } else {
                type = .named(binary, args, nullable: nullable)
            }
        }
        if let upper {
            return .flexible(type, upper)
        }
        return type
    }

    func typeParameter(_ node: JVMMetadataMessage) throws -> JVMTypeParameter {
        guard let id = node.integer(1) else { throw JVMClassReader.Invalid() }
        let name = try name(node.integer(2))
        return JVMTypeParameter(id: id, name: name, variance: node.integer(4) ?? 2,
                                bounds: try types(node, field: 5, indexField: 6), signature: "", isReified: node.integer(3) == 1)
    }

    func parameter(_ node: JVMMetadataMessage) throws -> JVMKotlinParameterInfo {
        JVMKotlinParameterInfo(name: try name(node.integer(2)),
            type: try requiredType(node, field: 3, indexField: 5),
            varargType: try type(node, field: 4, indexField: 6),
            hasDefault: (node.integer(1) ?? 0) & 2 != 0)
    }
}

private struct JVMMetadataWire {
    var bytes: ArraySlice<UInt8>

    var remaining: ArraySlice<UInt8> { bytes }

    mutating func varint() throws -> UInt64 {
        var result: UInt64 = 0
        for shift in stride(from: 0, through: 63, by: 7) {
            guard let byte = bytes.popFirst(), shift != 63 || byte <= 1 else { throw JVMClassReader.Invalid() }
            result |= UInt64(byte & 0x7F) << shift
            if byte & 0x80 == 0 { return result }
        }
        throw JVMClassReader.Invalid()
    }

    mutating func take(_ count: Int) throws -> ArraySlice<UInt8> {
        guard count <= bytes.count else { throw JVMClassReader.Invalid() }
        let result = bytes.prefix(count)
        bytes = bytes.dropFirst(count)
        return result
    }

    mutating func lengthDelimited() throws -> ArraySlice<UInt8> {
        guard let length = Int(exactly: try varint()) else { throw JVMClassReader.Invalid() }
        return try take(length)
    }
}

private struct JVMMetadataMessage {
    enum Field {
        case integer(UInt64)
        case bytes(ArraySlice<UInt8>)
    }

    let fields: [Int: [Field]]

    init(_ bytes: ArraySlice<UInt8>) throws {
        var stream = JVMMetadataWire(bytes: bytes)
        var fields: [Int: [Field]] = [:]
        while !stream.remaining.isEmpty {
            let key = try stream.varint()
            guard let number = Int(exactly: key >> 3), number > 0 else { throw JVMClassReader.Invalid() }
            switch key & 7 {
            case 0: fields[number, default: []].append(.integer(try stream.varint()))
            case 2: fields[number, default: []].append(.bytes(try stream.lengthDelimited()))
            case 1: _ = try stream.take(8)
            case 5: _ = try stream.take(4)
            default: throw JVMClassReader.Invalid()
            }
        }
        self.fields = fields
    }

    func integer(_ field: Int) -> Int? {
        guard case let .integer(value) = fields[field]?.last else { return nil }
        return Int(exactly: value)
    }

    func integers(_ field: Int) throws -> [Int] {
        var result: [Int] = []
        for item in fields[field] ?? [] {
            switch item {
            case .integer(let value):
                if let value = Int(exactly: value) { result.append(value) }
            case .bytes(let bytes):
                var stream = JVMMetadataWire(bytes: bytes)
                while !stream.remaining.isEmpty {
                    if let value = Int(exactly: try stream.varint()) { result.append(value) }
                }
            }
        }
        return result
    }

    func bytes(_ field: Int) -> ArraySlice<UInt8>? {
        guard case let .bytes(bytes) = fields[field]?.last else { return nil }
        return bytes
    }

    func message(_ field: Int) throws -> Self? { try bytes(field).map(Self.init) }

    func messages(_ field: Int) throws -> [Self] {
        try (fields[field] ?? []).compactMap { if case let .bytes(bytes) = $0 { try Self(bytes) } else { nil } }
    }
}
