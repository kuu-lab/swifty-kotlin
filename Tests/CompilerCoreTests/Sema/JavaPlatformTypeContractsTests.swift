@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct JavaCollectionsPlatformTests {
    @Test
    func explicitNullableTypeArgumentsCannotNarrowTheResult() throws {
        let context = try semaContext(from: """
            import java.util.Collections

            fun list(values: List<String?>): MutableList<String> =
                Collections.unmodifiableList<String?>(values)
            fun set(values: Set<String?>): MutableSet<String> =
                Collections.unmodifiableSet<String?>(values)
            fun map(values: Map<String, Int?>): MutableMap<String, Int> =
                Collections.unmodifiableMap<String, Int?>(values)
            fun keys(values: MutableMap<String?, Boolean>): MutableSet<String> =
                Collections.newSetFromMap<String?>(values)
            fun nullable(values: List<String?>): MutableList<String?> =
                Collections.unmodifiableList<String?>(values)
            """, expecting: [.error("KSWIFTK-SEMA-0469", count: 4)], includeStdlib: true)
        let lines = context.errorDiagnostics.compactMap { diagnostic in
            diagnostic.primaryRange.map { context.sourceManager.lineColumn(of: $0.start).line }
        }
        #expect(Set(lines) == [3, 5, 7, 9])
    }

    @Test
    func nonNullTypeArgumentsSupportFlexibleInputsAndResults() throws {
        _ = try semaContext(from: """
            import java.util.Collections
            fun list(values: List<String?>): MutableList<String?> = Collections.unmodifiableList<String>(values)
            fun set(values: Set<String?>): MutableSet<String?> = Collections.unmodifiableSet<String>(values)
            fun map(values: Map<String?, Int?>): MutableMap<String?, Int?> =
                Collections.unmodifiableMap<String, Int>(values)
            fun keys(values: MutableMap<String?, Boolean?>): MutableSet<String?> =
                Collections.newSetFromMap<String>(values)
            fun projected(values: Map<out String, Int>) = Collections.unmodifiableMap(values)
            fun wide(values: Map<String, Int>): MutableMap<Any?, Any?> =
                Collections.unmodifiableMap<Any?, Any?>(values)
            """, includeStdlib: true)
    }

    @Test
    func invariantResultPositionsConstrainOnlyCovariantInputs() throws {
        let context = try semaContext(from: """
            import java.util.Collections
            fun list(v: List<String?>): MutableList<String> = Collections.unmodifiableList(v)
            fun set(v: Set<String?>): MutableSet<String> = Collections.unmodifiableSet(v)
            fun map(v: Map<String?, Int?>): MutableMap<String, Int> = Collections.unmodifiableMap(v)
            fun key(v: Map<String?, Int?>): Map<String, Int?> = Collections.unmodifiableMap(v)
            fun mapped(v: Map<String, Boolean?>): MutableSet<String> = Collections.newSetFromMap(v)
            fun outKey(v: MutableMap<out String, Boolean>): MutableSet<out String> = Collections.newSetFromMap(v)
            fun inKey(v: MutableMap<in String, Boolean>): MutableSet<in String> = Collections.newSetFromMap(v)
            fun star(v: MutableMap<*, Boolean>): MutableSet<*> = Collections.newSetFromMap(v)
            fun read(v: List<String?>): List<String> = Collections.unmodifiableList(v)
            fun value(v: Map<String?, Int?>): Map<String?, Int> = Collections.unmodifiableMap(v)
            fun keys(v: MutableMap<String?, Boolean>): MutableSet<String> = Collections.newSetFromMap(v)
            fun saved(v: List<String?>): MutableList<String> {
                val result = Collections.unmodifiableList(v)
                return result
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let lines = context.errorDiagnostics.compactMap { diagnostic in
            diagnostic.primaryRange.map { context.sourceManager.lineColumn(of: $0.start).line }
        }
        #expect(Set(lines) == [10, 11, 12, 15])
    }

    @Test
    func kotlinCollectionInputsRemainReadOnly() throws {
        let context = try semaContext(from: """
            import java.util.Collections
            fun views(list: List<String>, set: Set<String>, map: Map<String, Int>) {
                Collections.unmodifiableList(list).add("a")
                Collections.unmodifiableSet(set).add("a")
                Collections.unmodifiableMap(map).put("a", 1)
                list.add("a")
                set.add("a")
                map.put("a", 1)
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let lines = context.errorDiagnostics.compactMap { diagnostic in
            diagnostic.primaryRange.map { context.sourceManager.lineColumn(of: $0.start).line }
        }
        #expect(Set(lines) == [6, 7, 8])
    }
}

/// KUU-3860: the synthetic `java.io` stream/reader/writer classes must keep
/// `java.io.Closeable` (and transitively `java.lang.AutoCloseable`) as a
/// supertype — JVM streams implement it, so parameters, assignments and
/// `is` checks against it must typecheck.
@Suite
struct JavaIOCloseableConformanceTests {
    @Test
    func compatibilityAnchorsCreateAndReuseInterfacesWithoutChangingExistingDeclarations() throws {
        let phase = DataFlowSemaPhase()
        let interner = StringInterner()
        let io = ["java", "io", "Closeable"].map(interner.intern)
        let lang = ["java", "lang", "AutoCloseable"].map(interner.intern)
        let fresh = SymbolTable()
        let closeable = phase.ensureJavaIOCloseableCompatibilityAnchor(symbols: fresh, interner: interner)
        let autoCloseable = phase.ensureJavaLangAutoCloseableCompatibilityAnchor(symbols: fresh, interner: interner)
        for (anchor, fqName) in [(closeable, io), (autoCloseable, lang)] {
            let info = try #require(fresh.symbol(anchor))
            #expect(info.kind == .interface)
            #expect(info.fqName == fqName)
            #expect(info.flags.contains(.synthetic))
            let parent = try #require(fresh.lookup(fqName: Array(fqName.dropLast())))
            #expect(fresh.parentSymbol(for: anchor) == parent)
        }
        let freshOrder = fresh.allSymbols().map(\.id)
        for path in [["java"], ["java", "io"], ["java", "lang"]] {
            let pkg = try #require(fresh.lookup(fqName: path.map(interner.intern)))
            let info = try #require(fresh.symbol(pkg))
            #expect(info.kind == .package)
            #expect(info.flags == [.synthetic])
            #expect(info.visibility == .public)
            #expect(info.declSite == nil)
        }
        #expect(phase.ensureJavaIOCloseableCompatibilityAnchor(symbols: fresh, interner: interner) == closeable)
        #expect(phase.ensureJavaLangAutoCloseableCompatibilityAnchor(symbols: fresh, interner: interner) == autoCloseable)
        #expect(fresh.allSymbols().map(\.id) == freshOrder)

        let existing = SymbolTable()
        let site = SourceRange(
            start: SourceLocation(file: FileID(rawValue: 1), offset: 0),
            end: SourceLocation(file: FileID(rawValue: 1), offset: 1)
        )
        let sourceIO = existing.define(
            kind: .interface, name: io[2], fqName: io, declSite: site, visibility: .public
        )
        let sourceLang = existing.define(
            kind: .interface, name: lang[2], fqName: lang, declSite: site, visibility: .public
        )
        // A preexisting package (even with a source site) must be reused as-is.
        let sourcePackage = existing.define(
            kind: .package, name: io[0], fqName: [io[0]], declSite: site, visibility: .public
        )
        let ioParent = existing.parentSymbol(for: sourceIO)
        let langParent = existing.parentSymbol(for: sourceLang)
        #expect(phase.ensureJavaIOCloseableCompatibilityAnchor(symbols: existing, interner: interner) == sourceIO)
        #expect(phase.ensureJavaLangAutoCloseableCompatibilityAnchor(symbols: existing, interner: interner) == sourceLang)
        #expect(existing.parentSymbol(for: sourceIO) == ioParent)
        #expect(existing.parentSymbol(for: sourceLang) == langParent)
        #expect(existing.lookupAll(fqName: [io[0]]) == [sourcePackage])
        let packageInfo = try #require(existing.symbol(sourcePackage))
        #expect(packageInfo.declSite == site)
        #expect(packageInfo.flags == [])
        let existingOrder = existing.allSymbols().map(\.id)
        #expect(phase.ensureJavaIOCloseableCompatibilityAnchor(symbols: existing, interner: interner) == sourceIO)
        #expect(phase.ensureJavaLangAutoCloseableCompatibilityAnchor(symbols: existing, interner: interner) == sourceLang)
        #expect(existing.allSymbols().map(\.id) == existingOrder)
        for anchor in [sourceIO, sourceLang] {
            let info = try #require(existing.symbol(anchor))
            #expect(info.declSite == site)
            #expect(!info.flags.contains(.synthetic))
        }
    }

    @Test
    func streamTypesConformToJavaIOCloseable() throws {
        let source = """
        import java.io.InputStream
        import java.io.OutputStream
        import java.io.ByteArrayInputStream
        import java.io.Reader
        import java.io.BufferedReader
        import java.io.Writer
        import java.io.BufferedWriter

        fun useCloseable(c: java.io.Closeable) { c.close() }
        fun useAutoCloseable(a: java.lang.AutoCloseable) { a.close() }

        fun streams() {
            useCloseable("abc".byteInputStream())
            val s: InputStream = ByteArrayInputStream("abc".toByteArray())
            useCloseable(s)
            useAutoCloseable(s)
            val c: java.io.Closeable = s
            val a: java.lang.AutoCloseable = s
            val isCloseable: Boolean = s is java.io.Closeable
            val isAutoCloseable: Boolean = s is java.lang.AutoCloseable
        }

        fun output(o: OutputStream) { useCloseable(o) }
        fun reader(r: Reader) { useCloseable(r) }
        fun bufferedReader(r: BufferedReader) { useCloseable(r) }
        fun writer(w: Writer) { useCloseable(w) }
        fun bufferedWriter(w: BufferedWriter) { useCloseable(w) }
        """
        let ctx = try semaContext(from: source, emit: .kirDump, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "diagnostics: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func closeResolvesThroughJavaCloseableInterfaces() throws {
        // `c.close()` on a java.io.Closeable / java.lang.AutoCloseable
        // receiver must resolve to the shared close member (itable dispatch),
        // not fail member resolution.
        let source = """
        import java.io.InputStream
        fun callOnCloseable(c: java.io.Closeable) { c.close() }
        fun callOnAutoCloseable(a: java.lang.AutoCloseable) { a.close() }
        fun viaParam(s: InputStream) { callOnCloseable(s); callOnAutoCloseable(s) }
        """
        let ctx = try semaContext(from: source, emit: .kirDump, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "diagnostics: \(ctx.diagnostics.diagnostics)"
        )
    }
}
