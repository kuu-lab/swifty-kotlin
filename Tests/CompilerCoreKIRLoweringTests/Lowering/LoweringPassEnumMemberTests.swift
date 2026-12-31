#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension LoweringPassRegressionTests {
    @Test
    func testEnumEntryBoundPropertyReferenceAccessorReadsEnumHelper() throws {
        let source = """
        enum class X {
            B {
                override val value = "OK"
                val bmr = this::value.get()
                override fun foo() = bmr
            };
            abstract val value: String
            abstract fun foo(): String
        }

        fun main() {
            println(X.B.foo())
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumEntryBoundPropertyRef", emit: .kirDump, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "enum entry bound property reference should lower: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        let getterCallsHelper = findAllKIRFunctions(in: module).contains { function in
            ctx.interner.resolve(function.name) == "get"
                && function.body.contains { instruction in
                    guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
                    return ctx.interner.resolve(callee).hasPrefix("$enumConstructorProperty$")
                }
        }
        #expect(getterCallsHelper)
    }

    @Test
    func testMutableEnumConstructorPropertyReferenceWritesEnumHelper() throws {
        let source = """
        enum class M(var v: Int) {
            P(1), Q(2)
        }

        fun main() {
            M.P.v = 99
            val ref = M.Q::v
            ref.set(7)
            println(ref.get())
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumMutableCtorPropertyRef", emit: .kirDump, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "mutable enum constructor property should keep setter helper: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        #expect(functions.contains {
            ctx.interner.resolve($0.name).hasPrefix("$enumPropertySetter$")
        })
        let setterCallsHelper = functions.contains { function in
            ctx.interner.resolve(function.name) == "set"
                && function.body.contains { instruction in
                    guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
                    return ctx.interner.resolve(callee).hasPrefix("$enumPropertySetter$")
                }
        }
        #expect(setterCallsHelper)
    }
}

extension LoweringPassRegressionTests {
    @Test
    func testInterfaceDefaultGetterVirtualCallBoxesEnumReceiver() throws {
        let source = """
        interface I { val stuff: String get() = "OK" }
        enum class E : I {
            X;
            fun test() = stuff
        }
        fun main() { println(E.X.test()) }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumInterfaceDefaultGetter", emit: .kirDump, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "interface default getter on enum entry should lower: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "test", in: module, interner: ctx.interner)

        let sema = try #require(ctx.sema)
        let enumSymbol = try #require(ctx.symbol("E"))
        let typeID = RuntimeTypeCheckToken.stableNominalTypeID(
            symbol: enumSymbol, sema: sema, interner: ctx.interner
        )
        let boxedResults = Set(body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, _, arguments, result?, _, _, _, _) = instruction,
                  arguments.count == 3,
                  module.arena.expr(arguments[2]) == .intLiteral(typeID),
                  module.arena.exprType(arguments[1]) == sema.types.stringType
            else { return nil }
            return result
        })
        let itableReceivers = body.compactMap { instruction -> KIRExprID? in
            guard case let .virtualCall(_, _, receiver, _, _, _, _, dispatch) = instruction,
                  case .itableDynamic = dispatch
            else {
                return nil
            }
            return receiver
        }
        #expect(!itableReceivers.isEmpty, "expected an itable getter read in test()")
        #expect(
            itableReceivers.allSatisfy { boxedResults.contains($0) },
            "itable-dispatched receiver must be the enum box, not the raw ordinal"
        )
    }

    @Test
    func testInterfaceGetterReadOnValuesElementBoxesReceiver() throws {
        let source = """
        interface I { val stuff: String get() = "OK" }
        enum class E : I { X }
        fun main() {
            println(E.X.stuff)
            println(E.values()[0].stuff)
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumInterfaceGetterElementRead", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let sema = try #require(ctx.sema)
        let enumSymbol = try #require(ctx.symbol("E"))
        let typeID = RuntimeTypeCheckToken.stableNominalTypeID(
            symbol: enumSymbol, sema: sema, interner: ctx.interner
        )
        let boxedResults = Set(body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, _, arguments, result?, _, _, _, _) = instruction,
                  arguments.count == 3,
                  module.arena.expr(arguments[2]) == .intLiteral(typeID),
                  module.arena.exprType(arguments[1]) == sema.types.stringType
            else { return nil }
            return result
        })
        let itableReceivers = body.compactMap { instruction -> KIRExprID? in
            guard case let .virtualCall(_, _, receiver, _, _, _, _, dispatch) = instruction,
                  case .itableDynamic = dispatch
            else {
                return nil
            }
            return receiver
        }
        #expect(itableReceivers.count == 2)
        #expect(itableReceivers.allSatisfy { boxedResults.contains($0) })
    }

    @Test
    func testStaticEnumEntriesStubNotReturnedAsInterfaceGetterImpl() throws {
        let source = """
        interface I { val entries: String get() = "OK" }
        enum class E : I { X }
        fun main() { val i: I = E.X; println(i.entries) }
        """
        let ctx = try semaContext(from: source, moduleName: "EnumEntriesStubVsInterfaceProperty", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)

        let iSym = try #require(ctx.symbol("I"))
        let eSym = try #require(ctx.symbol("E"))
        #expect(sema.symbols.symbol(iSym)?.kind == .interface)
        let iEntries = try #require(
            ctx.symbol("I.entries")
        )
        let implGetter = try #require(
            kirFindOverridePropertyGetter(for: iEntries, in: eSym, sema: sema),
            "the interface default getter must fill the itable slot"
        )
        let decoded = try #require(SyntheticSymbolScheme.decodedPropertyAccessor(implGetter))
        #expect(
            decoded.property == iEntries,
            "the `.static` E.entries stub must not be picked as the interface getter implementation"
        )

        let implSetter = kirFindOverridePropertySetter(for: iEntries, in: eSym, sema: sema)
        if let implSetter,
           let setterDecoded = SyntheticSymbolScheme.decodedPropertyAccessor(implSetter)
        {
            #expect(setterDecoded.property == iEntries)
        }
    }
}

