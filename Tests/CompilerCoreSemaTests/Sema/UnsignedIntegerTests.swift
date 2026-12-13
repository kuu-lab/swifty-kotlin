#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct UnsignedArrayOptInTests {
    private func check(
        _ source: String,
        frontendFlags: [String] = [],
        expectedWarningLines: Set<Int> = []
    ) throws -> [Diagnostic] {
        let ctx = try semaContext(from: source, expecting: expectedWarningLines.isEmpty ? [] : [.anySeverity("KSWIFTK-SEMA-OPT-IN", atLeast: true)], frontendFlags: frontendFlags, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let bundledWarnings = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-OPT-IN"
                && $0.message.contains("kotlin.ExperimentalUnsignedTypes")
                && $0.primaryRange.map { ctx.sourceManager.origin(of: $0.start.file)?.isBundledStdlib == true } == true
        }
        #expect(bundledWarnings.isEmpty, "Bundled implementation must opt in: \(bundledWarnings)")
        let diagnostics = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-OPT-IN"
                && $0.primaryRange.map { ctx.sourceManager.origin(of: $0.start.file) == .user } == true
        }
        let warningLines = Set(diagnostics.compactMap { diagnostic in
            diagnostic.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
        })
        #expect(warningLines.isSuperset(of: expectedWarningLines), "\(diagnostics)")
        return diagnostics
    }

    @Test(arguments: ["UInt", "ULong", "UByte", "UShort"])
    func factoriesAndSizeRequireWarning(_ type: String) throws {
        let factory = type.lowercased() + "ArrayOf"
        let diagnostics = try check("""
        fun main() {
            val u = \(factory)(1u)
            println(u.size)
        }
        """, expectedWarningLines: [2, 3])
        #expect(diagnostics.count >= 2, "Expected warnings for factory and size: \(diagnostics)")
        #expect(diagnostics.allSatisfy { $0.severity == .warning })
        #expect(diagnostics.allSatisfy { $0.message.contains("kotlin.ExperimentalUnsignedTypes") })
    }

    @Test(arguments: ["UInt", "ULong", "UByte", "UShort"])
    func constructorsAndTypeAnnotationsRequireWarning(_ type: String) throws {
        let diagnostics = try check("""
        fun allocate() { val u = \(type)Array(1) }
        fun initialize() { val u = \(type)Array(1) { 1u } }
        fun use(u: \(type)Array) {}
        """, expectedWarningLines: [1, 2, 3])
        #expect(diagnostics.allSatisfy { $0.severity == .warning })
    }

    @Test
    func unsignedArrayConversionsRequireWarning() throws {
        let diagnostics = try check("""
        fun main() {
            val signed = intArrayOf(1)
            val view = signed.asUIntArray()
            val copy = signed.toUIntArray()
            println(view.toList())
        }
        """, expectedWarningLines: [3, 4, 5])
        #expect(diagnostics.allSatisfy { $0.severity == .warning })
    }

    @Test
    func extensionPropertyAnnotationsRequireOptIn() throws {
        let diagnostics = try check("""
        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        @Target(AnnotationTarget.PROPERTY)
        annotation class ExperimentalProperty
        @ExperimentalProperty
        val String.experimentalLength: Int get() = length
        fun main() { println("x".experimentalLength) }
        """, expectedWarningLines: [6])
        #expect(diagnostics.contains { $0.message.contains("ExperimentalProperty") })
        #expect(diagnostics.allSatisfy { $0.severity == .warning })
    }

    @Test
    func unsignedVarargComparisonRequiresWarning() throws {
        let diagnostics = try check("""
        fun main() {
            val value: UInt = 1u
            println(maxOf(value, value, value, value))
            println(minOf(value, value, value, value))
        }
        """, expectedWarningLines: [3, 4])
        #expect(diagnostics.allSatisfy { $0.severity == .warning })
    }

    @Test(arguments: [
        "@file:OptIn(kotlin.ExperimentalUnsignedTypes::class)",
        "@OptIn(kotlin.ExperimentalUnsignedTypes::class)",
        "@kotlin.ExperimentalUnsignedTypes",
    ])
    func explicitOptInSuppressesWarnings(_ annotation: String) throws {
        let diagnostics = try check("""
        \(annotation)
        fun main() {
            val u = uintArrayOf(1u)
            val v: UIntArray = UIntArray(1) { 1u }
            println(u.size + v.size)
        }
        """)
        #expect(diagnostics.isEmpty, "\(diagnostics)")
    }

    @Test
    func enclosingOptInAppliesToNestedNominalMemberBodies() throws {
        let diagnostics = try check("""
        @OptIn(kotlin.ExperimentalUnsignedTypes::class)
        fun main() {
            val anonymous = object { fun values() = uintArrayOf(1u) }
            class Local { fun values() = uintArrayOf(2u) }
            println(anonymous.values().size + Local().values().size)
        }
        """)
        #expect(diagnostics.isEmpty, "\(diagnostics)")
    }

    @Test
    func compilerOptInSuppressesWarnings() throws {
        let diagnostics = try check(
            "fun main() { val u = uintArrayOf(1u); println(u.size) }",
            frontendFlags: ["opt-in=kotlin.ExperimentalUnsignedTypes"]
        )
        #expect(diagnostics.isEmpty, "\(diagnostics)")
    }

    @Test
    func scalarUnsignedAndSignedArraysRemainStable() throws {
        let diagnostics = try check("""
        import kotlinx.io.bytestring.ByteString

        fun main() {
            val i: UInt = 1u
            val l: ULong = 1uL
            val b: UByte = 1u
            val s: UShort = 1u
            val maximum = maxOf(i, i, i)
            val bytes = ByteString(b, b)
            val a = intArrayOf(1)
            val c = IntArray(1)
            println(a.size + c.size)
        }
        """)
        #expect(diagnostics.isEmpty, "\(diagnostics)")
    }
}

