#if canImport(Testing)
import Foundation
@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

/// KSP-496 follow-up: `inferCallableRefExpr` (`ExprTypeChecker+NameLambdaAndCallableRefInference.swift`)
/// used to fall back to the property's own *value* type when a property
/// callable reference (`Type::property`, `instance::property`, or bare
/// `::property`) had no expected type to adopt — e.g. `val ref = C::v` was
/// typed as `Int` instead of `KProperty1<C, Int>`. Since the KIR wrapper that
/// makes `is KProperty<*>` etc. work is only emitted when the bound type is
/// literally `KProperty0`/`KMutableProperty0`/`KProperty1`/`KMutableProperty1`
/// (see `LambdaLowerer+PropertyReferenceLowering.swift`), this silently
/// produced wrong values at runtime (observed: `println(C::v)` printed `0`).
///
/// These tests fix the Sema-level regression: a property callable reference
/// must infer to a real `KPropertyN`/`KMutablePropertyN` type even without an
/// expected type context, matching what `Type::method` already does for
/// function references.
@Suite
struct PropertyCallableReferenceDefaultTypeTests {
    @Test func concretePropertyReferenceNamesUseExactKotlinSpelling() {
        let interner = StringInterner()
        let knownNames = KnownCompilerNames(interner: interner)
        for spelling in ["KProperty0", "KMutableProperty0", "KProperty1", "KMutableProperty1"] {
            let kelvinSpelling = "K" + spelling.dropFirst()
            #expect(spelling == kelvinSpelling) // Swift normalizes the Kelvin sign.
            #expect(interner.intern(spelling) != interner.intern(kelvinSpelling))
            #expect(knownNames.isConcreteKPropertyReferenceName(interner.intern(spelling)))
            #expect(!knownNames.isConcreteKPropertyReferenceName(interner.intern(kelvinSpelling)))
        }
    }

