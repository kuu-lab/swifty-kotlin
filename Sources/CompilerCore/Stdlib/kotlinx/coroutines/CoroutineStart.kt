package kotlinx.coroutines

// Declared in Kotlin source (KUU-4375) so the enum value surface —
// `name`, `ordinal`, `values()`, `toString()` — behaves like the JVM
// enum instead of the collapsed synthetic markers. The launch/async
// start-mode rewrite only reads the entry's fqName, which stays
// `kotlinx.coroutines.CoroutineStart.<ENTRY>` either way. The ordinary
// value-backed isLazy getter also handles nonconstant receivers.
public enum class CoroutineStart {
    DEFAULT,
    LAZY,
    ATOMIC,
    UNDISPATCHED;

    // Getter body from kotlinx.coroutines 1.11.0 CoroutineStart.kt. Preserve
    // KSwiftK's existing callable surface (the bare marker did not require opt-in).
    public val isLazy: Boolean get() = this === LAZY
}
