#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func metadataVarintPreservesUnsignedAndZigzagBoundaries() throws {
        let boundaries = (0..<(Int.bitWidth - 1)).flatMap { [(1 << $0) - 1, 1 << $0] } + [Int.max]
        for value in boundaries {
            var proto = JVMMetadata.Proto()
            proto.varint(value)
            var cursor = ProtoCursor(Array(proto.bytes)[...])
            #expect(try cursor.readVarint() == UInt64(value))
            #expect(cursor.isAtEnd)
            #expect(proto.bytes.count == max(1, (Int.bitWidth - value.leadingZeroBitCount + 6) / 7))
        }
        let signed: [(Int64, UInt64)] = [(0, 0), (-1, 1), (1, 2), (-64, 127), (64, 128),
                                       (Int64.min, UInt64.max), (Int64.max, UInt64.max - 1)]
        for (value, encoded) in signed {
            var proto = JVMMetadata.Proto()
            proto.sint(2, value)
            var cursor = ProtoCursor(Array(proto.bytes)[...])
            #expect(try cursor.readVarint() == 16)
            #expect(try cursor.readVarint() == encoded)
            #expect(cursor.isAtEnd)
        }
    }

    @Test
    func relocatedFileFacadesKeepTheirLogicalKotlinPackageInBothMetadataFormats() throws {
        let marker = JVMAnnotation(
            descriptor: JVMMetadata.filePackageAnnotation,
            values: [("kotlinSourcePackage", .constant(.string("kotlin.collections")))],
            visible: false
        )
        var first = JVMProgram(
            internalClassName: "kotlin/text/physicalproof/RelocatedProof",
            sourceFileName: "Relocated.kt", functions: [], hasMain: false, moduleName: "relocation"
        )
        first.annotations = [marker]
        var second = JVMClass(
            name: "kotlin/text/zzproof/SecondProof", superclass: "java/lang/Object",
            interfaces: [], access: 0x31, functions: [], properties: []
        )
        second.isFileFacade = true
        second.annotations = [marker]
        first.classes = [second]
        let classIndex = JVMClassFile.ClassIndex(first)
        for bytes in [
            try JVMClassFile.emit(first, classIndex: classIndex),
            try JVMClassFile.emit(second, program: first, classIndex: classIndex)
        ] {
            #expect(bytes.range(of: Data("kotlin.collections".utf8)) != nil)
            #expect(bytes.range(of: Data(JVMMetadata.filePackageAnnotation.utf8)) == nil)
        }
        var parts = JVMMetadata.Proto()
        parts.string(1, "kotlin.collections")
        parts.string(5, "RelocatedProof")
        parts.int(6, 0)
        parts.string(5, "SecondProof")
        parts.int(6, 1)
        var module = JVMMetadata.Proto()
        module.data(1, parts.bytes)
        module.string(3, "kotlin.text.physicalproof")
        module.string(3, "kotlin.text.zzproof")
        #expect(Data(JVMMetadata.module(first).dropFirst(20)) == module.bytes)
    }

    @Test
    func metadataFlagsAreEncodedIndependentlyOfClassfileAccess() throws {
        let ownerName = "fixture/FlagOwner"
        func method(
            _ name: String, access: UInt16? = nil, parameters: [JVMValueType] = [],
            parameterNames: [String] = [], result: JVMValueType = .unit,
            isPrivate: Bool = false, isInternal: Bool = false, isAbstract: Bool = false
        ) -> JVMFunction {
            let instance = access.map { $0 & 0x0008 == 0 } ?? false
            let types = (instance ? [.reference(ownerName, nullable: false)] : []) + parameters
            var locals = types.enumerated().map { JVMValue(slot: $0.offset, type: $0.element) }
            var instructions: [JVMInstruction] = [.returnValue(nil)]
            if result == .int {
                let value = JVMValue(slot: locals.count, type: .int)
                locals.append(value)
                instructions = [.constant(.int(0), value), .returnValue(value)]
            }
            if name == "<init>" {
                var superInit = JVMForeignMethod(owner: "java/lang/Object", name: "<init>", descriptor: "()V",
                    parameters: [], result: .unit, isStatic: false, isInterface: false, isAbstract: false)
                superInit.isSpecial = true
                instructions.insert(.foreignCall(superInit, receiver: locals[0], arguments: [], result: nil), at: 0)
            }
            var function = JVMFunction(reference: JVMFunctionReference(name: name, parameters: parameters, result: result),
                isPrivate: isPrivate, locals: locals, parameterCount: types.count, instructions: isAbstract ? [] : instructions,
                parameterNames: parameterNames, isInternal: isInternal)
            function.access = access
            function.isAbstract = isAbstract
            function.isConstructor = name == "<init>"
            return function
        }

        let marker = JVMAnnotation(descriptor: "Lfixture/Marker;")
        var hiddenMethod = method("hidden", access: 0x001A, parameters: [.int], parameterNames: ["value"], isPrivate: true)
        hiddenMethod.annotations = [marker]
        hiddenMethod.parameterDefaultFlags = [true]
        hiddenMethod.parameterAnnotations = [[marker]]
        var callback = method("invoke", parameters: [.reference("kotlin/jvm/functions/Function0", nullable: false)],
            parameterNames: ["block"], isInternal: true)
        callback.isInline = true
        callback.parameterRequiresNoinline = [true]
        var tagged = method("tagged", parameters: [.int, .int], parameterNames: ["other"])
        tagged.isInfix = true
        tagged.isOperator = true
        tagged.kotlinReceiver = .named("kotlin/Int", [], nullable: false)
        tagged.parameterAnnotations = [[], [marker]]
        var suspended = method("suspended")
        suspended.isSuspend = true
        var program = JVMProgram(internalClassName: "fixture/FlagsKt", sourceFileName: "Flags.kt",
            functions: [hiddenMethod, callback, tagged, suspended], hasMain: false, moduleName: "FlagParity")
        program.typeAliases = [JVMTypeAlias(name: "Alias", modifiers: [.internal], typeParameters: [],
            underlyingType: .named("kotlin/Int", [], nullable: false), annotations: [marker])]

        let getter = JVMForeignMethod(owner: ownerName, name: "getItem", descriptor: "()I", parameters: [],
            result: .int, isStatic: false, isInterface: false, isAbstract: false)
        let setter = JVMForeignMethod(owner: ownerName, name: "setItem", descriptor: "(I)V", parameters: [.int],
            result: .unit, isStatic: false, isInterface: false, isAbstract: false)
        var property = JVMProperty(name: "item", type: .int, getter: getter, setter: setter, modifiers: [])
        property.customSetter = true
        property.isGetterInline = true
        property.isMovedFromInterfaceCompanion = true
        property.annotationsMethod = JVMForeignMethod(owner: ownerName, name: "getItem$annotations", descriptor: "()V",
            parameters: [], result: .unit, isStatic: true, isInterface: false, isAbstract: false)
        var primaryConstructor = method("<init>", access: 0x0004, parameters: [.int], parameterNames: ["id"])
        primaryConstructor.parameterDefaultFlags = [true]
        primaryConstructor.parameterAnnotations = [[marker]]
        var secondary = method("<init>", access: 0x0002, parameters: [.boolean], parameterNames: ["ignored"], isPrivate: true)
        secondary.isSecondaryConstructor = true
        let ownerMethods = [primaryConstructor, secondary, method("visible", access: 0x0004),
            method("getItem", access: 0x0011, result: .int),
            method("setItem", access: 0x0012, parameters: [.int], parameterNames: ["value"], isPrivate: true)]
        let ownerType = JVMClass(name: ownerName, superclass: "java/lang/Object", interfaces: [], access: 0x0021,
            functions: ownerMethods, properties: [property])
        let contractType = JVMClass(name: "fixture/Contract", superclass: "java/lang/Object", interfaces: [], access: 0x0601,
            functions: [method("abstractFun", access: 0x0401, isAbstract: true)], properties: [])
        program.classes = [ownerType, contractType]

        func declaration(_ bytecode: Data) throws -> (JVMClassInfo, [String], ProtoFields) {
            var reader = JVMClassReader(bytes: Array(bytecode))
            let info = try reader.read()
            let annotation = try #require(info.annotations.first { $0.descriptor == "Lkotlin/Metadata;" })
            func strings(_ element: String) throws -> [String] {
                let value = try #require(annotation.values.first { $0.0 == element }?.1)
                guard case let .array(entries) = value else { throw JVMClassfileFormatError() }
                return try entries.map { entry in
                    guard case let .constant(.string(string)) = entry else { throw JVMClassfileFormatError() }
                    return string
                }
            }
            let chunks = try strings("d1")
            let limit = chunks.reduce(0) { $0 + $1.utf16.count }
            let decoded = try LeanParser.decodeKotlinMetadata(chunks, limit: limit)
            let data = try #require(decoded)
            var cursor = ProtoCursor(data[...])
            let size = try Int(cursor.readVarint())
            _ = try cursor.readBytes(size)
            return (info, try strings("d2"), try ProtoFields(data[cursor.position...]))
        }

        func named(_ name: String, in container: ProtoFields, field: Int, names: [String]) throws -> ProtoFields {
            let records = try container.messages(field)
            return try #require(records.first { record in
                guard let index = record.int32(2).map(Int.init), names.indices.contains(index) else { return false }
                return names[index] == name
            })
        }

        let index = JVMClassFile.ClassIndex(program)
        let (_, packageNames, package) = try declaration(JVMClassFile.emit(program, classIndex: index))
        let hidden = try named("hidden", in: package, field: 3, names: packageNames)
        let block = try named("invoke", in: package, field: 3, names: packageNames)
        let infix = try named("tagged", in: package, field: 3, names: packageNames)
        let suspend = try named("suspended", in: package, field: 3, names: packageNames)
        let alias = try named("Alias", in: package, field: 5, names: packageNames)
        #expect(hidden.int32(9) == 3)
        #expect(try hidden.message(6)?.int32(1) == 3)
        #expect(block.int32(9) == 1024)
        #expect(try block.message(6)?.int32(1) == 8)
        #expect(infix.int32(9) == 774)
        #expect(try infix.message(6)?.int32(1) == 1)
        #expect(suspend.int32(9) == 8198)
        #expect(alias.int32(1) == 1)

        let (classfile, classNames, owner) = try declaration(JVMClassFile.emit(ownerType, program: program, classIndex: index))
        let visible = try named("visible", in: owner, field: 9, names: classNames)
        let item = try named("item", in: owner, field: 10, names: classNames)
        let constructors = try owner.messages(8)
        let primary = try #require(constructors.first { $0.int32(1) == 4 })
        #expect(try primary.message(2)?.int32(1) == 3)
        #expect(constructors.contains { $0.int32(1) == 18 })
        #expect(classfile.flags == 0x0021)
        #expect(classfile.methods.contains { $0.name == "visible" && $0.isProtected && !$0.isFinal })
        #expect(owner.int32(1) == 22)
        #expect(visible.int32(9) == 20)
        #expect(item.int32(11) == 1799)
        #expect(item.int32(7) == 262)
        #expect(item.int32(8) == 66)
        #expect(item.int32(101) == 1)

        let (interfaceFile, interfaceNames, contract) = try declaration(JVMClassFile.emit(contractType, program: program, classIndex: index))
        let abstract = try named("abstractFun", in: contract, field: 9, names: interfaceNames)
        #expect(interfaceFile.flags == 0x0601)
        #expect(contract.int32(1) == 102)
        #expect(contract.int32(104) == 1)
        #expect(abstract.int32(9) == 38)
    }
}

