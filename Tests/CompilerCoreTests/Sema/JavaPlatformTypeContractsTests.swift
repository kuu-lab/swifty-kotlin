@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct JavaCollectionsPlatformTests {
    @Test
    func explicitNullableTypesWarnThroughOverloadResolution() throws {
        _ = try semaContext(from: """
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
            """, expecting: [.warning("KSWIFTK-SEMA-0431", count: 4)], includeStdlib: true)
    }

    @Test
    func signatureRequiresMatchingNameAndInvariantPlatformParameter() {
        let fixture = Fixture()
        let nullable = fixture.types.make(.stringStruct(.nullable))
        let platform = fixture.types.make(.stringStruct(.platformType))
        let parameter = fixture.parameter(.platformType)
        let matching = fixture.signature([.out(parameter), .invariant(parameter)])
        let call = fixture.call([nullable])
        for method in ["unmodifiableList", "unmodifiableSet", "unmodifiableMap", "newSetFromMap"] {
            #expect(fixture.resolver.javaCollectionsCall(
                call, fqName: fixture.name(method), signature: matching, ctx: fixture.sema
            ).explicitTypeArgs == [platform])
        }

        let excluded: [TypeArg] = [
            .out(parameter), .in(parameter), .star, .invariant(platform),
            .invariant(fixture.parameter(.nullable)), .invariant(fixture.parameter(.nonNull))
        ]
        let method = fixture.name("unmodifiableList")
        #expect(fixture.resolver.javaCollectionsCall(
            call, fqName: method, signature: fixture.signature(excluded), ctx: fixture.sema
        ).explicitTypeArgs == [nullable])
        for argument in excluded {
            #expect(fixture.resolver.javaCollectionsCall(
                call, fqName: method, signature: fixture.signature([argument]), ctx: fixture.sema
            ).explicitTypeArgs == [nullable])
        }
        #expect(fixture.resolver.javaCollectionsCall(
            call, fqName: method, signature: fixture.signature([.star, .in(parameter), .invariant(parameter)]), ctx: fixture.sema
        ).explicitTypeArgs == [platform])
        for name in [fixture.name("synchronizedList"), Array(method.dropFirst()), method + [method[3]]] {
            #expect(fixture.resolver.javaCollectionsCall(
                call, fqName: name, signature: matching, ctx: fixture.sema
            ).explicitTypeArgs == [nullable])
        }
    }

    @Test
    func nullableCaptureRetainsItsIdentityInCallsAndSubstitutions() {
        let fixture = Fixture()
        let types = fixture.types
        let capture = CapturedTypeBounds(identity: 1, lower: types.nothingType, upper: types.nullableAnyType)
        let captured = fixture.parameter(.nullable, capture: capture)
        let nullable = fixture.parameter(.nullable)
        let platform = fixture.parameter(.platformType)
        let nonNull = fixture.parameter(.nonNull)
        let signature = fixture.signature([.invariant(fixture.parameter(.platformType, capture: capture))])
        let name = fixture.name("unmodifiableMap")
        let call = fixture.call([captured, nullable, nonNull, platform])
        #expect(fixture.resolver.javaCollectionsCall(
            call, fqName: name, signature: signature, ctx: fixture.sema
        ).explicitTypeArgs == [captured, platform, nonNull, platform])

        let first = TypeVarID(rawValue: 0)
        let second = TypeVarID(rawValue: 1)
        #expect(fixture.resolver.javaCollectionsSubstitution(
            [first: captured, second: nullable], fqName: name, signature: signature, ctx: fixture.sema
        ) == [first: captured, second: platform])
    }

    @Test
    func warningUsesExpectedVarianceNullabilityAndArity() {
        let fixture = Fixture()
        let types = fixture.types
        let nonNull = types.stringType
        let nullable = types.make(.stringStruct(.nullable))
        let platform = types.make(.stringStruct(.platformType))
        let capture = CapturedTypeBounds(identity: 1, lower: types.nothingType, upper: types.nullableAnyType)
        let captured = fixture.parameter(.nullable, capture: capture)
        let fqName = fixture.name("unmodifiableMap")
        let chosen = fixture.sema.symbols.define(
            kind: .function, name: fqName[3], fqName: fqName, declSite: nil, visibility: .public
        )
        fixture.sema.symbols.setFunctionSignature(
            fixture.signature([.invariant(fixture.parameter(.platformType))]), for: chosen
        )
        let cases: [(explicit: [TypeID], expected: [TypeArg], warns: Bool)] = [
            ([nullable], [.invariant(nonNull)], true),
            ([captured], [.out(nonNull)], true),
            ([nullable], [.in(nonNull)], false),
            ([nullable], [.star], false),
            ([nullable], [.out(nullable)], false),
            ([nullable], [.invariant(platform)], false),
            ([nonNull], [.out(nonNull)], false),
            ([platform], [.invariant(nonNull)], false),
            ([nullable, nullable], [.star, .out(nonNull)], true),
            ([nullable, nullable], [.invariant(nonNull)], false),
            ([nullable], [.invariant(nonNull), .star], false),
            ([], [], false)
        ]
        for (index, row) in cases.enumerated() {
            let before = fixture.sema.diagnostics.diagnostics.count
            let call = fixture.call(row.explicit, range: makeRange(start: index, end: index + 1))
            fixture.resolver.warnJavaCollectionsNullableArguments(
                call, expectedType: fixture.collection(row.expected), chosen: chosen, ctx: fixture.sema
            )
            let diagnostics = fixture.sema.diagnostics.diagnostics.dropFirst(before)
            #expect(diagnostics.map(\.code) == (row.warns ? ["KSWIFTK-SEMA-0431"] : []), "case \(index)")
            if row.warns {
                #expect(diagnostics.first?.severity == .warning)
                #expect(diagnostics.first?.primaryRange == call.range)
                #expect(diagnostics.first?.message == "Java type mismatch: a nullable type argument is used where a non-null collection element is expected.")
            }
        }
    }

    private struct Fixture {
        let resolver = OverloadResolver()
        let interner = StringInterner()
        let types = TypeSystem()
        let sema: SemaModule

        init() {
            sema = SemaModule(
                symbols: SymbolTable(), types: types, bindings: BindingTable(),
                diagnostics: DiagnosticEngine(), interner: interner
            )
        }

        func name(_ method: String) -> [InternedString] {
            ["java", "util", "Collections", method].map(interner.intern)
        }

        func collection(_ arguments: [TypeArg]) -> TypeID {
            types.make(.classType(ClassType(classSymbol: SymbolID(rawValue: 100), args: arguments)))
        }

        func signature(_ arguments: [TypeArg]) -> FunctionSignature {
            FunctionSignature(parameterTypes: [], returnType: collection(arguments))
        }

        func parameter(_ nullability: Nullability, capture: CapturedTypeBounds? = nil) -> TypeID {
            types.make(.typeParam(TypeParamType(
                symbol: SymbolID(rawValue: 101), nullability: nullability, capture: capture
            )))
        }

        func call(_ arguments: [TypeID], range: SourceRange = makeRange()) -> CallExpr {
            CallExpr(range: range, calleeName: interner.intern("view"), args: [], explicitTypeArgs: arguments)
        }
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