extension LoweringPassRegressionTests {
    @Test
    func testEnumInterpolationLowersToOrdinalToNameHelper() throws {
        let source = """
        enum class Direction { NORTH, EAST, SOUTH, WEST }
        fun render(d: Direction): String {
            return "dir=$d"
        }
        fun main() {
            println(render(Direction.SOUTH))
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumInterpolation", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains(where: { $0.hasPrefix("$enumOrdinalToName$") }),
                "the interpolated enum must be converted via the name helper; callees: \(callees)")
        #expect(!callees.contains(RuntimeCall.anyToString.name)
                && !callees.contains(RuntimeCall.anyToStringThrowing.name),
                "the ordinal must not reach the generic Any conversion; callees: \(callees)")
    }

    @Test
    func testEnumToStringLowersToOrdinalToNameHelper() throws {
        let source = """
        enum class Direction { NORTH, EAST, SOUTH, WEST }
        fun render(d: Direction): String {
            return d.toString()
        }
        fun main() {
            println(render(Direction.WEST))
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumToString", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains(where: { $0.hasPrefix("$enumOrdinalToName$") }),
                "toString() on an enum receiver must use the name helper; callees: \(callees)")
        #expect(!callees.contains(RuntimeCall.anyMemberToString.name),
                "the kotlin.Any binding must be rewritten away; callees: \(callees)")
    }

    @Test
    func testNonEnumToStringKeepsGenericAnyConversion() throws {
        let source = """
        class Holder(val code: Int)
        fun render(h: Holder): String {
            return h.toString()
        }
        fun main() {
            println(render(Holder(1)))
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "NonEnumToString", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(!callees.contains(where: { $0.hasPrefix("$enumOrdinalToName$") }),
                "a class receiver has no ordinal to name; callees: \(callees)")
    }

    @Test
    func testEnumEntryBodyToStringOverrideLowersToDispatchHelper() throws {
        let source = """
        enum class Op {
            ADD, MUL { override fun toString() = "times" };
        }
        fun render(o: Op): String {
            return o.toString()
        }
        fun main() {
            println(render(Op.MUL))
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumEntryBodyToString", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains(where: { $0.hasPrefix("$enumEntryDispatch$") }),
                "toString() must route through the entry dispatch helper when an entry overrides it; callees: \(callees)")
        #expect(!callees.contains(RuntimeCall.anyMemberToString.name),
                "the kotlin.Any binding must be rewritten away; callees: \(callees)")
    }

    @Test
    func testEnumClassLevelToStringOverrideLowersToDirectCall() throws {
        let source = """
        enum class Planet { MERCURY, VENUS; override fun toString() = "planet-" + name.lowercase() }
        fun render(p: Planet): String {
            return p.toString()
        }
        fun main() {
            println(render(Planet.VENUS))
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumClassLevelToString", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(!callees.contains(where: { $0.hasPrefix("$enumOrdinalToName$") }),
                "a class-level override must win over the default bare-name rendering; callees: \(callees)")
        #expect(!callees.contains(RuntimeCall.anyMemberToString.name),
                "the kotlin.Any binding must be rewritten away; callees: \(callees)")
    }

    @Test
    func testCharEnumPropertiesLowersToBundledEnumNameHelpers() throws {
        let source = """
        fun main() {
            println('a'.category)
            println('a'.directionality)
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "CharEnumPrint", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        _ = try findKIRFunction(named: "$enumOrdinalToName$6kotlin4text12CharCategory", in: module, interner: ctx.interner)
        _ = try findKIRFunction(named: "$enumOrdinalToName$6kotlin4text18CharDirectionality", in: module, interner: ctx.interner)
    }
}

