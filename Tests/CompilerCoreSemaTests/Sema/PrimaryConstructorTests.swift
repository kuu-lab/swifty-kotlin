@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct PrimaryConstructorPropertyOptInTests {
    private func check(_ source: String, frontendFlags: [String] = []) -> CompilationContext {
        TestStdlibCache.shared.prepare()
        let context = makeContextFromSource(source, frontendFlags: frontendFlags, includeStdlib: true, allowDefaultStdlibLibrary: true)
        do {
            try runSema(context)
        } catch {
            // Negative cases assert the collected diagnostics below.
        }
        return context
    }

    private func markerSource(level: String = "ERROR") -> String {
        """
        @RequiresOptIn(level = RequiresOptIn.Level.\(level))
        annotation class Gate
        @Gate
        class Experimental
        """
    }

    private func optInDiagnostics(_ context: CompilationContext) -> [Diagnostic] {
        context.diagnosticsWithCode("KSWIFTK-SEMA-OPT-IN")
    }

    @Test(arguments: ["val", "var"], ["OptIn", "param:OptIn", "property:OptIn"])
    func respectsParameterAndPropertySitesWithoutMovingAnnotations(kind: String, annotation: String) throws {
        let context = check(markerSource() + "\nclass Holder(@\(annotation)(Gate::class) \(kind) value: Experimental)")
        let isPropertyOnly = annotation == "property:OptIn"
        let expectedDiagnosticCount = isPropertyOnly ? 1 : 0
        let expectedOptInCount = isPropertyOnly ? 1 : 0

        #expect(context.diagnostics.hasError == isPropertyOnly, "\(context.diagnostics.diagnostics)")
        #expect(optInDiagnostics(context).count == expectedDiagnosticCount)
        let sema = try #require(context.sema)
        let property = try #require(sema.symbols.allSymbols().first {
            $0.fqName.map(context.interner.resolve) == ["Holder", "value"]
        })
        let optIns = sema.symbols.annotations(for: property.id).filter {
            $0.annotationFQName == "kotlin.OptIn"
        }
        #expect(optIns.count == expectedOptInCount)
        #expect(optIns.allSatisfy { $0.useSiteTarget == "property" })
    }

    @Test(arguments: ["WARNING", "ERROR"], [false, true])
    func siblingConsentIsLimitedToItsOwnHeader(level: String, optInFirst: Bool) throws {
        let consent = "@OptIn(Gate::class) "
        let context = check(markerSource(level: level) + """

        class Holder(\(optInFirst ? consent : "")val first: Experimental, \(optInFirst ? "" : consent)val second: Experimental)
        """)
        let diagnostics = optInDiagnostics(context)
        let expectedSeverity: DiagnosticSeverity = level == "ERROR" ? .error : .warning
        #expect(diagnostics.count == 1, "\(context.diagnostics.diagnostics)")
        #expect(diagnostics.allSatisfy { $0.severity == expectedSeverity })
        let sema = try #require(context.sema)
        let optedProperties = sema.bindings.primaryConstructorPropertyParameters.filter {
            !$0.value.parameter.annotations.isEmpty
                && sema.symbols.symbol($0.key)?.fqName.first.map(context.interner.resolve) == "Holder"
        }
        #expect(optedProperties.count == 1)
        let expectedOptedPropertyName = optInFirst ? "first" : "second"
        #expect(optedProperties.keys.allSatisfy {
            sema.symbols.symbol($0).map { context.interner.resolve($0.name) } == expectedOptedPropertyName
        })
    }

    @Test(arguments: ["", "param:"])
    func acceptsResolvedOptInImportAlias(site: String) {
        let context = check("import kotlin.OptIn as Consent\n" + markerSource() + "\nclass Holder(@\(site)Consent(Gate::class) val value: Experimental)")
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        #expect(optInDiagnostics(context).isEmpty)
    }

    @Test
    func unrelatedSameNamedAnnotationDoesNotGrantConsent() {
        let context = check("package example\nimport kotlin.reflect.KClass\n" + markerSource() + """

        annotation class OptIn(vararg val markerClass: KClass<*>)
        class Holder(@OptIn(Gate::class) val value: Experimental)
        """)
        #expect(context.diagnostics.hasError)
        #expect(optInDiagnostics(context).count == 1, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func correspondenceSkipsPlainParameters() {
        let context = check(markerSource() + """

        class Holder(plain: Int, @OptIn(Gate::class) val first: Experimental, other: String, @param:OptIn(Gate::class) var last: Experimental)
        """)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        #expect(optInDiagnostics(context).isEmpty)
    }

    @Test(arguments: [false, true])
    func localPrimaryPropertyChecksRetainTheSameConsentBoundary(optedIn: Bool) {
        let context = check(markerSource() + """

        fun host() {
            class Holder(\(optedIn ? "@OptIn(Gate::class) " : "")val value: Experimental)
        }
        """)
        let expectedHasError = !optedIn
        let expectedDiagnosticCount = optedIn ? 0 : 1
        #expect(context.diagnostics.hasError == expectedHasError, "\(context.diagnostics.diagnostics)")
        #expect(optInDiagnostics(context).count == expectedDiagnosticCount, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func consentDoesNotLeakToOtherOwnersOrNestedProperties() {
        let context = check(markerSource() + """

        class Accepted(@OptIn(Gate::class) val value: Experimental) {
            val bodyProperty: Experimental? = null
            class Nested(val value: Experimental)
        }
        class Rejected(val value: Experimental)
        """)
        #expect(optInDiagnostics(context).count == 3, "\(context.diagnostics.diagnostics)")
        #expect(context.diagnostics.hasError)
    }

    @Test
    func parameterConsentDoesNotAuthorizeUnrelatedSignature() {
        let context = check(markerSource() + """

        class Holder(@OptIn(Gate::class) val value: Experimental)
        fun caller(holder: Holder): Experimental? = null
        """)
        let diagnostics = optInDiagnostics(context)
        #expect(!diagnostics.isEmpty, "\(context.diagnostics.diagnostics)")
        #expect(diagnostics.allSatisfy {
            $0.primaryRange.map { context.sourceManager.lineColumn(of: $0.start).line == 6 } == true
        }, "\(diagnostics)")
    }

    @Test(arguments: ["WARNING", "ERROR"])
    func preservesUnoptedSeverityAndEnclosingConsent(level: String) {
        let unopted = check(markerSource(level: level) + "\nclass Holder(val value: Experimental)")
        let expectedHasError = level == "ERROR"
        #expect(optInDiagnostics(unopted).count == 1, "\(unopted.diagnostics.diagnostics)")
        #expect(unopted.diagnostics.hasError == expectedHasError)
        for declaration in [
            "@OptIn(Gate::class) class Holder(val value: Experimental)",
            "class Holder(@OptIn(Gate::class) value: Experimental)",
        ] {
            let context = check(markerSource(level: level) + "\n" + declaration)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            #expect(optInDiagnostics(context).isEmpty)
        }
        let file = check("@file:OptIn(Gate::class)\n" + markerSource(level: level) + "\nclass Holder(val value: Experimental)")
        #expect(optInDiagnostics(file).isEmpty, "\(file.diagnostics.diagnostics)")
        let global = check(markerSource(level: level) + "\nclass Holder(val value: Experimental)", frontendFlags: ["opt-in=Gate"])
        #expect(optInDiagnostics(global).isEmpty, "\(global.diagnostics.diagnostics)")
    }

    @Test(arguments: ["", "OptIn", "param:OptIn", "property:OptIn"])
    func unsignedVarargAnnotationPropertyRetainsRequiredWarnings(annotation: String) {
        let consent = annotation.isEmpty ? "" : "@\(annotation)(ExperimentalUnsignedTypes::class) "
        let context = check("annotation class Tags(\(consent)vararg val tags: ULong)")
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let diagnostics = optInDiagnostics(context)
        let expectedDiagnosticCount = (annotation.isEmpty || annotation == "property:OptIn") ? 1 : 0
        #expect(diagnostics.count == expectedDiagnosticCount, "\(context.diagnostics.diagnostics)")
        #expect(diagnostics.allSatisfy { $0.severity == .warning })
    }
}

