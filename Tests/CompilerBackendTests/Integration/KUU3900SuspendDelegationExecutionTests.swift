@testable import CompilerCore
import TestStdlibCache
import Testing

@Suite(.serialized)
struct KUU3900SuspendDelegationExecutionTests {
    @Test
    func suspendCallThroughInterfaceDelegationDeliversResult() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlin(
            try diffCaseSource("kuu_3900_suspend_by_delegation.kt", file: #filePath),
            expectedOutput: "foo delivered: false OK\nbar delivered: false SYNC\n",
            moduleName: "KUU3900SuspendByDelegation",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0
        )
    }
}
