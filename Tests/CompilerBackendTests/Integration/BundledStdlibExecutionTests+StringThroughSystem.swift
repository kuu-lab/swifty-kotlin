#if canImport(Testing)
@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testStringToCharArrayDestination(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            private fun codesOf(array: CharArray): String {
                val sb = StringBuilder()
                var index = 0
                while (index < array.size) {
                    if (index > 0) sb.append(',')
                    sb.append(array[index].code)
                    index++
                }
                return sb.toString()
            }

            fun main() {
                val dest = CharArray(5)
                val returned = "abc".toCharArray(dest, 1)
                println(codesOf(dest))
                println(returned === dest)
                println(codesOf("abcdef".toCharArray(CharArray(8), 1, 2, 4)))
                println(codesOf("abcdef".toCharArray(CharArray(6))))
                try {
                    "abc".toCharArray(CharArray(4), 0, 0, 9)
                } catch (e: IndexOutOfBoundsException) {
                    println("ioobe-end")
                }
                try {
                    "abc".toCharArray(CharArray(4), 3, 0, 2)
                } catch (e: IndexOutOfBoundsException) {
                    println("ioobe-fit")
                }
                try {
                    "abc".toCharArray(CharArray(4), 0, 2, 1)
                } catch (e: IllegalArgumentException) {
                    println("iae-range")
                }
            }
            """,
            expectedOutput: "0,97,98,99,0\ntrue\n0,99,100,0,0,0,0,0\n97,98,99,100,101,102\nioobe-end\nioobe-fit\niae-range\n",
            moduleName: "StringToCharArrayDestination",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testChildFailureCancelsParentAndSiblings() throws {
        try compileAndRunKotlin(
            diffCaseSource("coroutine_child_failure_propagation.kt", file: #filePath),
            expectedOutput: "await threw\nasync sibling active: false\nasync scope active: false\nasync kill\nparent cancelled\nlaunch scope active: false\nlaunch kill\njoining kill\nfirst while joining\nsupervisor kill\nsupervisor scope active: true\nsupervisor sibling completed\nnested kill\nouter scope active: true\nfirst child failure\ncleanup failure\n",
            moduleName: "KUU1338StructuredConcurrency",
            allowDefaultStdlibLibrary: false
        )
    }

    @Test
    func testFailedDeferredReachesTerminalJobState() throws {
        try compileAndRunKotlin(
            diffCaseSource("kuu1353_failed_deferred_job_state.kt", file: #filePath),
            expectedOutput: "ok.await=7\nok.isCompleted=true\nok.isActive=false\nok.isCancelled=false\nok.getCompleted=7\nok.ex=null\nc.await threw isCE=true\nc.isCompleted=true\nc.isActive=false\nc.isCancelled=true\nc.gc threw isCE=true\nc.ex isCE=true\nc.join-ok\nf.await threw ise=true msg=x\nf.isCompleted=true\nf.isActive=false\nf.isCancelled=true\nf.gc threw ise=true msg=x\nf.ex ise=true msg=x\nf.join threw isCE=true\ndone\nscope rethrew x\n",
            moduleName: "KUU1353FailedDeferredJobState",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testSuspendSAMFunctionValueAdaptation() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu_2434_suspend_sam_function_values.kt", file: #filePath),
            expectedOutput: "OK\nOK\n",
            moduleName: "KUU2434SuspendSAMAdaptation",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testSystemArraycopyExecution() throws {
        try compileAndRunKotlin(
            try diffCaseSource("system_arraycopy.kt", file: #filePath),
            expectedOutput: """
            [a, b, one, two, e]
            [7, 8]
            [1, 1, 2, 3, 4]
            zero-length-ok
            range-error
            negative-length-error
            store-error
            [copied, kept]
            [8, 9, 0, 0]
            primitive-store-error
            null-error

            """,
            moduleName: "KUU2223SystemArraycopy",
            allowDefaultStdlibLibrary: false
        )
    }
}
#endif
