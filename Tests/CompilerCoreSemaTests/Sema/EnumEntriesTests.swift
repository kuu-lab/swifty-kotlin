#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct EnumEntriesSourceMigrationTests {
    private static let fixture = SemaFixture(surface: "source-backed enum entries", includeStdlib: true)

    @Test func bareModeDoesNotInventWorkerEnumNominals() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let pkg = ["kotlin", "native", "concurrent"].map(ctx.interner.intern)
        for name in ["TransferMode", "FutureState"] {
            #expect(sema.symbols.lookupNominal(fqName: pkg + [ctx.interner.intern(name)]) == nil)
        }
        // The existing Worker/Future handle bootstrap is independent.
        for name in ["Worker", "Future"] {
            #expect(sema.symbols.lookupNominal(fqName: pkg + [ctx.interner.intern(name)]) != nil)
        }
    }

    @Test func remainingBundledEnumsExposeSourceBackedEntries() throws {
        let (sema, interner) = try Self.fixture.shared()
        let enumEntries = try #require(sema.symbols.lookup(fqName: [
            interner.intern("kotlin"), interner.intern("enums"), interner.intern("EnumEntries"),
        ]))
        let enumNames: [([String], [String])] = [
            (["kotlin", "annotation"], ["AnnotationRetention"]),
            (["kotlin", "annotation"], ["AnnotationTarget"]),
            (["kotlin", "time"], ["DurationUnit"]),
            (["kotlin", "text"], ["RegexOption"]),
            (["kotlin", "text"], ["CharCategory"]),
            (["kotlin"], ["DeprecationLevel"]),
            (["kotlin"], ["LazyThreadSafetyMode"]),
            (["kotlin", "io", "encoding"], ["Base64", "PaddingOption"]),
            (["kotlin", "native", "concurrent"], ["FutureState"]),
            (["kotlin", "native", "concurrent"], ["TransferMode"]),
        ]

        for (package, typeName) in enumNames {
            let name = package + typeName
            let fqName = name.map(interner.intern)
            let enumSymbol = try #require(sema.symbols.lookup(fqName: fqName), "Missing enum \(name)")
            if package == ["kotlin", "native", "concurrent"] {
                #expect(sema.symbols.symbol(enumSymbol)?.kind == .enumClass)
                #expect(sema.symbols.isSourceBackedSymbol(enumSymbol))
                #expect(!sema.symbols.isSyntheticStubSymbol(enumSymbol))
                #expect(sema.symbols.lookupAll(fqName: fqName).count == 1)
            }
            let enumType = sema.types.make(.classType(ClassType(
                classSymbol: enumSymbol, args: [], nullability: .nonNull
            )))
            if name == ["kotlin", "time", "DurationUnit"] {
                #expect(sema.symbols.isSourceBackedSymbol(enumSymbol))
                #expect(!sema.symbols.isSyntheticStubSymbol(enumSymbol))
            }
            let propertyName = package.map(interner.intern) + [interner.intern("entries")]
            let property = try #require(sema.symbols.lookupAll(fqName: propertyName).first { symbol in
                sema.symbols.symbol(symbol)?.kind == .property
                    && sema.symbols.extensionPropertyReceiverType(for: symbol) == enumType
            }, "Missing source entries extension for \(name)")
            #expect(sema.symbols.isSourceBackedSymbol(property), "\(name) entries must have Kotlin source")
            #expect(sema.symbols.externalLinkName(for: property) == nil)
            let propertyType = try #require(sema.symbols.propertyType(for: property))
            guard case let .classType(classType) = sema.types.kind(of: propertyType) else {
                Issue.record("\(name) entries must have EnumEntries<T> type")
                continue
            }
            #expect(classType.classSymbol == enumEntries)
            let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
            #expect(sema.symbols.isSourceBackedSymbol(getter))
            #expect(sema.symbols.externalLinkName(for: getter) == nil)
        }
    }
}

