@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport
import RuntimeABI

@Suite
struct AbstractListOpenMemberTests {
    @Test
    func canonicalMembersAndOverrideBindings() throws {

        let source = """
        class OpenList : AbstractList<Int>() {
            override val size: Int get() = 1
            override fun get(index: Int): Int = 7
            override fun indexOf(element: Int): Int = 101
            override fun lastIndexOf(element: Int): Int = 202
            override fun subList(fromIndex: Int, toIndex: Int): List<Int> = listOf(303)
        }
        fun probe(abstract: AbstractList<Int>, list: List<Int>) {
            abstract.indexOf(7)
            abstract.lastIndexOf(7)
            abstract.subList(0, 1)
            list.indexOf(7)
            list.lastIndexOf(7)
            list.subList(0, 1)
        }
        fun <L : List<Int>> boundedProbe(list: L) {
            list.indexOf(7)
            list.lastIndexOf(7)
            list.subList(0, 1)
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: nil,
                                             allowDefaultStdlibLibrary: false)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let collectionPkg = ["kotlin", "collections"].map(ctx.interner.intern)
            for (name, variance) in [("AbstractCollection", TypeVariance.out), ("AbstractMutableCollection", .invariant),
                                     ("AbstractList", .out), ("AbstractMutableList", .invariant)] {
                let namePath = collectionPkg + [ctx.interner.intern(name)]
                let nominal = try #require(sema.symbols.lookupNominal(fqName: namePath))
                #expect(sema.symbols.isSourceBackedSymbol(nominal))
                #expect(!sema.symbols.isSyntheticStubSymbol(nominal))
                #expect(sema.types.nominalTypeParameterVariances(for: nominal) == [variance])
                let constructors = sema.symbols.lookupAll(fqName: namePath + [ctx.interner.intern("<init>")])
                    .filter { sema.symbols.symbol($0)?.kind == .constructor }
                let ctor = try #require(constructors.first)
                #expect(constructors.count == 1)
                #expect(sema.symbols.isSourceBackedSymbol(ctor))
                #expect(sema.symbols.symbol(ctor)?.visibility == .protected)
            }
            let fqName = ["kotlin", "collections", "AbstractList"].map(ctx.interner.intern)
            let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
            let listFQName = ["kotlin", "collections", "List"].map(ctx.interner.intern)
            let listOwner = try #require(sema.symbols.lookupNominal(fqName: listFQName))
            let listLayout = try #require(sema.symbols.nominalLayout(for: listOwner))
            for (name, arity, slot) in [("get", 1, 0), ("listIterator", 1, 1), ("subList", 2, 2)] {
                let member = try #require(sema.symbols.lookupAll(fqName: listFQName + [ctx.interner.intern(name)]).first {
                    sema.symbols.parentSymbol(for: $0) == listOwner
                        && sema.symbols.symbol($0)?.flags.contains(.extensionMemberAlias) == false
                        && sema.symbols.functionSignature(for: $0)?.parameterTypes.count == arity
                })
                #expect(listLayout.vtableSlots[member] == slot)
            }
            for name in ["indexOf", "lastIndexOf", "subList"] {
                let members = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern(name)]).filter {
                    sema.symbols.parentSymbol(for: $0) == owner
                        && sema.symbols.symbol($0)?.kind == .function
                        && sema.symbols.symbol($0)?.flags.contains(.extensionMemberAlias) == false
                }
                #expect(members.count == 1)
                let member = try #require(members.first)
                let info = try #require(sema.symbols.symbol(member))
                #expect(info.flags.contains(.overrideMember))
                #expect(!info.flags.contains(.finalMember))
                #expect(sema.symbols.externalLinkName(for: member) == nil)
                #expect(sema.symbols.isSourceBackedSymbol(member))
                let file = try #require(sema.symbols.sourceFileID(for: member))
                #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/collections/AbstractList.kt")
            }
            var calls = 0
            for index in ast.arena.exprs.indices {
                let exprID = ExprID(rawValue: Int32(index))
                guard let range = ast.arena.exprRange(exprID),
                      ctx.sourceManager.path(of: range.start.file) == path,
                      case let .memberCall(_, name, _, _, _) = ast.arena.expr(exprID),
                      ["indexOf", "lastIndexOf", "subList"].contains(ctx.interner.resolve(name))
                else { continue }
                let callee = try #require(sema.bindings.callBinding(for: exprID)?.chosenCallee)
                let parent = try #require(sema.symbols.parentSymbol(for: callee))
                let parentName = try #require(sema.symbols.symbol(parent)).fqName.map(ctx.interner.resolve).joined(separator: ".")
                #expect(["kotlin.collections.AbstractList", "kotlin.collections.List"].contains(parentName), "\(ctx.interner.resolve(name)): \(parentName)")
                #expect(sema.symbols.symbol(callee)?.flags.contains(.extensionMemberAlias) == false)
                calls += 1
            }
            #expect(calls == 9)
        }
    }
}

@Suite
struct AbstractDoubleTimeSourceConstructorTests {
    @Test
    func constructorMatchesKotlin2310VisibilityAndSignature() throws {
        let source = """
        @file:Suppress("DEPRECATION", "DEPRECATION_ERROR")

        import kotlin.time.AbstractDoubleTimeSource
        import kotlin.time.DurationUnit
        import kotlin.time.ExperimentalTime

        @OptIn(ExperimentalTime::class)
        abstract class Probe : AbstractDoubleTimeSource(DurationUnit.MILLISECONDS)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)

