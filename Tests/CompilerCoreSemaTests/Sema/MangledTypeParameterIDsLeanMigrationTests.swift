#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite("Sema.MangledTypeParameterIDsLeanMigration")
struct MangledTypeParameterIDsLeanMigrationTests {
    @Test
    func canonicalizationPreservesRequiredSpellings() {
        let examples = [
            ("", ""),
            ("T", "T"),
            ("T-", "T-"),
            ("T0", "T0"),
            ("T1/T2/T1", "T0/T1/T0"),
            ("T-2,T2,T-2", "T0,T1,T0"),
            ("T01,T1,T01", "T0,T1,T0"),
            ("T00000000000000000000001/T1", "T0/T1"),
            ("name9T12xT12", "name9T0xT0"),
            ("plain9name", "plain9name"),
            ("TT7", "TT0"),
            ("abcT7defT7ghi", "abcT0defT0ghi"),
            ("T9,T-3,T01,T9", "T0,T1,T2,T0"),
            ("T-0,T0,T-00", "T0,T1,T2"),
            ("xT1yT2zT1", "xT0yT1zT0"),
            ("αT7βT7", "αT0βT0"),
            ("e\u{301}T-2éT-2型T９", "e\u{301}T0éT0型T９"),
            ("RLkotlinx.coroutines.CancellableContinuation<T22804>;", "RLkotlinx.coroutines.CancellableContinuation<T0>;"),
        ]
        for (input, expected) in examples {
            #expect(Array(canonicalizeMangledTypeParameterIDs(input).utf8) == Array(expected.utf8), "\(input)")
        }
    }

    @Test
    func longSignatureCanGrowBeyondScanSlack() {
        let firstIDs = (10 ..< 22).map { "T\($0)," }.joined()
        let canonicalFirstIDs = (0 ..< 12).map { "T\($0)," }.joined()
        let signature = "L型;<" + firstIDs + String(repeating: "T9,", count: 2_048) + "T-1>"
        let expected = "L型;<" + canonicalFirstIDs + String(repeating: "T12,", count: 2_048) + "T13>"

        #expect(Array(canonicalizeMangledTypeParameterIDs(signature).utf8) == Array(expected.utf8))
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