@Suite
struct DurationUnitSourceNominalTests {
    @Test(arguments: [false, true])
    func onlyTheDeclaredDurationUnitResolvesThroughImport(bundled: Bool) throws {
        let ctx = makeContextFromSource("""
        import kotlin.time.DurationUnit
        fun selected(): DurationUnit = DurationUnit.SECONDS
        """)
        let sourcePath = "__bundled_kotlin/time/DurationUnit.kt"
        if bundled {
            let source = try #require(BundledStdlib.collectBundledStdlibSources().first { $0.path == sourcePath })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError == !bundled)
        let sema = try #require(ctx.sema)
        let pkg = ["kotlin", "time"].map(ctx.interner.intern)
        let unitName = pkg + [ctx.interner.intern("DurationUnit")]
        if bundled {
            let declarations = sema.symbols.lookupAll(fqName: unitName)
            try #require(declarations.count == 1)
            let nominal = declarations[0]
            let info = try #require(sema.symbols.symbol(nominal))
            #expect(info.kind == .enumClass)
            #expect(!sema.symbols.isSyntheticStubSymbol(nominal))
            #expect(info.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == sourcePath)
        } else {
            #expect(sema.symbols.lookupNominal(fqName: unitName) == nil)
        }
        // Other actual compiler bootstrap contracts are intentionally unchanged.
        for name in ["Duration", "Instant"] {
            #expect(sema.symbols.lookupNominal(fqName: pkg + [ctx.interner.intern(name)]) != nil)
        }
        let duration = try #require(sema.symbols.lookupNominal(fqName: pkg + [ctx.interner.intern("Duration")]))
        #expect(sema.symbols.companionObjectSymbol(for: duration) != nil)
    }
}

@Suite
struct EnumEntryImportResolutionTests {
    private let enumSource = """
    package tokens
    enum class Kind { PLUS, MINUS }
    """

    private func checkImportSources(
        _ sources: [String],
        body: (CompilationContext) throws -> Void
    ) throws {
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(
                inputs: paths, includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false
            )
            #expect(!ctx.options.includeStdlib)
            try runSema(ctx)
            try body(ctx)
        }
    }

    @Test
    func wildcardImportsEntriesIntoOnlyTheConsumerFile() throws {
        let ctx = makeContextFromSources([
            enumSource,
            """
            import tokens.Kind.*
            fun main(){println(PLUS);println(when(PLUS){PLUS->3;MINUS->-3})}
            """,
            "package unrelated\nfun marker() = 0",
        ], includeStdlib: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let scopes = TypeCheckScopeBuilder().buildFileScopes(
            ast: ast, sema: sema, interner: ctx.interner, sourceManager: ctx.sourceManager
        )
        let consumerID = try #require(ctx.sourceManager.fileID(forPath: ctx.options.inputs[1]))
        let unrelatedID = try #require(ctx.sourceManager.fileID(forPath: ctx.options.inputs[2]))
        let consumer = try #require(scopes[consumerID.rawValue])
        let unrelated = try #require(scopes[unrelatedID.rawValue])
        for name in ["PLUS", "MINUS"] {
            let internedName = ctx.interner.intern(name)
            let entry = sema.symbols.lookupAll(fqName: ["tokens", "Kind", name].map(ctx.interner.intern))
            #expect(entry.count == 1)
            #expect(consumer.lookup(internedName) == entry)
            #expect(unrelated.lookup(internedName).isEmpty)
        }
        #expect(consumer.lookup(ctx.interner.intern("Kind")).isEmpty)
    }

    @Test(arguments: [
        "import tokens.Kind.PLUS\nfun choose() = when(PLUS){PLUS->3;tokens.Kind.MINUS->-3}",
        "import tokens.Kind.PLUS as positive\nfun choose() = when(positive){positive->3;tokens.Kind.MINUS->-3}",
        "import tokens.Kind\nfun choose() = when(Kind.PLUS){Kind.PLUS->3;Kind.MINUS->-3}",
    ])
    func explicitAliasedAndQualifiedEntriesRemainValid(consumer: String) throws {
        let ctx = makeContextFromSources([enumSource, consumer], includeStdlib: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun choose() = PLUS",
        "import tokens.*\nfun choose() = PLUS",
        "import tokens.Kind\nfun choose() = PLUS",
        "import tokens.Kind.PLUS\nfun choose() = MINUS",
        "import tokens.Kind.PLUS as positive\nfun choose() = PLUS",
    ])
    func entriesRequireAnEntryImport(consumer: String) throws {
        let ctx = makeContextFromSources([enumSource, consumer], includeStdlib: true)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0022" && $0.message.contains("Unresolved reference")
        }, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func wildcardImportDoesNotMakeIncompleteWhenExhaustive() throws {
        let ctx = makeContextFromSources([
            enumSource,
            """
            import tokens.Kind.*
            fun choose(value: tokens.Kind): Int = when(value){PLUS->3}
            """,
        ], includeStdlib: true)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "\(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0004")
    }

