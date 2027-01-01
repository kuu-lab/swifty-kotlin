#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing
import TestStdlibCache

@Suite
struct ExplicitImportResolutionTests {
    /// KUU-2068: adding a packaged singleton must not expose its bare value
    /// through the global classifier index in unrelated files.
    @Test(arguments: ["", "package sample", "import sample.*", "import sample.Utility", "import sample.Utility as Alias"])
    func packagedObjectValuesRequireLexicalImports(importDirective: String) throws {
        let owner = """
        package sample
        object Utility { fun compare(a: Any?, b: Any?): Boolean = a === b }
        """
        let name = importDirective.contains("as Alias") ? "Alias" : "Utility"
        let usage = """
        \(importDirective)
        fun same(a: Any?, b: Any?): Boolean = \(name).compare(a, b)
        fun qualified(a: Any?, b: Any?): Boolean = sample.Utility.compare(a, b)
        """
        try withTemporaryFiles(contents: [owner, usage]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try? runSema(ctx)
            let errors = diagnosticsForPath(paths[1], in: ctx).filter { $0.severity == .error }
            if importDirective.isEmpty {
                #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0022" && $0.message.contains("Utility") })
            } else {
                #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")
            }
        }
    }

    @Test
    func aliasHistoryPermitsOnlyFunctionOverloadsAndIgnoresFailedImports() throws {
        let ctx = try semaContext(from: [
            """
            package aliasA
            fun one(value: Int): Int = value
            class Box
            private class Hidden
            """,
            """
            package aliasB
            fun two(value: String): String = value
            """,
            """
            package aliasesValid
            import aliasA.one as shared
            import aliasB.two as shared
            fun selectInt(): Int = shared(1)
            fun selectString(): String = shared("one")
            """,
            """
            package aliasesFunctionFirst
            import aliasA.one as clash
            import aliasA.Box as clash
            """,
            """
            package aliasesClassifierFirst
            import aliasA.Box as clash
            import aliasB.two as clash
            """,
            """
            package aliasesUnresolved
            import aliasA.missing as recovered
            import aliasA.Box as recovered
            fun recoveredType(value: recovered): recovered = value
            """,
            """
            package aliasesInvisible
            import aliasA.Hidden as recovered
            import aliasB.two as recovered
            fun invisibleRecoveredCall(): String = recovered("three")
            """,
        ], expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0023", severity: .error).count == 2)
        #expect(!ctx.diagnosticsWithCode("KSWIFTK-SEMA-UNRESOLVED-IMPORT", severity: .error).isEmpty)
        #expect(!ctx.diagnosticsWithCode("KSWIFTK-SEMA-0040", severity: .error).isEmpty)
        let sema = try #require(ctx.sema)
        let one = try #require(ctx.symbol("aliasA.one"))
        let two = try #require(ctx.symbol("aliasB.two"))
        #expect(sema.bindings.callBindings.values.count {
            $0.chosenCallee == one && $0.parameterMapping == [0: 0]
        } == 1)
        #expect(sema.bindings.callBindings.values.count {
            $0.chosenCallee == two && $0.parameterMapping == [0: 0]
        } == 2)
        let box = try #require(ctx.symbol("aliasA.Box"))
        let recoveredType = try #require(ctx.symbol("aliasesUnresolved.recoveredType"))
        let signature = try #require(sema.symbols.functionSignature(for: recoveredType))
        guard case let .classType(result) = sema.types.kind(of: signature.returnType) else {
            Issue.record("Expected recovered classifier alias to retain the nominal result")
            return
        }
        #expect(result.classSymbol == box)
    }

    private func context(inputs: [String], useArtifact: Bool) throws -> CompilationContext {
        let artifact: String?
        if useArtifact {
            TestStdlibCache.shared.prepare()
            artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        } else {
            artifact = nil
        }
        let ctx = makeCompilationContext(
            inputs: inputs,
            includeStdlib: true,
            stdlibLibraryPath: artifact,
            allowDefaultStdlibLibrary: false
        )
        if useArtifact {
            #expect(ctx.options.stdlibLibraryPath == artifact)
            #expect(!ctx.options.includeStdlib)
        } else {
            #expect(ctx.options.stdlibLibraryPath == nil)
            #expect(ctx.options.includeStdlib)
        }
        return ctx
    }

    private func context(source: String, useArtifact: Bool) throws -> CompilationContext {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = try context(inputs: [path], useArtifact: useArtifact)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    @Test
    func companionPropertyDirectImportsResolve() throws {
        let source = try repositoryFileSource("Tests/SharedFixtures/Kotlin/companion_property_direct_import.kt")
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func classCompanionMembersCanBeImportedThroughClassName() throws {
        let source = """
        import Foo.BAR
        import Foo.answer as companionAnswer

        class Foo {
            companion object {
                val BAR = 42
                fun answer(): Int = BAR
            }
        }

        fun importedProperty(): Int = BAR
        fun importedFunction(): Int = companionAnswer()
        """
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = try context(inputs: [path], useArtifact: true)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors.map(\.message))")
    }

    @Test
    func companionPropertyImportsResolveWithUnrelatedImplicitReceivers() throws {
        let source = """
        import kotlin.Int.Companion.MAX_VALUE
        import kotlin.Long.Companion.MIN_VALUE as longMin
        import kotlin.time.Duration
        import kotlin.time.Duration.Companion.ZERO as zeroDuration

        fun String.maximum(): Int = MAX_VALUE
        class Reader {
            fun minimum(): Long = longMin
            fun zero(): Duration = with("receiver") { zeroDuration }
        }
        fun shadow(): Int { val MAX_VALUE = 7; return MAX_VALUE }
        """
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func inheritedObjectMemberImportsResolve() throws {
        let source = """
        import C.inherited
        import C.fromInterface
        import C.genericFromSuper
        import C.overload
        import C.own
        import C.ownExtension
        import C.ext
        import C.g1
        import C.g2
        import C.fromClass
        import HidingC.inherited as hiddenInherited

        interface FromInterface<T> {
            fun <E> E.fromInterface(): E = this
            fun genericFromSuper(value: T): T = value
            fun genericFromSuper(): T? = null
        }
        open class Base {
            open fun inherited(): String = "OK"
            fun overload(value: Int): String = "int"
            fun overload(value: String): String = "string"
            val <E> E.fromClass: E get() = this
        }
        object C : Base(), FromInterface<String> {
            fun own(): String = "OK"
            fun Boolean.ownExtension(): Int = 3
            val Int.ext: Int get() = 6
            fun <E> g1(value: E): E = value
            val <E> E.g2: E get() = this
        }
        object HidingC : Base() {
            override fun inherited(): String = "hidden"
        }

        fun importedClassMember(): String = inherited()
        fun importedInterfaceExtension(): Int = 9.fromInterface()
        fun importedClassExtensionProperty(): String = "OK".fromClass
        fun importedOwnExtension(): Int = true.ownExtension()
        fun importedOwnExtensionProperty(): Int = 5.ext
        fun importedGenericExtensionFunction(): String = g1("OK")
        fun importedGenericExtensionProperty(): String = "OK".g2
        fun importedGenericMember(): String = genericFromSuper("OK")
        fun importedGenericDefault(): String? = genericFromSuper()
        fun importedIntOverload(): String = overload(1)
        fun importedStringOverload(): String = overload("OK")
        fun importedOwnMember(): String = own()
        fun importedAlias(): String = hiddenInherited()
        fun qualified(): String = C.inherited()
        """
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [path],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let objectC = try #require(ctx.symbol("C"))
        let hidingC = try #require(ctx.symbol("HidingC"))
        let importedCallNames: Set<String> = [
            "inherited", "fromInterface", "fromClass", "genericFromSuper", "overload", "own",
            "hiddenInherited", "ownExtension", "ext", "g1", "g2",
        ]
        let importedCalls = sema.bindings.callBindings.compactMap { expression, binding -> (String, SymbolID?)? in
            let sourceName: InternedString?
            switch ast.arena.expr(expression) {
            case let .call(callee, _, _, _):
                if case let .nameRef(name, _) = ast.arena.expr(callee) {
                    sourceName = name
                } else {
                    sourceName = nil
                }
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                sourceName = name
            default:
                sourceName = nil
            }
            guard let sourceName,
                  let range = ast.arena.exprRange(expression),
                  ctx.sourceManager.path(of: range.start.file) == path
            else { return nil }
            let nameText = ctx.interner.resolve(sourceName)
            guard importedCallNames.contains(nameText) else { return nil }
            return (nameText, binding.dispatchReceiverSymbol)
        }
        #expect(importedCalls.count == 14, "Unexpected imported calls: \(importedCalls)")
        #expect(importedCalls.allSatisfy { name, receiver in
            receiver == (name == "hiddenInherited" ? hidingC : objectC)
        }, "Imported calls must retain their singleton dispatch receiver: \(importedCalls)")
    }

    /// KUU-4510: an imported member extension declared in a generic supertype
    /// must specialize its class type parameters from the imported object —
    /// `C : I<String>` binds `T` while the receiver binds `E`.
    @Test
    func importedGenericSupertypeMemberExtensionInfersMethodTypeParameter() throws {
        let source = """
        import C.fi

        interface I<T> {
            fun <E> E.fi(): E = this
        }
        object C : I<String>

        fun importedExtension(): Int = 9.fi()
        fun importedExtensionString(): String = "OK".fi()
        """
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [path],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let objectC = try #require(ctx.symbol("C"))
        let fiName = ctx.interner.intern("fi")
        let importedReceivers = sema.bindings.callBindings.compactMap { expression, binding -> SymbolID? in
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr(expression),
                  name == fiName
            else { return nil }
            return binding.dispatchReceiverSymbol
        }
        #expect(importedReceivers == [objectC, objectC],
                "Imported member extension calls must bind C as the dispatch receiver: \(importedReceivers)")
    }

    @Test(arguments: [
        "", "import library.*", "import library.answer", "import library.answer as renamed",
        "import library.ordinary", "import library.ordinary as renamed",
    ])
    func extensionPropertyImportsStillRequireReceiver(importDirective: String) throws {
        let declarations = """
        package library
        object Singleton
        val Singleton.answer: Int get() = 42
        val Int.ordinary: Int get() = this
        """
        let name = importDirective.contains("as renamed") ? "renamed"
            : importDirective.contains("ordinary") ? "ordinary" : "answer"
        let usage = """
        package app
        \(importDirective)
        fun read(): Int = \(name)
        """
        let ctx = try semaContext(from: [declarations, usage], expecting: [.anySeverity("KSWIFTK-SEMA-0022", atLeast: true)], includeStdlib: false)
        let errors = diagnosticsForPath(ctx.inputPath(1), in: ctx).filter { $0.severity == .error }
        #expect(errors.count == 1, "Unexpected diagnostics: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0022")
    }

    /// KUU-2731: a star-imported non-callable property must not hide a
    /// same-named default-imported function in call syntax.
    @Test
    func starImportedPropertyDoesNotShadowDefaultImportedFunctionCall() throws {
        let owner = """
        package kk
        val emptyMap: Map<String, String> = mapOf()
        """
        let usage = """
        package kk.impl
        import kk.*
        class DM { var backing: Map<String, String> = emptyMap() }
        """
        try withTemporaryFiles(contents: [owner, usage]) { paths in
            let ctx = try context(inputs: paths, useArtifact: true)
            try runSema(ctx)
            let errors = diagnosticsForPath(paths[1], in: ctx).filter { $0.severity == .error }
            #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")
        }
    }

    @Test
    func unusedUnresolvedExplicitImportsAreDiagnosed() throws {
        let source = """
        import kotlin.js.collections.asJsMapView
        import kotlin.js.collections.asJsReadonlyArrayView
        import kotlin.js.collections.asJsSetView
        fun main() {}
        """
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)

        let unresolvedImports = ctx.diagnosticsWithCode("KSWIFTK-SEMA-UNRESOLVED-IMPORT")
        #expect(DiagnosticRegistry.lookup("KSWIFTK-SEMA-UNRESOLVED-IMPORT")?.pass == "SEMA")
        #expect(unresolvedImports.count == 3, "Expected all three unused imports to be rejected: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func unresolvedMemberImportIsDiagnosedEvenWhenMemberIsUsed() throws {
        let source = """
        @file:OptIn(kotlin.js.ExperimentalJsExport::class, kotlin.js.ExperimentalJsCollectionsApi::class)
        import kotlin.js.collections.asJsMapView
        fun use(values: MutableMap<String, Int>) {
            values.asJsMapView()
        }
        """
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)

        let importErrors = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.message == "Unresolved import path."
        }
        #expect(importErrors.count == 1, "Expected the unused-as-import error while the member call still resolves: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nestedMemberAndExtensionImportsResolve() throws {
        let source = """
        import kotlin.collections.Map.Entry
        import kotlin.collections.Map.Entry as MapEntry
        import kotlin.ranges.isEmpty

        fun identity(entry: Entry<String, Int>): Entry<String, Int> = entry
        fun identityAlias(entry: MapEntry<String, Int>): MapEntry<String, Int> = entry
        fun isEmpty(range: IntRange): Boolean = range.isEmpty()
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = try context(inputs: paths, useArtifact: true)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test
    func javaLangIllegalArgumentExceptionImportResolvesAsKotlinType() throws {
        let source = """
        import java.lang.IllegalArgumentException
        import java.lang.IllegalArgumentException as JavaIllegalArgumentException

        fun fromImportedName(): IllegalArgumentException = JavaIllegalArgumentException("alias")
        fun kotlinFromJava(value: JavaIllegalArgumentException): kotlin.IllegalArgumentException = value
        fun javaFromKotlin(value: kotlin.IllegalArgumentException): JavaIllegalArgumentException = value
        fun withMessageAndCause(cause: Throwable): JavaIllegalArgumentException =
            JavaIllegalArgumentException("message", cause)
        """
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let javaAlias = try #require(ctx.symbol("java.lang.IllegalArgumentException"))
        #expect(sema.symbols.symbol(javaAlias)?.kind == .typeAlias)
    }

    @Test
    func javaUtilNoSuchElementExceptionImportResolvesAsKotlinType() throws {
        let source = """
        import java.util.NoSuchElementException
        import java.util.NoSuchElementException as JavaNoSuchElementException

        fun fromImportedName(): NoSuchElementException = JavaNoSuchElementException("empty")
        fun kotlinFromJava(value: JavaNoSuchElementException): kotlin.NoSuchElementException = value
        fun javaFromKotlin(value: kotlin.NoSuchElementException): JavaNoSuchElementException = value
        """
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let javaAlias = try #require(ctx.symbol("java.util.NoSuchElementException"))
        #expect(sema.symbols.symbol(javaAlias)?.kind == .typeAlias)
    }

    @Test
    func bundledExceptionConstructorAndUseBindingsFromArtifact() throws {
        let source = """
        package golden.sema

        // KSP-795: AutoCloseable.closeFinally preserves the primary exception and
        // suppresses a close exception when use() closes a failing resource.

        class ThrowingResource(private val throwOnClose: Boolean) : AutoCloseable {
            override fun close() {
                if (throwOnClose) throw IllegalStateException("close")
            }
        }

        fun useWithoutPrimary(): String {
            return try {
                ThrowingResource(true).use { "body" }
            } catch (e: Throwable) {
                e.message ?: "null"
            }
        }

        fun useWithPrimary(): Throwable {
            return try {
                ThrowingResource(true).use {
                    throw IllegalStateException("primary")
                }
            } catch (e: Throwable) {
                e
            }
        }

        fun useWithNullReceiver(): String {
            val resource: AutoCloseable? = null
            return resource.use { if (it == null) "null" else "resource" }
        }


        fun fromNoArg(): IllegalArgumentException = IllegalArgumentException()

        fun fromMessage(message: String?): IllegalArgumentException = IllegalArgumentException(message)

        fun fromCause(cause: Throwable?): IllegalArgumentException = IllegalArgumentException(cause)

        fun fromMessageCause(message: String?, cause: Throwable?): IllegalArgumentException =
            IllegalArgumentException(message, cause)

        fun main() {
            val message: String? = "argument"
            val exceptionCause: Throwable? = Exception("cause")
            println(fromNoArg().message ?: "null")
            println(fromMessage(message).message ?: "null")
            println(fromCause(exceptionCause).cause?.message ?: "null")
            println(fromMessageCause(message, exceptionCause).cause?.message ?: "null")
        }


        fun noSuchElementExceptionNoArg(): NoSuchElementException = NoSuchElementException()

        fun noSuchElementExceptionMessage(message: String?): NoSuchElementException =
            NoSuchElementException(message)

        fun catchNoSuchElementException(): String =
            try {
                throw NoSuchElementException("empty")
            } catch (e: NoSuchElementException) {
                e.message ?: "null"
            }
        """
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let throwableSymbol = try #require(ctx.symbol("kotlin.Throwable"))
        let throwable = sema.types.make(.classType(ClassType(
            classSymbol: throwableSymbol, args: [], nullability: .nonNull
        )))
        let string = sema.types.stringType
        let nullableString = sema.types.makeNullable(string)
        let nullableThrowable = sema.types.makeNullable(throwable)
        let constructors: [String: [TypeID]] = [
            "IllegalArgumentException()": [],
            "IllegalArgumentException(message)": [nullableString],
            "IllegalArgumentException(cause)": [nullableThrowable],
            "IllegalArgumentException(message, cause)": [nullableString, nullableThrowable],
            "NoSuchElementException()": [],
            "NoSuchElementException(message)": [nullableString],
            "NoSuchElementException(\"empty\")": [nullableString],
        ]
        var observedConstructors: Set<String> = []
        var useResults: [TypeID] = []
        for (expression, binding) in sema.bindings.callBindings {
            guard let range = ast.arena.exprRange(expression),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let symbol = sema.symbols.symbol(binding.chosenCallee)
            else { continue }
            let spelling = String(ctx.sourceManager.slice(range))
            if let expected = constructors[spelling] {
                let signature = try #require(sema.symbols.functionSignature(for: symbol.id))
                #expect(symbol.kind == .constructor)
                #expect(signature.parameterTypes == expected)
                observedConstructors.insert(spelling)
            }
            let fqName = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
            if fqName == "kotlin.use" {
                useResults.append(try #require(sema.bindings.exprTypes[expression]))
            }
        }
        #expect(observedConstructors == Set(constructors.keys))
        #expect(useResults.count == 3)
        #expect(useResults.filter { $0 == string }.count == 2)
        #expect(useResults.filter { $0 == throwable }.count == 1)
    }

    @Test
    func unknownJavaUtilExceptionImportRemainsUnresolved() throws {
        let source = """
        import java.util.KUU2296UnknownException
        """
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)
        let unresolvedImports = ctx.diagnosticsWithCode("KSWIFTK-SEMA-UNRESOLVED-IMPORT")
        #expect(unresolvedImports.count == 1, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func wildcardImportFromObjectIsDiagnosed() throws {
        let source = """
        package probes
        import probes.Holder.*

        @AliasedAnn(1)
        class ViaStar

        object Holder {
            annotation class AliasedAnn(val v: Int)
        }
        """
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)

        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0027")
        #expect(diagnostics.count == 1, "Expected the object wildcard import to be rejected: \(ctx.diagnostics.diagnostics)")
        #expect(diagnostics.first?.message == "Cannot import on demand from object 'Holder'.")
    }

    @Test
    func explicitlyImportedMathConstantsResolveInArtifactMode() throws {
        let source = """
        package golden.sema

        import kotlin.math.E
        import kotlin.math.PI

        fun readE(): Double = E
        fun readPI(): Double = PI
        fun copyE(): Double { val copied = E; return copied }
        fun copyPI(): Double { val copied = PI; return copied }
        fun rawBitsE(): Long = E.toRawBits()
        fun rawBitsPI(): Long = PI.toRawBits()
        """
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)

        var constantReferences: [String: Int] = [:]
        var rawBitsCalls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: ctx) else { continue }
            switch ast.arena.expr(id) {
            case let .nameRef(name, _):
                let spelling = ctx.interner.resolve(name)
                guard spelling == "E" || spelling == "PI" else { continue }
                let target = try #require(sema.bindings.identifierSymbol(for: id))
                let declaration = try #require(sema.symbols.symbol(target))
                #expect(declaration.kind == .property)
                #expect(declaration.fqName.map(ctx.interner.resolve) == ["kotlin", "math", spelling])
                #expect(sema.bindings.exprType(for: id) == sema.types.doubleType)
                constantReferences[spelling, default: 0] += 1
            case let .memberCall(receiver, name, _, _, _) where ctx.interner.resolve(name) == "toRawBits":
                let target = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
                let declaration = try #require(sema.symbols.symbol(target))
                #expect(declaration.fqName.map(ctx.interner.resolve) == ["kotlin", "toRawBits"])
                #expect(sema.bindings.exprType(for: receiver) == sema.types.doubleType)
                #expect(sema.bindings.exprType(for: id) == sema.types.longType)
                rawBitsCalls += 1
            default:
                break
            }
        }
        #expect(constantReferences == ["E": 3, "PI": 3])
        #expect(rawBitsCalls == 2)
    }

    /// KUU-4008: `import java.lang.Math.*` must contribute the JDK static
    /// facade's members — including members kotlin.math does not provide —
    /// instead of being rewritten onto the kotlin.math package.
    @Test
    func javaLangMathStarImportResolvesStaticMembers() throws {
        let source = """
        import java.lang.Math.*

        fun mathStarImportCalls(x: Double): Double =
            asin(x) + sqrt(x) + pow(x, 2.0) + floorDiv(7, 2).toDouble() + toRadians(180.0)

        fun mathStarImportProperties(): Double = PI + E + TAU
        """
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    /// Two explicit star imports of the same simple name stay ambiguous, the
    /// same overload set kotlinc reports for `java.lang.Math.*` +
    /// `kotlin.math.*` (kotlin.math is not a default import, so the facade
    /// members are not silently replaced by kotlin.math declarations).
    @Test
    func javaLangMathAndKotlinMathStarImportsStayAmbiguous() throws {
        let source = """
        import java.lang.Math.*
        import kotlin.math.*

        fun ambiguousProbe(x: Double) = asin(x)
        """
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)
        let ambiguous = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0003")
        #expect(!ambiguous.isEmpty, "Expected star-import ambiguity: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func explicitAndAliasedNestedObjectImportsResolve() throws {
        let source = """
        package probes
        import probes.Holder.AliasedAnn
        import probes.Holder.AliasedAnn as RenamedAnn

        @AliasedAnn(1)
        class ViaExplicit

        @RenamedAnn(2)
        class ViaAlias

        object Holder {
            annotation class AliasedAnn(val v: Int)
        }
        """
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: ["import importfixture.library.*", "import importfixture.library"])
    func sourcePackageImportFallbackStillContributesMembers(importDirective: String) throws {
        let sources = [
            """
            package importfixture.library
            class Token
            fun token(): Token = Token()
            """,
            """
            package importfixture.direct
            fun directToken(): Int = 1
            """,
            """
            package importfixture.app
            \(importDirective)
            import importfixture.direct.directToken
            fun use(): Token = token()
            fun useDirect(): Int = directToken()
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        for fqName in ["importfixture.library.token", "importfixture.direct.directToken"] {
            let chosen = try #require(ctx.symbol(fqName))
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == chosen })
        }
    }

    @Test
    func samePackageOverloadDoesNotHideExplicitlyImportedFunction() throws {
        let sources = [
            """
            package imported
            fun choose(value: Any): String = "imported"
            """,
            """
            package repro
            fun min(first: Int, second: Int, third: Int): Int = first + second + third
            """,
            """
            package repro
            import kotlin.math.min
            import kotlin.math.min as min2
            import imported.choose
            fun minimum2(first: Int, second: Int): Int = min(first, second)
            fun minimum3(first: Int, second: Int, third: Int): Int = min(first, second, third)
            fun minimumAlias2(first: Int, second: Int): Int = min2(first, second)
            fun minimumQualified2(first: Int, second: Int): Int = kotlin.math.min(first, second)
            fun choose(value: String): String = "same-package"
            fun chooseResult(): String = choose("value")
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = try context(inputs: paths, useArtifact: true)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let twoArgumentCall = try #require(selectedCall(
                named: "min", inFunction: "minimum2", ast: ast, sema: sema, interner: ctx.interner
            ))
            let threeArgumentCall = try #require(selectedCall(
                named: "min", inFunction: "minimum3", ast: ast, sema: sema, interner: ctx.interner
            ))
            let aliasedCall = try #require(selectedCall(
                named: "min2", inFunction: "minimumAlias2", ast: ast, sema: sema, interner: ctx.interner
            ))
            let priorityCall = try #require(selectedCall(
                named: "choose", inFunction: "chooseResult", ast: ast, sema: sema, interner: ctx.interner
            ))

            #expect(twoArgumentCall.fqName == "kotlin.math.min")
            #expect(twoArgumentCall.arity == 2)
            #expect(threeArgumentCall.fqName == "repro.min")
            #expect(threeArgumentCall.arity == 3)
            #expect(aliasedCall.fqName == "kotlin.math.min")
            #expect(aliasedCall.arity == 2)
            #expect(priorityCall.fqName == "imported.choose")
        }
    }

    /// KUU-4216: kotlinx-coroutines Builders.kt declares a same-package
    /// `flow` builder next to `import ... unsafeFlow as flow`. The builder
    /// interception used to resolve the lambda call against the package-tier
    /// candidate alone, so the import never joined the overload set.
    @Test
    func aliasedImportWinsOverSamePackageBuilderForLambdaCall() throws {
        let sources = [
            """
            package lib
            class Flow<T>(val origin: String)
            class Collector<T>
            fun <T> unsafeFlow(block: suspend Collector<T>.() -> Unit): Flow<T> = Flow("unsafe")
            """,
            """
            package repro
            import lib.Flow
            import lib.unsafeFlow as flow
            fun <T> flow(block: suspend lib.Collector<T>.() -> Unit): Flow<T> = Flow("safe")
            fun call(): Flow<Int> = flow { }
            """,
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = try context(inputs: paths, useArtifact: true)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let lambdaCall = try #require(selectedCall(
                named: "flow", inFunction: "call", ast: ast, sema: sema, interner: ctx.interner
            ))
            #expect(lambdaCall.fqName == "lib.unsafeFlow")
        }
    }

    /// KUU-4216: with a competing same-package overload the merged set must
    /// still prefer the explicit import when both candidates accept the
    /// lambda, while ordinary arguments keep resolving to the same-package
    /// overload.
    @Test
    func aliasedImportKeepsSamePackageScalarOverloadReachable() throws {
        let sources = [
            """
            package lib
            class Flow<T>(val origin: String)
            class Collector<T>
            fun <T> unsafeFlow(block: suspend Collector<T>.() -> Unit): Flow<T> = Flow("unsafe")
            """,
            """
            package repro
            import lib.Flow
            import lib.unsafeFlow as flow
            fun <T> flow(block: suspend lib.Collector<T>.() -> Unit): Flow<T> = Flow("safe")
            fun flow(tag: Int): Flow<String> = Flow("int-$tag")
            fun lambdaCall(): Flow<Int> = flow { }
            fun scalarCall(): Flow<String> = flow(42)
            """,
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = try context(inputs: paths, useArtifact: true)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let lambdaCall = try #require(selectedCall(
                named: "flow", inFunction: "lambdaCall", ast: ast, sema: sema, interner: ctx.interner
            ))
            let scalarCall = try #require(selectedCall(
                named: "flow", inFunction: "scalarCall", ast: ast, sema: sema, interner: ctx.interner
            ))
            #expect(lambdaCall.fqName == "lib.unsafeFlow")
            #expect(scalarCall.fqName == "repro.flow")
        }
    }

    /// KUU-4214: kotlinx-coroutines Builders.kt hits the same
    /// import-alias/same-package collision inside `Sequence<T>.asFlow()`,
    /// where the extension receiver adds a second implicit receiver to the
    /// `flow { }` call.
    @Test
    func aliasedImportWinsInsideExtensionFunctionBuilder() throws {
        let sources = [
            """
            package lib
            class Flow<T>(val origin: String)
            class Collector<T>
            fun <T> unsafeFlow(block: suspend Collector<T>.() -> Unit): Flow<T> = Flow("unsafe")
            """,
            """
            package repro
            import lib.Flow
            import lib.unsafeFlow as flow
            fun <T> flow(block: suspend lib.Collector<T>.() -> Unit): Flow<T> = Flow("safe")
            fun <T> Sequence<T>.asFlow(): Flow<T> = flow { }
            """,
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = try context(inputs: paths, useArtifact: true)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

            let sema = try #require(ctx.sema)
            let unsafeFlow = try #require(ctx.symbol("lib.unsafeFlow"))
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == unsafeFlow })
        }
    }

    @Test
    func samePackageFunctionStillRequiresAnExplicitImport() throws {
        let source = """
        package repro
        fun min(first: Int, second: Int, third: Int): Int = first + second + third
        fun minimum2(first: Int, second: Int): Int = min(first, second)
        """
        let ctx = try semaContext(from: [source], expecting: [.anySeverity("KSWIFTK-SEMA-0480", atLeast: true)], includeStdlib: false)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0480" }, "Expected the missing-import call to remain inapplicable: \(errors)")
    }

    /// KUU-4260: an explicit import still outranks a same-package declaration
    /// when the call passes a lambda — upstream `flow/operators/Zip.kt` calls
    /// `unsafeFlow` through `import ...unsafeFlow as flow` inside package
    /// `kotlinx.coroutines.flow`, which also declares `flow`.
    @Test
    func aliasedImportShadowsSamePackageFunctionForLambdaCall() throws {
        let sources = [
            """
            package builders
            fun <T> flow(block: () -> T): T = block()
            fun <T> pick(block: (Int) -> T): T = block(0)
            """,
            """
            package imported
            fun <T> unsafeFlow(block: () -> T): T = block()
            fun <T> unsafePick(g: (Int, Int) -> T): T = g(0, 0)
            """,
            """
            package builders
            import imported.unsafeFlow as flow
            import imported.unsafePick as pick
            fun viaAlias(): Int = flow { 42 }
            fun viaSamePackage(): String = pick { value -> "v" + value }
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = try context(inputs: paths, useArtifact: true)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let aliasedCall = try #require(selectedCall(
                named: "flow", inFunction: "viaAlias", ast: ast, sema: sema, interner: ctx.interner
            ))
            let fallbackCall = try #require(selectedCall(
                named: "pick", inFunction: "viaSamePackage", ast: ast, sema: sema, interner: ctx.interner
            ))

            #expect(aliasedCall.fqName == "imported.unsafeFlow")
            #expect(fallbackCall.fqName == "builders.pick")
        }
    }

    /// The explicit-import tier is deliberately disabled for star imports.
    /// A same-package declaration must therefore remain reachable even when
    /// a wildcard import contributes an identically shaped candidate.
    @Test
    func wildcardImportDoesNotClaimExplicitTierWithoutStdlib() throws {
        let sources = [
            """
            package imported
            fun pick(value: Int): Int = value
            """,
            """
            package app
            import imported.*
            fun pick(value: Int): Int = value
            fun result(): Int = pick(1)
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let call = try #require(selectedCall(
                named: "pick", inFunction: "result", ast: ast, sema: sema, interner: ctx.interner
            ))
            #expect(call.fqName == "app.pick")
        }
    }

    /// Functional-literal fitting still runs in Swift. When the imported
    /// candidate has a non-function parameter, tier selection must fold that
    /// fact back into the original candidate set instead of hiding the
    /// same-package lambda overload.
    @Test
    func functionalLiteralMismatchFallsBackToSamePackageCandidateWithoutStdlib() throws {
        let sources = [
            """
            package imported
            fun pick(value: Int): Int = value
            """,
            """
            package app
            import imported.pick
            fun pick(block: () -> Int): Int = block()
            fun result(): Int = pick { 1 }
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let call = try #require(selectedCall(
                named: "pick", inFunction: "result", ast: ast, sema: sema, interner: ctx.interner
            ))
            #expect(call.fqName == "app.pick")
        }
    }


    @Test
    func scalarAliasTierKeepsViabilityFallbackWithoutStdlib() throws {
        let sources = [
            """
            package imported
            fun preferred(value: Int): Int = value
            """,
            """
            package app
            import imported.preferred as pick
            fun pick(value: Int): Int = value + 1
            fun pick(value: String): String = value
            fun viaImported(): Int = pick(1)
            fun viaPackage(): String = pick("x")
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let imported = try #require(selectedCall(
            named: "pick", inFunction: "viaImported", ast: ast, sema: sema, interner: ctx.interner
        ))
        let fallback = try #require(selectedCall(
            named: "pick", inFunction: "viaPackage", ast: ast, sema: sema, interner: ctx.interner
        ))
        #expect(imported.fqName == "imported.preferred")
        #expect(fallback.fqName == "app.pick")
    }

    private func selectedCall(
        named calleeName: String,
        inFunction functionName: String,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner
    ) -> (fqName: String, arity: Int)? {
        let function = ast.sortedFiles
            .flatMap { file in
                file.topLevelDecls.compactMap { declID -> FunDecl? in
                    guard case let .funDecl(function) = ast.arena.decl(declID),
                          interner.resolve(function.name) == functionName else {
                        return nil
                    }
                    return function
                }
            }
            .first
        guard let function else { return nil }

        let bodyRange: SourceRange
        switch function.body {
        case .block(_, let range), .expr(_, let range):
            bodyRange = range
        case .unit:
            return nil
        }

        for index in ast.arena.exprs.indices {
            let exprID = ExprID(rawValue: Int32(index))
            guard let exprRange = ast.arena.exprRange(exprID), bodyRange.contains(exprRange),
                  case let .call(calleeID, _, _, _) = ast.arena.expr(exprID),
                  case let .nameRef(name, _) = ast.arena.expr(calleeID),
                  interner.resolve(name) == calleeName,
                  let chosen = sema.bindings.callBinding(for: exprID)?.chosenCallee,
                  let symbol = sema.symbols.symbol(chosen),
                  let signature = sema.symbols.functionSignature(for: chosen) else {
                continue
            }
            return (
                symbol.fqName.map(interner.resolve).joined(separator: "."),
                signature.parameterTypes.count
            )
        }
        return nil
    }

    @Test
    func bundledJvmAnnotationsContinuationAndCoroutineIntrinsicsAreImportable() throws {
        let sources = [
            """
            @file:JvmName("KUU1851JvmMarkers")
            @file:JvmMultifileClass
            import kotlin.jvm.JvmName
            import kotlin.jvm.JvmMultifileClass
            import kotlin.jvm.JvmOverloads

            @JvmName("renamed")
            @JvmOverloads
            fun named(value: Int = 0): Int = value
            """,
            """
            import kotlin.jvm.JvmInline
            import kotlin.jvm.JvmStatic
            import kotlin.jvm.JvmField

            @JvmInline value class Wrapped(val value: Int)

            object Holder {
                @JvmStatic fun staticMethod() = Unit
                @JvmField val field = 1
            }
            """,
            """
            import kotlin.coroutines.Continuation
            import kotlinx.coroutines.InternalCoroutinesApi
            import kotlinx.coroutines.intrinsics.startCoroutineCancellable

            @OptIn(InternalCoroutinesApi::class)
            fun start(block: suspend () -> Unit, completion: Continuation<Unit>) {
                block.startCoroutineCancellable(completion)
            }
            """,
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = try context(inputs: paths, useArtifact: true)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        }
    }

    /// `useContents` is a real Kotlin/Native top-level extension that user code
    /// imports by name, even though the compiler handles the call through
    /// scope-function interception rather than a declaration: the import must
    /// still resolve (it used to report KSWIFTK-SEMA-UNRESOLVED-IMPORT) and the
    /// intercepted call must keep type-checking.
    @Test
    func cinteropUseContentsImportResolves() throws {
        let source = """
        import kotlinx.cinterop.CStructVar
        import kotlinx.cinterop.CValue
        import kotlinx.cinterop.ExperimentalForeignApi
        import kotlinx.cinterop.useContents

        @ExperimentalForeignApi
        fun <T : CStructVar> expose(value: CValue<T>): T {
            return value.useContents { this }
        }
        """
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func cinteropUseContentsAliasImportResolves() throws {
        let source = """
        import kotlinx.cinterop.useContents as contents

        fun unrelated(): Int = 1
        """
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)

        let unresolvedImports = ctx.diagnosticsWithCode("KSWIFTK-SEMA-UNRESOLVED-IMPORT")
        #expect(unresolvedImports.isEmpty, "Aliased useContents import must resolve: \(unresolvedImports)")
    }

    @Test
    func wildcardImportResolvesPrecompiledLibraryPackage() throws {
        let source = """
        import kotlin.ranges.*
        fun isEmpty(range: IntRange): Boolean = range.isEmpty()
        """
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    /// KUU-3977: `kotlin.math` is not a default-import package, so bare
    /// `min`/`max` calls must stay unresolved without an explicit import.
    /// The bundled `Long.Companion.min`/`max` wrapper extensions must not
    /// leak into unqualified call resolution either.
    @Test(
        arguments: [
            "min(1, 2)", "max(1, 2)",
            "min(1L, 2L)", "max(1L, 2L)",
            "min(1.0, 2.0)", "max(1.0, 2.0)",
            "min(1f, 2f)", "max(1f, 2f)",
            "min('a', 'b')", "max('a', 'b')",
        ]
    )
    func kotlinMathMinMaxRejectWithoutImport(call: String) throws {
        let source = """
        fun probe() {
            _ = \(call)
        }
        """
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "Expected '\(call)' to stay unresolved without an import")
    }

    /// KUU-3977: explicit imports, qualified access, the `Long` companion
    /// facade, `java.lang.Math`, and member `min`/`max` APIs must keep
    /// resolving once the companion leak is closed.
    @Test
    func kotlinMathMinMaxStayReachableThroughImportsAndFacades() throws {
        let source = """
        import kotlin.math.min
        import kotlin.math.max as max2
        import kotlin.math.*

        fun imported(i: Int, l: Long, d: Double, f: Float): Int {
            val a = min(i, i) + max2(l, l).toInt() + min(d, d).toInt() + max2(f, f).toInt()
            val b = min(1.0, 2.0) + max(3.0, 4.0)
            return a + b.toInt()
        }
        fun qualified() = kotlin.math.min(1, 2) + kotlin.math.max(1L, 2L).toInt()
        fun javaFacade() = java.lang.Math.min(1, 2) + java.lang.Math.max(1.0, 2.0).toInt()
        fun members() = listOf(3, 1, 2).min() + sequenceOf(3, 1, 2).max() + minOf(1, 2) + maxOf(1L, 2L).toInt()
        """
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    /// KUU-3977/KUU-4341: the `Long` companion facade keeps resolving next
    /// to kotlin.math imports — same-named top-level imports must not
    /// shadow the companion-receiver extensions during scope fallback.
    @Test
    func longCompanionMinMaxFacadeResolvesWithKotlinMathImport() throws {
        let source = """
        import kotlin.math.min
        import kotlin.math.max as max2
        import kotlin.math.*

        fun companionFacade() = Long.min(1L, 2L) + Long.max(1L, 2L)
        fun importedStillWork() = min(1, 2) + max2(1.0, 2.0) + max(3, 4)
        """
        let ctx = try context(source: source, useArtifact: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}
#endif
