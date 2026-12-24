// DIFF_EXPECT_EXIT: 23

import kotlin.system.exitProcess

private fun caseProcessExit(): Int = 23

fun main() {
    val result = caseProcessExit()
    println("[process_exit] $result")
    exitProcess(result)
}