    @Test
    func sameNameEntriesFromTwoWildcardImportsAreAmbiguous() throws {
        let ctx = makeContextFromSources([
            enumSource,
            "package other\nenum class Kind { PLUS, OTHER }",
            """
            import tokens.Kind.*
            import other.Kind.*
            fun choose(): tokens.Kind = PLUS
            """,
        ], includeStdlib: true)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0003" && $0.message == "Ambiguous reference 'PLUS'."
        }, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func explicitAndLocalBindingsKeepPriorityOverWildcardEntries() throws {
        let ctx = makeContextFromSources([
            enumSource,
            "package other\nenum class Kind { PLUS, OTHER }",
            """
            import tokens.Kind.*
            import other.Kind.*
            import other.Kind.PLUS
            fun choose(): other.Kind = PLUS
            fun local(): Int { val PLUS = 7; return PLUS }
            """,
        ], includeStdlib: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func wildcardImportDoesNotExposeEntriesOfPrivateEnum() throws {
        let ctx = makeContextFromSources([
            "package tokens\nprivate enum class Secret { HIDDEN }",
            "import tokens.Secret.*\nfun choose() = HIDDEN",
        ], includeStdlib: true)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let scopes = TypeCheckScopeBuilder().buildFileScopes(
            ast: try #require(ctx.ast), sema: sema, interner: ctx.interner,
            sourceManager: ctx.sourceManager
        )
        let consumerID = try #require(ctx.sourceManager.fileID(forPath: ctx.options.inputs[1]))
        let consumer = try #require(scopes[consumerID.rawValue])
        #expect(consumer.lookup(ctx.interner.intern("HIDDEN")).isEmpty)
    }

    @Test(arguments: [false, true])
    func linkedExpectActualEntriesAreOneImportCandidate(isWildcard: Bool) throws {
        try checkImportSources([
            "package paired\nexpect enum class Kind { PLUS; fun marker(): Int }",
            "package paired\nactual enum class Kind { PLUS; actual fun marker(): Int = 3 }",
            """
            import paired.Kind.\(isWildcard ? "*" : "PLUS")
            fun choose(): Int = PLUS.marker()
            """,
        ]) { ctx in
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test(arguments: [false, true])
    func nestedEnumImportsRespectContainingClassVisibility(privateOwner: Bool) throws {
        try checkImportSources([
            "package nested\n\(privateOwner ? "private " : "")class Container { enum class Kind { PLUS } }",
            "import nested.Container.Kind.*\nfun choose(): Int = when(PLUS){PLUS->3}",
        ]) { ctx in
            #expect(ctx.diagnostics.hasError == privateOwner, "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test
    func privateEnumEntriesCanBeImportedWithinTheirFile() throws {
        try checkImportSources([
            """
            package tokens
            import tokens.Secret.*
            private enum class Secret { HIDDEN }
            fun choose(): Int = when(HIDDEN){HIDDEN->3}
            """,
        ]) { ctx in
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test
    func sourceEnumShadowsImportedLibraryEnumForWildcardEntryImport() throws {
        // KUU-4273: kotlinx-coroutines declares its own
        // `kotlinx.coroutines.selects.TrySelectDetailedResult`, shadowing the
        // bundled stdlib enum of the same FQN. `import ...TrySelectDetailedResult.*`
        // must contribute only the source enum's entries; importing both
        // enums' entries made every shared entry name ambiguous
        // (KSWIFTK-SEMA-0003 at Select.kt:882 upstream).
        try checkImportSources([
            """
            package kotlinx.coroutines.selects
            import kotlinx.coroutines.selects.TrySelectDetailedResult.*
            internal enum class TrySelectDetailedResult { SUCCESSFUL, REREGISTER, CANCELLED, ALREADY_SELECTED }
            private const val TRY_SELECT_SUCCESSFUL = 0
            fun TrySelectDetailedResult(x: Int): TrySelectDetailedResult = when (x) {
                TRY_SELECT_SUCCESSFUL -> SUCCESSFUL
                else -> REREGISTER
            }
            """,
        ]) { ctx in
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let fqName = ["kotlinx", "coroutines", "selects", "TrySelectDetailedResult"]
                .map(ctx.interner.intern)
            let sourceEnum = try #require(sema.symbols.lookupAll(fqName: fqName).first { id in
                sema.symbols.symbol(id)?.kind == .enumClass
                    && sema.symbols.symbol(id)?.flags.contains(.importedLibrary) != true
            })
            let converter = try #require(sema.symbols.lookupAll(fqName: fqName).first { id in
                sema.symbols.symbol(id)?.kind == .function
            })
            let signature = try #require(sema.symbols.functionSignature(for: converter))
            guard case let .classType(returnNominal) = sema.types.kind(of: signature.returnType) else {
                Issue.record("Expected class type return, got \(signature.returnType)")
                return
            }
            #expect(returnNominal.classSymbol == sourceEnum)
        }
    }

    @Test
    func wildcardImportDoesNotIntroduceInstanceOrCompanionMembers() throws {
        try checkImportSources([
            """
            package tokens
            enum class Kind {
                PLUS, MINUS;
                val code: Int = 3
                fun marker(): Int = 3
                companion object { val label: Int = 1; fun count(): Int = 2 }
            }
            """,
            "import tokens.Kind.*\nfun choose(): Int = when(PLUS){PLUS->3;MINUS->-3}",
        ]) { ctx in
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let scopes = TypeCheckScopeBuilder().buildFileScopes(
                ast: try #require(ctx.ast), sema: sema, interner: ctx.interner,
                sourceManager: ctx.sourceManager
            )
            let consumerID = try #require(ctx.sourceManager.fileID(forPath: ctx.options.inputs[1]))
            let consumer = try #require(scopes[consumerID.rawValue])
            let enumPath = ["tokens", "Kind"].map(ctx.interner.intern)
            for name in ["code", "marker", "label", "count", "values", "entries", "valueOf"] {
                let candidates = consumer.lookup(ctx.interner.intern(name))
                #expect(candidates.allSatisfy { id in
                    guard let symbol = sema.symbols.symbol(id) else { return false }
                    return Array(symbol.fqName.prefix(enumPath.count)) != enumPath
                })
            }
        }
    }
}

@Suite
struct EnumEntryInitBlockTests {
    @Test
    func initBlockInitializesEntryPropertiesInDeclarationOrder() throws {
        let source = """
        enum class E {
            A {
                val before = 40
                val value: Int
                init { value = before + 2 }
                val after = value
            }
        }
        """
        let ctx = try semaContext(source)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let enumDeclID = try #require(ast.files.first?.topLevelDecls.first)
        let enumDecl = try #require(ast.arena.decl(enumDeclID))
        guard case let .classDecl(decl) = enumDecl else {
            Issue.record("Expected an enum class declaration")
            return
        }
        let entry = try #require(decl.enumEntries.first)
        #expect(entry.initBlocks.count == 1)
        #expect(entry.classBodyInitOrder == [
            .property(0), .property(1), .initBlock(0), .property(2)
        ])
    }

