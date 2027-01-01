import Foundation
import CompilerCore

enum JVMClassFile {
    static func emit(_ program: JVMProgram, target: JVMTarget = .java8, javaParameters: Bool = false, classIndex: ClassIndex, optimization: OptimizationLevel = .O0) throws -> Data {
        let pool = JVMConstantPool()
        guard program.functions.count < 65_535 else { throw JVMEmissionError.limit("JVM class exceeds the method-count limit.") }
        var methods = try program.functions.map { try emitMethod($0, owner: program.internalClassName, javaParameters: javaParameters, pool: pool, optimization: optimization) }
        let launcherDescriptor = JVMProgram.launcherDescriptor
        let hasArrayMain = program.functions.contains {
            $0.reference.name == "main" && $0.reference.descriptor == launcherDescriptor
        }
        if program.hasMain && !hasArrayMain {
            var launcher = JVMBytes()
            launcher.u1(0xB8)
            launcher.u2(try pool.member(10, owner: program.internalClassName, name: "main", descriptor: "()V"))
            launcher.u1(0xB1)
            methods.append(JVMMethodCode(name: try pool.utf8("main"), descriptor: try pool.utf8(launcherDescriptor), access: 0x0009, code: launcher.data, stack: 0, locals: 1, frames: nil))
        }
        let metadata = try JVMMetadata.annotation(program, pool: pool)
        return try write(name: program.internalClassName, superclass: "java/lang/Object", interfaces: [], access: 0x0031, fields: program.properties.compactMap(\.field) + program.extraFields, fieldSignatures: fieldSignatures(program.properties), methods: methods, sourceFile: program.sourceFileName, metadata: metadata, annotations: program.annotations.filter { $0.descriptor != JVMMetadata.filePackageAnnotation }, signature: nil, classIndex: classIndex, rootClassName: program.internalClassName, majorVersion: target.classFileMajorVersion, pool: pool)
    }
    static func emit(_ type: JVMClass, program: JVMProgram, target: JVMTarget = .java8, javaParameters: Bool = false, classIndex: ClassIndex, optimization: OptimizationLevel = .O0) throws -> Data {
        if type.isFileFacade {
            var facade = JVMProgram(internalClassName: type.name, sourceFileName: type.sourceFileName ?? program.sourceFileName, functions: type.functions, hasMain: false, moduleName: program.moduleName)
            facade.properties = type.properties; facade.extraFields = type.extraFields; facade.typeAliases = type.typeAliases
            facade.annotations = type.annotations.filter { $0.descriptor == JVMMetadata.filePackageAnnotation }
            facade.classes = program.classes
            return try emit(facade, target: target, javaParameters: javaParameters, classIndex: classIndex, optimization: optimization)
        }
        let pool = JVMConstantPool()
        if let source = type.reifiedClones.first { try pool.seed(try source.body.analyze().pool) }
        var methods = try type.functions.map { try emitMethod($0, owner: type.name, javaParameters: javaParameters, pool: pool, optimization: optimization, escapesInline: type.escapesInline) }
        methods += try type.reifiedClones.map { try JVMReifiedCloneEmitter.emit($0, owner: type.name, pool: pool) }
        return try write(name: type.name, superclass: type.superclass, interfaces: type.interfaces, access: type.access, fields: type.properties.compactMap(\.field) + type.extraFields, fieldSignatures: fieldSignatures(type.properties).merging(type.extraFieldSignatures, uniquingKeysWith: { _, moved in moved }), methods: methods, sourceFile: type.sourceFileName ?? program.sourceFileName, metadata: type.emitMetadata ? try JVMMetadata.annotation(program, type: type, pool: pool) : nil, annotations: type.annotations, signature: type.genericSignature, typeParameters: type.typeParameters, recordComponents: type.recordComponents, classIndex: classIndex, rootClassName: program.internalClassName, enclosingMethod: type.enclosingMethod, majorVersion: target.classFileMajorVersion, pool: pool)
    }
    private static func fieldSignatures(_ properties: [JVMProperty]) -> [JVMFieldKey: String] {
        Dictionary(uniqueKeysWithValues: properties.compactMap { property in
            guard let field = property.field, let signature = property.fieldGenericSignature ?? property.genericSignature,
                  signature != field.type.descriptor else { return nil }
            return (field.key, signature)
        })
    }
    private static func emitMethod(_ function: JVMFunction, owner: String, javaParameters: Bool, pool: JVMConstantPool, optimization: OptimizationLevel, escapesInline: Bool = false) throws -> JVMMethodCode {
        var method = try JVMMethodEmitter(function: function, owner: owner, pool: pool, escapesInline: escapesInline, optimization: optimization).emit()
        method.annotations = function.annotations; method.parameterAnnotations = function.parameterAnnotations
        method.typeParameters = function.typeParameters
        method.declaredExceptions = function.declaredExceptions
        method.isDeprecated = function.isDeprecated
        method.annotationDefault = function.annotationDefault
        // Each descriptor parameter gets one entry, regardless of its local slot width.
        if javaParameters, method.access & 0x1000 == 0,
           function.javaParameters.count == function.reference.parameters.count {
            method.javaParameters = function.javaParameters
        }
        return method
    }
    private static func methodAttributes(_ method: JVMMethodCode, pool: JVMConstantPool) throws -> [(UInt16, Data)] {
        var attributes = try JVMAnnotations.methodAttributes(method, pool: pool)
        if !method.declaredExceptions.isEmpty {
            guard let count = UInt16(exactly: method.declaredExceptions.count) else {
                throw JVMEmissionError.limit("JVM Exceptions count exceeds the classfile limit.")
            }
            var data = JVMBytes()
            data.u2(count)
            for exception in method.declaredExceptions { data.u2(try pool.classInfo(exception)) }
            attributes.append((try pool.utf8("Exceptions"), data.data))
        }
        if let parameters = try methodParameters(method.javaParameters, pool: pool) {
            attributes.append((try pool.utf8("MethodParameters"), parameters))
        }
        return attributes
    }