        let sema = try #require(ctx.sema)
        let kotlinTime = ["kotlin", "time"].map { ctx.interner.intern($0) }
        let ownerSymbol = try #require(sema.symbols.lookup(fqName: kotlinTime + [
            ctx.interner.intern("AbstractDoubleTimeSource"),
        ]))
        let ownerType = sema.types.make(.classType(ClassType(
            classSymbol: ownerSymbol,
            args: [],
            nullability: .nonNull
        )))
        let durationUnitSymbol = try #require(sema.symbols.lookup(fqName: kotlinTime + [
            ctx.interner.intern("DurationUnit"),
        ]))
        let durationUnitType = sema.types.make(.classType(ClassType(
            classSymbol: durationUnitSymbol,
            args: [],
            nullability: .nonNull
        )))
        let constructorSymbol = try #require(sema.symbols.lookupAll(
            fqName: kotlinTime + [
                ctx.interner.intern("AbstractDoubleTimeSource"),
                ctx.interner.intern("<init>"),
            ]
        ).first { sema.symbols.symbol($0)?.kind == .constructor })
        let constructorInfo = try #require(sema.symbols.symbol(constructorSymbol))
        #expect(constructorInfo.visibility == .public)

        let signature = try #require(sema.symbols.functionSignature(for: constructorSymbol))
        #expect(signature.receiverType == ownerType)
        #expect(signature.parameterTypes == [durationUnitType])
        #expect(signature.returnType == ownerType)
        // TimeSources.kt supplies these concrete/abstract library types. The
        // ordinary declarations, rather than invented shells, own their hierarchy.
        let comparableMarksName = ["kotlin", "time", "TimeSource", "WithComparableMarks"].map(ctx.interner.intern)
        let comparableMarks = try #require(sema.symbols.lookup(fqName: comparableMarksName))
        let longSource = try #require(sema.symbols.lookup(fqName: kotlinTime + [ctx.interner.intern("AbstractLongTimeSource")]))
        let testSource = try #require(sema.symbols.lookup(fqName: kotlinTime + [ctx.interner.intern("TestTimeSource")]))
        for (nominal, parent) in [(ownerSymbol, comparableMarks), (longSource, comparableMarks), (testSource, longSource)] {
            #expect(sema.symbols.isSourceBackedSymbol(nominal))
            #expect(!sema.symbols.isSyntheticStubSymbol(nominal))
            #expect(sema.symbols.directSupertypes(for: nominal).contains(parent))
        }
    }

    @Test
    func noStdlibDoesNotInventConcreteTimeSources() throws {
        let ctx = makeContextFromSource("""
        import kotlin.time.AbstractDoubleTimeSource
        import kotlin.time.AbstractLongTimeSource
        import kotlin.time.TestTimeSource

        fun probe(a: AbstractDoubleTimeSource, b: AbstractLongTimeSource, c: TestTimeSource) {}
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        for name in ["AbstractDoubleTimeSource", "AbstractLongTimeSource", "TestTimeSource"] {
            #expect(sema.symbols.lookupAll(fqName: ["kotlin", "time", name].map(ctx.interner.intern)).isEmpty)
        }
    }
}

@Suite
struct BufferedWriterSourceOwnershipTests {
    @Test(arguments: [false, true])
    func sourceAndImportedWriterKeepTheirPublicSourceOwner(libraryMode: Bool) throws {
        if libraryMode { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(from: """
        import kotlin.io.bufferedWriter
        fun writer(out: java.io.OutputStream) = out.bufferedWriter()
        """, emit: libraryMode ? .executable : .kirDump, includeStdlib: true, allowDefaultStdlibLibrary: libraryMode)
        #expect(!ctx.diagnostics.hasError)
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
        let sema = try #require(ctx.sema)
        let functions = sema.symbols.lookupAll(fqName: ["kotlin", "io", "bufferedWriter"].map(ctx.interner.intern))
            .filter { sema.symbols.symbol($0)?.kind == .function }
        #expect(functions.count == 1)
        let owner = try #require(functions.first)
        if libraryMode {
            #expect(sema.symbols.symbol(owner)?.flags.contains(.importedLibrary) == true)
        } else {
            #expect(sema.symbols.symbol(owner)?.flags.contains(.synthetic) == false)
            #expect(sema.symbols.isSourceBackedSymbol(owner))
        }
    }
}

@Suite
struct KtorIOCoverageSourceTests {
    @Test
    func ktorPosixDispatcherImportsNativeIO() throws {
        let ctx = try semaContext(from: [
            """
            package io.ktor.utils.io
            import kotlinx.coroutines.CoroutineDispatcher
            expect fun ioDispatcher(): CoroutineDispatcher
            """,
            """
            package io.ktor.utils.io
            import kotlinx.coroutines.CoroutineDispatcher
            import kotlinx.coroutines.Dispatchers
            import kotlinx.coroutines.IO

            public actual fun ioDispatcher(): CoroutineDispatcher = Dispatchers.IO
            """,
            """
            package io.ktor.utils.io
            import kotlinx.coroutines.CoroutineDispatcher
            import kotlinx.coroutines.IO

            fun importedIODispatcher(): CoroutineDispatcher = IO
            """,
        ], includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let symbols = try #require(ctx.sema?.symbols)
        let io = try #require(symbols.lookupAll(fqName: ["kotlinx", "coroutines", "IO"].map(ctx.interner.intern)).first)
        let info = try #require(symbols.symbol(io))
        #expect(info.visibility == .public)
        #expect(symbols.isSourceBackedSymbol(io))
        let file = try #require(symbols.sourceFileID(for: io))
        #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlinx/coroutines/Dispatchers.kt")
    }

    @Test
    func ktorImportsResolveBundledAPIsAndOwnedDiscard() throws {
        let ctx = try semaContext(from: [
            """
            package io.ktor.utils.io.core
            import kotlinx.io.Source
            import kotlinx.io.InternalIoApi

            @OptIn(InternalIoApi::class)
            val Source.remaining: Long
                get() = buffer.size

            @OptIn(InternalIoApi::class)
            fun Source.discard(count: Long = Long.MAX_VALUE): Long {
                request(count)
                val countToDiscard = minOf(count, remaining)
                buffer.skip(countToDiscard)
                return countToDiscard
            }
            """,
            """
            package io.ktor.utils.io
            import io.ktor.utils.io.core.*
            import kotlinx.io.*
            import kotlinx.coroutines.*
            import kotlin.text.Charsets

            @OptIn(ExperimentalCoroutinesApi::class)
            fun copy(error: Throwable): Throwable? =
                if (error is CopyableThrowable<*>) error.createCopy() else error

            fun read(buffer: Buffer, source: Source): String {
                source.discard(2)
                source.discard(1)
                buffer.readString(0L, Charsets.UTF_8)
                buffer.readString(Charsets.UTF_8)
                return buffer.readString()
            }
            """,
        ], includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)

        let symbols = try #require(ctx.sema?.symbols)
        for fqName in [
            "kotlinx.coroutines.CopyableThrowable",
            "kotlinx.io.readString",
        ] {
            let found = symbols.lookupAll(fqName: fqName.split(separator: ".").map { ctx.interner.intern(String($0)) })
            #expect(!found.isEmpty)
            #expect(found.allSatisfy(symbols.isSourceBackedSymbol))
            #expect(found.allSatisfy { symbols.externalLinkName(for: $0) == nil })
        }
        #expect(symbols.lookupAll(fqName: ["kotlinx", "io", "discard"].map(ctx.interner.intern)).isEmpty)
    }
}

@Suite
struct Base64MemberAvailabilityTests {
    @Test
    func encodeAndDecodeIntoMembersResolve() throws {
        let source = """
        import kotlin.io.encoding.Base64
        import kotlin.io.encoding.ExperimentalEncodingApi

        @OptIn(ExperimentalEncodingApi::class)
        fun probe() {
            val src = "hello".encodeToByteArray()
            val encDst = ByteArray(16)
            val encDefault: Int = Base64.encodeIntoByteArray(src, encDst)
            val encFull: Int = Base64.encodeIntoByteArray(src, encDst, 4, 0, src.size)
            val encNamed: Int = Base64.encodeIntoByteArray(src, encDst, destinationOffset = 0)
            val decDst = ByteArray(16)
            val decDefault: Int = Base64.decodeIntoByteArray(encDst, decDst)
            val decCharSeq: Int = Base64.decodeIntoByteArray("aGVsbG8=", decDst)
            val encUrlSafe: Int = Base64.UrlSafe.encodeIntoByteArray(src, encDst)
            val decMime: Int = Base64.Mime.decodeIntoByteArray(encDst, decDst, 0, 0, encDefault)
            val decPem: Int = Base64.Pem.decodeIntoByteArray("aGVsbG8=", decDst, 1)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "Expected Base64 members to resolve: \(errors)")
    }

    @Test
    func nonExistentAndInternalMembersAreRejected() throws {
        // `decodeIntoArray` does not exist on JVM (unresolved reference), and
        // `paddingOption` is an internal member of `kotlin.io.encoding.Base64`
        // (kotlinc: "cannot access ... it is internal"). Both must stay
        // rejected: SEMA-0024 unresolved member or SEMA-0044 internal member.
        let expressions = [
            "Base64.decodeIntoArray(ByteArray(4), ByteArray(4))",
            "Base64.decodeIntoArray(\"aGVsbG8=\", ByteArray(4))",
            "Base64.paddingOption",
            "Base64.UrlSafe.paddingOption",
        ]
        let sources = expressions.enumerated().map { index, expression in
            """
            package rejected\(index)
            import kotlin.io.encoding.Base64
            import kotlin.io.encoding.ExperimentalEncodingApi

            @OptIn(ExperimentalEncodingApi::class)
            fun probe() {
                println(\(expression))
            }
            """
        }
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for (index, path) in paths.enumerated() {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(!errors.isEmpty, "Expected rejection of \(expressions[index])")
                #expect(
                    errors.contains { $0.code == "KSWIFTK-SEMA-0024" || $0.code == "KSWIFTK-SEMA-0044" },
                    "Expected unresolved/internal member diagnostic for \(expressions[index]), got \(errors)"
                )
            }
        }
    }
}

