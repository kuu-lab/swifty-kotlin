#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func collectionAggregatePlannerRetainsEveryValidatedResultField() throws {
        var facts = JVMCollectionAggregateFacts(
            operation: .sum, expressionOwner: .iterable, projection: .invariant,
            elementType: .int, elementNullability: .nonNull, primitiveNullability: .nonNull
        )
        let sum = try #require(LeanJVMCollectionAggregatePlanner.plan(facts))
        #expect(sum == JVMCollectionAggregatePlan(
            selection: .numericAggregate, elementType: .int, accumulatorType: .int,
            usesCounter: false, emptyAverageIsNaN: false, rejection: .none, callbackRejected: false
        ))

        facts.operation = .average
        facts.elementType = .long
        let average = try #require(LeanJVMCollectionAggregatePlanner.plan(facts))
        #expect(average == JVMCollectionAggregatePlan(
            selection: .numericAggregate, elementType: .long, accumulatorType: .double,
            usesCounter: true, emptyAverageIsNaN: true, rejection: .none, callbackRejected: false
        ))

        facts.projection = .input
        let rejected = try #require(LeanJVMCollectionAggregatePlanner.plan(facts))
        #expect(rejected == JVMCollectionAggregatePlan(
            selection: .none, elementType: nil, accumulatorType: nil,
            usesCounter: false, emptyAverageIsNaN: false, rejection: .rejectedProjection, callbackRejected: false
        ))

        let reduce = try #require(LeanJVMCollectionAggregatePlanner.plan(
            JVMCollectionAggregateFacts(
                operation: .runningReduce, typeOwner: .iterable, argumentCount: 1, callbackShape: .otherArity
            )
        ))
        #expect(reduce == JVMCollectionAggregatePlan(
            selection: .runningReduce, elementType: nil, accumulatorType: nil,
            usesCounter: false, emptyAverageIsNaN: false, rejection: .none, callbackRejected: true
        ))
    }

    @Test
    func sequenceAggregatesUseLeanPlansAndMatchKotlin() throws {
        let mode: EmitMode = .jvmClass
        let runtime = try m11Runtime()
        try withWorkspace { root in
            let source = #"""
            fun main() {
                println(sequenceOf(1.toByte(), 2.toByte()).sum())
                println(sequenceOf(4.toShort(), 5.toShort()).sum())
                println(sequenceOf(10, 20).sum())
                println(sequenceOf(30L, 40L).sum())
                println(sequenceOf(1.25f, 4.25f).sum())
                println(sequenceOf(1.25, 2.75).sum())
                println(sequenceOf(2L, 4L).average())
                println(sequenceOf<Int>().sum())
                println(sequenceOf<Double>().average().isNaN())
            }
            """#
            let compilation = try compile(
                source,
                root: root,
                mode: .jvmClass
            )
            #expect(compilation.0 == 0, "\(compilation.1.map(\.message))")

            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let calls = try javap(["-classpath", artifact, "-c", "HelloKt"])
            try #require(calls.exitCode == 0, "\(calls.stderr)")
            for (type, result) in [
                ("Byte", "I"), ("Short", "I"), ("Int", "I"),
                ("Long", "J"), ("Float", "F"), ("Double", "D"),
            ] {
                let method = "kotlin/sequences/SequencesKt.sumOf\(type):(Lkotlin/sequences/Sequence;)\(result)"
                #expect(calls.stdout.contains(method), "missing \(method)")
            }
            let candidate = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
            #expect(candidate.exitCode == 0, "\(candidate.stderr)")
            #expect(candidate.stdout == "3\n9\n30\n70\n5.5\n4.0\n3.0\n0\ntrue\n")
            #expect(candidate.stderr.isEmpty)

            let referenceCompile = try jvmTool(
                "kotlinc",
                ["hello.kt", "-cp", runtime, "-d", "reference.jar"],
                root: root
            )
            try #require(referenceCompile.exitCode == 0, "\(referenceCompile.stderr)")
            let reference = try java([
                "-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime,
                "HelloKt",
            ])
            #expect(reference.exitCode == 0, "\(reference.stderr)")
            #expect(candidate.stdout == reference.stdout)
            #expect(reference.stderr.isEmpty)
        }

        try withWorkspace { root in
            let invalid = try compile(
                "fun main() { println(sequenceOf(\"not numeric\").sum()) }",
                root: root,
                mode: .jvmClass
            )
            #expect(invalid.0 != 0)
            #expect(invalid.1.contains { $0.code == "KSWIFTK-SEMA-0024" })
        }
    }
}
#endif
