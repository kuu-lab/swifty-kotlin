import Foundation
@testable import CompilerCore
import Testing

#if canImport(Testing)
struct KotlinMetadataD1DecodeTests {

    @Test
    func stringArrayBoundariesDoNotAffectPackedDecode() {
        let units: [UInt16] = [0xFFFF, 2, 3, 4, 5, 6, 7, 8, 9]
        let whole = String(decoding: units, as: UTF16.self)
        let first = String(decoding: Array(units.prefix(4)), as: UTF16.self)
        let second = String(decoding: Array(units.dropFirst(4)), as: UTF16.self)
        let expected: [UInt8] = [0x01, 0xC1, 0x80, 0x50, 0x30, 0x1C, 0x10]
        #expect(JVMKotlinClassMetadata.decode([whole]) == expected)
        #expect(JVMKotlinClassMetadata.decode([first, second]) == expected)
    }
}
#endif

@Suite
struct JVMMetadataIndexedTypesTests {
    @Test
    func indexedAndInlineNestedFunctionTypesAgree() throws {
        let names = [
            "produce", "kotlin/String", "fixture/Context", "kotlin/Int", "kotlin/Function3",
            "kotlin/ExtensionFunctionType", "kotlin/ContextFunctionTypeParams",
            "androidx/compose/runtime/Composable", "kotlin/coroutines/Continuation", "fixture/Result", "kotlin/Function2",
        ]
        let annotations = message(100, integer(1, 5))
            + message(100, integer(1, 6) + message(2, message(2, integer(2, 2))))
            + message(100, integer(1, 7))
        func outer(_ arguments: [[UInt8]], nullable: Bool = false) -> [UInt8] {
            named(4, arguments, nullable: nullable) + annotations
        }
        func nested(input: [UInt8], continuation: [UInt8], carrierResult: [UInt8]) -> [UInt8] {
            named(10, [input, continuation, carrierResult], nullable: true) + integer(1, 1)
        }
        let indexedNested = nested(
            input: indexArgument(2), continuation: inlineArgument(named(8, [indexArgument(5)])),
            carrierResult: indexArgument(0)
        )
        let indexedOuter = outer([indexArgument(1), indexArgument(0), indexArgument(3), indexArgument(5)])
        let table = [named(1), named(2), named(3), indexedNested, indexedOuter, named(9)]
        let indexed = try result(names: names, types: table, firstNullable: 4, resultFields: integer(7, 4))
        let inlineResult = named(9, nullable: true)
        let inlineNested = nested(
            input: inlineArgument(named(3)), continuation: inlineArgument(named(8, [inlineArgument(inlineResult)])),
            carrierResult: inlineArgument(named(1))
        )
        let inline = outer(
            [inlineArgument(named(2)), inlineArgument(named(1)), inlineArgument(inlineNested), inlineArgument(inlineResult)],
            nullable: true
        )
        let decodedInline = try result(names: names, resultFields: message(3, inline) + integer(7, 999))
        let indexedShape = TypeShape(indexed)
        #expect(indexedShape == TypeShape(decodedInline))
        let nestedShape = TypeShape.function(
            [.named("kotlin/Int", [], false)], .named("fixture/Result", [], true),
            receiver: nil, nullable: true, suspend: true, context: [], composable: false
        )
        #expect(indexedShape == .function(
            [nestedShape], .named("fixture/Result", [], true),
            receiver: .named("kotlin/String", [], false), nullable: true, suspend: false,
            context: [.named("fixture/Context", [], false)], composable: true
        ))
    }

    @Test
    func keepsFlexibleBoundsVarianceAndSharedReferences() throws {
        let names = ["produce", "fixture/Generic"]
        let typeParameter = integer(7, 6)
        let star = message(2, integer(1, 3))
        let lower = named(1, [indexArgument(0, variance: 1), star, indexArgument(0)])
            + integer(4, 0) + integer(8, 0)
        let unusedCycle = named(1, [indexArgument(2)])
        let decoded = try result(names: names, types: [typeParameter, lower, unusedCycle],
                                 resultFields: integer(7, 1))
        let parameter = TypeShape.parameter(6, false, false)
        #expect(TypeShape(decoded) == .flexible(
            .named("fixture/Generic", [.init(variance: 1, type: parameter), .init(variance: 3, type: nil),
                                       .init(variance: 2, type: parameter)], false),
            parameter
        ))
    }

    @Test
    func functionParameterNamesResolveToIDsWithoutCapturingClassifiers() throws {
        let names = ["produce", "Element"]
        let parameter = message(4, integer(1, 17) + integer(2, 1))
        let byName = try result(names: names, resultFields: parameter + message(3, integer(9, 1) + integer(3, 1)))
        let byID = try result(names: names, resultFields: parameter + message(3, integer(7, 17) + integer(3, 1)))
        let nominal = try result(names: names, resultFields: parameter + message(3, named(1)))
        #expect(TypeShape(byName) == .parameter(17, true, false))
        #expect(TypeShape(byName) == TypeShape(byID))
        #expect(TypeShape(nominal) == .named("Element", [], false))
    }

    @Test
    func functionLocalTypeTableHasItsOwnIndicesAndNullability() throws {
        let names = ["produce", "fixture/Global", "fixture/Local"]
        let localTable = message(1, named(2)) + integer(2, 0)
        let decoded = try result(names: names, types: [named(1)],
                                 resultFields: integer(7, 0) + message(30, localTable))
        #expect(TypeShape(decoded) == .named("fixture/Local", [], true))
    }

    @Test
    func rejectsIndexedCyclesAndMissingEntries() throws {
        let names = ["produce", "fixture/Box"]
        let selfCycle = named(1, [indexArgument(0)])
        let throughInline = named(1, [inlineArgument(named(1, [indexArgument(1)]))])
        let backThroughUpper = named(1) + integer(4, 0) + integer(8, 0)
        for types in [[selfCycle], [throughInline, backThroughUpper], []] {
            #expect(throws: JVMClassfileFormatError.self) {
                try result(names: names, types: types, resultFields: integer(7, 0))
            }
        }
        #expect(throws: JVMClassfileFormatError.self) {
            try result(names: names, types: [named(1, [indexArgument(128)])], resultFields: integer(7, 0))
        }
    }

    @Test(arguments: [false, true])
    func accepts64NodesAndRejects65(mixed: Bool) throws {
        let names = ["produce", "fixture/Box"]
        func chain(_ count: Int) -> (entries: [[UInt8]], root: [UInt8]) {
            if mixed {
                let entries = (0..<(count / 2)).map { index in
                    index == 0 ? named(1) : named(1, [inlineArgument(named(1, [indexArgument(index - 1)]))])
                }
                let rootIndex = entries.count - 1
                let tail = named(1, [indexArgument(rootIndex)])
                let root = count.isMultiple(of: 2) ? tail : named(1, [inlineArgument(tail)])
                return (entries, message(3, root))
            }
            let entries = (0..<count).map { $0 == 0 ? named(1) : named(1, [indexArgument($0 - 1)]) }
            return (entries, integer(7, count - 1))
        }
        let limited = chain(64)
        var decoded = try result(names: names, types: limited.entries, resultFields: limited.root)
        for _ in 1..<64 {
            guard case let .named("fixture/Box", arguments, false) = decoded,
                  arguments.count == 1, let argument = arguments.first else {
                Issue.record("Expected another non-null Box")
                return
            }
            decoded = try #require(argument.type)
        }
        #expect(TypeShape(decoded) == .named("fixture/Box", [], false))
        let excessive = chain(65)
        #expect(throws: JVMClassfileFormatError.self) {
            try result(names: names, types: excessive.entries, resultFields: excessive.root)
        }
    }

    private func result(
        names: [String], types: [[UInt8]] = [], firstNullable: Int? = nil, resultFields: [UInt8]
    ) throws -> JVMKotlinType {
        var table = types.flatMap { message(1, $0) }
        if let firstNullable { table += integer(2, firstNullable) }
        let function = integer(2, 0) + resultFields
        let payload = [UInt8(0), 0] + message(3, function) + message(30, table)
        let raw = String(decoding: payload.map(UInt16.init), as: UTF16.self)
        let annotation = JVMAnnotation(descriptor: "Lkotlin/Metadata;", values: [
            ("k", .constant(.int(2))),
            ("d1", .array([.constant(.string(raw))])),
            ("d2", .array(names.map { .constant(.string($0)) })),
        ])
        let metadata = try #require(try JVMKotlinClassMetadata.read(annotation))
        return try #require(metadata.functions.first?.result)
    }

    private func named(_ name: Int, _ arguments: [[UInt8]] = [], nullable: Bool = false) -> [UInt8] {
        integer(6, name) + arguments.flatMap { $0 } + (nullable ? integer(3, 1) : [])
    }

    private func inlineArgument(_ type: [UInt8]) -> [UInt8] {
        message(2, message(2, type) + integer(3, 999))
    }

    private func indexArgument(_ index: Int, variance: Int = 2) -> [UInt8] {
        message(2, integer(1, variance) + integer(3, index))
    }

    private func message(_ field: Int, _ bytes: [UInt8]) -> [UInt8] {
        varint((field << 3) | 2) + varint(bytes.count) + bytes
    }

    private func integer(_ field: Int, _ value: Int) -> [UInt8] {
        varint(field << 3) + varint(value)
    }

    private func varint(_ value: Int) -> [UInt8] {
        var value = value
        var bytes: [UInt8] = []
        while value >= 128 {
            bytes.append(UInt8(value & 127) | 128)
            value >>= 7
        }
        bytes.append(UInt8(value))
        return bytes
    }

    private indirect enum TypeShape: Equatable {
        struct Argument: Equatable {
            let variance: Int
            let type: TypeShape?
        }

        case named(String, [Argument], Bool)
        case parameter(Int, Bool, Bool)
        case flexible(TypeShape, TypeShape)
        case function([TypeShape], TypeShape, receiver: TypeShape?, nullable: Bool, suspend: Bool,
                      context: [TypeShape], composable: Bool)

        init(_ type: JVMKotlinType) {
            switch type {
            case let .named(name, arguments, nullable):
                self = .named(name, arguments.map { .init(variance: $0.variance, type: $0.type.map(Self.init)) }, nullable)
            case let .parameter(id, nullable, definitelyNotNull):
                self = .parameter(id, nullable, definitelyNotNull)
            case let .flexible(lower, upper):
                self = .flexible(Self(lower), Self(upper))
            case let .function(inputs, result, receiver, nullable, suspend, context, composable):
                self = .function(inputs.map(Self.init), Self(result), receiver: receiver.map(Self.init),
                                 nullable: nullable, suspend: suspend, context: context.map(Self.init), composable: composable)
            }
        }
    }
}