extension LoweringPassRegressionTests {
    @Test(arguments: [false, true])
    func testExpectActualEnumHelpersBelongToActual(reverseInputs: Bool) throws {
        let declarations = [
            "package x\nexpect enum class E { A, B }",
            "package x\nactual enum class E { A, B, C }",
        ]
        let sources = (reverseInputs ? Array(declarations.reversed()) : declarations) + [
            "import x.E\nfun main(){println(E.B.toString()); println(E.values().size)}",
        ]
        let ctx = try loweringContext(from: sources, moduleName: "ExpectActualEnum", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let enumFQName = [ctx.interner.intern("x"), ctx.interner.intern("E")]
        let actualEnum = try #require(sema.symbols.lookupAll(fqName: enumFQName).first {
            sema.symbols.symbol($0)?.flags.contains(.actualDeclaration) == true
        })
        let enumNominals = module.arena.declarations.compactMap { declaration -> SymbolID? in
            guard case let .nominalType(nominal) = declaration,
                  sema.symbols.symbol(nominal.symbol)?.fqName == enumFQName
            else { return nil }
            return nominal.symbol
        }
        #expect(enumNominals == [actualEnum])
        let entryGlobals = module.arena.declarations.compactMap { declaration -> SymbolID? in
            guard case let .global(global) = declaration,
                  let symbol = sema.symbols.symbol(global.symbol),
                  symbol.kind == .field,
                  Array(symbol.fqName.dropLast()) == enumFQName
            else { return nil }
            return global.symbol
        }
        #expect(entryGlobals.count == 3)
        for entry in entryGlobals {
            #expect(sema.symbols.parentSymbol(for: entry) == actualEnum)
        }
        let actualB = try #require(entryGlobals.first {
            sema.symbols.symbol($0)?.name == ctx.interner.intern("B")
        })
        let main = try #require(module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration,
                  function.name == ctx.interner.intern("main")
            else { return nil }
            return function
        }.first)
        let receiverRefs = main.body.compactMap { instruction -> SymbolID? in
            guard case let .constValue(_, .symbolRef(symbol)) = instruction,
                  let entry = sema.symbols.symbol(symbol),
                  Array(entry.fqName.dropLast()) == enumFQName,
                  entry.kind == .field
            else { return nil }
            return symbol
        }
        #expect(receiverRefs == [actualB])
        let enumFunctions = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration,
                  let symbol = sema.symbols.symbol(function.symbol),
                  Array(symbol.fqName.dropLast()) == enumFQName
            else { return nil }
            return function
        }
        let helpers = enumFunctions.filter { function in
            let name = ctx.interner.resolve(function.name)
            return name.contains("$enumName$") || name.hasPrefix("$enumOrdinalToName$")
        }
        #expect(helpers.count == 4)
        #expect(Set(helpers.map(\.name)).count == 4)
        for helper in helpers {
            #expect(sema.symbols.parentSymbol(for: helper.symbol) == actualEnum)
        }
        let nameHelper = try #require(helpers.first {
            ctx.interner.resolve($0.name).hasPrefix("$enumOrdinalToName$")
        })
        let entryHelpers = Set(helpers.filter { $0.symbol != nameHelper.symbol }.map(\.name))
        let referencedNames = nameHelper.body.compactMap { instruction -> InternedString? in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction,
                  entryHelpers.contains(callee)
            else { return nil }
            return callee
        }
        #expect(referencedNames.count == 3)
        #expect(Set(referencedNames) == entryHelpers)

        let valuesName = ctx.interner.intern("values")
        let valuesFunctions = enumFunctions.filter { $0.name == valuesName }
        #expect(valuesFunctions.count == 1)
        let valuesFunction = try #require(valuesFunctions.first)
        #expect(sema.symbols.parentSymbol(for: valuesFunction.symbol) == actualEnum)
        #expect(sema.bindings.callBindings.values.contains {
            $0.chosenCallee == valuesFunction.symbol
        })
    }

    @Test(arguments: [false, true])
    func pairedEnumConstructorReflectionOnlyReferencesActualCtors(withCompanion: Bool) throws {
        let expectDecl = withCompanion
            ? "package x\nexpect enum class E { A, B; companion object { fun n(): E } }"
            : "package x\nexpect enum class E { A, B }"
        let actualDecl = withCompanion
            ? "package x\nactual enum class E { A, B; actual companion object { actual fun n(): E = A } }\nfun main() { println(E.A === E.B) }"
            : "package x\nactual enum class E { A, B }\nfun main() { println(E.A === E.B) }"
        let ctx = try loweringContext(from: [expectDecl, actualDecl], moduleName: "ExpectActualEnum", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let enumFQName = [ctx.interner.intern("x"), ctx.interner.intern("E")]
        let ctorFQName = enumFQName + [ctx.interner.intern("<init>")]
        let enumSymbols = sema.symbols.lookupAll(fqName: enumFQName)
        let expectEnum = try #require(enumSymbols.first {
            sema.symbols.symbol($0)?.flags.contains(.expectDeclaration) == true
        })
        let actualEnum = try #require(enumSymbols.first {
            sema.symbols.symbol($0)?.flags.contains(.actualDeclaration) == true
        })
        let ctorSymbols = sema.symbols.lookupAll(fqName: ctorFQName)
        let expectCtors = Set(ctorSymbols.filter {
            sema.symbols.parentSymbol(for: $0) == expectEnum
        })
        let actualCtors = Set(ctorSymbols.filter {
            sema.symbols.parentSymbol(for: $0) == actualEnum
        })
        #expect(expectCtors.count == 1)
        #expect(actualCtors.count == 1)

        let callableThunks = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration,
                  ctx.interner.resolve(function.name).hasPrefix("__kconstructor_callable_")
            else { return nil }
            return function
        }
        #expect(callableThunks.count == actualCtors.count)
        for thunk in callableThunks {
            for instruction in thunk.body {
                guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == "<init>"
                else { continue }
                #expect(symbol != nil && actualCtors.contains(symbol!))
            }
        }

        let reflectInitializers = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration,
                  ctx.interner.resolve(function.name).hasPrefix("__ctor_reflect_init_")
            else { return nil }
            return function
        }
        for initializer in reflectInitializers {
            for instruction in initializer.body {
                guard case let .constValue(_, .symbolRef(symbol)) = instruction else { continue }
                #expect(!expectCtors.contains(symbol))
            }
        }
    }
}

