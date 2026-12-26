#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import RuntimeABI
import Testing

@Suite
struct CodegenBackendMathOverloadEdgeCasesTests {

    @Test
    func testCodegenMathExtensionPropertiesLowerToSourceBackedAccessors() throws {
        let source = """
        import kotlin.math.*

        fun main() {
            val i: Int = -7
            val l: Long = -9L
            val f: Float = -3.5f
            val d: Double = -4.5
            val oneF: Float = 1.0f
            val oneD: Double = 1.0
            val ai: Int = i.absoluteValue
            val al: Long = l.absoluteValue
            val af: Float = f.absoluteValue
            val ad: Double = d.absoluteValue
            val si: Int = i.sign
            val sl: Int = l.sign
            val sf: Float = f.sign
            val sd: Double = d.sign
            val uf: Float = oneF.ulp
            val ud: Double = oneD.ulp
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "MathExtensionProperties",
                emit: .kirDump
            )
            try runToLowering(ctx)

            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
            let calls = extractCalleesWithArgumentCounts(from: body, interner: ctx.interner)
            try expectDeclaredRuntimeCalls(in: body, ctx: ctx)

            // Property accessors in the artifact are called by their JVM-style
            // `get` entry name rather than the Kotlin property name.  The
            // source has ten math property reads, each with one receiver.
            let artifactAccessors = calls.filter { $0.0 == "get" && $0.1 == 1 }
            #expect(
                artifactAccessors.count == 10,
                "Expected ten imported math property accessors, got \(calls)"
            )

            for extensionHelper in [
                "absoluteValue",
                "sign",
                "ulp",
            ] {
                #expect(
                    !calls.contains(where: { $0 == extensionHelper && $1 == 0 }),
                    "Extension property helper \(extensionHelper) must not be emitted as a top-level initializer"
                )
            }

            #expect(
                Set(RuntimeABISpec.mathFunctions.map(\.name)).isDisjoint(with: calls.map(\.0)),
                "Math property accessors must remain Kotlin-source backed, got \(calls)"
            )
        }
    }

    @Test
    func testCodegenMathMinMaxOverloadsLowerToSourceBackedCalls() throws {
        let source = """
        import kotlin.math.*

        fun sample(
            d1: Double, d2: Double,
            f1: Float, f2: Float,
            i1: Int, i2: Int,
            l1: Long, l2: Long,
            ui1: UInt, ui2: UInt,
            ul1: ULong, ul2: ULong
        ) {
            val maxD = max(d1, d2)
            val maxF = max(f1, f2)
            val maxI = max(i1, i2)
            val maxL = max(l1, l2)
            val maxUI = max(ui1, ui2)
            val maxUL = max(ul1, ul2)
            val minD = min(d1, d2)
            val minF = min(f1, f2)
            val minI = min(i1, i2)
            val minL = min(l1, l2)
            val minUI = min(ui1, ui2)
            val minUL = min(ul1, ul2)
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "MathMinMaxOverloads",
                emit: .kirDump
            )
            try runToLowering(ctx)

            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "sample", in: module, interner: ctx.interner)
            let calls = extractCalleesWithArgumentCounts(from: body, interner: ctx.interner)
            try expectDeclaredRuntimeCalls(in: body, ctx: ctx)

