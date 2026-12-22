import Foundation

private struct ExpectedCall: Encodable {
    let name: String
    let receiverParameterCount: Int
    let type: RuntimeABILLVMCallType
}

private struct Fixture: Encodable {
    let snapshot: RuntimeABISnapshot
    let calls: [ExpectedCall]
    let cTypes: [RuntimeABICType]
    let llvmTypes: [RuntimeABILLVMType]
}

@main
private enum RuntimeABISnapshotFixture {
    private enum FixtureError: Error {
        case incorrectCharPredicateEffect(String)
    }

    static func main() throws {
        let arguments = CommandLine.arguments
        if arguments.count == 1 {
            print(RuntimeABISpec.specVersion)
            return
        }
        let layout = RuntimeABITargetLayout(rawValue: Int(arguments[1])!)!
        let snapshot = RuntimeABISnapshot.current(targetLayout: layout)
        let encoder = JSONEncoder()
        let snapshotData = try encoder.encode(snapshot)
        let decoded = try RuntimeABISnapshot.readCurrent(snapshotData, targetLayout: layout)
        precondition(decoded == snapshot)

        // These runtime exports always return a boxed Boolean, with no
        // callback or Kotlin exception channel.
        for name in ["kk_char_isISOControl", "kk_char_isTitleCase"] {
            guard let declaration = decoded.declarations.first(where: { $0.name == name }),
                !declaration.isThrowing,
                declaration.parameters.map(\.type) == [.intptr],
                declaration.returnType == .intptr,
                !declaration.returnsRawBoolean
            else {
                throw FixtureError.incorrectCharPredicateEffect(name)
            }
        }

        let wrongLayout: RuntimeABITargetLayout = layout == .pointer32 ? .pointer64 : .pointer32
        try expectError(.targetLayoutMismatch) {
            try RuntimeABISnapshot.readCurrent(snapshotData, targetLayout: wrongLayout)
        }
        let fields = try JSONSerialization.jsonObject(with: snapshotData) as! [String: Any]
        for (name, value, error) in [
            ("schemaVersion", 2 as Any, RuntimeABIContractError.unsupportedSchema(2)),
            ("specVersion", "stale", .specVersionMismatch(expected: RuntimeABISpec.specVersion, actual: "stale")),
            ("declarations", [] as [String], .declarationMismatch),
        ] {
            let modified = fields.merging([name: value]) { _, new in new }
            let data = try JSONSerialization.data(withJSONObject: modified)
            try expectError(error) {
                try RuntimeABISnapshot.readCurrent(data, targetLayout: layout)
            }
        }

        let calls = try decoded.declarations.map { declaration in
            let receiverParameterCount = switch declaration.name {
            case "__kk_string_normalize_flat", "__kk_string_toInt_radix_flat": 4
            default: 0
            }
            return ExpectedCall(
                name: declaration.name,
                receiverParameterCount: receiverParameterCount,
                type: try declaration.llvmCallType(
                    targetLayout: layout,
                    receiverParameterCount: receiverParameterCount
                )
            )
        }
        let parser = RuntimeABISpec.byName["__kk_string_toInt_radix_flat"]!
        try expectError(.invalidReceiverCount) {
            try parser.llvmCallType(targetLayout: layout, receiverParameterCount: -1)
        }
        try expectError(.invalidParameter("outThrown")) {
            try parser.llvmCallType(targetLayout: layout, receiverParameterCount: parser.parameters.count)
        }
        let normalizer = RuntimeABISpec.byName["__kk_string_normalize_flat"]!
        try expectError(.invalidParameter("outLength")) {
            try normalizer.llvmCallType(targetLayout: layout, receiverParameterCount: 6)
        }
        let cTypes = RuntimeABICType.allCases
        let fixture = Fixture(
            snapshot: snapshot,
            calls: calls,
            cTypes: cTypes,
            llvmTypes: cTypes.map { $0.llvmType(targetLayout: layout) }
        )
        try encoder.encode(fixture).write(to: URL(fileURLWithPath: arguments[2]))
        try RuntimeABISpec.generateCHeader().write(
            to: URL(fileURLWithPath: arguments[3]), atomically: true, encoding: .utf8
        )
    }

    private static func expectError<T>(_ expected: RuntimeABIContractError, _ body: () throws -> T) throws {
        do {
            _ = try body()
            preconditionFailure("Expected \(expected)")
        } catch let error as RuntimeABIContractError where error == expected {
            return
        }
    }
}
