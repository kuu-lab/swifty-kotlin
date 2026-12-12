@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct NativeCInteropBetaInteropApiTests {
    private static let fixture = SemaFixture(surface: "BetaInteropApi", includeStdlib: true)

    private func sharedSema(
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws -> (SemaModule, StringInterner) {
        try Self.fixture.shared(sourceLocation: sourceLocation)
    }

    private func makeSema(
        source: String = "fun noop() {}",
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws -> (SemaModule, StringInterner) {
        try Self.fixture.make(source: source, sourceLocation: sourceLocation)
    }

    private func runSemaCollectingDiagnostics(_ source: String) -> CompilationContext {
        let ctx = makeContextFromSource(source, includeStdlib: true)
        do {
            try runSema(ctx)
        } catch {
            // Tests assert on collected diagnostics.
        }
        return ctx
    }

    private func betaInteropApiSymbol(sema: SemaModule, interner: StringInterner) throws -> SymbolID {
        try #require(sema.symbols.lookup(fqName: ["kotlinx", "cinterop", "BetaInteropApi"].map { interner.intern($0) }), "kotlinx.cinterop.BetaInteropApi must be registered")
    }

    @Test func testBetaInteropApiAnnotationIsRegistered() throws {
        let (sema, interner) = try sharedSema()
        let symbol = try betaInteropApiSymbol(sema: sema, interner: interner)

        #expect(sema.symbols.symbol(symbol)?.kind == .annotationClass)
    }

    @Test func testBetaInteropApiCarriesOfficialTargets() throws {
        let (sema, interner) = try sharedSema()
        let symbol = try betaInteropApiSymbol(sema: sema, interner: interner)
        let target = try #require(
            sema.symbols.annotations(for: symbol).first { $0.annotationFQName == "kotlin.annotation.Target" },
            "BetaInteropApi must carry @Target metadata"
        )
        let expectedTargets = [
            "AnnotationTarget.TYPEALIAS",
            "AnnotationTarget.FUNCTION",
            "AnnotationTarget.PROPERTY",
            "AnnotationTarget.ANNOTATION_CLASS",
            "AnnotationTarget.CLASS",
        ]

        #expect(Set(target.arguments) == Set(expectedTargets))
    }

    @Test func testBetaInteropApiCarriesRequiresOptInWarning() throws {
        let (sema, interner) = try sharedSema()
        let symbol = try betaInteropApiSymbol(sema: sema, interner: interner)
        let requiresOptIn = try #require(
            sema.symbols.annotations(for: symbol).first { $0.annotationFQName == "kotlin.RequiresOptIn" },
            "BetaInteropApi must carry @RequiresOptIn"
        )

        #expect(
            requiresOptIn.arguments.contains("level=RequiresOptIn.Level.WARNING"),
            "BetaInteropApi must be a warning-level opt-in marker; got \(requiresOptIn.arguments)"
        )
    }

    @Test func testBetaInteropApiIsAcceptedOnOfficialTargets() throws {
        _ = try makeSema(source: """
        import kotlinx.cinterop.BetaInteropApi

        @BetaInteropApi
        class BetaClass

        @BetaInteropApi
        annotation class BetaMarker

        @BetaInteropApi
        fun betaFunction() {}

        @BetaInteropApi
        val betaProperty: Int = 1

        @BetaInteropApi
        typealias BetaAlias = String
        """)
    }

    @Test func testUsingBetaInteropApiWithoutOptInProducesWarningDiagnostic() {
        let source = """
        import kotlinx.cinterop.BetaInteropApi

        @BetaInteropApi
        fun betaFunction() {}

        fun probe() {
            betaFunction()
        }
        """
        let ctx = runSemaCollectingDiagnostics(source)
        let optInWarnings = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .warning
        }

        #expect(!(optInWarnings.isEmpty), "Expected warning-level opt-in diagnostic for BetaInteropApi usage")
    }
}