            for expected in ["max", "min"] {
                #expect(
                    calls.filter { isKotlinCallee($0, named: expected) && $1 == 2 }.count == 6,
                    "Expected six source-backed \(expected) overload calls, got \(calls)"
                )
            }

            #expect(
                Set(RuntimeABISpec.mathFunctions.map(\.name)).isDisjoint(with: calls.map(\.0)),
                "min/max are Kotlin-source backed and must not call __kk_math_* helpers, got \(calls)"
            )
        }
    }

    @Test
    func testCodegenMathSignedZeroSymmetryFunctionsLowerToRuntimeHelpers() throws {
        let source = """
        import kotlin.math.*

        fun sample(d: Double, f: Float) {
            val a2d = atan2(d, d)
            val a2f = atan2(f, f)
            val cbrtD = cbrt(d)
            val cbrtF = cbrt(f)
            val sinhD = sinh(d)
            val sinhF = sinh(f)
            val coshD = cosh(d)
            val coshF = cosh(f)
            val tanhD = tanh(d)
            val tanhF = tanh(f)
            val atanhD = atanh(d)
            val atanhF = atanh(f)
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "MathSignedZeroSymmetry",
                emit: .kirDump
            )
            try runToLowering(ctx)

            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "sample", in: module, interner: ctx.interner)
            let calls = extractCallees(from: body, interner: ctx.interner)
            try expectDeclaredRuntimeCalls(in: body, ctx: ctx)

            for sourceFunction in [
                "atan2", "cbrt", "sinh", "cosh", "tanh", "atanh",
            ] {
                #expect(
                    calls.contains(where: { isKotlinCallee($0, named: sourceFunction) }),
                    "Expected the consumer call to remain source-backed as \(sourceFunction), got \(calls)"
                )
            }

            #expect(
                Set(RuntimeABISpec.mathFunctions.map(\.name)).isDisjoint(with: calls),
                "Consumer calls must use source-backed math declarations, got \(calls)"
            )
        }
    }

    @Test
    func testCodegenRemainingFloatingMathOverloadsLowerToRuntimeHelpers() throws {
        let source = """
        import kotlin.math.*

        fun sample(d: Double, f: Float, i: Int) {
            val ieeeD = d.IEEErem(d)
            val ieeeF = f.IEEErem(f)
            val nextD = d.nextTowards(d)
            val nextF = f.nextTowards(f)
            val powF = f.pow(f)
            val powDI = d.pow(i)
            val powFI = f.pow(i)
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "MathRemainingFloatingOverloads",
                emit: .kirDump
            )
            try runToLowering(ctx)

            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "sample", in: module, interner: ctx.interner)
            let calls = extractCalleesWithArgumentCounts(from: body, interner: ctx.interner)
            try expectDeclaredRuntimeCalls(in: body, ctx: ctx)

            for sourceFunction in ["IEEErem", "nextTowards", "pow"] {
                #expect(
                    calls.contains(where: { isKotlinCallee($0.0, named: sourceFunction) && $0.1 == 2 }),
                    "Expected the consumer call to remain source-backed as \(sourceFunction), got \(calls)"
                )
            }

            #expect(
                Set(RuntimeABISpec.mathFunctions.map(\.name)).isDisjoint(with: calls.map(\.0)),
                "Consumer calls must use source-backed math declarations, got \(calls)"
            )
        }
    }

    @Test
    func testCodegenFQNMathCallsLowerLikeImportedCalls() throws {
        let source = """
        fun sample(i: Int, d: Double) {
            val absI = kotlin.math.abs(i)
            val absD = kotlin.math.abs(d)
            val sqrtD = kotlin.math.sqrt(d)
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "FQNMathCalls",
                emit: .kirDump
            )
            try runToLowering(ctx)

            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "sample", in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            try expectDeclaredRuntimeCalls(in: body, ctx: ctx)

            #expect(
                callees.filter { isKotlinCallee($0, named: "abs") }.count == 2,
                "FQN abs(Int)/abs(Double) must lower to the Kotlin-source abs, got \(callees)"
            )
            #expect(containsKotlinCallee("sqrt", in: callees), "FQN sqrt(Double) must lower to the stdlib artifact, got \(callees)")
            #expect(
                Set(RuntimeABISpec.mathFunctions.map(\.name)).isDisjoint(with: callees),
                "FQN consumer calls must not bypass source-backed math declarations, got \(callees)"
            )
        }
    }

}

@Suite
struct CodegenBackendMathRuntimeEdgeCasesTests {

    @Test
    func testCodegenCompilesMathPowFloatingSpecialCases() throws {
        let source = """
        import kotlin.math.*

        fun main() {
            println((-2.0).pow(0.5).isNaN())
            println((-2.0f).pow(0.5f).isNaN())

            println((-1.0).pow(Double.POSITIVE_INFINITY) == 1.0)
            println((-1.0).pow(Double.NEGATIVE_INFINITY) == 1.0)
            println((-1.0f).pow(Float.POSITIVE_INFINITY) == 1.0f)
            println((-1.0f).pow(Float.NEGATIVE_INFINITY) == 1.0f)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "MathPowFloatingSpecialCases",
            expected:
                """
                true
                true
                true
                true
                true
                true
                """
                + "\n"
        )
    }
}
#endif