    static func methodParameters(_ parameters: [JVMMethodParameter], pool: JVMConstantPool) throws -> Data? {
        guard !parameters.isEmpty else { return nil }
        do {
            return Data(try LeanJVMMethodParameters.encode(
                parameters, name: \.name, access: \.access
            ) { try pool.utf8($0) })
        } catch LeanJVMMethodParameters.Failure.countOverflow {
            throw JVMEmissionError.limit("JVM MethodParameters count exceeds the classfile limit.")
        } catch LeanJVMMethodParameters.Failure.unavailable {
            throw JVMEmissionError.limit("Lean JVM MethodParameters encoder is unavailable.")
        }
    }
    struct ClassIndex {
        typealias Entry = (name: String, outer: String?, inner: String?, access: UInt16)

        private let entries: [Entry]
        private let planner: LeanJVMInnerClasses

        init(_ program: JVMProgram) {
            entries = program.classes.compactMap { type in
                if let outer = type.outerName {
                    guard let inner = type.innerName else { return (type.name, nil, nil, 0) }
                    let visibility: UInt16 = type.modifiers.contains(.private) ? 2 : (type.modifiers.contains(.protected) ? 4 : 1)
                    return (type.name, outer, inner, (type.access & 0x7610) | visibility | (type.isInner ? 0 : 8))
                }
                guard type.enclosingMethod != nil else { return nil }
                // Synthetic local states retain their actual class visibility
                // and modality in the anonymous InnerClasses row.
                if type.access & 0x1000 != 0 {
                    return (type.name, nil, type.innerName, (type.access & 0x0017) | 8)
                }
                return (type.name, nil, type.innerName, 0x0019)
            }
            planner = LeanJVMInnerClasses(
                emitted: program.classes.map(\.name),
                entries: entries.map { ($0.name, $0.outer) }
            )
        }