@Suite
struct NativeCInteropCArrayPointerTypeAliasTests {
    @Test func testCArrayPointer() throws {
        let source = """
        import kotlinx.cinterop.CArrayPointer
        import kotlinx.cinterop.CPointed

        fun pass(value: CArrayPointer<CPointed>): CArrayPointer<CPointed> {
            return value
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        #expect(!(ctx.diagnostics.hasError), "Expected CArrayPointer typealias to resolve, got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let cinteropPackage = ["kotlinx", "cinterop"].map { interner.intern($0) }
        let aliasSymbol = try #require(
            sema.symbols.lookup(fqName: cinteropPackage + [interner.intern("CArrayPointer")])
        )
        let cPointerSymbol = try #require(
            sema.symbols.lookup(fqName: cinteropPackage + [interner.intern("CPointer")])
        )
        let typeParameter = try #require(sema.symbols.typeAliasTypeParameters(for: aliasSymbol).first)
        let typeParameterType = sema.types.make(.typeParam(TypeParamType(
            symbol: typeParameter,
            nullability: .nonNull
        )))
        let expectedUnderlying = sema.types.make(.classType(ClassType(
            classSymbol: cPointerSymbol,
            args: [.invariant(typeParameterType)],
            nullability: .nonNull
        )))
        #expect(sema.symbols.symbol(aliasSymbol)?.kind == .typeAlias)
        #expect(sema.symbols.symbol(typeParameter)?.name == interner.intern("T"))
        #expect(sema.symbols.typeAliasUnderlyingType(for: aliasSymbol) == expectedUnderlying)
    }

}

@Suite
struct NativeCInteropCArrayPointerVarTypeAliasTests {
    @Test func testCArrayPointerVar() throws {
        let source = """
        import kotlinx.cinterop.CArrayPointerVar
        import kotlinx.cinterop.CPointed

        fun pass(value: CArrayPointerVar<CPointed>): CArrayPointerVar<CPointed> {
            return value
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        #expect(!(ctx.diagnostics.hasError), "Expected CArrayPointerVar typealias to resolve, got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let cinteropPackage = ["kotlinx", "cinterop"].map { interner.intern($0) }
        let aliasSymbol = try #require(
            sema.symbols.lookup(fqName: cinteropPackage + [interner.intern("CArrayPointerVar")])
        )
        let cPointerVarSymbol = try #require(
            sema.symbols.lookup(fqName: cinteropPackage + [interner.intern("CPointerVar")])
        )
        let typeParameter = try #require(sema.symbols.typeAliasTypeParameters(for: aliasSymbol).first)
        let typeParameterType = sema.types.make(.typeParam(TypeParamType(
            symbol: typeParameter,
            nullability: .nonNull
        )))
        let expectedUnderlying = sema.types.make(.classType(ClassType(
            classSymbol: cPointerVarSymbol,
            args: [.invariant(typeParameterType)],
            nullability: .nonNull
        )))
        #expect(sema.symbols.symbol(aliasSymbol)?.kind == .typeAlias)
        #expect(sema.symbols.symbol(typeParameter)?.name == interner.intern("T"))
        #expect(sema.symbols.typeAliasUnderlyingType(for: aliasSymbol) == expectedUnderlying)
    }

}

@Suite
struct NativeCInteropCOpaquePointerTypeAliasTests {
    @Test func testCOpaquePointer() throws {
        let source = """
        import kotlinx.cinterop.COpaquePointer

        fun pass(value: COpaquePointer): COpaquePointer {
            return value
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        #expect(!(ctx.diagnostics.hasError), "Expected COpaquePointer typealias to resolve, got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let cinteropPackage = ["kotlinx", "cinterop"].map { interner.intern($0) }
        let aliasSymbol = try #require(
            sema.symbols.lookup(fqName: cinteropPackage + [interner.intern("COpaquePointer")])
        )
        let cPointerSymbol = try #require(
            sema.symbols.lookup(fqName: cinteropPackage + [interner.intern("CPointer")])
        )
        let cPointedSymbol = try #require(
            sema.symbols.lookup(fqName: cinteropPackage + [interner.intern("CPointed")])
        )
        let cPointedType = sema.types.make(.classType(ClassType(
            classSymbol: cPointedSymbol,
            args: [],
            nullability: .nonNull
        )))
        let expectedUnderlying = sema.types.make(.classType(ClassType(
            classSymbol: cPointerSymbol,
            args: [.out(cPointedType)],
            nullability: .nonNull
        )))
        #expect(sema.symbols.symbol(aliasSymbol)?.kind == .typeAlias)
        #expect(sema.symbols.typeAliasTypeParameters(for: aliasSymbol) == [])
        #expect(sema.symbols.typeAliasUnderlyingType(for: aliasSymbol) == expectedUnderlying)
    }

}

@Suite
struct NativeCInteropCOpaquePointerVarTypeAliasTests {
    @Test func testCOpaquePointerVar() throws {
        let source = """
        import kotlinx.cinterop.COpaquePointerVar

        fun pass(value: COpaquePointerVar): COpaquePointerVar {
            return value
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        #expect(!(ctx.diagnostics.hasError), "Expected COpaquePointerVar typealias to resolve, got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let cinteropPackage = ["kotlinx", "cinterop"].map { interner.intern($0) }
        let aliasSymbol = try #require(
            sema.symbols.lookup(fqName: cinteropPackage + [interner.intern("COpaquePointerVar")])
        )
        let cPointerVarOfSymbol = try #require(
            sema.symbols.lookup(fqName: cinteropPackage + [interner.intern("CPointerVarOf")])
        )
        let cOpaquePointerAlias = try #require(
            sema.symbols.lookup(fqName: cinteropPackage + [interner.intern("COpaquePointer")])
        )
        let cOpaquePointerType = try #require(sema.symbols.typeAliasUnderlyingType(for: cOpaquePointerAlias))
        let expectedUnderlying = sema.types.make(.classType(ClassType(
            classSymbol: cPointerVarOfSymbol,
            args: [.invariant(cOpaquePointerType)],
            nullability: .nonNull
        )))
        #expect(sema.symbols.symbol(aliasSymbol)?.kind == .typeAlias)
        #expect(sema.symbols.typeAliasTypeParameters(for: aliasSymbol) == [])
        #expect(sema.symbols.typeAliasUnderlyingType(for: aliasSymbol) == expectedUnderlying)
    }

}

