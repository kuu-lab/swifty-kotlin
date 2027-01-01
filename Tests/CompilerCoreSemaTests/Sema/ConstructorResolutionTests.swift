@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct SecondaryConstructorInlineNonLocalReturnTests {
    @Test
    func inlineLambdaReturnTargetsSecondaryConstructor() throws {
        let ctx = try kirContext(from: """
        inline fun run2(block: () -> Unit) = block()

        class Box {
            val value: Int
            constructor(flag: Boolean) {
                if (flag) {
                    value = 1
                    run2 { return }
                } else {
                    value = 2
                }
            }
        }

        fun functionControl(): Int {
            run2 { return 42 }
            return -1
        }

        class ConstructorControl {
            var marker = false
            constructor() {
                run2 { return@run2 }
                marker = true
            }
        }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let bindings = sema.bindings
        let constructorReturns = bindings.functionReturnLambdaPaths.keys.filter { expression in
            guard let target = bindings.identifierSymbol(for: expression),
                  sema.symbols.symbol(target)?.kind == .constructor
            else { return false }
            return true
        }
        #expect(constructorReturns.count == 1)
    }

    @Test
    func nonInlineLambdaReturnCannotTargetConstructor() throws {
        let ctx = try semaContext(from: """
        fun runPlain(block: () -> Unit) = block()

        class Box {
            constructor() { runPlain { return } }
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0042", atLeast: true)], includeStdlib: false, allowDefaultStdlibLibrary: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0042", in: ctx)
    }

    @Test(arguments: ["42"])
    func constructorRejectsReturnValues(value: String) throws {
        let ctx = try semaContext(from: """
        inline fun run2(block: () -> Unit) = block()

        class Box {
            constructor() { run2 { return \(value) } }
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0042", atLeast: true)], includeStdlib: true, allowDefaultStdlibLibrary: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0042", in: ctx)
    }

    @Test
    func constructorAcceptsUnitReturnFromInlineLambda() throws {
        let ctx = try semaContext(from: """
        inline fun run2(block: () -> Unit) = block()

        class Box {
            constructor() { run2 { return Unit } }
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
    }

    @Test
    func inlineReturnParticipatesInConstructorPropertyInitialization() throws {
        let ctx = makeContextFromSource("""
        inline fun run2(block: () -> Unit) = block()

        class Missing {
            val value: Int
            constructor() {
                run2 { return }
                value = 1
            }
        }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)

        try runSema(ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0424", in: ctx)
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0042" })
    }
}

/// KUU-3948: constructor-delegation arguments (`: this(...)`, `: super(...)`)
/// and supertype-constructor arguments in the class header / object
/// declaration evaluate before the instance exists, so reading or writing a
/// member of the class being constructed reports `KSWIFTK-SEMA-0058`
/// ("cannot access '<this>' before the instance has been initialized"),
/// matching kotlinc — regardless of member initialization order.
///
/// Explicit `this.` receivers, member-function calls, and inherited members
/// in the same positions are already rejected during type checking with other
/// codes (SEMA-0051 / SEMA-0002 / SEMA-0022); the unqualified member read was
/// the silent path.
@Suite
struct SecondaryConstructorThisReadTests {
    static let rejected = [
        // `this` delegation reading an own member.
        "class Box { val value = 1; constructor(a: Int) { }; constructor() : this(TARGET) }",
        "class Box(val p: Int) { val value = 1; constructor() : this(TARGET) }",
        // Even a member declared before the constructor is unreachable —
        // `this` itself does not exist yet.
        "class Box { constructor(a: Int) { }; val value = 1; constructor() : this(TARGET) }",
        // `super` delegation reading an own member.
        "open class Base(val a: Int); class Box : Base { val value = 1; constructor() : super(TARGET) }",
        // Supertype-constructor arguments in the class header.
        "open class Base(val a: Int); class Box : Base(TARGET) { val value = 1 }",
        // The read may be nested inside an argument expression.
        "class Box { val value = 1; constructor(a: Int) { }; constructor() : this(TARGET + 1) }",
        "class Box { val value = 1; constructor(a: Int) { }; constructor() : this(a = TARGET) }",
        "class Box { val value = 1; constructor(a: String) { }; constructor() : this(\"${TARGET}\") }",
        // Member access chained on an own member read.
        "class Box { val inner = Inner(); val value = 1; constructor(a: Int) { }; constructor() : this(TARGET.x) }; class Inner { val x = 4 }",
    ]

    static let accepted = [
        // Literals, parameters, and top-level or other-instance values.
        "class Box { val value = 1; constructor(a: Int) { }; constructor() : this(3) }",
        "class Box { val value = 1; constructor(a: Int) { }; constructor(q: Int) : this(q) }",
        "open class Base(val a: Int); class Box : Base { val value = 1; constructor(q: Int) : super(q) }",
        "val top = 1; class Box { val value = 1; constructor(a: Int) { }; constructor() : this(top) }",
        // Members of another instance are not this instance's `this`.
        "class Box { val value = 1; constructor(a: Int) { }; constructor() : this(other.value) }; val other = Box(2)",
        // Companion-object members do not need the instance.
        "class Box { constructor(a: Int) { }; constructor() : this(c); companion object { val c = 1 } }",
        // A stored lambda runs after construction, so it may read members.
        "class Box { val value = 1; constructor(a: () -> Int) { }; constructor() : this({ TARGET }) }",
        // An `inner` class may read members of its captured outer `this`.
        "open class Base(val a: Int); open class Outer { val o = 1; inner class Inner : Base { constructor() : super(o) } }",
        // Primary-constructor parameters are values, not members, in the
        // supertype-constructor argument scope.
        "open class Base(val a: Int); class Box(val p: Int) : Base(p) { val value = 1 }",
    ]

    @Test(arguments: rejected)
    func rejectsThisReadBeforeInstanceExists(source: String) throws {
        try check(
            source.replacingOccurrences(of: "TARGET", with: "value"),
            expectedThisAccessErrors: 1
        )
    }

    @Test(arguments: accepted)
    func acceptsNonThisValues(source: String) throws {
        try check(
            source.replacingOccurrences(of: "TARGET", with: "value"),
            expectedThisAccessErrors: 0
        )
    }

    private func check(_ source: String, expectedThisAccessErrors: Int) throws {
        let ctx = try semaContext(from: source, expecting: expectedThisAccessErrors == 0 ? [] : [.anySeverity("KSWIFTK-SEMA-0058", count: expectedThisAccessErrors, atLeast: true)], includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(
            errors.filter { $0.code == "KSWIFTK-SEMA-0058" }.count == expectedThisAccessErrors,
            "\(source): \(errors)"
        )
        if expectedThisAccessErrors == 0 { #expect(errors.isEmpty, "\(source): \(errors)") }
    }
}

@Suite
struct SecondaryConstructorDeprecationSuppressionTests {
    @Test
    func suppressDeprecationOnSecondaryConstructorCoversDeprecatedParameterType() throws {
        let ctx = try semaContext(from: """
        @Deprecated("x") interface Old

        class C(val a: Int) {
            @Suppress("UNUSED_PARAMETER", "DEPRECATION")
            @Deprecated("y")
            constructor(a: Int, b: Old) : this(a)
        }

        class D(val a: Int) {
            constructor(a: Int, b: Old) : this(a)
        }

        class Outer {
            class N(val a: Int) {
                @Suppress("DEPRECATION")
                constructor(a: Int, b: Old) : this(a)
            }
        }
        """, includeStdlib: false)
        let lines = ctx.diagnosticsWithCode("KSWIFTK-SEMA-DEPRECATED", severity: .warning)
            .compactMap { $0.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line } }
        #expect(lines == [10])
    }
}

@Suite(.serialized)
struct ProtectedNestedInheritedConstructorTests {
    @Test
    func sourceModeAllowsOwnerAndSubclassToCallInheritedProtectedConstructor() throws {
        try checkValidAccess(fromSource: true, optimization: 0)
    }

    @Test
    func stdlibArtifactAllowsOwnerAndSubclassToCallInheritedProtectedConstructor() throws {
        try checkValidAccess(fromSource: false, optimization: 0)
    }

    @Test
    func inaccessibleProtectedAccessAndExplicitConstructorStayRejected() throws {
        let source = """
        open class CommonMarkdownConstraints {
            protected data class ListMarkerInfo(val markerLength: Int, val markerType: Char)
        }

        class GfmConstraints : CommonMarkdownConstraints() {
            fun fromSubclass(): Int =
                CommonMarkdownConstraints.ListMarkerInfo(2, '*').markerLength
        }

        open class ExplicitOwner {
            data class Explicit protected constructor(val value: Int)
            fun fromOwner(): Int = Explicit(1).value
        }

        class ExplicitOwnerChild : ExplicitOwner() {
            fun fromSubclass(): Int = ExplicitOwner.Explicit(2).value
        }

        class Unrelated {
            fun fromUnrelated(): Int = CommonMarkdownConstraints.ListMarkerInfo(3, '!').markerLength
        }
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let context = try makeSemaContext(
                inputs: paths,
                fromSource: false,
                optimization: 0
            )
            try runSema(context)

            let protectedErrors = context.diagnostics.diagnostics.filter {
                $0.severity == .error && $0.code == "KSWIFTK-SEMA-0041"
            }
            #expect(protectedErrors.filter { $0.message.contains("'ListMarkerInfo'") }.count == 1, "\(protectedErrors)")
            #expect(protectedErrors.filter { $0.message.contains("'Explicit'") }.count == 2, "\(protectedErrors)")
        }
    }

    private func checkValidAccess(fromSource: Bool, optimization: Int) throws {
        let source = """
        open class CommonMarkdownConstraints {
            protected data class ListMarkerInfo(val markerLength: Int, val markerType: Char)

            fun fromOwner(): Int = ListMarkerInfo(1, '-').markerLength
        }

        class GfmConstraints : CommonMarkdownConstraints() {
            fun fromSubclass(): Int =
                CommonMarkdownConstraints.ListMarkerInfo(2, '*').markerLength
        }
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let context = try makeSemaContext(
                inputs: paths,
                fromSource: fromSource,
                optimization: optimization
            )
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        }
    }

    private func makeSemaContext(
        inputs: [String],
        fromSource: Bool,
        optimization: Int
    ) throws -> CompilationContext {
        if !fromSource {
            TestStdlibCache.shared.prepare()
        }
        let options = CompilerOptions(
            moduleName: "ProtectedNestedInheritedConstructor",
            inputs: inputs,
            outputPath: FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path,
            emit: .kirDump,
            target: defaultTargetTriple(),
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            includeStdlib: true,
            stdlibLibraryPath: fromSource ? nil : CompilerOptions.defaultStdlibLibraryPath,
            allowDefaultStdlibLibrary: false
        )
        return CompilationContext(
            options: options,
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
    }
}

@Suite
struct ActualConstructorSupertypeCompatibilityTests {
    @Test
    func testActualConstructorKeywordPairsWhenExpectSupertypeIsPreserved() throws {
        let ctx = try semaContext(from: [
            """
            package sample.kmp
            expect interface IP
            expect open class MessageCtor(message: String): IP
            expect open class EmptyCtor(): IP
            expect open class GenericCtor<T>(value: T): IP
            expect open class HeaderCtor(message: String): IP
            expect open class NoSupertype(message: String)
            """,
            """
            package sample.kmp
            actual interface IP
            actual open class MessageCtor actual constructor(message: String): IP
            actual open class EmptyCtor actual constructor(): IP
            actual open class GenericCtor<T> actual constructor(value: T): IP
            actual open class HeaderCtor(message: String): IP
            actual open class NoSupertype actual constructor(message: String)
            """,
        ], includeStdlib: false)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected all matching expect/actual classes to pair, got: \(errors)")

        let sema = try #require(ctx.sema)
        for name in ["MessageCtor", "EmptyCtor", "GenericCtor", "HeaderCtor", "NoSupertype"] {
            let fqName = [
                ctx.interner.intern("sample"),
                ctx.interner.intern("kmp"),
                ctx.interner.intern(name),
            ]
            let symbols = sema.symbols.lookupAll(fqName: fqName).compactMap { sema.symbols.symbol($0) }
            let expect = try #require(symbols.first { $0.flags.contains(.expectDeclaration) }, "Missing expect \(name)")
            let actual = try #require(symbols.first { $0.flags.contains(.actualDeclaration) }, "Missing actual \(name)")
            #expect(sema.symbols.actualSymbol(for: expect.id) == actual.id, "Expected \(name) to link")
        }
    }

    @Test
    func testActualConstructorSupertypeMismatchRemainsIncompatible() throws {
        let ctx = try semaContext(from: [
            """
            package sample.mismatch
            expect interface Marker
            expect interface Other
            expect class C(message: String): Marker
            """,
            """
            package sample.mismatch
            actual interface Marker
            actual interface Other
            actual class C actual constructor(message: String): Other
            """,
        ], expecting: [.anySeverity("KSWIFTK-MPP-UNRESOLVED", atLeast: true)], includeStdlib: false)

        let errorCodes = ctx.diagnostics.diagnostics.compactMap { diagnostic -> String? in
            guard diagnostic.severity == .error else { return nil }
            return diagnostic.code
        }
        #expect(
            errorCodes.contains("KSWIFTK-MPP-UNRESOLVED"),
            "The actual constructor spelling must not make a different supertype compatible: \(ctx.diagnostics.diagnostics)"
        )
    }
}

@Suite
struct FunInterfaceConstructorCallableReferenceTests {
    private func context(_ source: String) throws -> CompilationContext {
        let path = "/fun-interface-constructor-reference.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        return ctx
    }

    @Test
    func funInterfaceConstructorReferenceHasSyntheticSamFactoryType() throws {
        let ctx = try context("""
        fun interface KRunnable { fun run() }
        val kr = ::KRunnable
        fun main() {
            val ctor: (() -> Unit) -> KRunnable = ::KRunnable
        }
        """)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let file = try #require(ctx.sourceManager.fileID(forPath: ctx.options.inputs[0]))
        let references = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let expression = ExprID(rawValue: Int32(index))
            guard ast.arena.exprRange(expression)?.start.file == file,
                  case .callableRef? = ast.arena.expr(expression)
            else { return nil }
            return expression
        }
        try #require(references.count == 2)
        for reference in references {
            let type = try #require(sema.bindings.exprType(for: reference))
            guard case let .functionType(function) = sema.types.kind(of: type) else {
                Issue.record("A fun-interface constructor reference should have a function type.")
                continue
            }
            #expect(function.isCallableReference)
            #expect(function.params.count == 1)
            guard let parameter = function.params.first,
                  case let .functionType(samFunction) = sema.types.kind(of: parameter)
            else {
                Issue.record("The constructor reference should accept its SAM function value.")
                continue
            }
            #expect(samFunction.params.isEmpty)
            #expect(samFunction.returnType == sema.types.unitType)
            guard case let .classType(interfaceType) = sema.types.kind(of: function.returnType),
                  let interface = sema.symbols.symbol(interfaceType.classSymbol)
            else {
                Issue.record("The constructor reference should return KRunnable.")
                continue
            }
            #expect(ctx.interner.resolve(interface.name) == "KRunnable")
            #expect(interface.flags.contains(.funInterface))
            #expect(sema.bindings.callableRefKind(for: reference) == .functionRef)
            #expect(!sema.bindings.isSamConversion(reference))
            #expect(sema.bindings.samInterfaceType(for: reference) == function.returnType)
            #expect(sema.bindings.samUnderlyingFunctionType(for: reference) == parameter)
        }
    }

    @Test
    func ordinaryInterfaceDoesNotGainAConstructorReference() throws {
        let ctx = try context("""
        interface Ordinary { fun run() }
        fun invalid(): (() -> Unit) -> Ordinary = ::Ordinary
        """)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0022"
        })
    }
}

@Suite struct ConstructorDelegationLookupContractTests {
    @Test func primaryAndSecondaryNamedDelegationsRetainOwnerAndMapping() throws {
        let ctx = try semaContext(from: """
        open class Base(val text: String, val number: Int)
        class Primary(val flag: Boolean) : Base(number = 1, text = "primary")
        class Secondary : Base {
            constructor(value: String) : super(number = 2, text = value)
            constructor() : this(value = "secondary")
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let classes: [ClassDecl] = ast.sortedFiles.flatMap(\.topLevelDecls).compactMap {
            guard case let .classDecl(decl) = ast.arena.decl($0) else { return nil }
            return decl
        }
        let base = try #require(ctx.symbol("Base"))
        let secondaryOwner = try #require(ctx.symbol("Secondary"))
        let primaryDecl = try #require(classes.first { ctx.interner.resolve($0.name) == "Primary" })
        let primary = try #require(sema.symbols.symbols(atDeclSite: primaryDecl.range).first {
            sema.symbols.symbol($0)?.kind == .constructor
        })
        let primaryBinding = try #require(sema.bindings.constructorDelegationCallBinding(for: primary))
        #expect(sema.symbols.parentSymbol(for: primaryBinding.chosenCallee) == base)
        #expect(primaryBinding.parameterMapping == [0: 1, 1: 0])

        let secondaryDecl = try #require(classes.first { ctx.interner.resolve($0.name) == "Secondary" })
        #expect(secondaryDecl.secondaryConstructors.count == 2)
        for constructor in secondaryDecl.secondaryConstructors {
            let symbol = try #require(sema.symbols.symbols(atDeclSite: constructor.range).first {
                sema.symbols.symbol($0)?.kind == .constructor
            })
            let delegation = try #require(constructor.delegationCall)
            let binding = try #require(sema.bindings.constructorDelegationCallBinding(for: symbol))
            let isThis = delegation.kind == .this
            #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == (isThis ? secondaryOwner : base))
            #expect(binding.parameterMapping == (isThis ? [0: 0] : [0: 1, 1: 0]))
            #expect(binding.chosenCallee != symbol)
        }
    }
}