extension LoweringPassRegressionTests {
    @Test
    func testAnnotationTargetFactoryRetainsEnumNameHelpersAcrossRetentions() throws {
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let fixture = try String(contentsOf: repository.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/annotation_target_metadata_factory.kt"
        ), encoding: .utf8)
        let main = try #require(fixture.range(of: "fun main() {"))
        let source = String(fixture[..<main.lowerBound]) + "fun main() {}"
        try assertAnnotationFactoryEnumDependencies(source, enumNames: ["AnnotationTarget", "AnnotationRetention"])
    }

    @Test
    func testExpressionTargetFactoryRetainsEnumNameHelper() throws {
        try assertAnnotationFactoryEnumDependencies("""
        @Target(AnnotationTarget.EXPRESSION)
        @Retention(AnnotationRetention.SOURCE)
        annotation class Tag
        fun main() {}
        """, enumNames: ["AnnotationTarget"])
    }

    @Test
    func testUnannotatedKIRDoesNotRetainAnnotationEnumNameHelpers() throws {
        let ctx = try loweringContext(from: "fun main() {}", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let helperNames = module.arena.declarations.compactMap { declaration -> String? in
            guard case let .function(function) = declaration else { return nil }
            return ctx.interner.resolve(function.name)
        }
        #expect(!helperNames.contains { $0.hasPrefix("$enumOrdinalToName$") && $0.contains("AnnotationTarget") })
        #expect(!helperNames.contains { $0.hasPrefix("$enumOrdinalToName$") && $0.contains("AnnotationRetention") })
    }

    private func assertAnnotationFactoryEnumDependencies(_ source: String, enumNames: [String]) throws {
        let ctx = try loweringContext(from: source, emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let functions = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        for enumName in enumNames {
            let owner = try #require(sema.symbols.lookup(fqName: ["kotlin", "annotation", enumName].map(ctx.interner.intern)))
            let helperName = NameMangler.enumOrdinalToNameHelperName(
                for: try #require(sema.symbols.symbol(owner)), interner: ctx.interner
            )
            #expect(functions.contains { function in
                ctx.interner.resolve(function.name).hasPrefix("$annotationFactory$") && function.body.contains {
                    if case let .call(_, callee, _, _, _, _, _, _) = $0 { return callee == helperName }
                    return false
                }
            })
            let helper = try #require(functions.first { $0.name == helperName })
            #expect(!helper.body.isEmpty)
        }
        #expect(KIRVerifier.verify(module: module, symbols: sema.symbols, interner: ctx.interner).isEmpty)
    }
}

