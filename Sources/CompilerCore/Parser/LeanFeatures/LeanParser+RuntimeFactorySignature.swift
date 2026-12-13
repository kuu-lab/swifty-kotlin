import Foundation
import RuntimeABI

extension LeanParser {
    static func runtimeFactorySignatureMatches(
        functionParameters: [Bool],
        abiParameters: [RuntimeABIParameter]
    ) -> Bool {
        var words = functionParameters.map { UInt64($0 ? 1 : 0) }
        for parameter in abiParameters {
            let kind: UInt64 = switch parameter.type {
            case .intptr: 1
            case .nullableConstUInt8Pointer: 2
            default: 0
            }
            let name = parameter.name.precomposedStringWithCanonicalMapping.utf8
            words.append(kind)
            words.append(UInt64(name.count))
            words.append(contentsOf: name.map(UInt64.init))
        }
        guard let result = runScan(RuntimeFactorySignatureInput(
            words: words,
            logicalCount: UInt64(functionParameters.count)
        )), result.valid else {
            preconditionFailure("Lean runtime factory signature matcher rejected its input")
        }
        return result.isMatch
    }
}
