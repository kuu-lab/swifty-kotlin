package java.lang

// The JVM stdlib producer does not index JDK class files. The consumer still
// reads this interface from the JDK; this declaration is never emitted.
interface AutoCloseable {
    fun close()
}
