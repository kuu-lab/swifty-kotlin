import Foundation
import CompilerCore

enum JVMMetadata {
    struct Proto {
        var bytes = Data()
        mutating func varint(_ raw: Int) { unsignedVarint(UInt64(raw)) }
        mutating func unsignedVarint(_ raw: UInt64) {
            var value = raw
            while value >= 128 { bytes.append(UInt8(value & 127) | 128); value >>= 7 }
            bytes.append(UInt8(value))
        }
        mutating func int(_ field: Int, _ value: Int) { varint(field << 3); varint(value) }
        mutating func sint(_ field: Int, _ value: Int64) {
            varint((field << 3) | 0)
            let encoded = (UInt64(bitPattern: value) << 1) ^ UInt64(bitPattern: value >> 63)
            unsignedVarint(encoded)
        }
        mutating func fixed32(_ field: Int, _ value: UInt32) {
            varint((field << 3) | 5)
            for shift in stride(from: 0, through: 24, by: 8) { bytes.append(UInt8(truncatingIfNeeded: value >> shift)) }
        }
        mutating func fixed64(_ field: Int, _ value: UInt64) {
            varint((field << 3) | 1)
            for shift in stride(from: 0, through: 56, by: 8) { bytes.append(UInt8(truncatingIfNeeded: value >> shift)) }
        }
        mutating func data(_ field: Int, _ value: Data) {
            varint(field << 3 | 2); varint(value.count); bytes.append(value)
        }
        mutating func string(_ field: Int, _ value: String) { data(field, Data(value.utf8)) }
    }
    static func annotationClassID(
        _ descriptor: String, use: JVMMetadataAnnotationClassIDUse
    ) throws -> (name: String, dimensions: Int) {
        switch LeanJVMMetadataAnnotationClassID.resolve(descriptor, use: use) {
        case let .resolved(name, dimensions):
            return (name, dimensions)
        case .unsupportedDescriptor:
            throw JVMEmissionError.limit("Unsupported JVM metadata class literal descriptor: " + descriptor)
        case .invalidAnnotationDescriptor:
            throw JVMEmissionError.limit("Invalid JVM annotation class descriptor.")
        case .invalidEnumDescriptor:
            throw JVMEmissionError.limit("Invalid JVM metadata enum descriptor.")
        }
    }

    static let filePackageAnnotation = "Lkotlin/jvm/JvmPackageName;"

    private static func physicalPackage(_ name: String) -> String {
        name.split(separator: "/").dropLast().joined(separator: ".")
    }

    private static func sourcePackage(_ name: String, annotations: [JVMAnnotation]) -> String {
        if let annotation = annotations.first(where: { $0.descriptor == filePackageAnnotation }),
           let (_, value) = annotation.values.first(where: { $0.0 == "kotlinSourcePackage" }),
           case let .constant(.string(package)) = value {
            return package
        }
        return physicalPackage(name)
    }

