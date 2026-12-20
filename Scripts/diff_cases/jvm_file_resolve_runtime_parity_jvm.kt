// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM launcher and both runtime pairings.
// DIFF_JVM_RUNTIME_PARITY: jar

import java.io.File

private fun expectResult(value: String, expected: String) {
    check(value == expected)
    println(value)
}

fun main() {
    println("[file_resolve]")
    expectResult(File("parent").resolve("child").getPath(), "parent/child")
    expectResult(File("parent/").resolve("child").getPath(), "parent/child")
    expectResult(File("/tmp/parent").resolve("/abs").getPath(), "/abs")
    expectResult(File("parent").resolve("").getPath(), "parent")
    expectResult(File("parent").resolve("../child").getPath(), "parent/../child")
    expectResult(File("parent").resolve(File("child")).getPath(), "parent/child")
}