@Suite
struct PrimaryConstructorParameterScopeTests {
    @Test
    func onlyEnumClassesCollectEnumEntries() throws {
        let source = """
        class B(d: Int) {
            init { if (d < 2) println("small") }
        }
        enum class E(d: Int) {
            ONE(1), TWO(2);
            init { if (d < 2) println("small") }
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runFrontend(ctx)
            let ast = try #require(ctx.ast)
            let classes = ast.arena.decls.compactMap { decl -> ClassDecl? in
                guard case let .classDecl(classDecl) = decl else { return nil }
                return classDecl
            }
            let ordinary = try #require(classes.first { $0.name == ctx.interner.intern("B") })
            #expect(ordinary.enumEntries.isEmpty)
            #expect(ordinary.initBlocks.count == 1)
            let enumeration = try #require(classes.first { $0.name == ctx.interner.intern("E") })
            #expect(enumeration.enumEntries.map { ctx.interner.resolve($0.name) } == ["ONE", "TWO"])
            #expect(enumeration.initBlocks.count == 1)
        }
    }

    @Test(arguments: ["", ": Base(d.inner)"])
    func nonPropertyObjectParameterIsVisibleInInitBlock(supertype: String) throws {
        let source = """
        fun println(value: String) {}
        class Wrap(val inner: Int)
        open class Base(val value: Int)
        class B(d: Wrap) \(supertype) {
            init {
                if (d.inner < 2) println("small")
            }
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: false)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test(arguments: [
        "fun get() = x",
        "fun get(): Int = x",
        "fun get(): Int { return x }",
        "val value: Int get() = x",
    ])
    func nonPropertyParameterIsNotVisibleInMemberBodies(member: String) throws {
        let source = """
        class Box(x: Int) {
            \(member)
        }
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0022", atLeast: true)], includeStdlib: false)

        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "\(errors)")
        let error = try #require(errors.first)
        #expect(error.code == "KSWIFTK-SEMA-0022")
        #expect(error.message == "Unresolved reference 'x'.")
    }

    @Test
    func nonPropertyParameterIsVisibleDuringInitialization() throws {
        let source = """
        class Box(x: Int) {
            val copied: Int = x
            var initialized: Int = 0
            init { initialized = x }
            fun get(): Int = copied + initialized
        }
        class PrimaryVararg(vararg values: String) {
            init { val captured = values }
        }
        class SecondaryVararg {
            constructor(vararg values: String) { val captured = values }
        }
        fun functionVararg(vararg values: String) { val captured = values }
        """

        let ctx = try semaContext(from: source, includeStdlib: false)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        let sema = try #require(ctx.sema)
        var signatures: [FunctionSignature] = []
        for name in ["PrimaryVararg", "SecondaryVararg"] {
            let owner = try #require(ctx.symbol(name))
            let ctor = try #require(sema.symbols.lookupAll(fqName: [name, "<init>"].map(ctx.interner.intern)).first {
                sema.symbols.symbol($0)?.kind == .constructor
                    && sema.symbols.parentSymbol(for: $0) == owner
            })
            signatures.append(try #require(sema.symbols.functionSignature(for: ctor)))
        }
        let function = try #require(ctx.symbol("functionVararg"))
        signatures.append(try #require(sema.symbols.functionSignature(for: function)))
        for signature in signatures {
            #expect(signature.valueParameterIsVararg == [true])
            let parameter = try #require(signature.valueParameterSymbols.first)
            #expect(sema.bindings.isCollectionSymbol(parameter))
        }
    }

    @Test(arguments: ["val", "var"])
    func propertyParameterIsVisibleInMemberBodies(keyword: String) throws {
        let source = """
        class Box(\(keyword) x: Int) {
            fun get(): Int = x
            fun getFromBlock(): Int { return x }
            val value: Int get() = x
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: false)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }
}

@Suite
struct PrimaryCtorVisibilityTests {
    @Test func testPrimaryConstructorVisibilityAndInvalidExplicitTypeArguments() throws {
        let sources = [
            """
            package test

            class Hidden private constructor()
            sealed class SealedHidden private constructor()
            class Outer {
                class Nested private constructor()
            }
            """,
            """
            package format

            fun main() {
                val text = "%s".format<String>("age")
                println(text)
            }
            """,
        ]

        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)