    @Test
    func incompleteEntryInitializationPathsAreRejected() throws {
        let ctx = try semaContext("""
        enum class E {
            A {
                val value: Int
                init { if (true) value = 1 }
            }
        }
        """)

        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0424" })
    }

    @Test
    func entryPropertyWithoutInitializerOrInitBlockIsRejected() throws {
        let ctx = try semaContext("enum class E { A { val value: Int } }")

        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0424" })
    }

    private func semaContext(_ source: String) throws -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        try source.write(toFile: path, atomically: true, encoding: .utf8)
        let ctx = makeCompilationContext(
            inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        try runSema(ctx)
        return ctx
    }
}

@Suite
struct EnumEntryInvokeTests {
    @Test
    func enumEntryCallResolvesThroughEnumMemberInvoke() throws {
        let ctx = makeContextFromSource("""
        enum class Invocable {
            ONE, TWO;
            operator fun invoke(value: Int): Int = value
            fun echo(value: Int): Int = value
        }

        enum class GenericInvocable {
            ONE;
            operator fun <T> invoke(value: T): T = value
        }

        class Callable {
            operator fun invoke(value: Int): Int = value
        }

        fun sample(): Int = Invocable.ONE(42)
            + Invocable.TWO.echo(42)
            + GenericInvocable.ONE("OK").length
            + Callable()(42)
        """, includeStdlib: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let entryCall = try #require(ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(receiver, name, _, args, _) = ast.arena.expr(id),
                  ctx.interner.resolve(name) == "ONE",
                  !args.isEmpty,
                  case .nameRef = ast.arena.expr(receiver)
            else {
                return nil
            }
            return id
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: entryCall))
        #expect(sema.symbols.symbol(binding.chosenCallee)?.name == ctx.interner.intern("invoke"))
        let entrySymbol = try #require(sema.bindings.enumEntryInvokeReceiverSymbol(for: entryCall))
        #expect(sema.symbols.symbol(entrySymbol)?.name == ctx.interner.intern("ONE"))
    }

    @Test
    func nonInvocableEnumEntryCallRemainsRejected() throws {
        let ctx = makeContextFromSource("""
        enum class NotInvocable { ONE }
        fun invalid() = NotInvocable.ONE(42)
        """, includeStdlib: true)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test
    func privateEnumMemberInvokeRemainsInaccessible() throws {
        let ctx = makeContextFromSource("""
        enum class Hidden {
            ONE;
            private operator fun invoke(value: Int): Int = value
        }
        fun invalid() = Hidden.ONE(42)
        """, includeStdlib: true)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains { $0.message.contains("private") })
    }
}