/// KSP-905/KSP-908: published internal storage constructors participate in
/// overload resolution without replacing primitive size-only allocation.
@Suite
struct UnsignedArrayConstructorResolutionTests {
    @Test
    func publishedStorageConstructorsResolveToBundledSource() throws {
        let ctx = try semaContext(from: """
        @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")

        fun fromBytes(storage: ByteArray): UByteArray = UByteArray(storage)
        fun fromInts(storage: IntArray): UIntArray = UIntArray(storage)
        """, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Expected unsigned storage constructors to resolve cleanly: \(ctx.diagnostics.diagnostics)"
        )

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (arrayName, storageTypeName) in [
            ("UByteArray", "ByteArray"),
            ("UIntArray", "IntArray"),
        ] {
            let callExpr = try #require(userCall(named: arrayName, ast: ast, ctx: ctx))
            let chosenCallee = try #require(
                sema.bindings.callBinding(for: callExpr)?.chosenCallee,
                "Expected \(arrayName)(storage) to bind its source constructor"
            )
            let symbol = try #require(sema.symbols.symbol(chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: chosenCallee))

            #expect(symbol.visibility == .internal)
            #expect(!symbol.flags.contains(.synthetic))
            #expect(sema.symbols.isSourceBackedSymbol(chosenCallee))
            #expect(signature.parameterTypes.count == 1)
            guard case let .classType(storageType) = sema.types.kind(of: signature.parameterTypes[0]),
                  case let .classType(returnType) = sema.types.kind(of: signature.returnType),
                  let storageSymbol = sema.symbols.symbol(storageType.classSymbol),
                  let returnSymbol = sema.symbols.symbol(returnType.classSymbol)
            else {
                Issue.record("Expected \(arrayName)(storage) to use class-typed storage and return values")
                continue
            }
            #expect(ctx.interner.resolve(storageSymbol.name) == storageTypeName)
            #expect(ctx.interner.resolve(returnSymbol.name) == arrayName)
            #expect(sema.bindings.stdlibSpecialCallKind(for: callExpr) == nil)
        }
    }

    @Test
    func storageConstructorsDoNotShadowPrimitiveSizeAllocation() throws {
        let ctx = try semaContext(from: """
        fun allocateUBytes(size: Int): UByteArray = UByteArray(size)
        fun allocateUInts(size: Int): UIntArray = UIntArray(size)
        """, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Expected unsigned size constructors to resolve cleanly: \(ctx.diagnostics.diagnostics)"
        )

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for arrayName in ["UByteArray", "UIntArray"] {
            let callExpr = try #require(userCall(named: arrayName, ast: ast, ctx: ctx))
            #expect(sema.bindings.callBinding(for: callExpr)?.chosenCallee == nil)
            #expect(sema.bindings.stdlibSpecialCallKind(for: callExpr) == .arrayConstructor)
        }
    }

    private func userCall(
        named expectedName: String,
        ast: ASTModule,
        ctx: CompilationContext
    ) -> ExprID? {
        firstExprID(in: ast) { _, expr in
            guard case let .call(callee, _, _, range) = expr,
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else {
                return false
            }
            return ctx.interner.resolve(name) == expectedName
        }
    }
}

@Suite
struct UnsignedRandomExtensionScopeTests {
    private let declarations = """
    package kotlin.random
    open class Random {
        fun nextInt(): Int = 1
        fun nextLong(): Long = 1L
        companion object Default : Random()
    }
    fun Random.nextUInt(): UInt = 1u
    fun Random.nextULong(): ULong = 1uL
    """