@Suite
struct JVMMetadataMemberSignatureTests {
    @Test(arguments: 0 ... 7)
    func onlyProtectedAndPublicMembersReadExplicitSignatures(visibility: Int) throws {
        let visible = visibility == 2 || visibility == 3
        let descriptor = visible ? signature(descriptorIndex: 2) : message(100, [0])
        let function = field(9, UInt64(visibility << 1)) + field(2, 0) + descriptor

        #expect(try sourceNames(function) == (visible ? ["jvmName()J": "member"] : [:]))
    }

    @Test(arguments: [5, 8, 13])
    func explicitDescriptorTakesPriorityOverReceiverOrSuspendAndSkipsTypeDecoding(marker: Int) throws {
        let function = field(2, 0) + receiverOrSuspend(marker)
            + signature(descriptorIndex: 2)
            + message(30, [0]) + message(6, [0]) + message(3, [0])

        #expect(try sourceNames(function) == ["jvmName()J": "member"])
    }

    @Test(arguments: [5, 8, 13])
    func receiverAndSuspendMembersWithoutExplicitDescriptorSkipReturnTypeDecoding(marker: Int) throws {
        let function = field(2, 0) + receiverOrSuspend(marker) + message(3, [0])

        #expect(try sourceNames(function).isEmpty)
    }