        func relevant(owner: String, root: String, references: Set<String>) throws -> [Entry] {
            try planner.relevant(owner: owner, root: root, references: references).map { entries[$0] }
        }
    }
    private static func write(name: String, superclass: String, interfaces: [String], access: UInt16, fields: [JVMField], fieldSignatures: [JVMFieldKey: String] = [:], methods: [JVMMethodCode], sourceFile: String, metadata: Data?, annotations: [JVMAnnotation] = [], signature: String?, typeParameters: [JVMTypeParameter] = [], recordComponents: [JVMRecordComponent] = [], classIndex: ClassIndex, rootClassName: String, enclosingMethod: JVMEnclosingMethod? = nil, majorVersion: UInt16 = 52, pool: JVMConstantPool) throws -> Data {
        guard methods.count <= 65_535, fields.count <= 65_535, interfaces.count <= 65_535 else { throw JVMEmissionError.limit("JVM member/interface count exceeds the classfile limit.") }
        guard recordComponents.count <= 65_535 else { throw JVMEmissionError.limit("JVM record component count exceeds the classfile limit.") }
        guard recordComponents.isEmpty || majorVersion >= 60 else { throw JVMEmissionError.limit("JVM Record attributes require classfile version 60 or later.") }
        let thisClass = try pool.classInfo(name), superClass = try pool.classInfo(superclass)
        let interfaceIndices = try interfaces.map(pool.classInfo)
        let fieldIndices = try fields.map { (try pool.utf8($0.name), try pool.utf8($0.type.descriptor)) }
        let codeName = try pool.utf8("Code"), stackMapName = try pool.utf8("StackMapTable")
        let sourceName = try pool.utf8("SourceFile"), sourceIndex = try pool.utf8(sourceFile)
        let signatureName = try pool.utf8("Signature")
        let fieldGenerics = try fields.map { try fieldSignatures[$0.key].map { try pool.utf8($0) } }
        let classSignature = try signature.map { try pool.utf8($0) }
        let methodSignatures = try methods.map { try $0.signature.map { try pool.utf8($0) } }
        let classAnnotations = try JVMAnnotations.attributes(annotations, metadata: metadata, pool: pool)
        let typeParameterAttributes = try JVMAnnotations.typeParameterAttributes(typeParameters, targetType: 0x00, pool: pool)
        let constantName = try pool.utf8("ConstantValue")
        let fieldConstants = try fields.map { field -> UInt16? in
            guard let constant = field.constantValue else { return nil }
            if case let .boolean(value) = constant { return try pool.constant(.int(value ? 1 : 0)) }
            return try pool.constant(constant)
        }
        let fieldAnnotations = try fields.map { try JVMAnnotations.attributes($0.annotations, deprecated: $0.isDeprecated, pool: pool) }
        let methodAttributes = try methods.map { try self.methodAttributes($0, pool: pool) }
        let recordAttributeName: UInt16? = recordComponents.isEmpty ? nil : try pool.utf8("Record")
        let recordComponentIndices = try recordComponents.map { component in
            (try pool.utf8(component.name), try pool.utf8(component.type.descriptor), try component.genericSignature.map { try pool.utf8($0) })
        }
        let relevantInnerClasses = try classIndex.relevant(owner: name, root: rootClassName, references: pool.referencedClassNames)
        let innerAttribute: (name: UInt16, indices: [(UInt16, UInt16, UInt16, UInt16)])?
        if relevantInnerClasses.isEmpty {
            innerAttribute = nil
        } else {
            let name = try pool.utf8("InnerClasses")
            let indices = try relevantInnerClasses.map { entry in
                (
                    try pool.classInfo(entry.0),
                    try entry.1.map { try pool.classInfo($0) } ?? 0,
                    try entry.2.map { try pool.utf8($0) } ?? 0,
                    entry.3
                )
            }
            innerAttribute = (name, indices)
        }
        let enclosingAttribute = try enclosingMethod.map { method in
            let name = try pool.utf8("EnclosingMethod")
            let methodIndex = try method.name == "<clinit>"
                ? 0
                : pool.nameAndType(method.name, method.descriptor)
            return (name: name, owner: try pool.classInfo(method.owner), method: methodIndex)
        }
        let bootstrapAttribute = try pool.bootstrapMethodsAttribute()
        var bytes = JVMBytes()
        bytes.u4(0xCAFEBABE); bytes.u2(0); bytes.u2(majorVersion)
        pool.write(to: &bytes)
        bytes.u2(access); bytes.u2(thisClass); bytes.u2(superClass)
        bytes.u2(UInt16(interfaceIndices.count))
        for interface in interfaceIndices { bytes.u2(interface) }
        bytes.u2(UInt16(fields.count))
        for (i, pair) in zip(fields, fieldIndices).enumerated() {
            let (field, indices) = pair
            bytes.u2(field.access); bytes.u2(indices.0); bytes.u2(indices.1); bytes.u2(UInt16((fieldGenerics[i] == nil ? 0 : 1) + (fieldConstants[i] == nil ? 0 : 1) + fieldAnnotations[i].count))
            for (name, data) in fieldAnnotations[i] { bytes.attribute(name, data) }
            if let constant = fieldConstants[i] { bytes.attribute(constantName, index: constant) }
            if let generic = fieldGenerics[i] { bytes.attribute(signatureName, index: generic) }
        }
        bytes.u2(UInt16(methods.count))
        for (i, pair) in zip(methods, methodSignatures).enumerated() {
            let (method, generic) = pair
            let attributes = methodAttributes[i]
            guard method.exceptions.count <= 65_535 else { throw JVMEmissionError.limit("JVM exception table exceeds the classfile limit.") }
            let codeSize: UInt32?
            if method.access & 0x0400 == 0 {
                let nestedSize = method.frames.map { 6 + $0.count } ?? 0
                let attributeSize = 12 + method.code.count + nestedSize + 8 * method.exceptions.count
                guard let size = UInt32(exactly: attributeSize) else { throw JVMEmissionError.limit("JVM Code attribute exceeds the classfile size limit.") }
                codeSize = size
            } else { codeSize = nil }
            bytes.u2(method.access); bytes.u2(method.name); bytes.u2(method.descriptor)
            bytes.u2(UInt16((generic == nil ? 0 : 1) + (codeSize == nil ? 0 : 1) + attributes.count))
            for (name, data) in attributes { bytes.attribute(name, data) }
            if let codeSize {
                bytes.attributeHeader(codeName, length: codeSize)
                bytes.u2(method.stack); bytes.u2(method.locals); bytes.u4(UInt32(method.code.count))
                bytes.data.append(method.code); bytes.u2(UInt16(method.exceptions.count))
                for entry in method.exceptions { bytes.u2(entry.0); bytes.u2(entry.1); bytes.u2(entry.2); bytes.u2(entry.3) }
                if let frames = method.frames {
                    bytes.u2(1); bytes.attribute(stackMapName, frames)
                } else { bytes.u2(0) }
            }
            if let generic { bytes.attribute(signatureName, index: generic) }
        }
        let classAttributeCount = 1 + classAnnotations.count + typeParameterAttributes.count + (classSignature == nil ? 0 : 1) + (innerAttribute == nil ? 0 : 1) + (enclosingAttribute == nil ? 0 : 1) + (bootstrapAttribute == nil ? 0 : 1) + (recordAttributeName == nil ? 0 : 1)
        guard classAttributeCount <= 65_535 else { throw JVMEmissionError.limit("JVM class attribute count exceeds the classfile limit.") }
        bytes.u2(UInt16(classAttributeCount)); bytes.attribute(sourceName, index: sourceIndex)
        for (name, data) in classAnnotations { bytes.attribute(name, data) }
        for (name, data) in typeParameterAttributes { bytes.attribute(name, data) }
        if let classSignature { bytes.attribute(signatureName, index: classSignature) }
        if let innerAttribute {
            bytes.attributeHeader(innerAttribute.name, length: UInt32(2 + 8 * innerAttribute.indices.count)); bytes.u2(UInt16(innerAttribute.indices.count))
            for entry in innerAttribute.indices { bytes.u2(entry.0); bytes.u2(entry.1); bytes.u2(entry.2); bytes.u2(entry.3) }
        }
        if let enclosingAttribute {
            bytes.attributeHeader(enclosingAttribute.name, length: 4); bytes.u2(enclosingAttribute.owner); bytes.u2(enclosingAttribute.method)
        }
        if let bootstrapAttribute {
            guard let size = UInt32(exactly: bootstrapAttribute.data.count) else { throw JVMEmissionError.limit("JVM BootstrapMethods attribute exceeds the classfile size limit.") }
            bytes.attributeHeader(bootstrapAttribute.nameIndex, length: size); bytes.data.append(bootstrapAttribute.data)
        }
        if let recordAttributeName {
            var recordData = JVMBytes()
            recordData.u2(UInt16(recordComponents.count))
            for indices in recordComponentIndices {
                recordData.u2(indices.0); recordData.u2(indices.1)
                recordData.u2(indices.2 == nil ? 0 : 1)
                if let generic = indices.2 {
                    recordData.attribute(signatureName, index: generic)
                }
            }
            guard let size = UInt32(exactly: recordData.data.count) else { throw JVMEmissionError.limit("JVM Record attribute exceeds the classfile size limit.") }
            bytes.attributeHeader(recordAttributeName, length: size); bytes.data.append(recordData.data)
        }
        return bytes.data
    }
}

private extension JVMBytes {
    mutating func attributeHeader(_ name: UInt16, length: UInt32) {
        u2(name); u4(length)
    }

    mutating func attribute(_ name: UInt16, _ payload: Data) {
        attributeHeader(name, length: UInt32(payload.count))
        data.append(payload)
    }

    mutating func attribute(_ name: UInt16, index: UInt16) {
        attributeHeader(name, length: 2)
        u2(index)
    }
}
