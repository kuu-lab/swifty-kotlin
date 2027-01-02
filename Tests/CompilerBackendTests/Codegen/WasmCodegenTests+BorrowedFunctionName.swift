@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func functionNameQueryStopsAtTheFirstApplicableSuffix() throws {
        let scan = try #require(WasmFunctionNameScan(resolve: LeanParser.resolveFeatureSymbol))
        typealias Kind = WasmFunctionNameScan.Kind
        var queries: [Kind] = []
        var offsets: [UInt64] = []
        let result = scan.call(endOffset: 19) { kind, offset in
            queries.append(kind)
            offsets.append(offset)
            switch kind {
            case .namespaceSeparator: return 11
            case .syntheticIDSuffix: return 7
            default: return nil
            }
        }
        #expect(result == 7)
        #expect(queries == [.namespaceSeparator, .syntheticIDSuffix])
        #expect(offsets == [19, 11])

        queries.removeAll()
        offsets.removeAll()
        let limit = UInt64.max - 1
        let missing = scan.call(endOffset: limit) { kind, offset in
            queries.append(kind)
            offsets.append(offset)
            return nil
        }
        #expect(missing == limit)
        #expect(queries == [.namespaceSeparator, .syntheticIDSuffix, .syntheticPrefix, .numberSuffix])
        #expect(offsets == Array(repeating: limit, count: 4))
    }
}