private struct SyntheticEnumRewriteObservationPass: LoweringPass {
    static let name = DataEnumSealedSynthesisPass.name
    static let requiredStage = DataEnumSealedSynthesisPass.requiredStage
    static let producedStage = DataEnumSealedSynthesisPass.producedStage
    let observe: (KIRModule, KIRContext) throws -> Void

    func run(module: KIRModule, ctx: KIRContext) throws {
        try observe(module, ctx)
    }
}

extension LoweringPassRegressionTests {
    @Test
    func syntheticPlatformEnumEntryRewritePreservesUnrelatedBodiesAndLocations() throws {
        let ctx = try kirContext(from: """
        import kotlin.native.OsFamily
        enum class Local { A, B }
        fun value(): OsFamily = OsFamily.MACOSX
        fun sourceBacked(): Local = Local.B
        fun ordinary(x: Int): Int = x + 1
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        var passes = LoweringPhase.makeDefaultPasses()
        let index = try #require(passes.firstIndex { $0 is DataEnumSealedSynthesisPass })
        let actualPass = passes[index]
        var observed = false
        passes[index] = SyntheticEnumRewriteObservationPass { module, kirCtx in
            observed = true
            let value = try findKIRFunction(named: "value", in: module, interner: ctx.interner)
            let sourceBacked = try findKIRFunction(named: "sourceBacked", in: module, interner: ctx.interner)
            let ordinary = try findKIRFunction(named: "ordinary", in: module, interner: ctx.interner)
            let entry = try #require(sema.symbols.lookup(fqName: ["kotlin", "native", "OsFamily", "MACOSX"].map(ctx.interner.intern)))
            #expect(!sema.symbols.isSourceBackedSymbol(entry))
            let entryIndex = try #require(value.body.firstIndex {
                if case let .constValue(_, .symbolRef(symbol)) = $0 { return symbol == entry }
                return false
            })
            guard case let .constValue(result, _) = value.body[entryIndex] else {
                Issue.record("Missing selected enum entry reference")
                return
            }
            try actualPass.run(module: module, ctx: kirCtx)
            var expected = value.body
            expected[entryIndex] = .constValue(result: result, value: .intLiteral(1))
            let updated = try findKIRFunction(named: "value", in: module, interner: ctx.interner)
            #expect(updated.body == expected)
            #expect(updated.instructionLocations == value.instructionLocations)
            for original in [sourceBacked, ordinary] {
                let current = try findKIRFunction(named: ctx.interner.resolve(original.name), in: module, interner: ctx.interner)
                #expect(current.body == original.body)
                #expect(current.instructionLocations == original.instructionLocations)
            }
        }
        try LoweringPhase(passes: passes).run(ctx)
        #expect(observed)
        #expect(!ctx.diagnostics.hasError)
    }
}
#endif