@Suite
struct DurationFactoryImportTests {
    private static let units = [
        "nanoseconds", "microseconds", "milliseconds", "seconds", "minutes", "hours", "days",
    ]
    private static let factories = units.flatMap { unit in
        ["1", "2L", "1.5"].map { "println(\($0).\(unit))" }
    }.joined(separator: "\n")

    @Test(arguments: ["", "import kotlin.time.*", "import kotlin.time.Duration"])
    func factoriesRequireCompanionImports(imports: String) throws {
        let ctx = try semaContext(from: "\(imports)\nfun main() {\n\(Self.factories)\n}", expecting: [.error(count: 21)], includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.count == 21, "Got: \(errors)")
        for unit in Self.units {
            #expect(errors.contains { $0.message.contains(unit) })
        }
    }

    @Test
    func explicitImportsResolveAllNumericFactories() throws {
        let imports = Self.units.map { "import kotlin.time.Duration.Companion.\($0)" }
            .joined(separator: "\n")
        let (sema, interner) = try SemaFixture(surface: "Duration factories", includeStdlib: true).make(
            source: "\(imports)\nfun main() {\n\(Self.factories)\n}"
        )
        let package = ["kotlin", "time"].map { interner.intern($0) }
        let companion = package + [interner.intern("Duration"), interner.intern("Companion")]
        for unit in Self.units {
            let name = interner.intern(unit)
            #expect(sema.symbols.lookupAll(fqName: package + [name]).isEmpty)
            let properties = sema.symbols.lookupAll(fqName: companion + [name]).filter {
                sema.symbols.symbol($0)?.kind == .property
            }
            #expect(properties.count == 3)
            let receivers = properties.compactMap { sema.symbols.extensionPropertyReceiverType(for: $0) }
            for receiver in [sema.types.intType, sema.types.longType, sema.types.doubleType] {
                #expect(receivers.contains(receiver))
            }
        }
    }

