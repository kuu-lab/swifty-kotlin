struct LeanJVMJavaToKotlinClassMap {
    struct Tags: OptionSet {
        let rawValue: UInt64
        static let mapped = Tags(rawValue: 1)
        static let javaLangException = Tags(rawValue: 2)
        static let supertypeBlocked = Tags(rawValue: 4)
        static let supertypeRequiresCovered = Tags(rawValue: 8)
        static let void = Tags(rawValue: 16)
    }

    enum Column: UInt64 {
        case mappedType = 0
        case reference = 1
        case supertype = 2
        case signatureBase = 3
        case annotation = 4
        case primitive = 5
        case primitiveArray = 6
    }

    struct Row {
        let tags: Tags
        fileprivate let columns: [UInt64: String]

        subscript(column: Column) -> String? { columns[column.rawValue] }
    }

    enum Supertype: Equatable {
        case blocked
        case fixed(String)
        case whenCovered(String)
    }

    let classes: [String: Row]
    let descriptors: [String: Row]
    let mappedTypes: [String: String]
    let referenceTypes: [String: String]
    let mappedExceptions: [String: String]
    let javaLangExceptions: Set<String>
    let supertypes: [String: Supertype]
    let signatureBases: [String: String]
    let annotationTypes: [String: String]
    let primitiveTypes: [String: String]
    let primitiveArrayTypes: [String: String]
    let primitiveArraysOfKotlinTypes: [String: String]
    let primitiveArrayElements: [String: JVMValueType]

    static let shared = LeanJVMJavaToKotlinClassMap(
        words: requireLeanResult(LeanParser.runScan(JVMJavaToKotlinClassMapInput(bytes: []), capacityBoost: 1 << 14)).words
    )

    init(words: [UInt64]) {
        var reader = Reader(bytes: Self.unpack(words))
        var classes: [String: Row] = [:]
        var descriptors: [String: Row] = [:]
        for _ in 0 ..< reader.word() {
            let kind = reader.word()
            let name = reader.string()
            let tags = Tags(rawValue: reader.word())
            var columns: [UInt64: String] = [:]
            for _ in 0 ..< reader.word() {
                let column = reader.word()
                columns[column] = reader.string()
            }
            let row = Row(tags: tags, columns: columns)
            switch kind {
            case 0: classes[name] = row
            case 1: descriptors[name] = row
            default: preconditionFailure("Unknown Java-to-Kotlin class map row kind \(kind)")
            }
        }
        precondition(reader.isAtEnd, "Trailing bytes in the Java-to-Kotlin class map")
        self.classes = classes
        self.descriptors = descriptors
        mappedTypes = classes.compactMapValues { $0[.mappedType] }
        referenceTypes = classes.compactMapValues { $0[.reference] }
        mappedExceptions = classes.compactMapValues { $0.tags.contains(.javaLangException) ? $0[.mappedType] : nil }
        javaLangExceptions = Set(classes.filter { $0.value.tags.contains(.javaLangException) }.keys)
        supertypes = classes.compactMapValues { row in
            if row.tags.contains(.supertypeBlocked) { return .blocked }
            guard let kotlin = row[.supertype] else { return nil }
            return row.tags.contains(.supertypeRequiresCovered) ? .whenCovered(kotlin) : .fixed(kotlin)
        }
        signatureBases = classes.compactMapValues { $0[.signatureBase] }
        annotationTypes = classes.compactMapValues { $0[.annotation] }
        primitiveTypes = descriptors.compactMapValues { $0[.primitive] }
        primitiveArrayTypes = descriptors.compactMapValues { $0[.primitiveArray] }
        primitiveArraysOfKotlinTypes = Dictionary(uniqueKeysWithValues: descriptors.values.compactMap { row in
            row[.primitive].flatMap { kotlin in row[.primitiveArray].map { (kotlin, $0) } }
        })
        primitiveArrayElements = Dictionary(uniqueKeysWithValues: descriptors.compactMap { descriptor, row in
            guard let array = row[.primitiveArray], array.hasPrefix("kotlin."),
                  let element = try? JVMDescriptor.parse("()" + descriptor).1
            else { return nil }
            return (String(array.dropFirst("kotlin.".count)), element)
        })
    }

    private static func unpack(_ words: [UInt64]) -> [UInt8] {
        guard let countWord = words.first, countWord <= UInt64(Int.max),
              words.count == 1 + (Int(countWord) + 7) / 8
        else { preconditionFailure("Malformed Java-to-Kotlin class map") }
        let count = Int(countWord)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(count)
        for index in 0 ..< count {
            bytes.append(UInt8(truncatingIfNeeded: words[1 + index / 8] >> UInt64((index % 8) * 8)))
        }
        return bytes
    }

    private struct Reader {
        let bytes: [UInt8]
        var offset = 0

        var isAtEnd: Bool { offset == bytes.count }

        mutating func word() -> UInt64 {
            precondition(offset + 8 <= bytes.count, "Truncated Java-to-Kotlin class map")
            var value: UInt64 = 0
            for index in 0 ..< 8 {
                value |= UInt64(bytes[offset + index]) << UInt64(index * 8)
            }
            offset += 8
            return value
        }

        mutating func string() -> String {
            let count = Int(word())
            precondition(offset + count <= bytes.count, "Truncated Java-to-Kotlin class map")
            defer { offset += count }
            return String(decoding: bytes[offset ..< offset + count], as: UTF8.self)
        }
    }
}