extension JVMBackendTests {
    @Test
    func primitiveBuiltinsPreserveNumericPromotionOrder() throws {
        let program = JVMProgram(internalClassName: "EmptyKt", sourceFileName: "Empty.kt",
                                 functions: [], hasMain: false, moduleName: "test")
        let resources = try JVMBuiltins.resources(for: program)
        #expect(resources.map(\.0) == ["kotlin/kotlin.kotlin_builtins", "kotlin/collections/collections.kotlin_builtins"])
        let bytes = try #require(resources.first?.1)
        #expect(Array(bytes.prefix(16)) == [0, 0, 0, 3, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 7])
        let fragment = try ProtoFields(Array(bytes.dropFirst(16)))
        let table = try #require(try fragment.message(1))
        let strings = table.wireValues(1).compactMap { value in
            if case .bytes(let bytes) = value { return String(decoding: bytes, as: UTF8.self) }
            return nil
        }
        let names = try #require(try fragment.message(2)).messages(1)
        func shortName(_ id: UInt64?) throws -> String {
            let index = try #require(id)
            let short = try #require(names[Int(index)].varint(2))
            return strings[Int(short)]
        }
        let numeric = ["Byte", "Short", "Int", "Long", "Float", "Double"]
        let arithmetic = ["plus", "minus", "times", "div", "rem", "compareTo"]
        var visited: [String] = []
        for cls in try fragment.messages(4) {
            let name = try shortName(cls.varint(3))
            guard let left = numeric.firstIndex(of: name) else { continue }
            visited.append(name)
            var actual: [String] = []
            for function in try cls.messages(9) {
                let opID = try #require(function.varint(2))
                let op = strings[Int(opID)]
                guard arithmetic.contains(op) else { continue }
                let parameters = try function.messages(6)
                let parameter = try #require(parameters.first)
                let argument = try #require(try parameter.message(3))
                let result = try #require(try function.message(3))
                actual.append(try "\(op):\(shortName(argument.varint(6))):\(shortName(result.varint(6)))")
            }
            let expected = numeric.enumerated().flatMap { right, operand in
                arithmetic.map { op in
                    let result = op == "compareTo" ? "Int" : numeric[max(2, max(left, right))]
                    return "\(op):\(operand):\(result)"
                }
            }
            #expect(actual == expected, "\(name)")
        }
        #expect(visited == numeric)
    }