        let sema = try #require(ctx.sema)
        #expect(
            constructorVisibility(["test", "Hidden"], symbols: sema.symbols, interner: ctx.interner) == .private
        )
        #expect(
            constructorVisibility(["test", "SealedHidden"], symbols: sema.symbols, interner: ctx.interner) == .private
        )
        #expect(
            constructorVisibility(["test", "Outer", "Nested"], symbols: sema.symbols, interner: ctx.interner) == .private
        )

        let paths = ctx.sourceManager.fileIDs().filter { ctx.sourceManager.origin(of: $0) == .user }
        #expect(paths.count == 2)
        let formatPath = paths[1]
        let formatDiagnostics = ctx.diagnostics.diagnostics.filter {
            $0.primaryRange?.start.file == formatPath && $0.code == "KSWIFTK-SEMA-0002"
        }
        #expect(formatDiagnostics.count == 1, "Expected explicit type argument on String.format to report KSWIFTK-SEMA-0002, got: \(ctx.diagnostics.diagnostics)")

        let hiddenErrors = ctx.diagnostics.diagnostics.filter { $0.severity == .error && $0.primaryRange?.start.file == paths[0] }
        #expect(
            hiddenErrors.isEmpty,
            "Unexpected diagnostics for constructor visibility source: \(hiddenErrors.map { "\($0.code): \($0.message)" })"
        )
    }

    private func constructorVisibility(
        _ typePath: [String],
        symbols: SymbolTable,
        interner: StringInterner
    ) -> Visibility? {
        let fqName = typePath.map(interner.intern) + [interner.intern("<init>")]
        guard let symbolID = symbols.lookup(fqName: fqName),
              let symbol = symbols.symbol(symbolID)
        else {
            return nil
        }
        return symbol.visibility
    }
}
