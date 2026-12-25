package kotlin.io

import java.io.BufferedReader
import java.io.Reader
import kotlin.sequences.Sequence
import kotlin.sequences.generateSequence

public inline fun <T> Reader.useLines(block: (Sequence<String>) -> T): T {
    val reader = if (this is BufferedReader) this else BufferedReader(this)
    // Dispatch through Reader so user overrides are not treated as a runtime box.
    val closeTarget: Reader = reader
    var failure: Throwable? = null
    try {
        return block(generateSequence<String> { reader.readLine() })
    } catch (problem: Throwable) {
        failure = problem
        throw problem
    } finally {
        val primaryFailure = failure
        if (primaryFailure == null) {
            closeTarget.close()
        } else {
            try {
                closeTarget.close()
            } catch (closeFailure: Throwable) {
                primaryFailure.addSuppressed(closeFailure)
            }
        }
    }
}