    @Test
    func aliasesAndCompanionReceiverScopesResolve() throws {
        _ = try SemaFixture(surface: "Duration companion scope", includeStdlib: true).make(source: """
        import kotlin.time.Duration
        import kotlin.time.Duration.Companion.seconds as sec

        fun main() {
            println(1.sec)
            println(2L.sec)
            println(1.5.sec)
            Duration.run { println(1.seconds); println(2L.minutes); println(1.5.hours) }
            with(Duration) { println(1.days); println(2L.microseconds); println(1.5.nanoseconds) }
        }
        """)
    }

    @Test
    func importsDoNotLeakToOtherNamesOrFiles() throws {
        let sources = [
            "import kotlin.time.Duration.Companion.seconds\nfun imported() = 1.seconds",
            "fun unimported() = 1.seconds",
            "import kotlin.time.Duration.Companion.seconds as sec\nfun original() = 1.seconds",
            "import kotlin.time.Duration.Companion.seconds\nfun otherUnit() = 1.minutes",
            "package kotlin.time\nfun samePackage() = 1.seconds",
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            #expect(diagnosticsForPath(paths[0], in: ctx).allSatisfy { $0.severity != .error })
            for path in paths.dropFirst() {
                #expect(diagnosticsForPath(path, in: ctx).contains { $0.severity == .error })
            }
        }
    }
}

