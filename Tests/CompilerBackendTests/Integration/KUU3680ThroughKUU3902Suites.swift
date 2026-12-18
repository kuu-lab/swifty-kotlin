@testable import CompilerCore
import TestStdlibCache
import Testing

@Suite(.serialized)
struct KUU3680ContextOperatorCrashRegressionTests {
    @Test
    func contextualMemberExtensionDefaultArgumentRuns() throws {
        try compileAndRunKotlin(
            """
            @file:OptIn(kotlin.ExperimentalContextParameters::class)

            class Context; class Extended
            class Containing {
                context(_: Context) fun Extended.foo(obj: Any? = null) {}
            }
            fun main() {
                with(Containing()) { with(Context()) { Extended().foo(); println("OK") } }
            }
            """,
            expectedOutput: "OK\n",
            moduleName: "KUU3680ContextMemberExtensionDefault"
        )
    }

    @Test
    func contextualIncReceivesItsReceiverDuringPostfixIncrement() throws {
        try compileAndRunKotlin(
            """
            @file:OptIn(kotlin.ExperimentalContextParameters::class)

            class C(var i: Int)
            context(c: Int)
            operator fun C.inc() = C(i + 1)
            fun main() {
                var b = C(0)
                with(9) { b++ }
                println(b.i)
            }
            """,
            expectedOutput: "1\n",
            moduleName: "KUU3680ContextIncOperator"
        )
    }
}

@Suite(.serialized)
struct KUU3900SuspendDelegationExecutionTests {
    @Test
    func suspendCallThroughInterfaceDelegationDeliversResult() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlin(
            try diffCaseSource("kuu_3900_suspend_by_delegation.kt", file: #filePath),
            expectedOutput: "foo delivered: false OK\nbar delivered: false SYNC\n",
            moduleName: "KUU3900SuspendByDelegation",
            allowDefaultStdlibLibrary: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization))
        )
    }
}

@Suite(.serialized)
struct KUU3902BoxedValueClassToStringTests {
    @Test(arguments: [false, true])
    func erasedAndNullableValueClassToStringUnwrapsBoxedReceiver(fromArtifact: Bool) throws {
        try assertBoxedValueClassToStringOutput(fromArtifact: fromArtifact, optimization: .O0)
    }

    func checkOptimizedValueClassToStringUnwrapsBoxedReceiverWithStdlibArtifact() throws {
        try assertBoxedValueClassToStringOutput(fromArtifact: true, optimization: .O2)
    }

    private func assertBoxedValueClassToStringOutput(
        fromArtifact: Bool,
        optimization: OptimizationLevel
    ) throws {
        if fromArtifact {
            TestStdlibCache.shared.prepare()
        }
        try compileAndRunKotlin(
            try diffCaseSource("kuu_3902_boxed_value_class_tostring.kt", file: #filePath),
            expectedOutput: "IC(s=OK)\nII(i=42)\nS(s=str)\nN(x=nullable)\nN(x=null)\nR(c=H(h))\nD(d=1.5)\nW<w>\nIC(s=direct)\nII(i=7)\nS(s=ds)\nN(x=dn)\nR(c=H(dh))\nD(d=2.5)\nIC(s=nullable-slot)\ninterp: IC(s=nullable-slot)\nconcat: IC(s=nullable-slot)\nIC(s=nullable-slot)\nII(i=9)\ni2: II(i=9)\nII(i=9)\nS(s=ns)\nN(x=nn)\nN(x=null)\nR(c=H(rh))\nDC(v=IC(s=nullable-slot))\nD(d=3.5)\nnull\nnull\n[IC(s=nullable-slot)]\n[IC(s=e)]\nOK\nnullable-slot\ntrue\n",
            moduleName: "KUU3902BoxedValueClassToString",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: optimization,
            expectedStderr: ""
        )
    }
}
