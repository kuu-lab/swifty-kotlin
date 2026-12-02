#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct WhenCoverageLeanTests {
    @Test func testLeanCoverageMatchesSwiftFiniteSetReference() {
        let domain: [UInt64] = [0, 1, 2]
        for candidateMask in 0 ..< 8 {
            let candidates = domain.enumerated().compactMap { index, value in
                candidateMask & (1 << index) == 0 ? nil : value
            }
            for coveredMask in 0 ..< 8 {
                let covered = domain.enumerated().compactMap { index, value in
                    coveredMask & (1 << index) == 0 ? nil : value
                }
                for hasElse in [false, true] {
                    let expected = hasElse || candidates.allSatisfy(covered.contains)
                    #expect(LeanParser.whenCoverage(
                        candidates: candidates,
                        covered: covered,
                        hasElse: hasElse
                    ) == expected)
                    #expect(LeanParser.whenCoverage(
                        candidates: candidates,
                        covered: covered + covered,
                        hasElse: hasElse
                    ) == expected)
                    let repeatedCandidates = candidates + (candidates.first.map { [$0] } ?? [])
                    #expect(LeanParser.whenCoverage(
                        candidates: repeatedCandidates,
                        covered: covered,
                        hasElse: hasElse
                    ) == expected)
                }
            }
        }

        let encodedSymbol = UInt64(UInt32.max) + 3
        #expect(LeanParser.whenCoverage(
            candidates: [encodedSymbol],
            covered: [encodedSymbol],
            hasElse: false
        ) == true)

        let highBitID = UInt64(1) << 63
        #expect(LeanParser.whenCoverage(
            candidates: [highBitID],
            covered: [highBitID],
            hasElse: false
        ) == true)
        #expect(LeanParser.whenCoverage(
            candidates: [highBitID],
            covered: [0],
            hasElse: false
        ) == false)
        #expect(LeanParser.whenCoverage(
            candidates: [UInt64.max],
            covered: [UInt64.max],
            hasElse: false
        ) == true)
    }

    @Test func testLargeFiniteSetCoverage() {
        let candidates = (0 ..< 4_096).map { UInt64($0) + 3 }
        let start = DispatchTime.now().uptimeNanoseconds
        let result = LeanParser.whenCoverage(
            candidates: candidates,
            covered: candidates,
            hasElse: false
        )
        let elapsed = DispatchTime.now().uptimeNanoseconds - start

        #expect(result == true)
        print("KUU-4812 4096-candidate Lean coverage: \(elapsed / 1_000_000) ms")
        #expect(LeanParser.whenCoverage(
            candidates: candidates,
            covered: Array(candidates.dropLast()),
            hasElse: false
        ) == false)
    }

    @Test func testBooleanWhenHotPathCostIncludesLeanBridgeConversion() {
        let (sema, _, types, _) = makeSemaModule()
        let analyzer = DataFlowAnalyzer()
        let subjectType = types.make(.primitive(.boolean, .nonNull))
        let branches = WhenBranchSummary(
            coveredSymbols: [],
            hasElse: false,
            hasTrueCase: true,
            hasFalseCase: true
        )
        let iterations = 30_000

        func previousSwiftCoverage() -> Bool {
            [DataFlowValue.boolean(true), .boolean(false)].allSatisfy { value in
                switch value {
                case let .boolean(value):
                    return value ? branches.hasTrueCase : branches.hasFalseCase
                case .null, .symbol:
                    return false
                }
            }
        }

        var swiftPasses = 0
        let swiftStart = DispatchTime.now().uptimeNanoseconds
        for _ in 0 ..< iterations {
            if previousSwiftCoverage() { swiftPasses += 1 }
        }
        let swiftElapsed = DispatchTime.now().uptimeNanoseconds - swiftStart

        var leanPasses = 0
        let leanStart = DispatchTime.now().uptimeNanoseconds
        for _ in 0 ..< iterations {
            if analyzer.isWhenExhaustive(subjectType: subjectType, branches: branches, sema: sema) {
                leanPasses += 1
            }
        }
        let leanElapsed = DispatchTime.now().uptimeNanoseconds - leanStart

        #expect(leanPasses == swiftPasses)
        let swiftPerCall = swiftElapsed / UInt64(iterations)
        let leanPerCall = leanElapsed / UInt64(iterations)
        let ratio = Double(leanElapsed) / Double(max(swiftElapsed, 1))
        print(
            "KUU-4812 Boolean when hot path: Swift \(swiftPerCall) ns/call; "
                + "Lean plus Swift conversion \(leanPerCall) ns/call (\(String(format: "%.1fx", ratio)) of Swift)"
        )
    }
}
#endif
