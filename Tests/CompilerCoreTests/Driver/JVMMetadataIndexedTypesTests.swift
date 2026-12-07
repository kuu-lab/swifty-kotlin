@testable import CompilerCore
import Testing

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
            #expect(throws: JVMClassReader.Invalid.self) {
                try result(names: names, types: types, resultFields: integer(7, 0))
            }
        }
        #expect(throws: JVMClassReader.Invalid.self) {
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
        #expect(throws: JVMClassReader.Invalid.self) {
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
