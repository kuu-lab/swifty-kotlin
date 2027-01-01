@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct JavaThreadLocalTests {
    // Declaration contracts are owned by DataFlow; end-to-end body and
    // dispatch behavior is covered by the backend source/artifact matrix.
    @Test func sourceBackedJavaSignatures() throws {
        try withTemporaryFile(contents: "fun main() { val local = ThreadLocal<String>() }") { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, allowDefaultStdlibLibrary: false)
            try runFrontend(ctx)
            try DataFlowSemaPhase().run(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let owner = try #require(ctx.symbol("java.lang.ThreadLocal"))
            #expect(sema.symbols.symbol(owner)?.flags.contains(.openType) == true)
            #expect(sema.symbols.symbol(owner)?.flags.contains(.synthetic) == false)
            for (name, visibility) in [("initialValue", Visibility.protected), ("get", .public)] {
                let symbol = try #require(sema.symbols.lookup(fqName: ["java", "lang", "ThreadLocal", name].map(ctx.interner.intern)))
                #expect(sema.symbols.symbol(symbol)?.visibility == visibility)
                let declaration = try #require(sema.symbols.symbol(symbol))
                let checker = VisibilityChecker(symbols: sema.symbols, interner: ctx.interner)
                #expect(checker.isAccessible(
                    declaration, fromFile: FileID(rawValue: 0), enclosingClass: nil
                ) == (visibility == .public))
                #expect(checker.isAccessible(
                    declaration, fromFile: FileID(rawValue: 0), enclosingClass: owner
                ))
                #expect(sema.symbols.symbol(symbol)?.flags.contains(.openType) == true)
                let signature = try #require(sema.symbols.functionSignature(for: symbol))
                #expect(sema.types.nullability(of: signature.returnType) == .platformType)
            }
        }
    }

    @Test(arguments: [
        ("class Local : ThreadLocal<String>() { override fun initialValue(): Int = 1 }", "KSWIFTK-SEMA-OVERRIDE-RETURN"),
        ("class Local : ThreadLocal<String>() { private override fun initialValue(): String = \"bad\" }", "KSWIFTK-SEMA-0478"),
    ])
    func invalidOverridesAreRejected(source: String, diagnosticCode: String) throws {
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, allowDefaultStdlibLibrary: false)
            try runFrontend(ctx)
            try? DataFlowSemaPhase().run(ctx)
            #expect(ctx.diagnostics.diagnostics.contains {
                $0.severity == .error && $0.code == diagnosticCode
            }, "Expected \(diagnosticCode), got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test(arguments: [SourceOrigin.user, .bundledStdlib])
    func unannotatedThreadLocalReturnsStayNullable(origin: SourceOrigin) throws {
        let source = """
        package java.lang
        class ThreadLocal<T> {
            fun get(): T? = null
            fun initialValue(): T? = null
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8), origin: origin)
            try runFrontend(ctx)
            try DataFlowSemaPhase().run(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            for name in ["get", "initialValue"] {
                let symbol = try #require(sema.symbols.lookup(
                    fqName: ["java", "lang", "ThreadLocal", name].map(ctx.interner.intern)
                ))
                let signature = try #require(sema.symbols.functionSignature(for: symbol))
                #expect(sema.types.nullability(of: signature.returnType) == .nullable)
            }
        }
    }

    @Test func importedUserDeclarationKeepsNullableResults() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try """
        { "formatVersion": 2, "sourceVarargStorageABI": "array-v1", "moduleName": "UserThreadLocal", "metadata": "metadata.bin" }
        """.write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let records = [
            MetadataRecord(kind: .class, mangledName: "_", fqName: "java.lang.ThreadLocal"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "java.lang.ThreadLocal.get", typeSignature: "F0<Q<T0>>"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "java.lang.ThreadLocal.initialValue", typeSignature: "F0<Q<T0>>"),
        ]
        try MetadataEncoder().serializeCompactIndexed(records)
            .write(to: directory.appendingPathComponent("metadata.bin"), options: .atomic)
        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            try runFrontend(ctx)
            try DataFlowSemaPhase().run(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            for name in ["get", "initialValue"] {
                let symbol = try #require(sema.symbols.lookup(
                    fqName: ["java", "lang", "ThreadLocal", name].map(ctx.interner.intern)
                ))
                let signature = try #require(sema.symbols.functionSignature(for: symbol))
                #expect(sema.types.nullability(of: signature.returnType) == .nullable)
            }
        }
    }
}

@Suite
struct JavaCharacterTests {
    @Test(arguments: ["", "import java.lang.Character", "import java.lang.Character as C"])
    func sourceBackedSignatures(importLine: String) throws {
        let name = importLine.hasSuffix(" as C") ? "C" : "Character"
        let source = """
        \(importLine)
        fun count(cp: Int): Int = \(name).charCount(cp)
        fun space(cp: Int): Boolean = \(name).isSpaceChar(cp)
        fun category(cp: Int): Int = \(name).getType(cp)
        fun mark(): Byte = \(name).NON_SPACING_MARK
        fun enclosing(): Byte = \(name).ENCLOSING_MARK
        fun format(): Byte = \(name).FORMAT
        fun bytes(): Int = \(name).BYTES
        fun size(): Int = \(name).SIZE
        fun minValue(): Char = \(name).MIN_VALUE
        fun maxValue(): Char = \(name).MAX_VALUE
        fun minSurrogate(): Char = \(name).MIN_SURROGATE
        fun maxCodePoint(): Int = \(name).MAX_CODE_POINT
        """
        try withTemporaryFile(contents: source) { path in
            let context = makeCompilationContext(inputs: [path], includeStdlib: true, allowDefaultStdlibLibrary: false)
            try runFrontend(context)
            try DataFlowSemaPhase().run(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let ownerPath = ["java", "lang", "Character"].map(context.interner.intern)
            let owner = try #require(sema.symbols.lookup(fqName: ownerPath))
            #expect(sema.symbols.symbol(owner)?.kind == .class)
            #expect(sema.symbols.symbol(owner)?.flags.contains(.synthetic) == false)
            let companion = try #require(sema.symbols.companionObjectSymbol(for: owner))
            let companionSymbol = try #require(sema.symbols.symbol(companion))
            #expect(companionSymbol.kind == .object)
            #expect(sema.symbols.isSourceBackedSymbol(companion))
            for (method, result) in [("charCount", sema.types.intType),
                                     ("isSpaceChar", sema.types.booleanType),
                                     ("getType", sema.types.intType)] {
                let candidates = sema.symbols.lookupAll(fqName: companionSymbol.fqName + [context.interner.intern(method)])
                let symbol = try #require(candidates.first {
                    sema.symbols.functionSignature(for: $0)?.parameterTypes == [sema.types.intType]
                })
                #expect(sema.symbols.isSourceBackedSymbol(symbol))
                let signature = try #require(sema.symbols.functionSignature(for: symbol))
                #expect(signature.returnType == result)
            }
            for (constant, type) in [
                ("NON_SPACING_MARK", sema.types.byteType), ("ENCLOSING_MARK", sema.types.byteType),
                ("FORMAT", sema.types.byteType),
                ("BYTES", sema.types.intType), ("SIZE", sema.types.intType),
                ("MIN_VALUE", sema.types.charType), ("MAX_VALUE", sema.types.charType),
                ("MIN_HIGH_SURROGATE", sema.types.charType), ("MAX_HIGH_SURROGATE", sema.types.charType),
                ("MIN_LOW_SURROGATE", sema.types.charType), ("MAX_LOW_SURROGATE", sema.types.charType),
                ("MIN_SURROGATE", sema.types.charType), ("MAX_SURROGATE", sema.types.charType),
                ("MIN_RADIX", sema.types.intType), ("MAX_RADIX", sema.types.intType),
                ("MIN_SUPPLEMENTARY_CODE_POINT", sema.types.intType), ("MIN_CODE_POINT", sema.types.intType),
                ("MAX_CODE_POINT", sema.types.intType),
            ] {
                let symbol = try #require(sema.symbols.lookup(fqName: companionSymbol.fqName + [context.interner.intern(constant)]))
                #expect(sema.symbols.isSourceBackedSymbol(symbol))
                #expect(sema.symbols.propertyType(for: symbol) == type)
            }
        }
    }
}

@Suite
struct JavaDoubleTests {
    @Test
    func positiveInfinityUsesTheKotlinDoubleType() throws {
        let source = """
        fun kotlinInfinity(): Double = Double.POSITIVE_INFINITY
        fun javaInfinity(): Double = java.lang.Double.POSITIVE_INFINITY
        fun sameInfinity(): Boolean = kotlinInfinity() == javaInfinity()
        """
        let context = try semaContext(from: source, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")

        let sema = try #require(context.sema)
        let javaDoublePath = ["java", "lang", "Double"].map(context.interner.intern)
        let javaDouble = try #require(sema.symbols.lookup(fqName: javaDoublePath))
        #expect(sema.symbols.symbol(javaDouble)?.kind == .class)
    }

    @Test(arguments: [
        "isNaN(0.0)",
        "isInfinite(0.0)",
        "isFinite(0.0)",
        "compare(1.0, 2.0)",
        "signum(-1.5)",
        "sum(1.0, 2.0)",
        "min(1.0, 2.0)",
        "max(1.0, 2.0)",
        "parseDouble(\"1.0\")",
        "toString(1.0)",
    ])
    func kotlinDoubleDoesNotExposeJavaLangStaticMethods(_ call: String) throws {
        let source = "fun probe() = Double.\(call)"
        try withTemporaryFile(contents: source) { path in
            let context = makeCompilationContext(inputs: [path], includeStdlib: true, allowDefaultStdlibLibrary: false)
            try runSema(context)
            #expect(context.diagnostics.hasError, "Expected Double.\(call) to be rejected")
        }
    }

    @Test
    func javaLangDoubleStaticMethodsRemainAvailable() throws {
        let source = """
        fun isNaN(): Boolean = java.lang.Double.isNaN(0.0)
        fun isInfinite(): Boolean = java.lang.Double.isInfinite(0.0)
        fun isFinite(): Boolean = java.lang.Double.isFinite(0.0)
        fun compare(): Int = java.lang.Double.compare(1.0, 2.0)
        fun signum(): Double = java.lang.Double.signum(-1.5)
        fun sum(): Double = java.lang.Double.sum(1.0, 2.0)
        fun min(): Double = java.lang.Double.min(1.0, 2.0)
        fun max(): Double = java.lang.Double.max(1.0, 2.0)
        fun parseDouble(): Double = java.lang.Double.parseDouble("1.0")
        fun toString(): String = java.lang.Double.toString(1.0)
        """
        let context = try semaContext(from: source, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")

        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let owner = try #require(context.symbol("java.lang.Double"))
        let companion = try #require(sema.symbols.companionObjectSymbol(for: owner))
        for method in ["isNaN", "isInfinite", "isFinite", "compare", "signum", "sum",
                       "min", "max", "parseDouble", "toString"] {
            let call = try #require(memberCallExprIDs(
                named: method, in: ast, path: context.inputPath(),
                ctx: context, interner: context.interner
            ).first)
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let parent = sema.symbols.parentSymbol(for: chosen)
            #expect(parent == owner || parent == companion)
            #expect(sema.symbols.symbol(chosen)?.name == context.interner.intern(method))
        }
    }
}

/// KUU-4003: bundled java.util.Arrays.sort(array, comparator) overloads —
/// the SAM/lambda and ranged forms the ticket reported as unresolved.
/// End-to-end ordering is pinned by the java_util_arrays_sort_comparator
/// diff case; these tests pin the compile-time surface.
@Suite
struct JavaUtilArraysSortComparatorTests {
    @Test
    func arraysSortAcceptsComparatorOverloads() throws {
        let context = makeContextFromSource("""
        import java.util.Arrays
        import java.util.Comparator

        fun main() {
            val words = arrayOf("b", "a", "c")
            Arrays.sort(words) { first, second -> first.compareTo(second) }
            println(Arrays.toString(words))

            val ranged = arrayOf("d", "a", "c", "b")
            Arrays.sort(ranged, 1, 3) { first, second -> second.compareTo(first) }
            println(Arrays.toString(ranged))

            val explicit = arrayOf(3, 1, 2)
            val byOnes = Comparator<Int> { first, second -> first % 10 - second % 10 }
            Arrays.sort(explicit, byOnes)
            println(Arrays.toString(explicit))

            val natural = arrayOf("d", "c")
            Arrays.sort(natural, null)
            println(Arrays.toString(natural))

            val rangedNatural = arrayOf("f", "e", "d", "c")
            Arrays.sort(rangedNatural, 1, 3, null)
            println(Arrays.toString(rangedNatural))

            val parallel = arrayOf("b", "a")
            Arrays.parallelSort(parallel) { first, second -> first.compareTo(second) }
            println(Arrays.toString(parallel))

            val parallelRanged = arrayOf(4, 1, 3, 2)
            Arrays.parallelSort(parallelRanged, 1, 3) { first, second -> second - first }
            println(Arrays.toString(parallelRanged))
        }
        """, includeStdlib: true)
        do { try runSema(context) } catch {}
        let errors = context.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }
}

@Suite
struct JavaNioFilesSourceTests {
    @Test
    func testPublicFacadeResolvesFromBundledSource() throws {
        let context = try semaContext(from: """
        import java.nio.file.Files
        import java.nio.file.Path
        import java.nio.file.Paths
        fun path(): Path = Paths.get("parts", "input.txt")
        fun bytes(path: Path): ByteArray = Files.readAllBytes(path)
        """, includeStdlib: true)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        for name in ["Path", "Paths", "Files"] {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["java", "nio", "file", name].map { context.interner.intern($0) }
            ))
            #expect(sema.symbols.isSourceBackedSymbol(symbol))
        }
    }

    @Test(arguments: [
        "Files.readAllBytes(\"input.txt\")",
        "Paths.get(42)",
        "Files.readString(Paths.get(\"input.txt\"))",
    ])
    func testFacadeRejectsWrongTypesAndUnsupportedMembers(expression: String) throws {
        let context = makeContextFromSource("""
        import java.nio.file.Files
        import java.nio.file.Paths
        fun main() { println(\(expression)) }
        """, includeStdlib: true)
        do {
            try runSema(context)
        } catch {
            // The diagnostic, rather than the pipeline error, owns rejection.
        }
        #expect(context.diagnostics.hasError, "Expected rejection of \(expression)")
    }
}

@Suite
struct JavaBase64AndCharsetAvailabilityTests {
    @Test
    func jdkBase64AndCharsetSurfaceResolves() throws {
        let source = """
        import java.nio.charset.Charset
        import java.nio.charset.StandardCharsets
        import java.util.Base64
        import java.util.SortedMap

        fun probe(): String {
            val encoder: Base64.Encoder = Base64.getEncoder()
            val decoder: Base64.Decoder = Base64.getDecoder()
            val encoded = encoder.encodeToString(byteArrayOf(1))
            val decoded: ByteArray = decoder.decode(encoded)
            val utf8: Charset = StandardCharsets.UTF_8
            val available: SortedMap<String, Charset> = Charset.availableCharsets()
            return "$encoded:${decoded.size}:${utf8.name()}:${available.containsKey(\"UTF-8\")}"
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "Expected Java Base64 and charset APIs to resolve: \(errors)")
    }
}

@Suite
struct JavaLangReflectModifierTests {
    @Test
    func modifierConstantsResolveFromBundledSourceStdlib() throws {
        let source = try diffCaseSource("java_reflect_modifier.kt", file: #filePath)
        let context = try semaContext(from: source, includeStdlib: true)

        #expect(
            !context.diagnostics.hasError,
            "Modifier constants should resolve from the bundled source stdlib: \(context.diagnostics.diagnostics)"
        )
    }
}