    @Test
    func unresolvedDescriptorFallsBackToTypesAndKeepsExplicitJvmName() throws {
        let intType = field(6, 3)
        let function = field(2, 0) + signature(descriptorIndex: 99)
            + message(6, message(3, intType)) + message(3, intType)

        #expect(try sourceNames(function) == ["jvmName(I)I": "member"])
    }

    @Test
    func fallbackDecodesParameterMessagesBeforeRejectingReceiver() {
        let function = field(2, 0) + receiverOrSuspend(5) + message(6, [0])

        #expect(throws: KlibFormatError.self) { try sourceNames(function) }
    }

    private func sourceNames(_ function: [UInt8]) throws -> [String: String] {
        let strings = ["member", "jvmName", "()J", "kotlin/Int"]
        let nameTable = message(1, field(1, UInt64(strings.count)))
        let payloadBytes = varint(UInt64(nameTable.count)) + nameTable + message(9, function)
        var payload = JVMKotlinMetadataPayload()
        payload.version = [2, 4]
        payload.data1 = [String(decoding: [0] + payloadBytes.map(UInt16.init), as: UTF16.self)]
        payload.data2 = strings
        return try payload.collidingMemberSourceNames(byteLimit: payloadBytes.count)
    }

    private func receiverOrSuspend(_ marker: Int) -> [UInt8] {
        switch marker {
        case 5: message(5, [])
        case 8: field(8, 0)
        default: field(9, 6 | (1 << 13))
        }
    }