    @Test
    func bundledUnsignedExtensionsHonorImportsOnInstancesAndCompanions() throws {
        for receiver in ["random", "Random", "Random.Default"] {
            for imports in [
                "import kotlin.random.Random",
                "import kotlin.random.*",
                "import kotlin.random.Random\nimport kotlin.random.nextUInt\nimport kotlin.random.nextULong",
                "import kotlin.random.Random\nimport kotlin.random.nextUInt as uintBits\nimport kotlin.random.nextULong as ulongBits",
            ] {
                let alias = imports.contains("as uintBits")
                let source = """
                \(imports)
                fun use(random: Random) {
                    val a: UInt = \(receiver).\(alias ? "uintBits" : "nextUInt")()
                    val b: ULong = \(receiver).\(alias ? "ulongBits" : "nextULong")()
                }
                """
                try withTemporaryFile(contents: source) { path in
                    let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
                    _ = ctx.sourceManager.addFile(
                        path: "__bundled_unsigned_random.kt", contents: Data(declarations.utf8), origin: .bundledStdlib
                    )
                    do { try runSema(ctx) } catch { }
                    let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
                    if imports == "import kotlin.random.Random" {
                        #expect(errors.count == 2, "\(receiver): \(errors)")
                        #expect(errors.allSatisfy { $0.message.contains("Unresolved") })
                    } else {
                        #expect(errors.isEmpty, "\(receiver), \(imports): \(errors)")
                    }
                }
            }
        }
    }

    @Test
    func samePackageExposesUnsignedExtensionsWithoutImports() throws {
        let source = """
        package kotlin.random

        fun uintBits(random: Random): UInt = random.nextUInt()
        fun ulongBits(): ULong = Random.Default.nextULong()
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            _ = ctx.sourceManager.addFile(
                path: "__bundled_unsigned_random.kt", contents: Data(declarations.utf8), origin: .bundledStdlib
            )
            try runSema(ctx)
            #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        }
    }

    @Test
    func aliasDoesNotExposeOriginalNamesAndSignedMembersNeedNoImport() throws {
        let source = """
        import kotlin.random.Random
        import kotlin.random.nextUInt as uintBits
        import kotlin.random.nextULong as ulongBits
        fun use(random: Random) {
            random.nextInt()
            random.nextLong()
            random.uintBits()
            random.ulongBits()
            random.nextUInt()
            random.nextULong()
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            _ = ctx.sourceManager.addFile(
                path: "__bundled_unsigned_random.kt", contents: Data(declarations.utf8), origin: .bundledStdlib
            )
            do { try runSema(ctx) } catch { }
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.count == 2, "\(errors)")
            #expect(errors.allSatisfy { $0.message.contains("Unresolved") })
        }
    }
}

@Suite
struct UnsignedIndexedAssignmentTests {
    @Test(arguments: [("UByte", "ubyteArrayOf", "255u"), ("UShort", "ushortArrayOf", "65535u")])
    func arrayAssignmentContextualizesUnsignedLiteral(
        elementName: String, factory: String, literal: String
    ) throws {
        let ctx = try semaContext(from: """
        @OptIn(ExperimentalUnsignedTypes::class)
        fun main() {
            val a = \(factory)(0u)
            a[0] = \(literal)
            println(a[0])
        }
        """, includeStdlib: true)
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(diagnostics.isEmpty, "\(diagnostics)")
        try expectAssignedType(elementName, ctx: ctx)
    }

    @Test(arguments: [("UByte", "255u"), ("UShort", "65535u")])
    func genericOperatorSetSubstitutesReceiverBeforeContextualizingLiteral(
        elementName: String, literal: String
    ) throws {
        let ctx = try semaContext(from: """
        class Slot<T> {
            operator fun set(index: Int, value: T) {}
        }
        fun assign(slot: Slot<\(elementName)>) {
            slot[0] = \(literal)
        }
        """, includeStdlib: true)
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(diagnostics.isEmpty, "\(diagnostics)")
        let assignment = try expectAssignedType(elementName, ctx: ctx)
        let sema = try #require(ctx.sema)
        let callee = try #require(sema.bindings.callBinding(for: assignment)?.chosenCallee)
        let symbol = try #require(sema.symbols.symbol(callee))
        #expect(symbol.name == KnownCompilerNames(interner: ctx.interner).sbSet)
        #expect(!symbol.flags.contains(.synthetic))
    }

    @Test(arguments: [
        ("UByteArray", "256u"), ("UShortArray", "65536u"),
        ("UByteArray", "value"), ("UShortArray", "value"),
        ("UByteArray", "255"), ("UByteArray", "255uL"),
    ])
    func assignmentRejectsValuesThatCannotNarrow(arrayName: String, value: String) throws {
        let ctx = try semaContext(from: """
        fun assign(a: \(arrayName), value: UInt) {
            a[0] = \(value)
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0473", atLeast: true)], includeStdlib: true)
        let diagnostics = ctx.diagnostics.diagnostics
        #expect(diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0473"
        }, "Expected a type error: \(diagnostics)")
    }

    @discardableResult
    private func expectAssignedType(_ name: String, ctx: CompilationContext) throws -> ExprID {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let assignment = try #require(firstExprID(in: ast) { _, expr in
            guard case let .indexedAssign(_, _, _, range) = expr else { return false }
            return ctx.sourceManager.origin(of: range.start.file) == .user
        })
        guard case let .indexedAssign(_, _, value, _) = ast.arena.expr(assignment) else {
            Issue.record("Expected indexed assignment")
            return assignment
        }
        let expectedType = name == "UByte" ? sema.types.ubyteType : sema.types.ushortType
        let assignedType = sema.bindings.exprType(for: value)
        #expect(assignedType == expectedType)
        return assignment
    }
}
#endif
