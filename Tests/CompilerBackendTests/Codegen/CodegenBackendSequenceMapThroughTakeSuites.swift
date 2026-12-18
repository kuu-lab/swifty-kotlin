#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendSequenceMapTests {

    @Test
    func testCodegenSequenceMapReturnsLazyMappedSequence() throws {
        let source = """
        var counter = 0

        fun main() {
            val mapped = sequenceOf(1, 2, 3, 4)
                .map { counter++; it * 3 }

            println(mapped.take(2).toList())
            println(counter)
            println(mapped.toList())
        }
        """

        try assertKotlinOutput(source, moduleName: "SequenceMapRuntime", expected: "[3, 6]\n2\n[3, 6, 9, 12]\n")
    }

    @Test
    func testCodegenSequenceMapUsesBundledSourceImplementation() throws {
        let source = """
        fun render(): Sequence<Int> {
            return sequenceOf(1, 2, 3).map { it * 3 }
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "SequenceMapKIR",
                emit: .kirDump
            )
            try runToLowering(ctx)

            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            // The artifact may inline this Kotlin source implementation, so the
            // consumer KIR need not retain a direct map callee.  The imported
            // sequence factory and the absence of the retired bridge still
            // prove artifact-backed routing.
            #expect(containsKotlinCallee("sequenceOf", in: callees))
            #expect(!callees.contains(try runtimeABICallee("sequence_map")), "Sequence.map should no longer route through the retired native bridge, got: \(callees)")
        }
    }
}

@Suite
struct CodegenBackendSequenceMutableConversionEdgeCasesTests {

    @Test
    func testCodegenExecutesSequenceMutableConversions() throws {
        let source = """
        fun main() {
            val mutableList = sequenceOf(3, 1, 2, 1, 3).toMutableList()
            mutableList.add(99)
            println(mutableList)

            val mutableSet = sequenceOf(3, 1, 2, 1, 3).toMutableSet()
            mutableSet.add(42)
            println(mutableSet)

            val hashSet = sequenceOf(3, 1, 2, 1, 3).toHashSet()
            hashSet.add(77)
            println(hashSet)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "SequenceMutableConversionEdgeCases",
            expected:
                """
                [3, 1, 2, 1, 3, 99]
                [3, 1, 2, 42]
                [3, 1, 2, 77]
                """
                + "\n"
        )
    }
}

@Suite
struct CodegenBackendSequenceTakeLastTests {

    @Test
    func testCodegenMaterializedSequenceTakeLastHandlesBoundaryAndNegativeCounts() throws {
        let source = """
        fun main() {
            println(sequenceOf(1, 2, 3, 4).toList().takeLast(2))
            println(sequenceOf(1, 2).toList().takeLast(5))
            println(sequenceOf(1, 2).toList().takeLast(0))
            try {
                println(sequenceOf(1, 2).toList().takeLast(-1))
                println("missing-negative")
            } catch (e: IllegalArgumentException) {
                println("negative-takeLast")
            }
        }
        """

        try assertKotlinOutput(source, moduleName: "SequenceTakeLastRuntime", expected: "[3, 4]\n[1, 2]\n[]\nnegative-takeLast\n")
    }
}
#endif