    private func signature(descriptorIndex: UInt64) -> [UInt8] {
        message(100, field(1, 1) + field(2, descriptorIndex))
    }

    private func field(_ number: UInt64, _ value: UInt64) -> [UInt8] {
        varint(number << 3) + varint(value)
    }

    private func message(_ number: UInt64, _ bytes: [UInt8]) -> [UInt8] {
        varint((number << 3) | 2) + varint(UInt64(bytes.count)) + bytes
    }

    private func varint(_ value: UInt64) -> [UInt8] {
        if value < 128 { return [UInt8(value)] }
        return [UInt8(value & 127) | 128] + varint(value >> 7)
    }
}

@Suite
struct JVMMetadataStringsTests {
    @Test
    func resolvesSourcesAndOperationsInMetadataOrder() throws {
        let records = [
            integer(2, 8) + bytes(6, Array("xL雪@😀;z".utf8)) + integer(3, 2)
                + bytes(4, [1, 7]) + integer(5, 64) + integer(5, 36),
            integer(1, 2) + integer(2, 1),
            integer(2, 44) + integer(3, 1),
            bytes(4, [0, 1]),
            bytes(6, []),
            integer(3, 1),
            integer(3, 99) + bytes(4, [3, 1]) + bytes(5, varint(65536) + [46]),
        ]
        let strings = [
            "ignored", "ignored", "ignored", "pkg/A$B", "😀", "ignored", "$\u{0301}", "$", "末尾",
        ]
        let nestedSeparator = "$\u{0301}".replacingOccurrences(of: "$", with: ".")
        let expected = ["雪.😀", "kotlin/Nothing", "kotlin/Nothing", "pkg/A.B", "�", "", nestedSeparator, "$", "末尾"]
        let functions = strings.indices.map { index in bytes(9, integer(2, index) + integer(7, 0)) }.flatMap { $0 }
        let classMessage = functions + bytes(30, bytes(1, integer(6, 2)))
        let decoded = try JVMKotlinClassMetadata.read(annotation(records, strings, classMessage))
        let metadata = try #require(decoded)
        #expect(metadata.functions.map(\.name) == expected)
        #expect(metadata.functionIndicesByJVMName["kotlin/Nothing"] == [1, 2])
        #expect(metadata.functionIndicesByJVMName["雪.😀"] == [0])
        #expect(metadata.functionIndicesByJVMName["missing"] == nil)
        for function in metadata.functions {
            guard case .named(let name, _, false) = function.result else {
                Issue.record("expected an indexed result type")
                continue
            }
            #expect(name == "kotlin/Nothing")
        }
    }