/// KUU-4028: `CPointer`/`CArrayPointer` element write (`set` operator),
/// pointer arithmetic (`plus`), `CPointer.getPointer(scope)`, the `Long`
/// index `get`, `rawValue`, and `CPointerVarOf` element `set`/`plus` must
/// resolve against the synthetic kotlinx.cinterop surface.
@Suite(.serialized)
struct NativeCInteropPointerElementOpsTests {
    private func context(_ source: String, library: Bool) throws -> CompilationContext {
        if library { TestStdlibCache.shared.prepare() }
        let artifact = library ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        return ctx
    }

    @Test(arguments: [false, true])
    func arrayPointerSetPlusAndGetPointerResolve(library: Bool) throws {
        let ctx = try context("""
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*
        fun main() {
            memScoped {
                val arr = allocArray<IntVar>(3)
                arr[0] = 10
                arr[1] = 20
                val read: Int = arr[0].value
                val p = arr.getPointer(this)
                val advanced = arr + 1
                val viaLongIndex: Int = arr[0L].value
                val stepped = arr + 2L
            }
        }
        """, library: library)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test(arguments: [false, true])
    func primitiveVarKindsAcceptSetAndPlus(library: Bool) throws {
        let ctx = try context("""
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*
        fun main() {
            memScoped {
                val bools = allocArray<BooleanVar>(1)
                bools[0] = true
                val bytes = allocArray<ByteVar>(1)
                bytes[0] = 65
                val shorts = allocArray<ShortVar>(1)
                shorts[0] = -30000
                val ints = allocArray<IntVar>(1)
                ints[0] = 7
                val uints = allocArray<UIntVar>(1)
                uints[0] = 9u
                val longs = allocArray<LongVar>(1)
                longs[0] = 1234567890123L
                val ulongs = allocArray<ULongVar>(1)
                ulongs[0] = 9uL
                val floats = allocArray<FloatVar>(1)
                floats[0] = 1.5f
                val doubles = allocArray<DoubleVar>(1)
                doubles[0] = -2.5
                val ushorts = allocArray<UShortVar>(1)
                ushorts[0] = 3u.toUShort()
                val ubytes = allocArray<UByteVar>(1)
                ubytes[0] = 4u.toUByte()
                val next = ints + 1
                val raw = ints.rawValue
            }
        }
        """, library: library)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test(arguments: [false, true])
    func pointerElementArraySetAndPlusResolve(library: Bool) throws {
        let ctx = try context("""
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*
        fun main() {
            memScoped {
                val ints = allocArray<IntVar>(2)
                val ptrs = allocArray<CPointerVarOf<CPointer<IntVar>>>(2)
                ptrs[0] = ints
                ptrs[1] = ints + 1
                ptrs[0] = null
                val next = ptrs + 1
                val element = ptrs[0]
            }
        }
        """, library: library)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }
}
