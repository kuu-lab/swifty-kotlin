#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite("Sema.MangledTypeParameterIDsLeanMigration")
struct MangledTypeParameterIDsLeanMigrationTests {
    private func legacyCanonicalize(_ text: String) -> String {
        let bytes = Array(text.utf8)
        var canonicalIndices: [String: Int] = [:]
        var output: [UInt8] = []
        var index = 0
        while index < bytes.count {
            guard bytes[index] == 0x54, index + 1 < bytes.count else {
                output.append(bytes[index])
                index += 1
                continue
            }
            var digitStart = index + 1
            if bytes[digitStart] == 0x2D { digitStart += 1 }
            guard digitStart < bytes.count, (0x30 ... 0x39).contains(bytes[digitStart]) else {
                output.append(bytes[index])
                index += 1
                continue
            }
            var tokenEnd = digitStart + 1
            while tokenEnd < bytes.count, (0x30 ... 0x39).contains(bytes[tokenEnd]) {
                tokenEnd += 1
            }
            let rawID = String(decoding: bytes[(index + 1) ..< tokenEnd], as: UTF8.self)
            let canonicalIndex = canonicalIndices[rawID] ?? {
                let next = canonicalIndices.count
                canonicalIndices[rawID] = next
                return next
            }()
            output.append(0x54)
            output.append(contentsOf: String(canonicalIndex).utf8)
            index = tokenEnd
        }
        return String(decoding: output, as: UTF8.self)
    }

    @Test
    func canonicalizationMatchesLegacyForRequiredSpellings() throws {
        let inputs = [
            "", "T", "T-", "T0", "T1/T2/T1", "T-2,T2,T-2",
            "T01,T1,T01", "T00000000000000000000001/T1",
            "name9T12xT12", "plain9name", "TT7", "abcT7defT7ghi",
            "T9,T-3,T01,T9", "T-0,T0,T-00", "xT1yT2zT1", "αT7βT7",
            "RLkotlinx.coroutines.CancellableContinuation<T22804>;",
        ]
        for input in inputs {
            let bytes = Array(input.utf8)
            let leanBytes = try #require(LeanParser.canonicalizeMangledTypeParameterIDs(bytes))
            let lean = String(decoding: leanBytes, as: UTF8.self)
            #expect(lean == legacyCanonicalize(input))
            #expect(canonicalizeMangledTypeParameterIDs(input) == legacyCanonicalize(input))
        }
    }

    @Test
    func canonicalizationIsOrderPreservingAndIdempotent() {
        let input = "prefixT9middleT-3tailT01endT9suffix"
        let once = canonicalizeMangledTypeParameterIDs(input)
        #expect(once == "prefixT0middleT1tailT2endT0suffix")
        #expect(canonicalizeMangledTypeParameterIDs(once) == once)
    }

    @Test
    func rebasedLibrarySignaturesMatchAndDistinctOverloadsDoNot() {
        let metadata = "F2<RLkotlinx.coroutines.CancellableContinuation<T22804>;,T22813,F3<Lkotlin.Throwable;,T22813,Lkotlin.coroutines.CoroutineContext;,U>,U>"
        let imported = "F2<RLkotlinx.coroutines.CancellableContinuation<T-1022804>;,T-1022813,F3<Lkotlin.Throwable;,T-1022813,Lkotlin.coroutines.CoroutineContext;,U>,U>"
        let other = "F2<RLkotlinx.coroutines.CancellableContinuation<T-1022804>;,T-1022804,Q<F1<Lkotlin.Throwable;,U>>,U>"
        #expect(canonicalizeMangledTypeParameterIDs(metadata) == canonicalizeMangledTypeParameterIDs(imported))
        #expect(canonicalizeMangledTypeParameterIDs(imported) != canonicalizeMangledTypeParameterIDs(other))
    }
}
#endif