    @Test
    func predefinedIndexesTerminateEvenWhenRecordPositionsMatch() throws {
        let records = [integer(2, 1), integer(2, 0), integer(2, 2)]
        let strings = ["zero", "one", "two"]
        let expected = ["kotlin/Nothing", "kotlin/Any", "kotlin/Unit"]
        for index in strings.indices {
            let decoded = try JVMKotlinClassMetadata.read(annotation(records, strings, integer(4, index)))
            let metadata = try #require(decoded)
            #expect(metadata.companion == expected[index])
        }
    }

    @Test(arguments: [[0xC0, 0xAF], [0xED, 0xA0, 0x80], [0xF4, 0x90, 0x80, 0x80], [0xE9, 0x9B]] as [[UInt8]])
    func rejectsInvalidLiteralUTF8EvenWithValidPredefinedIndex(_ invalid: [UInt8]) {
        let record = bytes(6, invalid) + integer(2, 8)
        #expect(throws: JVMClassfileFormatError.self) {
            try JVMKotlinClassMetadata.read(annotation([record], ["fallback"], integer(4, 0)))
        }
    }

    @Test
    func rejectsInvalidRangesAndNameIndexes() {
        let malformed = [
            annotation([integer(1, 0)], ["text"], integer(4, 0)),
            annotation([integer(1, 2)], ["text"], integer(4, 0)),
            annotation([[], []], ["text"], integer(4, 0)),
            annotation([], ["text"], integer(4, 1)),
        ]
        for annotation in malformed {
            #expect(throws: JVMClassfileFormatError.self) {
                try JVMKotlinClassMetadata.read(annotation)
            }
        }
    }

    @Test
    func readsKotlincClassFixture() throws {
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CompilerBackendTests/Fixtures/ImportedComposeMultiDefaultMasks/PanelKt.class")
        var reader = JVMClassReader(bytes: Array(try Data(contentsOf: fixture)))
        let info = try reader.read()
        let annotation = try #require(info.annotations.first { $0.descriptor == "Lkotlin/Metadata;" })
        let decoded = try JVMKotlinClassMetadata.read(annotation)
        let metadata = try #require(decoded)
        let function = try #require(metadata.functions.first { $0.name == "renderTopLevel" })
        #expect(function.jvmName == "renderTopLevel")
        #expect(function.parameters.count == 32)
        #expect(function.parameters.first?.name == "p0")
    }

    private func annotation(_ records: [[UInt8]], _ strings: [String], _ message: [UInt8]) -> JVMAnnotation {
        let table = records.flatMap { bytes(1, $0) }
        let payload = [UInt8(0)] + varint(table.count) + table + message
        let d1 = String(decoding: payload.map(UInt16.init), as: UTF16.self)
        return JVMAnnotation(descriptor: "Lkotlin/Metadata;", values: [
            ("d1", .array([.constant(.string(d1))])),
            ("d2", .array(strings.map { .constant(.string($0)) })),
        ])
    }

    private func integer(_ field: Int, _ value: Int) -> [UInt8] {
        varint(field << 3) + varint(value)
    }

    private func bytes(_ field: Int, _ value: [UInt8]) -> [UInt8] {
        varint((field << 3) | 2) + varint(value.count) + value
    }

    private func varint(_ value: Int) -> [UInt8] {
        var value = value
        var result: [UInt8] = []
        while value >= 128 {
            result.append(UInt8(value & 127) | 128)
            value >>= 7
        }
        result.append(UInt8(value))
        return result
    }
}