@Suite
struct EnumEntryNestedClassDelegationTests {
    // KUU-3672: a class nested inside an enum entry's anonymous class body is
    // not part of the enum's `nestedClasses`/`nestedObjects` — its declIDs live
    // on `EnumEntryDecl.nestedClasses`. They still need the same class
    // delegation registration (delegated interfaces, `$delegate_*` storage,
    // forwarding members) as any other nested class.
    @Test
    func innerClassDelegationRegistersInterfaceStorageAndForwarders() throws {
        let ctx = makeContextFromSource("""
        interface IFoo { fun foo(): String }
        interface IBar { fun bar(): String }
        enum class Test : IFoo, IBar {
            FOO {
                inner class Inner : IFoo by FOO
                val z = Inner()
                override fun foo() = "OK"
                override fun bar() = z.foo()
            }
        }
        fun box() = Test.FOO.bar()
        """, includeStdlib: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let innerSymbol = try #require(sema.symbols.lookup(fqName: [
            ctx.interner.intern("Test"),
            ctx.interner.intern("FOO"),
            ctx.interner.intern("Inner"),
        ]))
        let interfaces = sema.symbols.delegatedInterfaces(forClass: innerSymbol)
        #expect(interfaces.count == 1)
        let interface = try #require(interfaces.first)
        #expect(sema.symbols.classDelegationExpr(forClass: innerSymbol, interface: interface) != nil)
        #expect(sema.symbols.classDelegationField(forClass: innerSymbol, interface: interface) != nil)
        #expect(!sema.symbols.classDelegationForwardingMethodSymbols(forClass: innerSymbol).isEmpty)
    }
}