    static func annotation(_ program: JVMProgram, type declaration: JVMClass? = nil, pool: JVMConstantPool) throws -> Data {
        func metadataName(_ name: String) -> String { name.replacingOccurrences(of: "$", with: ".") }
        var strings: [String] = []
        // Swift String equality merges canonically equivalent spellings. Metadata
        // indices must retain the exact UTF-16 units and first insertion order.
        var stringIndices: [[UInt16]: Int] = [:]
        func index(_ string: String) -> Int {
            let units = Array(string.utf16)
            if let i = stringIndices[units] { return i }
            let i = strings.count
            strings.append(string)
            stringIndices[units] = i
            return i
        }
        func type(_ type: JVMValueType) -> Data {
            let name: String
            switch type {
            case .byte: name = "kotlin/Byte"
            case .short: name = "kotlin/Short"
            case .char: name = "kotlin/Char"
            case .uint, .ulong, .ubyte, .ushort, .unsignedArray: name = type.unsignedName!
            case .int: name = "kotlin/Int"
            case .long: name = "kotlin/Long"
            case .float: name = "kotlin/Float"
            case .double: name = "kotlin/Double"
            case .boolean: name = "kotlin/Boolean"
            case .string: name = "kotlin/String"
            case .unit: name = "kotlin/Unit"
            case let .reference(ref, _, _):
                name = ref == "java/lang/String" ? "kotlin/String" : (ref == "java/lang/Object" ? "kotlin/Any" : ref)
            }
            var proto = Proto(); proto.int(6, index(name))
            if type.isPlatform {
                proto.int(4, index("kotlin.jvm.PlatformType"))
                var upper = Proto(); upper.int(6, index(name)); upper.int(3, 1)
                proto.data(5, upper.bytes)
            } else if type.isNullable { proto.int(3, 1) }
            return proto.bytes
        }
        func sourceType(_ t: JVMKotlinType) -> Data {
            var p = Proto()
            switch t {
            case let .function(parameters, result, receiver, nullable, suspend, context, composable):
                let layout = JVMMetadataFunctionLayout.plan(
                    contextCount: context.count, valueCount: parameters.count,
                    hasReceiver: receiver != nil, isSuspend: suspend
                )
                let arguments: [JVMKotlinType] = layout.argumentGroups.flatMap { group in
                    switch group {
                    case .context: return context
                    case .receiver:
                        guard let receiver else { preconditionFailure("Missing JVM metadata extension receiver") }
                        return [receiver]
                    case .values: return parameters
                    case .result: return [result]
                    case .continuation:
                        return [.named("kotlin/coroutines/Continuation", [
                            JVMKotlinTypeArgument(type: result, variance: 2)
                        ], nullable: false)]
                    case .nullableAny: return [.named("kotlin/Any", [], nullable: true)]
                    }
                }
                p.bytes = sourceType(.named(
                    "kotlin/Function" + String(layout.arity),
                    arguments.map { JVMKotlinTypeArgument(type: $0, variance: 2) },
                    nullable: nullable
                ))
                if layout.flags != 0 { p.int(1, layout.flags) }
                if layout.extensionAnnotation {
                    var annotation = Proto(); annotation.int(1, index("kotlin/ExtensionFunctionType"))
                    p.data(100, annotation.bytes)
                }
                if layout.contextAnnotation {
                    var value = Proto(); value.int(1, 3); value.int(2, context.count << 1)
                    var argument = Proto(); argument.int(1, index("count")); argument.data(2, value.bytes)
                    var annotation = Proto(); annotation.int(1, index("kotlin/ContextFunctionTypeParams")); annotation.data(2, argument.bytes)
                    p.data(100, annotation.bytes)
                }
                if composable {
                    var annotation = Proto()
                    annotation.int(1, index(JVMKotlinType.composableMetadataAnnotationName))
                    p.data(100, annotation.bytes)
                }
            case let .flexible(lower, upper):
                p.bytes = sourceType(lower); p.int(4, index("kotlin.jvm.PlatformType")); p.data(5, sourceType(upper))
            case let .parameter(id, nullable, definitelyNotNull):
                if definitelyNotNull { p.int(1, 2) }
                p.int(7, id)
                if nullable { p.int(3, 1) }
            case let .named(name, arguments, nullable):
                p.int(6, index(metadataName(name)))
                if nullable { p.int(3, 1) }
                for argument in arguments {
                    var a = Proto(); a.int(1, argument.variance)
                    if let type = argument.type { a.data(2, sourceType(type)) }
                    p.data(2, a.bytes)
                }
            }
            return p.bytes
        }
        func typeParameter(_ parameter: JVMTypeParameter) -> Data {
            var p = Proto(); p.int(1, parameter.id); p.int(2, index(parameter.name)); if parameter.isReified { p.int(3, 1) }; p.int(4, parameter.variance)
            for bound in parameter.bounds { p.data(5, sourceType(bound)) }
            return p.bytes
        }
        func requireFlags<Flags>(_ flags: Flags?) throws -> Flags {
            guard let flags else { throw JVMEmissionError.metadataFlagsUnavailable }
            return flags
        }
        func methodFlags(
            _ method: JVMFunction,
            constructor: Bool = false,
            customAccessor: Bool = false,
            inlineAccessor: Bool = false
        ) -> Int? {
            LeanJVMMetadataFlags.method(
                access: method.access,
                isPrivate: method.isPrivate,
                isInternal: method.isInternal,
                isAbstract: method.isAbstract,
                hasAnnotations: !method.annotations.isEmpty,
                isOperator: method.isOperator,
                isInfix: method.isInfix,
                isInline: method.isInline,
                isSuspend: method.isSuspend,
                isConstructor: constructor,
                isSecondary: method.isSecondaryConstructor,
                isCustomAccessor: customAccessor,
                isInlineAccessor: inlineAccessor
            )
        }
        func parameterFlags(
            _ function: JVMFunction, index: Int, annotationOffset: Int, requiresNoinline: Bool = false
        ) throws -> Int {
            let annotationIndex = index + annotationOffset
            return try requireFlags(LeanJVMMetadataFlags.parameter(
                requiresNoinline: requiresNoinline,
                hasDefaultValue: function.parameterDefaultFlags.indices.contains(index) && function.parameterDefaultFlags[index],
                hasAnnotations: function.parameterAnnotations.indices.contains(annotationIndex) && !function.parameterAnnotations[annotationIndex].isEmpty
            ))
        }
        func signature(_ name: String, _ descriptor: String) -> Data {
            var proto = Proto(); proto.int(1, index(name)); proto.int(2, index(descriptor)); return proto.bytes
        }
        func parameter(_ name: String, _ parameterType: JVMValueType, _ source: JVMKotlinType? = nil, flags: Int = 0, vararg: JVMKotlinType? = nil) -> Data {
            var proto = Proto(); if flags != 0 { proto.int(1, flags) }; proto.int(2, index(name)); proto.data(3, source.map(sourceType) ?? type(parameterType)); if let vararg { proto.data(4, sourceType(vararg)) }; return proto.bytes
        }
        func contract(_ function: JVMFunction) -> Data? {
            var result = Proto()
            for planned in jvmMetadataContractEffects(
                callsInPlaceEffects: function.callsInPlaceEffects,
                parameterCount: function.parameterNames.count,
                normalReturnConditionParameter: function.normalReturnConditionParameter,
                invocation: { kind in
                    switch kind {
                    case .unknown: .unknown
                    case .atMostOnce: .atMostOnce
                    case .exactlyOnce: .exactlyOnce
                    case .atLeastOnce: .atLeastOnce
                    }
                }
            ) {
                var effect = Proto()
                switch planned {
                case let .normalReturn(parameter):
                    var expression = Proto()
                    expression.int(2, parameter)
                    effect.int(1, 0)
                    effect.data(3, expression.bytes)
                case let .callsInPlace(parameter, invocation):
                    var argument = Proto()
                    argument.int(2, parameter)
                    effect.int(1, 1)
                    effect.data(2, argument.bytes)
                    effect.int(4, invocation)
                }
                result.data(1, effect.bytes)
            }
            return result.bytes.isEmpty ? nil : result.bytes
        }
        func function(_ function: JVMFunction) throws -> Data {
            let ref = function.reference
            var proto = Proto(); proto.int(9, try requireFlags(methodFlags(function)))
            if let receiver = function.kotlinReceiver { proto.data(5, sourceType(receiver)) }
            proto.int(2, index(function.sourceName ?? ref.name)); proto.data(3, function.kotlinResult.map(sourceType) ?? type(ref.result))
            for t in function.typeParameters { proto.data(4, typeParameter(t)) }
            let parameterOffset = function.metadataParameterOffset + (function.kotlinReceiver == nil ? 0 : 1)
            for (i, pair) in zip(function.parameterNames, ref.parameters.dropFirst(parameterOffset)).enumerated() {
                let flags = try parameterFlags(function, index: i, annotationOffset: parameterOffset,
                    requiresNoinline: function.parameterRequiresNoinline.indices.contains(i) && function.parameterRequiresNoinline[i])
                proto.data(6, parameter(pair.0, pair.1,
                    function.kotlinParameters.indices.contains(i) ? function.kotlinParameters[i] : nil,
                    flags: flags, vararg: function.parameterVarargTypes.indices.contains(i) ? function.parameterVarargTypes[i] : nil))
            }
            if let effects = contract(function) { proto.data(32, effects) }
            proto.data(100, signature(ref.name, ref.descriptor)); return proto.bytes
        }
        func propertyMetadata(_ property: JVMProperty, findAccessor: (JVMForeignMethod) -> JVMFunction?) throws -> Data {
            let fieldOnly = property.isAccessorlessMemberField
            let getter = fieldOnly ? nil : findAccessor(property.getter)
            let setterReference = fieldOnly ? nil : property.setter
            let setter = setterReference.flatMap(findAccessor)
            var proto = Proto()
            let hasSetter = fieldOnly ? property.setter != nil : setter != nil
            let flags = try requireFlags(LeanJVMMetadataFlags.property(
                getterAccess: getter?.access ?? (fieldOnly ? 0x0010 : 0),
                isPrivate: property.modifiers.contains(.private),
                isProtected: property.modifiers.contains(.protected),
                isInternal: property.modifiers.contains(.internal),
                isGetterAbstract: getter?.isAbstract == true,
                isConst: property.modifiers.contains(.const),
                hasAnnotationsMethod: property.annotationsMethod != nil || property.usesAuthoredFieldAccess,
                hasSetter: hasSetter,
                isLateinit: property.modifiers.contains(.lateinit),
                hasDelegate: property.delegateSymbol != nil,
                isMovedFromInterfaceCompanion: property.isMovedFromInterfaceCompanion
            ))
            proto.int(11, flags.flags)
            proto.int(2, index(property.name)); proto.data(3, property.kotlinType.map(sourceType) ?? type(property.type))
            // Accessors carry the property's own type parameters, excluding owner parameters.
            for parameter in (getter ?? setter)?.typeParameters ?? [] {
                proto.data(4, typeParameter(parameter))
            }
            if let receiver = property.kotlinReceiver { proto.data(5, sourceType(receiver)) }
            if !property.modifiers.contains(.const), let getter {
                proto.int(7, try requireFlags(methodFlags(getter,
                    customAccessor: property.customGetter, inlineAccessor: property.isGetterInline)))
            }
            if let setter {
                proto.int(8, try requireFlags(methodFlags(setter,
                    customAccessor: property.customSetter, inlineAccessor: property.isSetterInline)))
                proto.data(6, parameter(setter.parameterNames.first ?? "value", property.type, property.kotlinType))
            }
            guard let plan = LeanJVMPropertySignature.plan(
                hasDelegateField: property.delegateField != nil,
                hasBackingField: property.field != nil,
                hasRelocatedField: property.relocatedField != nil,
                isConst: property.modifiers.contains(.const),
                hasAnnotationsMethod: property.annotationsMethod != nil,
                hasGetter: getter != nil,
                hasSetterReference: setterReference != nil
            ) else {
                throw JVMEmissionError.limit("Lean JVM property signature planner is unavailable.")
            }
            var jvm = Proto()
            let field: JVMField? = switch plan.fieldSource {
            case .none, .constant: nil
            case .delegateField: property.delegateField
            case .backingField: property.field
            case .relocatedField: property.relocatedField
            }
            if let field { jvm.data(1, signature(field.name, field.type.descriptor)) }
            if plan.fieldSource == .constant { jvm.data(1, signature(property.name, property.type.descriptor)) }
            if plan.emitAnnotationsMethod, let carrier = property.annotationsMethod {
                jvm.data(2, signature(carrier.name, carrier.descriptor))
            }
            if plan.emitGetter { jvm.data(3, signature(property.getter.name, property.getter.descriptor)) }
            if plan.emitSetter, let method = setterReference {
                jvm.data(4, signature(method.name, method.descriptor))
            }
            if flags.jvmFlags != 0 { proto.int(101, flags.jvmFlags) }
            proto.data(100, jvm.bytes); return proto.bytes
        }
        func metadataAnnotation(_ annotation: JVMAnnotation) throws -> Data {
            let (name, _) = try annotationClassID(annotation.descriptor, use: .annotation)
            var proto = Proto(); proto.int(1, index(name))
            for (argumentName, value) in annotation.values {
                var argument = Proto()
                argument.int(1, index(argumentName))
                argument.data(2, try metadataAnnotationArgument(value))
                proto.data(2, argument.bytes)
            }
            return proto.bytes
        }
        func metadataAnnotationArgument(_ value: JVMAnnotationValue) throws -> Data {
            var proto = Proto()
            switch value {
            case let .constant(constant):
                switch constant {
                case let .int(number): proto.int(1, 3); proto.sint(2, Int64(number))
                case let .long(number): proto.int(1, 4); proto.sint(2, number)
                case let .float(number): proto.int(1, 5); proto.fixed32(3, number.bitPattern)
                case let .double(number): proto.int(1, 6); proto.fixed64(4, number.bitPattern)
                case let .boolean(value): proto.int(1, 7); proto.sint(2, value ? 1 : 0)
                case let .string(value): proto.int(1, 8); proto.int(5, index(value))
                case .null: throw JVMEmissionError.limit("Null is not a JVM metadata annotation value.")
                }
            case let .integral(number, tag):
                let type: Int
                switch tag {
                case 66: type = 0 // BYTE
                case 67: type = 1 // CHAR
                case 83: type = 2 // SHORT
                default: throw JVMEmissionError.limit("Unsupported JVM metadata integral annotation tag.")
                }
                proto.int(1, type); proto.sint(2, Int64(number))
            case let .enumEntry(descriptor, entryName):
                let (name, _) = try annotationClassID(descriptor, use: .enumEntry)
                proto.int(1, 10); proto.int(6, index(name)); proto.int(7, index(entryName))
            case let .classType(descriptor):
                let (name, dimensions) = try annotationClassID(descriptor, use: .classLiteral)
                proto.int(1, 9); proto.int(6, index(name))
                if dimensions > 0 { proto.int(11, dimensions) }
            case let .annotation(annotation):
                proto.int(1, 11); proto.data(8, try metadataAnnotation(annotation))
            case let .array(values):
                proto.int(1, 12)
                for element in values { proto.data(9, try metadataAnnotationArgument(element)) }
            }
            return proto.bytes
        }
        func typeAlias(_ alias: JVMTypeAlias) throws -> Data {
            var p = Proto(); p.int(1, try requireFlags(LeanJVMMetadataFlags.typeAlias(
                isPrivate: alias.modifiers.contains(.private),
                isProtected: alias.modifiers.contains(.protected),
                isInternal: alias.modifiers.contains(.internal),
                hasAnnotations: !alias.annotations.isEmpty
            ))); p.int(2, index(alias.name))
            for t in alias.typeParameters { p.data(3, typeParameter(t)) }
            p.data(4, sourceType(alias.underlyingType)); p.data(6, sourceType(alias.underlyingType))
            for annotation in alias.annotations { p.data(8, try metadataAnnotation(annotation)) }
            return p.bytes
        }
        let properties = declaration?.properties ?? program.properties
        let accessorProperties = properties.lazy.filter { !$0.isAccessorlessMemberField }
        let accessorNames = Set(accessorProperties.flatMap { [$0.getter.name + $0.getter.descriptor] + ($0.setter.map { [$0.name + $0.descriptor] } ?? []) })
        let functions = declaration?.functions ?? program.functions
        // Keep small owners on the direct lookup path: indexing a handful
        // of physical methods costs more than scanning them. For larger
        // owners with multiple properties, index only demanded names.
        let accessorFunctions: [String: [JVMFunction]]?
        if properties.count > 1 && functions.count >= 10 {
            let names = Set(accessorProperties.flatMap { [$0.getter.name] + ($0.setter.map { [$0.name] } ?? []) })
            var byName: [String: [JVMFunction]] = [:]
            for function in functions where names.contains(function.reference.name) {
                byName[function.reference.name, default: []].append(function)
            }
            accessorFunctions = byName
        } else {
            accessorFunctions = nil
        }
        func findAccessor(_ method: JVMForeignMethod) -> JVMFunction? {
            let candidates = accessorFunctions.map { $0[method.name] ?? [] } ?? functions
            return candidates.first { $0.reference.name == method.name && $0.reference.descriptor == method.descriptor }
        }
        var package = Proto()
        if let declaration {
            let flags = try requireFlags(LeanJVMMetadataFlags.classDeclaration(
                access: declaration.access,
                isPrivate: declaration.modifiers.contains(.private),
                isProtected: declaration.modifiers.contains(.protected),
                isInternal: declaration.modifiers.contains(.internal),
                isSealed: declaration.isSealed,
                isInterface: declaration.isInterface,
                hasAnnotations: !declaration.annotations.isEmpty,
                isValue: declaration.isValue,
                isFunInterface: declaration.isFunInterface,
                isData: declaration.isData,
                isInner: declaration.isInner,
                isCompanion: declaration.isCompanion,
                isObject: declaration.isObject,
                isEnum: declaration.isEnum,
                isAnnotation: declaration.isAnnotation
            ))
            package.int(1, flags.flags)
            package.int(3, index(metadataName(declaration.name)))
            if let underlying = declaration.underlyingProperty { package.int(17, index(underlying)) }
            for alias in declaration.typeAliases { package.data(11, try typeAlias(alias)) }
            if let companion = declaration.companionName { package.int(4, index(companion)) }
            for nested in declaration.nestedNames { package.int(7, index(nested)) }
            for subclass in declaration.sealedSubclasses { package.int(16, index(metadataName(subclass))) }
            for entry in declaration.enumEntries { var value = Proto(); value.int(1, index(entry)); package.data(13, value.bytes) }
            for t in declaration.typeParameters { package.data(5, typeParameter(t)) }
            if !declaration.kotlinSupertypes.isEmpty { for t in declaration.kotlinSupertypes { package.data(6, sourceType(t)) } }
            else { for parent in [declaration.superclass] + declaration.interfaces { package.data(6, type(.reference(parent, nullable: false))) } }
            // isJvmSynthetic keeps user @JvmSynthetic functions in metadata despite ACC_SYNTHETIC,
            // but compiler-generated impl bridges (hidden originals) stay excluded via isSynthetic.
            for member in declaration.functions + [declaration.annotationConstructor].compactMap({ $0 }) where !member.isMetadataHidden && ((member.access ?? 0) & 0x1000 == 0 || (member.isJvmSynthetic && !member.isSynthetic)) && member.reference.name != "<clinit>" {
                if member.isConstructor || member.isValueConstructor {
                    if member.isSynthetic { continue }
                    var proto = Proto()
                    proto.int(1, try requireFlags(methodFlags(member, constructor: true)))
                    for (i, pair) in zip(member.parameterNames, member.reference.parameters.dropFirst(member.kotlinParameterOffset)).enumerated() {
                        let flags = try parameterFlags(member, index: i, annotationOffset: member.kotlinParameterOffset)
                        proto.data(2, parameter(pair.0, pair.1,
                            member.kotlinParameters.indices.contains(i) ? member.kotlinParameters[i] : nil,
                            flags: flags, vararg: member.parameterVarargTypes.indices.contains(i) ? member.parameterVarargTypes[i] : nil))
                    }
                    proto.data(100, signature(member.isValueConstructor ? "constructor-impl" : "<init>", member.metadataDescriptor ?? member.reference.descriptor)); package.data(8, proto.bytes)
                } else if !accessorNames.contains(member.reference.name + member.reference.descriptor) { package.data(9, try function(member)) }
            }
            for property in declaration.properties { package.data(10, try propertyMetadata(property, findAccessor: findAccessor)) }
            package.int(101, index(program.moduleName))
            if flags.jvmFlags != 0 { package.int(104, flags.jvmFlags) }
        } else {
            for alias in program.typeAliases { package.data(5, try typeAlias(alias)) }
            for member in program.functions where !member.isMetadataHidden && !member.isSynthetic && member.reference.name != "<clinit>" && !accessorNames.contains(member.reference.name + member.reference.descriptor) { package.data(3, try function(member)) }
            for property in program.properties { package.data(4, try propertyMetadata(property, findAccessor: findAccessor)) }
            package.int(101, index(program.moduleName))
        }
        var record = Proto(); record.int(1, strings.count)
        var table = Proto(); table.data(1, record.bytes)
        var wire = Proto(); wire.varint(table.bytes.count); wire.bytes.append(table.bytes); wire.bytes.append(package.bytes)
        // BitEncoding's UTF8 mode: the NUL marker is followed by one UTF-16
        // code unit per raw byte, then encoded as classfile modified UTF-8.
        let units = [UInt16(0)] + wire.bytes.map(UInt16.init)
        let chunks = stride(from: 0, to: units.count, by: 30_000).map {
            String(decoding: units[$0..<min($0 + 30_000, units.count)], as: UTF16.self)
        }
        guard strings.count <= 65_535, chunks.count <= 65_535 else { throw JVMEmissionError.limit("Kotlin metadata exceeds annotation array limits.") }
        var bytes = JVMBytes(); bytes.u2(1); bytes.u2(try pool.utf8("Lkotlin/Metadata;")); bytes.u2(6)
        func int(_ value: Int) throws {
            bytes.u1(73); bytes.u2(try pool.constant(.int(Int32(value))))
        }
        func namedInt(_ name: String, _ value: Int) throws {
            bytes.u2(try pool.utf8(name)); try int(value)
        }
        func array(_ name: String, _ values: [String]) throws {
            bytes.u2(try pool.utf8(name)); bytes.u1(91); bytes.u2(UInt16(values.count))
            for value in values { bytes.u1(115); bytes.u2(try pool.utf8(value)) }
        }
        try namedInt("k", declaration == nil ? 2 : 1)
        bytes.u2(try pool.utf8("mv")); bytes.u1(91); bytes.u2(3)
        for number in [2, 0, 0] { try int(number) }
        try namedInt("xi", 48)
        try array("d1", chunks); try array("d2", strings)
        // pn is optional, but explicit package names also describe root facades.
        bytes.u2(try pool.utf8("pn")); bytes.u1(115)
        let name = declaration?.name ?? program.internalClassName
        let source = declaration == nil ? sourcePackage(name, annotations: program.annotations) : physicalPackage(name)
        bytes.u2(try pool.utf8(source))
        return bytes.data
    }
    static func module(_ program: JVMProgram) -> Data {
        let facades = [(program.internalClassName, program.annotations)]
            + program.classes.filter(\.isFileFacade).map { ($0.name, $0.annotations) }
        let parts = facades.map { name, annotations in
            (name: name, source: sourcePackage(name, annotations: annotations), physical: physicalPackage(name))
        }
        let packages = Dictionary(grouping: parts, by: \.source)
        let physicalPackages = Set(parts.filter { $0.source != $0.physical }.map(\.physical)).sorted()
        let physicalIDs = Dictionary(uniqueKeysWithValues: physicalPackages.enumerated().map { ($0.element, $0.offset) })
        var module = Proto()
        for name in packages.keys.sorted() {
            var package = Proto(); package.string(1, name)
            for part in packages[name]!.sorted(by: { $0.name < $1.name }) {
                let shortName = String(part.name.split(separator: "/").last!)
                if part.source == part.physical {
                    package.string(2, shortName)
                } else {
                    package.string(5, shortName)
                    package.int(6, physicalIDs[part.physical]!)
                }
            }
            module.data(1, package.bytes)
        }
        for name in physicalPackages { module.string(3, name) }
        var bytes = JVMBytes()
        for value: UInt32 in [3, 2, 0, 0, 0] { bytes.u4(value) }
        bytes.data.append(module.bytes); return bytes.data
    }
}
