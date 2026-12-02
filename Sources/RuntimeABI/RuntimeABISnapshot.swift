import Foundation

public enum RuntimeABITargetLayout: Int, Codable, Sendable {
    case pointer32 = 32
    case pointer64 = 64
}

public enum RuntimeABIContractError: Error, Equatable, Sendable {
    case unsupportedSchema(Int)
    case specVersionMismatch(expected: String, actual: String)
    case targetLayoutMismatch
    case declarationMismatch
    case invalidReceiverCount
    case invalidParameter(String)
}

// Shared with ParserProofs.Contracts.RuntimeABISnapshot. Width describes the
// target's default address space and intptr_t. The producer supplies it.
public struct RuntimeABISnapshot: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let specVersion: String
    public let targetLayout: RuntimeABITargetLayout
    public let declarations: [RuntimeABIFunctionSpec]

    public static func current(targetLayout: RuntimeABITargetLayout) -> Self {
        Self(
            schemaVersion: currentSchemaVersion,
            specVersion: RuntimeABISpec.specVersion,
            targetLayout: targetLayout,
            declarations: RuntimeABISpec.allFunctions
        )
    }

    public static func readCurrent(_ data: Data, targetLayout: RuntimeABITargetLayout) throws -> Self {
        let decoder = JSONDecoder()
        let version = try decoder.decode(Version.self, from: data)
        guard version.schemaVersion == currentSchemaVersion else {
            throw RuntimeABIContractError.unsupportedSchema(version.schemaVersion)
        }
        guard version.specVersion == RuntimeABISpec.specVersion else {
            throw RuntimeABIContractError.specVersionMismatch(
                expected: RuntimeABISpec.specVersion, actual: version.specVersion
            )
        }
        let snapshot = try decoder.decode(Self.self, from: data)
        guard snapshot.targetLayout == targetLayout else {
            throw RuntimeABIContractError.targetLayoutMismatch
        }
        guard snapshot.declarations == RuntimeABISpec.allFunctions else {
            throw RuntimeABIContractError.declarationMismatch
        }
        return snapshot
    }

    private struct Version: Decodable {
        let schemaVersion: Int
        let specVersion: String
    }
}