@Suite
struct EnumEntryVarargConstructorTests {
    private func context(for source: String) throws -> CompilationContext {
        TestStdlibCache.shared.prepare()
        _ = try #require(CompilerOptions.defaultStdlibLibraryPath)
        return makeContextFromSources([source], includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test(arguments: [
        "enum class E(vararg val xs: Int) { EMPTY, ONE(1), MANY(1, 2, 3) }",
        "enum class E(vararg val xs: String) { EMPTY, ONE(\"x\"), MANY(\"x\", \"y\") }",
        "enum class E(val label: String, vararg val xs: Int) { A(\"a\", 1, *intArrayOf(2)), B(xs = intArrayOf(1, 2), label = \"b\") }",
        "enum class E(vararg val xs: String) { A(*arrayOf(\"a\")), B(xs = arrayOf(\"b\")) }",
        "enum class E(vararg val xs: Int = intArrayOf(1)) { A, B(2, 3) }",
        "class C(vararg val xs: Int)\nfun build() = C(1, 2, 3)",
    ])
    func acceptsOrdinaryVarargArguments(source: String) throws {
        let ctx = try context(for: source)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func selectsSecondaryConstructorsForEnumEntries() throws {
        let ctx = try context(for: """
        enum class E(val label: String) {
            EMPTY(), NUMBER(7);
            constructor() : this("empty") {}
            constructor(value: Int) : this(value.toString()) {}
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let owner = try #require(sema.symbols.lookup(fqName: ["E"].map(ctx.interner.intern)))
        let ownerInfo = try #require(sema.symbols.symbol(owner))
        let constructorName = ctx.interner.intern("<init>")
        let constructors = sema.symbols.lookupAll(fqName: ownerInfo.fqName + [constructorName]).filter {
            sema.symbols.parentSymbol(for: $0) == owner
        }
        #expect(constructors.count == 3, "Expected primary and two secondary constructors: \(constructors)")
        func selectedParameterCount(_ entryName: String) -> Int? {
            guard let entry = sema.symbols.lookup(fqName: ["E", entryName].map(ctx.interner.intern)),
                  let binding = sema.bindings.enumEntryConstructorBinding(for: entry)
            else { return nil }
            return sema.symbols.functionSignature(for: binding.chosenCallee)?.parameterTypes.count
        }
        #expect(selectedParameterCount("EMPTY") == 0)
        #expect(selectedParameterCount("NUMBER") == 1)
    }

    @Test(arguments: [
        "enum class E(val x: Int) { BAD(1, 2) }",
        "enum class E { BAD(1) }",
        "enum class E(val x: Int) { BAD(x = 1, x = 2) }",
        "enum class E(vararg val xs: Int) { BAD(xs = intArrayOf(1), xs = intArrayOf(2)) }",
        "enum class E(vararg val xs: Int) { BAD(1, xs = intArrayOf(2)) }",
        "enum class E(vararg val xs: Int) { BAD(unknown = intArrayOf(1)) }",
        "enum class E(val x: Int) { BAD }",
        "enum class E(vararg val xs: Int, val tail: String) { BAD(1, \"tail\") }",
        "enum class E(vararg val xs: Int) { BAD(1, \"wrong\", 3) }",
        "enum class E(vararg val xs: Int) { BAD(xs = 1) }",
        "enum class E(vararg val xs: Int) { BAD(*arrayOf(1)) }",
        "enum class E(vararg val xs: String) { BAD(*intArrayOf(1)) }",
        "enum class E(vararg val xs: String) { BAD(xs = arrayOf(1)) }",
        "enum class E(val value: String) { BAD(1) }",
        "enum class E(val value: String) { BAD(1); constructor(flag: Boolean) : this(flag.toString()) }",
        "interface Left\ninterface Right\nenum class E { BAD(null); constructor(left: Left?) {}; constructor(right: Right?) {} }",
        "interface Left\ninterface Right\nenum class E(val left: Left?) { BAD(null); constructor(right: Right?) : this(null as Left?) {} }",
    ])
    func rejectsInvalidConstructorArguments(source: String) throws {
        let ctx = try context(for: source)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "Expected rejection: \(source)")
    }
}
#endif