/// KUU-1263/KUU-1468: clock getters unavailable in Kotlin/JVM must not resolve through bundled source.
@Suite
struct RemovedSystemTimeFunctionTests {
    @Test
    func removedFunctionsAreUnresolvedForAllImportStyles() throws {
        let names = ["getTimeMillis", "getTimeMicros", "getTimeNanos"]
        let styles = ["explicit", "wildcard", "alias", "qualified"]
        var sources: [String] = []
        var callNames: [String] = []
        for name in names {
            for style in styles {
                let declaration: String
                let callName: String
                switch style {
                case "explicit":
                    declaration = "import kotlin.system.\(name)\nfun now(): Long = \(name)()"
                    callName = name
                case "wildcard":
                    declaration = "import kotlin.system.*\nfun now(): Long = \(name)()"
                    callName = name
                case "alias":
                    declaration = "import kotlin.system.\(name) as removedClock\nfun now(): Long = removedClock()"
                    callName = "removedClock"
                default:
                    declaration = "fun now(): Long = kotlin.system.\(name)()"
                    callName = ""
                }
                sources.append("package probe\(sources.count)\n" + declaration)
                callNames.append(callName)
            }
        }
        // Compile the bundled stdlib once while keeping each import scope isolated.
        let ctx = makeContextFromSources(sources, includeStdlib: true)
        do {
            try runSema(ctx)
        } catch {
            // Sema reports errors before throwing; assert each file's failure below.
        }
        for (index, callName) in callNames.enumerated() {
            #expect(ctx.diagnostics.diagnostics.contains {
                guard $0.severity == .error, let range = $0.primaryRange else { return false }
                return ctx.sourceManager.path(of: range.start.file).hasSuffix("/input\(index).kt")
                    && ["KSWIFTK-SEMA-0022", "KSWIFTK-SEMA-0023"].contains($0.code)
                    && $0.message.contains("Unresolved")
                    && (callName.isEmpty || $0.message.contains("'\(callName)'"))
            }, "Expected unresolved removed API in input\(index), got: \(ctx.diagnostics.diagnostics)")
        }
        let sema = try #require(ctx.sema)
        for name in names {
            let fq = ["kotlin", "system", name].map { ctx.interner.intern($0) }
            #expect(sema.symbols.lookupAll(fqName: fq).isEmpty)
        }
    }

    @Test
    func wildcardImportStillAllowsUserDefinedClockFunctions() throws {
        let ctx = try semaContext(from: """
        import kotlin.system.*
        fun getTimeMillis(): Long = 1L
        fun getTimeMicros(): Long = 2L
        fun getTimeNanos(): Long = 2L
        fun now(): Long = getTimeMillis() + getTimeMicros() + getTimeNanos()
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
    }
}

/// KUU-3420: Kotlin 2.4.20 does not resolve these bundled String extensions.
@Suite
struct RemovedStringIndentFunctionTests {
    @Test
    func removedIndentOverloadsAreUnresolved() throws {
        let ctx = makeContextFromSource("""
        package probe
        fun noArgument(): String = "a".indent()
        fun withArgument(): String = "a".indent(2)
        """, includeStdlib: true)

        do {
            try runSema(ctx)
        } catch {
            // Sema reports errors before throwing; assert both overloads below.
        }

        let unresolvedIndentCalls = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.message.contains("Unresolved") && $0.message.contains("'indent'")
        }
        #expect(
            unresolvedIndentCalls.count == 2,
            "Expected both removed overloads to be unresolved, got: \(ctx.diagnostics.diagnostics)"
        )

        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "text", "indent"].map { ctx.interner.intern($0) }
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }
}
