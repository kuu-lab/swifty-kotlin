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
        #expect(!sema.symbols.isSyntheticStubSymbol(symbol))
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

        let ctx = try semaContext(from: source, includeStdlib: false)

        #expect(!(ctx.diagnostics.hasError), "Expected CArrayPointerVar typealias to resolve, got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let cinteropPackage = ["kotlinx", "cinterop"].map { interner.intern($0) }
        let aliasSymbol = try #require(
            sema.symbols.lookup(fqName: cinteropPackage + [interner.intern("CArrayPointerVar")])
        )
        let cPointerVarOfSymbol = try #require(
            sema.symbols.lookup(fqName: cinteropPackage + [interner.intern("CPointerVarOf")])
        )
        let typeParameter = try #require(sema.symbols.typeAliasTypeParameters(for: aliasSymbol).first)
        let typeParameterType = sema.types.make(.typeParam(TypeParamType(
            symbol: typeParameter,
            nullability: .nonNull
        )))
        let cPointerSymbol = try #require(
            sema.symbols.lookup(fqName: cinteropPackage + [interner.intern("CPointer")])
        )
        let pointer = sema.types.make(.classType(ClassType(
            classSymbol: cPointerSymbol,
            args: [.invariant(typeParameterType)],
            nullability: .nonNull
        )))
        let expectedUnderlying = sema.types.make(.classType(ClassType(
            classSymbol: cPointerVarOfSymbol,
            args: [.invariant(pointer)],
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
    func missingNullableAddressConversionKeepsOrdinaryBinderOwnership(occupied: Bool) throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        let pkg = phase.ensurePackage(path: ["kotlinx", "cinterop"], symbols: symbols, interner: interner)
        func nominal(_ name: String) -> SymbolID {
            phase.ensureClassSymbol(named: name, in: pkg, symbols: symbols, interner: interner)
        }
        let pointer = nominal("CPointer")
        let pointed = types.make(.classType(ClassType(classSymbol: nominal("CPointed"))))
        let variable = types.make(.classType(ClassType(classSymbol: nominal("CVariable"))))
        let name = interner.intern("toLong")
        let fqName = pkg + [name]
        let tName = interner.intern("T")
        let original = fqName + [tName]
        var ordinary: (owner: SymbolID, binder: SymbolID, reserved: SymbolID, signature: FunctionSignature)?
        if occupied {
            let binder = symbols.define(kind: .typeParameter, name: tName, fqName: original,
                                        declSite: nil, visibility: .private)
            let reserved = symbols.define(kind: .typeParameter, name: tName,
                                          fqName: original + [interner.intern("$compat0")],
                                          declSite: nil, visibility: .private)
            symbols.setTypeParameterUpperBounds([variable], for: binder)
            symbols.setTypeParameterUpperBounds([variable], for: reserved)
            let owner = symbols.define(kind: .function, name: name, fqName: fqName,
                                       declSite: nil, visibility: .public)
            symbols.setParentSymbol(owner, for: binder)
            let element = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
            let receiver = types.make(.classType(ClassType(classSymbol: pointer,
                args: [.invariant(element)], nullability: .nullable)))
            let signature = FunctionSignature(receiverType: receiver, parameterTypes: [],
                returnType: types.longType, typeParameterSymbols: [binder],
                typeParameterUpperBoundsList: [[variable]])
            symbols.setFunctionSignature(signature, for: owner)
            symbols.setExternalLinkName("kk_cpointer_toLong", for: owner)
            ordinary = (owner, binder, reserved, signature)
        }
        let sourceManager = SourceManager()
        var previousFallback: SymbolID?
        for _ in 0 ..< 2 {
            phase.registerMissingCInteropPointerFallbacks(symbols: symbols, types: types,
                interner: interner, sourceManager: sourceManager)
            let candidates = symbols.lookupAll(fqName: fqName)
            #expect(candidates.count == (occupied ? 2 : 1))
            if let row = ordinary {
                #expect(symbols.parentSymbol(for: row.binder) == row.owner)
                #expect(symbols.typeParameterUpperBounds(for: row.binder) == [variable])
                #expect(symbols.symbol(row.binder)?.flags.contains(.synthetic) == false)
                #expect(symbols.functionSignature(for: row.owner) == row.signature)
                #expect(symbols.parentSymbol(for: row.reserved) == nil)
                #expect(symbols.typeParameterUpperBounds(for: row.reserved) == [variable])
                #expect(symbols.symbol(row.reserved)?.flags.contains(.synthetic) == false)
            }
            let fallback = try #require(candidates.first {
                symbols.isSyntheticStubSymbol($0) && symbols.externalLinkName(for: $0) == "kk_cpointer_toLong"
            })
            if let previousFallback { #expect(previousFallback == fallback) }
            previousFallback = fallback
            let signature = try #require(symbols.functionSignature(for: fallback))
            let binder = try #require(signature.typeParameterSymbols.first)
            #expect(symbols.parentSymbol(for: binder) == fallback)
            #expect(symbols.typeParameterUpperBounds(for: binder) == [pointed])
            #expect(signature.typeParameterUpperBoundsList == [[pointed]])
            let expected = occupied ? original + [interner.intern("$compat1")] : original
            #expect(symbols.symbol(binder)?.fqName == expected)
            #expect(signature.returnType == types.longType)
            let element = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
            #expect(signature.receiverType == types.make(.classType(ClassType(classSymbol: pointer,
                args: [.invariant(element)], nullability: .nullable))))
        }
    }

    @Test(arguments: [false, true])
    func sourceAndImportedPointerGetKeepReturnTypesAndExtensionPrecedence(library: Bool) throws {
        let ctx = try context("""
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        package pointerownership
        import kotlinx.cinterop.*
        import kotlinx.cinterop.get as readElement

        fun byteIndex(pointer: CPointer<ByteVar>): Byte = pointer[0]
        fun byteMember(pointer: CPointer<ByteVar>): Byte = pointer.get(0)
        fun byteAlias(pointer: CPointer<ByteVar>): Byte = pointer.readElement(0)
        fun byteLong(pointer: CPointer<ByteVar>): ByteVar = pointer[0L]
        fun intIndex(pointer: CPointer<IntVar>): IntVar = pointer[0]
        fun intLong(pointer: CPointer<IntVar>): IntVar = pointer.get(0L)
        fun <T : CPointed> genericIndex(pointer: CPointer<T>): T = pointer[0]
        fun <T : CPointed> genericLong(pointer: CPointer<T>): T = pointer[0L]
        fun userPriority(pointer: CPointer<IntVar>): IntVar {
            operator fun CPointer<IntVar>.get(index: Int): IntVar = this.pointed
            val index = pointer[0]
            return pointer.get(index.value)
        }
        """, library: library)
        #expect(ctx.errorDiagnostics.isEmpty, "(ctx.errorDiagnostics)")
        #expect(!ctx.diagnosticsWithCode("KSWIFTK-SEMA-0102").contains {
            $0.message.contains("CPointer") && $0.message.contains("'get'")
        })
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let pointer = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
        let get = ctx.interner.intern("get")
        let alias = ctx.interner.intern("readElement")
        let bundled = ["kotlinx", "cinterop", "get"].map(ctx.interner.intern)
        let link = "kk_cpointer_get"
        var genericInt = 0
        var genericLong = 0
        var specializedByte = 0
        var user = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: ctx), let expr = ast.arena.expr(id) else { continue }
            switch expr {
            case .indexedAccess: break
            case let .memberCall(_, name, _, _, _) where name == get || name == alias: break
            default: continue
            }
            let chosen = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(chosen))
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            if symbol.fqName != bundled {
                #expect(symbol.flags.contains(.localFunction))
                user += 1
                continue
            }
            #expect(sema.symbols.parentSymbol(for: chosen) != pointer)
            #expect(sema.symbols.isSourceBackedSymbol(chosen))
            #expect(symbol.flags.contains(.importedLibrary) == library)
            if sema.symbols.externalLinkName(for: chosen) == link {
                #expect(signature.typeParameterSymbols.count == 1)
                if case .typeParam = sema.types.kind(of: signature.returnType) {} else {
                    Issue.record("Generic pointer access must return a variable view")
                }
                if signature.parameterTypes == [sema.types.intType] {
                    genericInt += 1
                } else {
                    #expect(signature.parameterTypes == [sema.types.longType])
                    genericLong += 1
                }
            } else {
                #expect(signature.returnType == sema.types.make(.primitive(.byte, .nonNull)))
                #expect(signature.parameterTypes == [sema.types.intType])
                specializedByte += 1
            }
        }
        #expect(genericInt == 2)
        #expect(genericLong == 3)
        #expect(specializedByte == 3)
        #expect(user == 2)
    }

    @Test
    func genericPointerGetStillResolvesWithoutStdlib() throws {
        let ctx = try semaContext(from: """
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            fun <T : CPointed> byInt(pointer: CPointer<T>): T = pointer[0]
            fun <T : CPointed> byLong(pointer: CPointer<T>): T = pointer[0L]
            """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "(ctx.errorDiagnostics)")
    }

    @Test
    func arrayPointerSetPlusAndGetPointerResolve() throws {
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
        """, library: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func primitiveVarKindsAcceptSetAndPlus() throws {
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
        """, library: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func pointerElementArraySetAndPlusResolve() throws {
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
        """, library: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }
}
