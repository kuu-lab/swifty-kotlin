// DIFF_CANDIDATE_ONLY_EXPECTED_OUTPUT: resource_helpers.expected.stdout
// Candidate-only: runtime resource helpers have no JVM reference; backend
// execution coverage stages the resource under an isolated runtime root.
import java.lang.getSystemClassLoader
import kotlin.io.resourceExists
import kotlin.io.readResourceAsText

fun main() {
    val loader = getSystemClassLoader()
    val path = loader.getResource("Tests/SharedFixtures/Kotlin/hello.txt")
    val stream = loader.getResourceAsStream("Tests/SharedFixtures/Kotlin/hello.txt")
    val exists = resourceExists("Tests/SharedFixtures/Kotlin/hello.txt")
    val text = readResourceAsText("Tests/SharedFixtures/Kotlin/hello.txt")
    val first = stream?.read()

    println(path?.endsWith("/Tests/SharedFixtures/Kotlin/hello.txt") == true)
    println(stream != null)
    println(exists)
    println(text)
    println(first)
    stream?.close()
}