@Suite
struct JVMMetadataWireTests {
    @Test(arguments: [[], [0], [1], [2], [3]] as [[Int32]], [0, 1, 2, 4, 5] as [Int32])
    func metadataVersionAndKindGateMalformedClassPreparation(version: [Int32], kind: Int32) throws {
        var payload = JVMKotlinMetadataPayload()
        payload.kind = kind
        payload.version = version
        payload.data1 = [String(decoding: [0, 0x80] as [UInt16], as: UTF16.self)]
        let supported = version.first.map { (1...2).contains($0) } ?? false
        let classQueries: [() throws -> Bool] = [
            { try payload.directSupertypes(byteLimit: 1) == nil }, { try payload.classPropertyCandidates(byteLimit: 1).isEmpty },
            { try payload.classFieldPropertyCandidates(byteLimit: 1).isEmpty }, { try payload.constructorParameterNames(byteLimit: 1).isEmpty },
        ]
        for query in classQueries {
            if supported && kind == 1 { #expect(throws: (any Error).self) { try query() } }
            else { #expect(try query()) }
        }
    }

    @Test(arguments: [
        [0x80],
        Array(repeating: 0x80, count: 9) + [0x02],
        Array(repeating: 0x80, count: 9) + [0x01],
        [0x01],
        [0x00, 0x08, 0x80],
        [0x00, 0x0A] + Array(repeating: 0x80, count: 9) + [0x01],
        [0x00, 0x0A, 0x02, 0x00],
        [0x00, 0x09, 0x00],
        [0x00, 0x0D, 0x00],
        [0x00, 0x0B],
        [0x05, 0x0A, 0x03, 0x22, 0x01, 0x80],
    ] as [[UInt8]])
    func malformedWireRetainsInvalidClassError(_ bytes: [UInt8]) {
        #expect(throws: JVMClassfileFormatError.self) {
            try JVMKotlinClassMetadata.read(annotation(bytes))
        }
    }

    @Test
    func preservesJVMFieldHandlingAcrossSkippedFixedFields() throws {
        let bytes: [UInt8] = [
            0x80, 0x00,
            0x08, 0x2A,
            0x0D, 0, 0, 0, 0,
            0x09, 0, 0, 0, 0, 0, 0, 0, 0,
            0x80, 0x80, 0x80, 0x80, 0x10, 0
        ]
        let decoded = try JVMKotlinClassMetadata.read(annotation(bytes))
        let metadata = try #require(decoded)
        #expect(metadata.classFlags == 42)
    }

    @Test
    func lengthDelimitedCursorMatchesKlibScannerRange() throws {
        let length = 130
        let payload = Array(repeating: UInt8(0xA5), count: length)
        let bytes = [0, 0, 0x0A, 0x82, 0x01] + payload + [0x10, 0x2A]
        let message = bytes[2...]
        let fields = try ProtoFields(message)
        var cursor = ProtoCursor(bytes[3...])
        let consumed = try cursor.readLengthDelimited()
        #expect(fields.wireValues(1) == [.bytes(consumed)])
        guard case .bytes(let scanned) = try #require(fields.wireValues(1).first) else {
            Issue.record("expected a length-delimited field")
            return
        }
        #expect(consumed.startIndex == scanned.startIndex)
        #expect(cursor.position == scanned.endIndex)
        #expect(try cursor.readVarint() == 0x10)
        #expect(try cursor.readVarint() == fields.varint(2))
    }

    private func annotation(_ bytes: [UInt8]) -> JVMAnnotation {
        let data = String(decoding: [0] + bytes.map(UInt16.init), as: UTF16.self)
        return JVMAnnotation(descriptor: "Lkotlin/Metadata;", values: [
            ("d1", .array([.constant(.string(data))])),
            ("d2", .array([.constant(.string("name"))])),
        ])
    }
}