    @Test(arguments: [0, 1, 2], ["complete", "missing", "inconsistent"])
    func declaredPropertyFunctionSupertypeKeepsCompleteMetadata(arity: Int, shape: String) {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let phase = DataFlowSemaPhase()
        func define(_ path: [String], kind: SymbolKind = .interface,
                    flags: SymbolFlags = []) -> SymbolID {
            let fqName = path.map(interner.intern)
            return symbols.define(kind: kind, name: fqName[fqName.count - 1],
                fqName: fqName, declSite: nil, visibility: .public, flags: flags)
        }
        let name = "KProperty\(arity)"
        let property = define(["kotlin", "reflect", name], flags: [.importedLibrary])
        let function = define(["kotlin", "Function", "Function\(arity)"])
        let parameters = (0...arity).map { define(["kotlin", "reflect", name, "T\($0)"], kind: .typeParameter) }
        types.setNominalTypeParameterSymbols(parameters, for: property)
        let parameterTypes = parameters.map {
            types.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull)))
        }
        let declared = parameterTypes.map { TypeArg.invariant($0) }
        let fallback: [TypeArg] = parameterTypes.dropLast().map { .in($0) } + [.out(parameterTypes[arity])]
        symbols.setDirectSupertypes([function], for: property)
        types.setNominalDirectSupertypes([function], for: property)
        if shape != "missing" {
            symbols.setSupertypeTypeArgs(declared, for: property, supertype: function)
            types.setNominalSupertypeTypeArgs(shape == "complete" ? declared : fallback, for: property, supertype: function)
        }
        #expect(symbols.isSourceBackedSymbol(property))

        phase.patchKPropertyFunctionSupertypes(symbols: symbols, types: types, interner: interner)
        let expected = shape == "complete" ? declared : fallback
        #expect(symbols.directSupertypes(for: property) == [function])
        #expect(types.directNominalSupertypes(for: property) == [function])
        #expect(symbols.supertypeTypeArgs(for: property, supertype: function) == expected)
        #expect(types.nominalSupertypeTypeArgs(for: property, supertype: function) == expected)
    }

    @Test func bootstrapPropertyFunctionSupertypesPreserveVarianceAndArity() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let phase = DataFlowSemaPhase()
        func define(_ path: [String], kind: SymbolKind = .interface) -> SymbolID {
            let fqName = path.map(interner.intern)
            return symbols.define(
                kind: kind, name: fqName[fqName.count - 1], fqName: fqName,
                declSite: nil, visibility: .public
            )
        }
        let functions = (0...2).map { define(["kotlin", "Function", "Function\($0)"]) }
        let cases = [("KProperty0", 0), ("KProperty1", 1), ("KProperty2", 2)]
        var properties: [(id: SymbolID, parameters: [SymbolID], arity: Int)] = []
        for (name, arity) in cases {
            let property = define(["kotlin", "reflect", name])
            let parameters = (0...arity).map {
                define(["kotlin", "reflect", name, "T\($0)"], kind: .typeParameter)
            }
            types.setNominalTypeParameterSymbols(
                arity == 2 ? Array(parameters.dropLast()) : parameters, for: property
            )
            properties.append((property, parameters, arity))
        }

        phase.patchKPropertyFunctionSupertypes(symbols: symbols, types: types, interner: interner)
        let property2 = properties[2]
        #expect(symbols.directSupertypes(for: property2.id).isEmpty)
        #expect(types.directNominalSupertypes(for: property2.id).isEmpty)
        types.setNominalTypeParameterSymbols(property2.parameters, for: property2.id)
        phase.patchKPropertyFunctionSupertypes(symbols: symbols, types: types, interner: interner)

        for (property, parameters, arity) in properties {
            let function = functions[arity]
            let parameterTypes = parameters.map {
                types.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull)))
            }
            let expected: [TypeArg]
            switch arity {
            case 0: expected = [.out(parameterTypes[0])]
            case 1: expected = [.in(parameterTypes[0]), .out(parameterTypes[1])]
            case 2: expected = [.in(parameterTypes[0]), .in(parameterTypes[1]), .out(parameterTypes[2])]
            default: expected = []
            }
            #expect(symbols.directSupertypes(for: property) == [function])
            #expect(types.directNominalSupertypes(for: property) == [function])
            #expect(symbols.supertypeTypeArgs(for: property, supertype: function) == expected)
            #expect(types.nominalSupertypeTypeArgs(for: property, supertype: function) == expected)
        }
    }

    @Test(arguments: [0, 1, 2], [false, true])
    func bootstrapPropertyFunctionSupertypesSkipMissingPairs(missingArity: Int, missingProperty: Bool) {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let phase = DataFlowSemaPhase()
        func define(_ path: [String], kind: SymbolKind = .interface) -> SymbolID {
            let fqName = path.map(interner.intern)
            return symbols.define(
                kind: kind, name: fqName[fqName.count - 1], fqName: fqName,
                declSite: nil, visibility: .public
            )
        }
        var rows: [(property: SymbolID?, function: SymbolID?, parameters: [SymbolID])] = []
        for arity in 0...2 {
            let name = "KProperty\(arity)"
            let property = arity == missingArity && missingProperty ? nil : define(["kotlin", "reflect", name])
            let function = arity == missingArity && !missingProperty ? nil : define(["kotlin", "Function", "Function\(arity)"])
            let parameters: [SymbolID] = property.map { property in
                let ids = (0...arity).map { define(["kotlin", "reflect", name, "T\($0)"], kind: .typeParameter) }
                types.setNominalTypeParameterSymbols(ids, for: property)
                return ids
            } ?? []
            rows.append((property, function, parameters))
        }
        phase.patchKPropertyFunctionSupertypes(symbols: symbols, types: types, interner: interner)
        for (arity, row) in rows.enumerated() {
            guard let property = row.property else {
                #expect(symbols.lookup(fqName: ["kotlin", "reflect", "KProperty\(arity)"].map(interner.intern)) == nil)
                continue
            }
            guard let function = row.function else {
                #expect(symbols.directSupertypes(for: property).isEmpty)
                #expect(types.directNominalSupertypes(for: property).isEmpty)
                #expect(symbols.lookup(fqName: ["kotlin", "Function", "Function\(arity)"].map(interner.intern)) == nil)
                continue
            }
            let arguments = row.parameters.map {
                types.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull)))
            }
            let expected: [TypeArg] = arguments.dropLast().map { .in($0) } + [.out(arguments[arity])]
            #expect(symbols.directSupertypes(for: property) == [function])
            #expect(types.directNominalSupertypes(for: property) == [function])
            #expect(symbols.supertypeTypeArgs(for: property, supertype: function) == expected)
            #expect(types.nominalSupertypeTypeArgs(for: property, supertype: function) == expected)
        }
    }

    @Test func mutablePropertyReferencesUseInheritedFunctionContractsWithoutStdlib() throws {
        let ctx = try kirContext(from: """
        import kotlin.reflect.KMutableProperty0
        import kotlin.reflect.KMutableProperty1

        var global = 3
        class Holder(var value: Int)
        fun take0(call: () -> Int): Int = call()
        fun take1(call: (Holder) -> Int, holder: Holder): Int = call(holder)
        fun exercise(): Int {
            val holder = Holder(5)
            val p: KMutableProperty0<Int> = ::global
            val q: KMutableProperty1<Holder, Int> = Holder::value
            val f0: () -> Int = p
            val f1: (Holder) -> Int = q
            val before = p.get() + q.get(holder) + f0() + f1(holder)
            p.set(7)
            q.set(holder, 9)
            return before + p() + q(holder) + take0(p) + take1(q, holder)
        }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let holder = try #require(ctx.symbol("Holder"))
        let holderType = sema.types.make(.classType(ClassType(classSymbol: holder, args: [], nullability: .nonNull)))
        let mutableBase = try #require(ctx.symbol("kotlin.reflect.KMutableProperty"))
        for arity in [0, 1] {
            let mutable = try #require(ctx.symbol("kotlin.reflect.KMutableProperty\(arity)"))
            let readOnly = try #require(ctx.symbol("kotlin.reflect.KProperty\(arity)"))
            let function = try #require(ctx.symbol("kotlin.Function.Function\(arity)"))
            #expect(Set(sema.symbols.directSupertypes(for: mutable)) == [readOnly, mutableBase])
            #expect(Set(sema.types.directNominalSupertypes(for: mutable)) == [readOnly, mutableBase])
            let args: [TypeArg] = arity == 0 ? [.invariant(sema.types.intType)]
                : [.invariant(holderType), .invariant(sema.types.intType)]
            let projected: [TypeArg] = arity == 0 ? [.out(sema.types.intType)]
                : [.in(holderType), .out(sema.types.intType)]
            #expect(sema.types.liftedNominalSupertypeArgs(from: mutable, childArgs: args, to: function) == projected)
            let mutableType = sema.types.make(.classType(ClassType(classSymbol: mutable, args: args, nullability: .nonNull)))
            let functionType = sema.types.make(.classType(ClassType(classSymbol: function, args: projected, nullability: .nonNull)))
            #expect(sema.types.isSubtype(mutableType, functionType))
            let setter = try #require(sema.symbols.lookupAll(fqName: ["kotlin", "reflect", "KMutableProperty\(arity)", "set"].map(ctx.interner.intern)).first)
            #expect(sema.symbols.nominalLayout(for: mutable)?.vtableSlots[setter] == 0)
        }
        let ast = try #require(ctx.ast)
        let userCalls = sema.bindings.callBindings.compactMap { id, binding -> [String]? in
            guard let range = ast.arena.exprRange(id), ctx.sourceManager.origin(of: range.start.file) == .user else { return nil }
            return sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve)
        }
        for arity in [0, 1] {
            #expect(userCalls.contains(["kotlin", "reflect", "KProperty\(arity)", "get"]))
            #expect(userCalls.contains(["kotlin", "reflect", "KMutableProperty\(arity)", "set"]))
        }
        try LoweringPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        #expect(findAllKIRFunctions(in: module).contains { ctx.interner.resolve($0.name) == "exercise" })
    }

    @Test func nullableExtensionPropertyReferences() throws {
        let ctx = try semaContext(from: """
        class A
        val A?.foo: String get() = "O"
        var <T> T.bar: T get() = this; set(v) {}
        fun test() {
            val ref = A?::foo
            val value: String = ref(null)
            String?::bar.set(null, null)
        }
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let genericReference = try #require(firstUserExprID(in: ctx) { _, expr in
            guard case let .callableRef(_, member, _) = expr else { return false }
            return member == ctx.interner.intern("bar")
        })
        let property = try #require(sema.bindings.identifierSymbol(for: genericReference))
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
        let specialization = try #require(sema.bindings.callableReferenceBindings[genericReference])
        #expect(specialization.chosenCallee == getter)
        #expect(!specialization.substitutedTypeArguments.isEmpty)
    }

    private func classTypeSymbol(
        for exprID: ExprID,
        sema: SemaModule
    ) throws -> (symbol: SemanticSymbol, args: [TypeArg]) {
        let exprType = try #require(sema.bindings.exprTypes[exprID])
        guard case let .classType(classType) = sema.types.kind(of: exprType) else {
            Issue.record("Expected a class type for the callable reference, got \(sema.types.kind(of: exprType))")
            throw TestFailure.unexpectedShape
        }
        let symbol = try #require(sema.symbols.symbol(classType.classSymbol))
        return (symbol, classType.args)
    }

    private enum TestFailure: Error { case unexpectedShape }

    @Test func testUnboundImmutablePropertyReferenceInfersKProperty1WithoutExpectedType() throws {
        let ctx = try semaContext(from: """
        class C(val v: Int)
        fun main() {
            val ref = C::v
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected clean compile, got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let callableRefExprID = try #require(firstUserExprID(in: ctx) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })

        #expect(sema.bindings.isUnboundCallableRef(callableRefExprID))
        #expect(sema.bindings.callableRefKind(for: callableRefExprID) == .propertyRef)
        let target = try #require(sema.bindings.identifierSymbol(for: callableRefExprID))
        #expect(sema.symbols.symbol(target)?.kind == .property)
        #expect(sema.symbols.symbol(target)?.name == ctx.interner.intern("v"))

        let (symbol, args) = try classTypeSymbol(for: callableRefExprID, sema: sema)
        #expect(
            symbol.fqName.map { ctx.interner.resolve($0) } == ["kotlin", "reflect", "KProperty1"],
            "C::v without an expected type should infer KProperty1<C, Int>, got fqName \(symbol.fqName.map { ctx.interner.resolve($0) })"
        )
        #expect(args.count == 2, "KProperty1 takes two type arguments (owner, value).")
    }

    @Test func testClassNameCompanionPropertyReferenceInfersKProperty0() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KProperty0
        class Sample { companion object { const val value = 1 } }
        fun take(property: KProperty0<Int>): Int = property.get()
        fun main() { take(Sample::value) }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected clean compile, got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let reference = try #require(firstUserExprID(in: ctx) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })
        let (symbol, args) = try classTypeSymbol(for: reference, sema: sema)
        #expect(
            symbol.fqName.map { ctx.interner.resolve($0) } == ["kotlin", "reflect", "KProperty0"],
            "Sample::value is owned by the companion and should infer KProperty0<Int>"
        )
        #expect(args == [.invariant(sema.types.intType)])
        #expect(!sema.bindings.isUnboundCallableRef(reference))
    }

    @Test func classNameReferenceToMissingCompanionPropertyRemainsUnresolved() throws {
        let ctx = try semaContext(from: """
        class Sample { companion object { const val value = 1 } }
        fun main() { val ref = Sample::missing }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0022", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error
                && $0.code == "KSWIFTK-SEMA-0022"
                && $0.message == "Unresolved reference '::missing'."
        })
    }

    @Test func testInheritedGenericPropertyReferenceSubstitutesValueType() throws {
        let ctx = try semaContext(from: """
        open class Parent<T>(val value: T)
        class Child<T>(value: T) : Parent<T>(value)
        fun main() {
            val ref = Child<Int>::value
            val value: Int = ref.get(Child(42))
        }
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        try #require(errors.isEmpty, "Unexpected diagnostics: \(errors)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let ref = try #require(firstUserExprID(in: ctx) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })
        let (symbol, args) = try classTypeSymbol(for: ref, sema: sema)
        #expect(symbol.fqName.map { ctx.interner.resolve($0) } == ["kotlin", "reflect", "KProperty1"])
        try #require(args.count == 2)
        #expect(args[1] == .invariant(sema.types.intType))
        guard case let .invariant(ownerType) = args[0],
              case let .classType(owner) = sema.types.kind(of: ownerType) else {
            Issue.record("Expected a concrete receiver type")
            return
        }
        #expect(sema.symbols.symbol(owner.classSymbol)?.name == ctx.interner.intern("Child"))
        #expect(owner.args == [.invariant(sema.types.intType)])
        #expect(!sema.types.typeContainsAnyTypeParam(try #require(sema.bindings.exprTypes[ref])))
    }

    @Test func testBoundImmutablePropertyReferenceInfersKProperty0WithoutExpectedType() throws {
        let ctx = try semaContext(from: """
        class C(val v: Int)
        fun main(c: C) {
            val ref = c::v
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected clean compile, got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let callableRefExprID = try #require(firstUserExprID(in: ctx) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })

        #expect(!sema.bindings.isUnboundCallableRef(callableRefExprID))
        #expect(sema.bindings.callableRefKind(for: callableRefExprID) == .propertyRef)
        let target = try #require(sema.bindings.identifierSymbol(for: callableRefExprID))
        #expect(sema.symbols.symbol(target)?.kind == .property)
        #expect(sema.symbols.symbol(target)?.name == ctx.interner.intern("v"))

        let (symbol, args) = try classTypeSymbol(for: callableRefExprID, sema: sema)
        #expect(
            symbol.fqName.map { ctx.interner.resolve($0) } == ["kotlin", "reflect", "KProperty0"],
            "c::v without an expected type should infer KProperty0<Int>, got fqName \(symbol.fqName.map { ctx.interner.resolve($0) })"
        )
        #expect(args.count == 1, "KProperty0 takes one type argument (value).")
    }

    @Test func testBoundGenericMemberPropertyReferenceSpecializesCapturedReceiverType() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        fun box(): String {
            var methodVar = "OK"

            fun localMethod(): String {
                return lazy { methodVar }::value.get()
            }

            return localMethod()
        }

        fun minimized(): String = lazy { "OK" }::value.get()
        fun directRead(): String = lazy { "OK" }.value

        class ConcreteBox(val value: String)
        fun nonGenericBoundReference(): String = ConcreteBox("OK")::value.get()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let errors = ctx.errorDiagnostics
        try #require(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let inputPath = try #require(ctx.options.inputs.first)
        let inputFileID = try #require(ctx.sourceManager.fileID(forPath: inputPath))
        let references = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard let expr = ast.arena.expr(exprID),
                  case .callableRef = expr,
                  ast.arena.exprRange(exprID)?.start.file == inputFileID
            else { return nil }
            return exprID
        }
        try #require(references.count == 3)

        for reference in references {
            let (symbol, args) = try classTypeSymbol(for: reference, sema: sema)
            #expect(symbol.fqName.map { ctx.interner.resolve($0) } == ["kotlin", "reflect", "KProperty0"])
            try #require(args.count == 1)
            #expect(args[0] == .invariant(sema.types.stringType))
            #expect(!sema.types.typeContainsAnyTypeParam(try #require(sema.bindings.exprTypes[reference])))
        }
    }

    @Test(arguments: [
        "val ref: KProperty0<Int> = Box(\"OK\")::value",
        "val ref: KProperty1<Box<String>, String> = Box(\"OK\")::value",
    ])
    func rejectsIncompatibleBoundGenericPropertyReference(declaration: String) throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        import kotlin.reflect.KProperty0
        import kotlin.reflect.KProperty1
        class Box<T>(val value: T)
        fun main() { \(declaration) }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0468", atLeast: true)], includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0468"
        })
    }

    @Test func testUnboundMutablePropertyReferenceInfersKMutableProperty1WithoutExpectedType() throws {
        let ctx = try semaContext(from: """
        class C(var v: Int)
        fun main() {
            val ref = C::v
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected clean compile, got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let callableRefExprID = try #require(firstUserExprID(in: ctx) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })

        let (symbol, _) = try classTypeSymbol(for: callableRefExprID, sema: sema)
        #expect(
            symbol.fqName.map { ctx.interner.resolve($0) } == ["kotlin", "reflect", "KMutableProperty1"],
            "C::v of a `var` property without an expected type should infer KMutableProperty1<C, Int>, got fqName \(symbol.fqName.map { ctx.interner.resolve($0) })"
        )
    }

    @Test func testBareTopLevelPropertyReferenceInfersKProperty0WithoutExpectedType() throws {
        let ctx = try semaContext(from: """
        val answer: Int = 42
        fun main() {
            val ref = ::answer
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected clean compile, got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let callableRefExprID = try #require(firstUserExprID(in: ctx) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })

        #expect(!sema.bindings.isUnboundCallableRef(callableRefExprID))
        #expect(sema.bindings.callableRefKind(for: callableRefExprID) == .propertyRef)
        let target = try #require(sema.bindings.identifierSymbol(for: callableRefExprID))
        #expect(sema.symbols.symbol(target)?.kind == .property)
        #expect(sema.symbols.symbol(target)?.name == ctx.interner.intern("answer"))

        let (symbol, args) = try classTypeSymbol(for: callableRefExprID, sema: sema)
        #expect(
            symbol.fqName.map { ctx.interner.resolve($0) } == ["kotlin", "reflect", "KProperty0"],
            "::answer without an expected type should infer KProperty0<Int>, got fqName \(symbol.fqName.map { ctx.interner.resolve($0) })"
        )
        #expect(args.count == 1, "KProperty0 takes one type argument (value).")
    }

    /// An explicit expected type must still win over the default (unchanged
    /// pre-existing behavior — this test just pins it so a future change to
    /// the default-inference path doesn't accidentally start overriding it).
    @Test func testExplicitExpectedTypeStillWinsOverDefaultInference() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KProperty1
        class C(val v: Int)
        fun main() {
            val ref: KProperty1<C, Int> = C::v
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected clean compile, got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let callableRefExprID = try #require(firstUserExprID(in: ctx) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })

        let (symbol, _) = try classTypeSymbol(for: callableRefExprID, sema: sema)
        #expect(symbol.fqName.map { ctx.interner.resolve($0) } == ["kotlin", "reflect", "KProperty1"])
    }

    /// A property reference is also a valid function value in Kotlin
    /// (`val f: (C) -> Int = C::v`, `list.map(C::v)`), so a function-typed
    /// expected type must still be honored as-is — the same as before this
    /// fix — rather than being overridden by the newly-inferred KPropertyN
    /// default. This only pins the Sema-level type binding: whether the
    /// resulting KIR/codegen path for a property reference bound to an
    /// explicit function type actually links and runs correctly is tracked
    /// separately in TODO.md (a pre-existing, unrelated bug — reproducible
    /// on stock master with no dependency on this fix).
    @Test func testExplicitFunctionTypeExpectedTypeStillWinsOverKPropertyDefault() throws {
        let ctx = try semaContext(from: """
        class C(val v: Int)
        fun main() {
            val f: (C) -> Int = C::v
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected clean compile, got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let callableRefExprID = try #require(firstUserExprID(in: ctx) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })

        let exprType = try #require(sema.bindings.exprTypes[callableRefExprID])
        guard case .functionType = sema.types.kind(of: exprType) else {
            Issue.record("Expected C::v bound to (C) -> Int to keep a function type, got \(sema.types.kind(of: exprType))")
            return
        }
    }
}

@Suite
struct PropertyAccessorSlotPlannerTests {

    @Test
    func layoutSynthesisUsesLeanAccessorSlotPlan() throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let baseName = interner.intern("Base")
        let derivedName = interner.intern("Derived")
        let valueName = interner.intern("value")
        let freshName = interner.intern("fresh")

        let base = symbols.define(
            kind: .class,
            name: baseName,
            fqName: [baseName],
            declSite: nil,
            visibility: .public
        )
        let baseValue = symbols.define(
            kind: .property,
            name: valueName,
            fqName: [baseName, valueName],
            declSite: nil,
            visibility: .public,
            flags: [.openType, .mutable]
        )
        symbols.setParentSymbol(base, for: baseValue)

        let derived = symbols.define(
            kind: .class,
            name: derivedName,
            fqName: [derivedName],
            declSite: nil,
            visibility: .public
        )
        let derivedValue = symbols.define(
            kind: .property,
            name: valueName,
            fqName: [derivedName, valueName],
            declSite: nil,
            visibility: .public,
            flags: [.overrideMember, .mutable]
        )
        symbols.setParentSymbol(derived, for: derivedValue)
        let fresh = symbols.define(
            kind: .property,
            name: freshName,
            fqName: [derivedName, freshName],
            declSite: nil,
            visibility: .public,
            flags: [.openType, .mutable]
        )
        symbols.setParentSymbol(derived, for: fresh)
        symbols.setDirectSupertypes([base], for: derived)

        let baseGetter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: baseValue)
        let baseSetter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: baseValue)
        let derivedGetter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: derivedValue)
        let derivedSetter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: derivedValue)
        let freshGetter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: fresh)
        let freshSetter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: fresh)
        var slots: [SymbolID: Int] = [:]
        var nextSlot = 2

        DataFlowSemaPhase.assignPropertyAccessorVtableSlots(
            for: try #require(symbols.symbol(derived)),
            symbols: symbols,
            inheritedVtable: [baseGetter: 0, baseSetter: 1],
            vtableSlots: &slots,
            nextVtableSlot: &nextSlot
        )

        #expect(slots[derivedGetter] == 0)
        #expect(slots[derivedSetter] == 1)
        #expect(slots[freshGetter] == 2)
        #expect(slots[freshSetter] == 3)
        #expect(nextSlot == 4)
    }
}
#endif