    @Test
    func classOutputKeepsModuleWriteAfterAllClassFiles() throws {
        try withWorkspace { root in
            let output = root.appendingPathComponent("classes")
            let modulePath = output.appendingPathComponent("META-INF/JVMTest.kotlin_module")
            try FileManager.default.createDirectory(at: modulePath, withIntermediateDirectories: true)
            let result = try compile("import other.Other\nfun main() { println(Other().value()) }", root: root,
                                     additionalSources: [("Other.kt", "package other\nclass Other { fun value(): Int = 42 }")])
            #expect(result.0 == 1)
            #expect(result.1.contains { $0.code == "KSWIFTK-JVM-0002" })
            for path in ["HelloKt.class", "other/Other.class"] {
                let bytes = try Data(contentsOf: output.appendingPathComponent(path))
                #expect(Array(bytes.prefix(4)) == [0xCA, 0xFE, 0xBA, 0xBE])
            }
            var isDirectory: ObjCBool = false
            #expect(FileManager.default.fileExists(atPath: modulePath.path, isDirectory: &isDirectory))
            #expect(isDirectory.boolValue)
        }
    }

    @Test
    func kotlinMetadataEncodingsPreserveTypesAndDiagnostics() throws {
        try withWorkspace { root in
            try """
                package fixture

                abstract class NullableItems : List<String?>
                """.write(to: root.appendingPathComponent("NullableItems.kt"), atomically: true, encoding: .utf8)
            var expectedDiagnostics: [String]?
            for legacy in [false, true] {
                let dependency = root.appendingPathComponent(legacy ? "legacy" : "direct")
                let compiled = try jvmTool(
                    "kotlinc", ["-J-Dkotlin.jvm.serialization.use8to7=\(legacy)", "NullableItems.kt", "-d", dependency.path],
                    root: root
                )
                try #require(compiled.exitCode == 0, "\(compiled.stderr)")

                let classFile = dependency.appendingPathComponent("fixture/NullableItems.class")
                var reader = JVMClassReader(bytes: Array(try Data(contentsOf: classFile)))
                let info = try reader.read()
                let annotation = try #require(info.annotations.first { $0.descriptor == "Lkotlin/Metadata;" })
                func strings(_ key: String) -> [String] {
                    guard case let .array(values) = annotation.values.first(where: { $0.0 == key })?.1 else { return [] }
                    return values.compactMap { value in
                        guard case let .constant(.string(string)) = value else { return nil }
                        return string
                    }
                }
                let chunks = strings("d1")
                let marker = try #require(chunks.first?.utf16.first)
                #expect((marker != 0) == legacy)
                var payload = JVMKotlinMetadataPayload()
                payload.version = [2]
                payload.data1 = chunks
                payload.data2 = strings("d2")
                let size = chunks.reduce(0) { $0 + $1.utf16.count } - (marker == 0 || marker == 0xFFFF ? 1 : 0)
                try #require(size > 0)
                #expect(try LeanParser.decodeKotlinMetadata(chunks, limit: size) != nil)
                try payload.cacheDecodedPayload(limit: size)
                let types = try payload.readOnlyCollectionSupertypes(byteLimit: size)
                #expect(info.kotlinReadOnlyCollectionSupertypes == types)
                #expect(types["java/util/List"] == "kotlin.collections.List<kotlin.String?>")
                let original = payload
                payload.data2 = []
                #expect(throws: JVMClassfileFormatError.self) {
                    try payload.readOnlyCollectionSupertypes(byteLimit: size)
                }
                try payload.cacheDecodedPayload(limit: size)
                #expect(throws: JVMClassfileFormatError.self) {
                    try payload.readOnlyCollectionSupertypes(byteLimit: size)
                }
                #expect(try original.readOnlyCollectionSupertypes(byteLimit: size) == types)
                payload.data2 = original.data2
                #expect(try payload.readOnlyCollectionSupertypes(byteLimit: size) == types)
                try payload.cacheDecodedPayload(limit: size)
                // A valid transport can contain an incomplete declaration table.
                // Root parsing remains a query failure, not an eager decoder failure.
                payload.data1 = ["\u{0}\u{7f}"]
                try #require(try LeanParser.decodeKotlinMetadata(payload.data1, limit: size) != nil)
                func rootError(_ payload: JVMKotlinMetadataPayload) -> String? {
                    do {
                        _ = try payload.functionTable(byteLimit: size)
                        return nil
                    } catch {
                        return String(reflecting: error)
                    }
                }
                let uncachedError = try #require(rootError(payload))
                try payload.cacheDecodedPayload(limit: size)
                #expect(rootError(payload) == uncachedError)
                #expect(rootError(payload) == uncachedError)
                payload.data1 = chunks
                #expect(try payload.readOnlyCollectionSupertypes(byteLimit: size) == types)
                for kind: Int32 in [4, 3] {
                    payload.kind = kind
                    try payload.cacheDecodedPayload(limit: size)
                    #expect(try payload.functionTable(byteLimit: size) == nil)
                    #expect(try payload.readOnlyCollectionSupertypes(byteLimit: size).isEmpty)
                }
                payload.kind = 1
                payload.version = [3]
                try payload.cacheDecodedPayload(limit: size)
                #expect(try payload.functionTable(byteLimit: size) == nil)
                payload.version = [2]
                #expect(try payload.readOnlyCollectionSupertypes(byteLimit: size) == types)
                #expect(try LeanParser.decodeKotlinMetadata(chunks, limit: size - 1) == nil)
                #expect(throws: JVMClassfileFormatError.self) {
                    try payload.readOnlyCollectionSupertypes(byteLimit: size - 1)
                }
                try payload.cacheDecodedPayload(limit: size - 1)
                #expect(throws: JVMClassfileFormatError.self) {
                    try payload.readOnlyCollectionSupertypes(byteLimit: size - 1)
                }

                func consumer(access: String) -> String {
                    """
                        import fixture.NullableItems
                        import java.util.Objects

                        fun probe(items: NullableItems) {
                            items.forEach { println(it\(access)length) }
                            println(Objects.requireNonNull("x"))
                        }
                        """
                }
                let (_, accepted, safeDiagnostics) = try m22Build(
                    root: root, sources: [("Safe.kt", consumer(access: "?."))],
                    name: "\(legacy)-safe.jar", classpath: [dependency.path]
                )
                try #require(accepted == 0, "\(safeDiagnostics.map(\.message))")
                let (_, rejected, unsafeDiagnostics) = try m22Build(
                    root: root, sources: [("Unsafe.kt", consumer(access: "."))],
                    name: "\(legacy)-unsafe.jar", classpath: [dependency.path]
                )
                #expect(rejected != 0)
                let errors = unsafeDiagnostics.filter { $0.severity == .error }.map { "\($0.code) \($0.message)" }
                #expect(errors.contains { $0.contains("nullable receiver") })
                if let expectedDiagnostics {
                    #expect(errors == expectedDiagnostics)
                } else {
                    expectedDiagnostics = errors
                }
            }
        }
    }

    @Test(arguments: [false, true], [0, 4, 5, 8])
    func metadataAccessorLookupRetainsFirstExactPhysicalSignature(nominal: Bool, paddingCount: Int) throws {
        let owner = "fixture/AccessorOwner"
        func foreign(_ name: String, parameters: [JVMValueType] = [], result: JVMValueType) -> JVMForeignMethod {
            JVMForeignMethod(owner: owner, name: name,
                descriptor: "(" + parameters.map(\.descriptor).joined() + ")" + result.descriptor,
                parameters: parameters, result: result, isStatic: !nominal, isInterface: false, isAbstract: false)
        }
        func method(_ target: JVMForeignMethod, access: UInt16, parameterNames: [String] = []) -> JVMFunction {
            var function = JVMFunction(reference: JVMFunctionReference(name: target.name, parameters: target.parameters, result: target.result),
                isPrivate: false, locals: [], parameterCount: target.parameters.count, instructions: [],
                parameterNames: parameterNames, isInternal: false)
            function.access = access
            // The property lookup considers all physical functions, including
            // metadata-hidden bridges; function metadata itself stays omitted.
            function.isMetadataHidden = true
            return function
        }
        let getter = foreign("getValue", result: .int)
        let alternateGetter = foreign("getValue", result: .string)
        let setter = foreign("setValue", parameters: [.int], result: .unit)
        let missingGetter = foreign("getMissing", result: .int)
        let missingSetter = foreign("setMissing", parameters: [.int], result: .unit)
        let unrelated = foreign("getOther", result: .int)
        let properties = [
            JVMProperty(name: "value", type: .int, getter: getter, setter: setter, modifiers: []),
            JVMProperty(name: "alternate", type: .string, getter: alternateGetter, modifiers: []),
            JVMProperty(name: "missing", type: .int, getter: missingGetter, setter: missingSetter, modifiers: []),
        ]
        let first = method(getter, access: 0x0011)
        let later = method(getter, access: 0x0001)
        let otherDescriptor = method(alternateGetter, access: 0x0011)
        let set = method(setter, access: 0x0011, parameterNames: ["value"])
        let decoy = method(unrelated, access: 0x0011)
        let padding = (0 ..< paddingCount).map {
            method(foreign("ignored" + String($0), result: .int), access: 0x0011)
        }

        func encode(_ functions: [JVMFunction]) throws -> Data {
            var program = JVMProgram(internalClassName: owner, sourceFileName: "Accessor.kt",
                functions: functions, hasMain: false, moduleName: "AccessorLookup")
            program.properties = properties
            let declaration = nominal ? JVMClass(name: owner, superclass: "java/lang/Object", interfaces: [],
                access: 0x0031, functions: functions, properties: properties) : nil
            let pool = JVMConstantPool()
            let annotation = try JVMMetadata.annotation(program, type: declaration, pool: pool)
            var encodedPool = JVMBytes()
            pool.write(to: &encodedPool)
            return encodedPool.data + annotation
        }

        // Synthetic duplicate physical signatures are deliberate here: this
        // exercises the metadata writer in isolation, not classfile validation.
        // Padding crosses the direct/indexed threshold without affecting
        // metadata: all padding methods are metadata-hidden.
        let expected = try encode(padding + [otherDescriptor, first, set])
        #expect(try encode(padding + [decoy, otherDescriptor, first, later, set]) == expected)
        #expect(try encode(padding + [decoy, otherDescriptor, later, first, set]) != expected)
    }

    @Test
    func metadataWriterPreservesComposableCallbackTypeAnnotations() throws {
        let unit = JVMKotlinType.named("kotlin/Unit", [], nullable: false)
        let string = JVMKotlinType.named("kotlin/String", [], nullable: false)
        let int = JVMKotlinType.named("kotlin/Int", [], nullable: false)
        func callback(_ composable: Bool, nullable: Bool = false,
                      receiver: JVMKotlinType? = nil, context: [JVMKotlinType] = [],
                      suspend: Bool = false, parameters: [JVMKotlinType] = []) -> JVMKotlinType {
            .function(parameters, unit, receiver: receiver, nullable: nullable,
                      isSuspend: suspend, context: context, isComposable: composable)
        }
        func sameType(_ actual: JVMKotlinType, _ expected: JVMKotlinType) -> Bool {
            switch (actual, expected) {
            case let (.named(a, aa, an), .named(e, ea, en)):
                return a == e && an == en && aa.count == ea.count
                    && zip(aa, ea).allSatisfy { x, y in
                        guard x.variance == y.variance, let xt = x.type, let yt = y.type else { return false }
                        return sameType(xt, yt)
                    }
            case let (.function(ap, ar, ax, an, asu, ac, am),
                      .function(ep, er, ex, en, esu, ec, em)):
                let receiverMatches: Bool
                switch (ax, ex) {
                case (nil, nil): receiverMatches = true
                case let (a?, e?): receiverMatches = sameType(a, e)
                default: receiverMatches = false
                }
                return an == en && asu == esu && am == em
                    && ap.count == ep.count && zip(ap, ep).allSatisfy { sameType($0.0, $0.1) }
                    && ac.count == ec.count && zip(ac, ec).allSatisfy { sameType($0.0, $0.1) }
                    && sameType(ar, er) && receiverMatches
            default: return false
            }
        }

        // The physical parameter is an independent input. Keep it identical
        // across each writer-only pair: this does not admit any source shape
        // or choose a different JVM callback carrier.
        func encode(_ type: JVMKotlinType, physical: String) throws -> Data {
            let parameter = JVMValueType.reference(physical, nullable: false)
            var function = JVMFunction(
                reference: JVMFunctionReference(name: "accept", parameters: [parameter], result: .unit),
                isPrivate: false, locals: [JVMValue(slot: 0, type: parameter)],
                parameterCount: 1, instructions: [.returnValue(nil)],
                parameterNames: ["content"], isInternal: false
            )
            function.access = 0x0009
            function.checksParameters = false
            function.kotlinParameters = [type]
            let program = JVMProgram(internalClassName: "fixture/CallbacksKt", sourceFileName: "Callbacks.kt",
                functions: [function], hasMain: false, moduleName: "CallbackMetadata")
            return try JVMClassFile.emit(program, classIndex: JVMClassFile.ClassIndex(program))
        }
        func check(_ bytes: Data, expected: JVMKotlinType, physical: String) throws {
            var reader = JVMClassReader(bytes: Array(bytes))
            let info = try reader.read()
            let method = try #require(info.methods.first { $0.name == "accept" })
            #expect(method.descriptor == "(L" + physical + ";)V")
            let annotation = try #require(info.annotations.first { $0.descriptor == "Lkotlin/Metadata;" })
            let metadata = try #require(try JVMKotlinClassMetadata.read(annotation))
            let function = try #require(metadata.functions.first { $0.name == "accept" })
            let parameter = try #require(function.parameters.first)
            #expect(sameType(parameter.type, expected), "\(parameter.type) != \(expected)")
        }

        let cases: [(JVMKotlinType, JVMKotlinType, String)] = [
            (callback(false), callback(true), "kotlin/jvm/functions/Function2"),
            (callback(false, nullable: true), callback(true, nullable: true), "kotlin/jvm/functions/Function2"),
            (callback(false, receiver: string), callback(true, receiver: string), "kotlin/jvm/functions/Function3"),
            (callback(false, context: [string], parameters: [int]),
                callback(true, context: [string], parameters: [int]), "kotlin/jvm/functions/Function4"),
            (callback(false, suspend: true, parameters: [int]),
                callback(true, suspend: true, parameters: [int]), "kotlin/jvm/functions/Function4"),
            (.named("kotlin/collections/List", [.init(type: callback(false), variance: 2)], nullable: false),
                .named("kotlin/collections/List", [.init(type: callback(true), variance: 2)], nullable: false),
                "java/util/List"),
            (callback(false, parameters: [callback(false)]),
                callback(false, parameters: [callback(true)]), "kotlin/jvm/functions/Function1"),
        ]
        for (ordinary, composable, physical) in cases {
            let before = try encode(ordinary, physical: physical)
            let after = try encode(composable, physical: physical)
            try check(before, expected: ordinary, physical: physical)
            try check(after, expected: composable, physical: physical)
            #expect(before != after)
        }
    }

}
#endif
