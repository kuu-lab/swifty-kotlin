@testable import CompilerCore
import Testing

@Suite
struct KIRDefaultFieldInitializerLeanTests {
    @Test
    func floatingPointLiteralsUseTheDestinationAndLiteralPrecision() {
        let types = TypeSystem()
        let halfway = Double(Float.leastNonzeroMagnitude) / 2
        let magnitudes: [Double] = [
            0, .leastNonzeroMagnitude, halfway.nextDown, halfway, halfway.nextUp,
            Double(Float.leastNonzeroMagnitude), Double(Float.leastNormalMagnitude),
            1, Double(Float.greatestFiniteMagnitude), .greatestFiniteMagnitude, .infinity, .nan,
        ]

        for value in magnitudes + magnitudes.map({ -$0 }) {
            let roundedFloat = Float(value)
            let cases: [(TypeID, KIRExprKind, Bool)] = [
                (types.floatType, .floatLiteral(value), roundedFloat.bitPattern == 0),
                (types.floatType, .doubleLiteral(value), roundedFloat.bitPattern == 0),
                (types.doubleType, .floatLiteral(value), Double(roundedFloat).bitPattern == 0),
                (types.doubleType, .doubleLiteral(value), value.bitPattern == 0),
            ]
            for (field, literal, expected) in cases {
                #expect(KIRDefaultFieldInitializer.isDefaultValue(literal, for: field, types: types) == expected)
            }
        }
    }

    @Test
    func onlyMatchingZeroLiteralKindsAreOmitted() {
        let types = TypeSystem()
        let zeroes: [KIRExprKind] = [
            .boolLiteral(false), .charLiteral(0), .intLiteral(0), .longLiteral(0),
            .uintLiteral(0), .ulongLiteral(0), .floatLiteral(0), .doubleLiteral(0),
        ]
        let nonDefaults: [KIRExprKind] = [
            .boolLiteral(true), .charLiteral(1), .intLiteral(.min), .longLiteral(-1),
            .uintLiteral(1), .ulongLiteral(.max), .floatLiteral(1), .doubleLiteral(1),
            .null, .unit, .temporary(0),
        ]
        let primitives: [(PrimitiveType, [KIRExprKind])] = [
            (.boolean, [.boolLiteral(false)]),
            (.char, [.charLiteral(0)]),
            (.byte, [.intLiteral(0), .longLiteral(0)]),
            (.short, [.intLiteral(0), .longLiteral(0)]),
            (.int, [.intLiteral(0), .longLiteral(0)]),
            (.long, [.intLiteral(0), .longLiteral(0)]),
            (.ubyte, [.intLiteral(0), .longLiteral(0), .uintLiteral(0), .ulongLiteral(0)]),
            (.ushort, [.intLiteral(0), .longLiteral(0), .uintLiteral(0), .ulongLiteral(0)]),
            (.uint, [.intLiteral(0), .longLiteral(0), .uintLiteral(0), .ulongLiteral(0)]),
            (.ulong, [.intLiteral(0), .longLiteral(0), .uintLiteral(0), .ulongLiteral(0)]),
            (.float, [.floatLiteral(0), .doubleLiteral(0)]),
            (.double, [.floatLiteral(0), .doubleLiteral(0)]),
        ]

        for (primitive, defaults) in primitives {
            let field = types.make(.primitive(primitive, .nonNull))
            for literal in zeroes + nonDefaults {
                #expect(KIRDefaultFieldInitializer.isDefaultValue(literal, for: field, types: types) == defaults.contains(literal))
            }
        }
    }

    @Test
    func nullDefaultsDistinguishNullableAndPlatformFields() {
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 1)
        for nullability: Nullability in [.nonNull, .nullable, .platformType] {
            let shapes: [TypeKind] = [
                .any(nullability), .stringStruct(nullability),
                .primitive(.int, nullability),
                .classType(ClassType(classSymbol: symbol, args: [], nullability: nullability)),
                .typeParam(TypeParamType(symbol: symbol, nullability: nullability)),
                .functionType(FunctionType(params: [], returnType: types.unitType, nullability: nullability)),
                .kClassType(KClassType(argument: types.anyType, nullability: nullability)),
            ]
            for shape in shapes {
                let field = types.make(shape)
                let acceptsZero = shape == .primitive(.int, .nonNull)
                #expect(KIRDefaultFieldInitializer.isDefaultValue(.null, for: field, types: types) == (nullability == .nullable))
                #expect(KIRDefaultFieldInitializer.isDefaultValue(.intLiteral(0), for: field, types: types) == acceptsZero)
            }
        }

        let otherShapes: [(TypeKind, Bool)] = [
            (.unit, false), (.nullableUnit, true), (.platformUnit, true), (.error, false),
            (.nothing(.nonNull), false), (.nothing(.nullable), true), (.nothing(.platformType), true),
            (.intersection([types.make(.any(.nullable)), types.make(.stringStruct(.nullable))]), false),
        ]
        for (shape, expected) in otherShapes {
            let field = types.make(shape)
            #expect(KIRDefaultFieldInitializer.isDefaultValue(.null, for: field, types: types) == expected)
            #expect(!KIRDefaultFieldInitializer.isDefaultValue(.unit, for: field, types: types))
        }
    }
}

@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct KlibFloatingFieldInitializerTests {
    @Test
    func importedConstructorOmitsPositiveZeroAndStoresNegativeZero() throws {
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/floating-field-initializers.klib")

        try withTemporaryFile(contents: """
        import klibfieldinitializers.FloatingFieldInitializers
        fun main() { FloatingFieldInitializers() }
        """) { path in
            let context = makeCompilationContext(
                inputs: [path],
                searchPaths: [fixture.path],
                includeStdlib: false
            )
            try runToKIR(context)
            let sema = try #require(context.sema)
            let module = try #require(context.kir)
            let constructor = try #require(findAllKIRFunctions(in: module).first {
                context.interner.resolve($0.name) == "<init>"
            })
            let stores = constructor.body.compactMap { instruction -> (offset: KIRExprID, value: KIRExprID)? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      context.interner.resolve(callee) == "kk_array_set"
                else { return nil }
                #expect(arguments.count == 3)
                guard arguments.count == 3 else { return nil }
                return (arguments[1], arguments[2])
            }
            let storedValues = stores.map { $0.value }
            #expect(storedValues.count == 2)
            let constants = Dictionary(uniqueKeysWithValues: constructor.body.compactMap {
                instruction -> (KIRExprID, KIRExprKind)? in
                guard case let .constValue(result, value) = instruction else { return nil }
                return (result, value)
            })
            // The imported field offset must retain its literal arena kind,
            // integer type, and matching const instruction.
            for store in stores {
                let value = try #require(constants[store.offset])
                guard case .intLiteral = value else {
                    Issue.record("expected an integer field offset")
                    continue
                }
                #expect(module.arena.expr(store.offset) == value)
                #expect(module.arena.exprType(store.offset) == sema.types.intType)
            }
            let negatedTypes = constructor.body.compactMap { instruction -> TypeID? in
                guard case let .binary(.multiply, lhs, rhs, result) = instruction,
                      storedValues.contains(result)
                else { return nil }
                switch (constants[lhs], constants[rhs]) {
                case let (.floatLiteral(value), .floatLiteral(-1)) where value.bitPattern == 0:
                    return sema.types.floatType
                case let (.doubleLiteral(value), .doubleLiteral(-1)) where value.bitPattern == 0:
                    return sema.types.doubleType
                default:
                    return nil
                }
            }
            #expect(Set(negatedTypes) == [sema.types.floatType, sema.types.doubleType])

            try LoweringPhase().run(context)
            #expect(context.errorDiagnostics.isEmpty)
        }
    }
}

@Suite
struct ForwardObjectLazyInitKIRTests {
    @Test(arguments: [false, true])
    func companionAccessToLaterObjectRetainsLazyInitGuard(topLevelAccess: Bool) throws {
        let source = """
        class Factory {
            companion object {
                fun value(): Int = Later.value
            }
        }
        \(topLevelAccess ? "val first = Later.value" : "")
        object Later { val value = 42 }
        fun main() { Factory.value() }
        """
        let path = "/virtual/forward-object.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let objectSymbol = try #require(ctx.sema?.symbols.lookup(fqName: [ctx.interner.intern("Later")]))
        let propertySymbol = try #require(ctx.sema?.symbols.lookup(fqName: ["Later", "value"].map(ctx.interner.intern)))
        let initializer = try #require(findAllKIRFunctions(in: module).first {
            ctx.interner.resolve($0.name) == "__object_lazy_init_\(objectSymbol.rawValue)"
        })
        for name in topLevelAccess ? ["value", "main"] : ["value"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let guardIndex = try #require(body.firstIndex {
                if case let .call(symbol, _, _, _, _, _, _, _) = $0 { return symbol == initializer.symbol }
                return false
            })
            let loadIndex = try #require(body.firstIndex {
                if case let .loadGlobal(_, symbol) = $0 { return symbol == propertySymbol }
                return false
            })
            #expect(guardIndex < loadIndex)
        }
        for function in findAllKIRFunctions(in: module) {
            #expect(!kirCalls(in: function.body).contains { ctx.interner.resolve($0.callee) == "Later" })
        }
    }

    @Test
    func constPropertyReadEvaluatesExplicitExpressionReceiver() throws {
        let source = """
        object C {
            val initialized = 1
            const val x = 42
        }
        fun getC(): C = C
        fun main() {
            getC().x
            C.x
        }
        """
        let path = "/virtual/const-receiver.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runToKIR(ctx)

        let module = try #require(ctx.kir)
        _ = try #require(ctx.sema)
        let getC = try #require(findAllKIRFunctions(in: module).first {
            ctx.interner.resolve($0.name) == "getC"
        })
        let objectSymbol = try #require(ctx.symbol("C"))
        let objectInit = try #require(findAllKIRFunctions(in: module).first {
            ctx.interner.resolve($0.name) == "__object_lazy_init_\(objectSymbol.rawValue)"
        })
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let getCBody = try findKIRFunctionBody(named: "getC", in: module, interner: ctx.interner)
        #expect(body.contains {
            if case let .call(symbol, _, _, _, _, _, _, _) = $0 {
                return symbol == getC.symbol
            }
            return false
        }, "the call receiver must remain in KIR after the const value is inlined")
        #expect(!body.contains {
            if case let .call(symbol, _, _, _, _, _, _, _) = $0 {
                return symbol == objectInit.symbol
            }
            return false
        }, "a nominal qualifier used only for a const read must not initialize its object")
        #expect(getCBody.contains {
            if case let .call(symbol, _, _, _, _, _, _, _) = $0 {
                return symbol == objectInit.symbol
            }
            return false
        }, "evaluating getC() must retain the object's normal lazy initialization")
        #expect(body.contains {
            if case .constValue(_, .intLiteral(42)) = $0 { return true }
            return false
        }, "the const value should still be inlined")
    }

    @Test
    func nestedObjectAccessDoesNotEmitEnclosingObjectLazyInit() throws {
        let source = """
        object O {
            class C {
                object Q { val value = 3 }
                companion object { val value = 5 }
            }
            interface I {
                companion object { val value = 7 }
            }
            object P { val value = 42 }
            init {}
        }
        operator fun O.P.getValue(thisRef: Any?, property: Any?): Int = value
        val delegated by O.P
        fun readP(): Int = O.P.value
        fun main() { readP() }
        """
        let path = "/virtual/nested-object-delegate.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let oSymbol = try #require(ctx.sema?.symbols.lookup(fqName: [ctx.interner.intern("O")]))
        let pSymbol = try #require(ctx.sema?.symbols.lookup(fqName: ["O", "P"].map(ctx.interner.intern)))
        let oInitName = "__object_lazy_init_\(oSymbol.rawValue)"
        let pInitName = "__object_lazy_init_\(pSymbol.rawValue)"
        let nestedNames = [
            (["O", "C", "Q"], "__object_lazy_init_"),
            (["O", "C", "Companion"], "__companion_lazy_init_"),
            (["O", "I", "Companion"], "__companion_lazy_init_"),
            (["O", "P"], "__object_lazy_init_"),
        ]
        let functions = findAllKIRFunctions(in: module)
        for (fqName, prefix) in nestedNames {
            let symbol = try #require(ctx.sema?.symbols.lookup(fqName: fqName.map(ctx.interner.intern)))
            let expected = prefix + String(symbol.rawValue)
            #expect(functions.filter { ctx.interner.resolve($0.name) == expected }.count == 1)
        }
        var sawPGuard = false
        for function in findAllKIRFunctions(in: module) {
            for call in kirCalls(in: function.body) {
                let callee = ctx.interner.resolve(call.callee)
                #expect(callee != oInitName)
                if callee == pInitName { sawPGuard = true }
            }
        }
        #expect(sawPGuard)
    }

    @Test
    func objectMemberReadStillEmitsOwnerLazyInit() throws {
        let source = """
        object O {
            val x = 7
            init {}
        }
        fun readX(): Int = O.x
        fun main() { readX() }
        """
        let path = "/virtual/object-member-read.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let oSymbol = try #require(ctx.sema?.symbols.lookup(fqName: [ctx.interner.intern("O")]))
        let initializer = try #require(findAllKIRFunctions(in: module).first {
            ctx.interner.resolve($0.name) == "__object_lazy_init_\(oSymbol.rawValue)"
        })
        let body = try findKIRFunctionBody(named: "readX", in: module, interner: ctx.interner)
        #expect(kirCalls(in: body).contains { $0.symbol == initializer.symbol })
    }
}

@Suite
struct TopLevelPropertyStoreKIRTests {
    @Test
    func directAndCompoundAssignmentsRetainExplicitGlobalStores() throws {
        let source = """
        private var counter = 0
        private var nullable: Int? = null
        fun assign() { counter = 5; counter += 2; nullable = 8; nullable = null }
        fun shadow(): Int { var counter = 3; counter += 4; return counter }
        """
        for optimization in [OptimizationLevel.O0, .O2] {
            let interner = StringInterner()
            let diagnostics = DiagnosticEngine()
            let sourceManager = SourceManager()
            let context = CompilationContext(
                options: CompilerOptions(
                    moduleName: "GlobalStore", inputs: [], outputPath: "unused", emit: .kirDump,
                    target: .wasmWASI, optLevel: optimization,
                    includeStdlib: false, allowDefaultStdlibLibrary: false
                ),
                sourceManager: sourceManager, diagnostics: diagnostics, interner: interner
            )
            _ = sourceManager.addFile(path: "GlobalStore.kt", contents: Data(source.utf8), origin: .user)
            try LexPhase().run(context)
            try ParsePhase().run(context)
            try BuildASTPhase().run(context)
            try SemaPhase().run(context)
            try BuildKIRPhase().run(context)
            try LoweringPhase().run(context)
            try #require(!diagnostics.hasError)
            let module = try #require(context.kir)
            let symbols = try #require(context.sema?.symbols)
            let counter = try #require(symbols.lookup(fqName: [interner.intern("counter")]))
            let nullable = try #require(symbols.lookup(fqName: [interner.intern("nullable")]))
            let functions = module.arena.declarations.compactMap { decl -> KIRFunction? in
                if case let .function(function) = decl { return function }
                return nil
            }
            let assign = try #require(functions.first { interner.resolve($0.name) == "assign" })
            let shadow = try #require(functions.first { interner.resolve($0.name) == "shadow" })
            let writes = assign.body.compactMap { instruction -> SymbolID? in
                if case let .storeGlobal(_, symbol) = instruction { return symbol }
                return nil
            }
            #expect(writes == [counter, counter, nullable, nullable])
            #expect(!shadow.body.contains {
                if case .storeGlobal = $0 { return true }
                return false
            })
        }
    }
}

#if canImport(Testing)
@Suite
struct ClassDelegationStorageContractTests {
    @Test(arguments: [false, true])
    func methodAndPropertyForwardersLoadTheSameDelegateStorage(isEnum: Bool) throws {
        let owner = isEnum ? "enum class Choice : Payload by Impl { ZULU, ALPHA }" : """
        class Choice : Payload by Impl
        object Singleton : Payload by Impl
        class Outer {
            class Nested : Payload by Impl
            object NestedObject : Payload by Impl
        }
        fun localChoice(): Payload {
            class LocalChoice : Payload by Impl
            return LocalChoice()
        }
        fun anonymousChoice(): Payload = object : Payload by Impl {}
        fun main() {
            localChoice()
            anonymousChoice()
        }
        """
        let ctx = try kirContext(from: """
        interface Payload {
            fun payload(): Int
            var value: Int
        }
        object Impl : Payload {
            override fun payload(): Int = 7
            override var value: Int = 3
        }
        \(owner)
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let payload = try #require(ctx.symbol("Payload"))
        let owners = sema.symbols.allSymbols().filter {
            sema.symbols.classDelegationField(forClass: $0.id, interface: payload) != nil
        }
        try #require(owners.count == (isEnum ? 1 : 6))
        for owner in owners {
            try assertForwardersLoadDelegate(
                choice: owner.id, payload: payload, isEnum: isEnum, ctx: ctx,
                sema: sema, module: module
            )
        }
    }

    private func assertForwardersLoadDelegate(
        choice: SymbolID, payload: SymbolID, isEnum: Bool,
        ctx: CompilationContext, sema: SemaModule, module: KIRModule
    ) throws {
        let field = try #require(sema.symbols.classDelegationField(forClass: choice, interface: payload))
        let methods = sema.symbols.classDelegationForwardingMethodSymbols(forClass: choice)
        let properties = sema.symbols.classDelegationForwardingPropertySymbols(forClass: choice)
        try #require(methods.count == 1)
        try #require(properties.count == 1)
        let property = try #require(properties.first)
        let symbols = methods + [
            SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property),
            SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property),
        ]
        let functions = findAllKIRFunctions(in: module)
        let expectedCallee: InternedString
        if isEnum {
            let fieldName = try #require(sema.symbols.symbol(field)?.name)
            expectedCallee = EnumPropertyHelperNames.placeholder(
                prefix: EnumPropertyHelperNames.getterPrefix,
                ownerSymbol: choice, propertyName: fieldName, interner: ctx.interner
            )
        } else {
            expectedCallee = KIRRuntimeFunction.arrayGet.name(in: ctx.interner)
        }
        for symbol in symbols {
            let function = try #require(functions.first { $0.symbol == symbol })
            let loads = kirCalls(in: function.body).filter { $0.callee == expectedCallee }
            try #require(loads.count == 1)
            let load = try #require(loads.first)
            let result = try #require(load.result)
            let receiver = try #require(load.arguments.first)
            let receiverSymbol = try #require(function.params.first?.symbol)
            #expect(function.body[..<load.index].contains(.constValue(result: receiver, value: .symbolRef(receiverSymbol))))
            #expect(load.canThrow == !isEnum)
            if isEnum {
                #expect(load.arguments == [receiver])
            } else {
                try #require(load.arguments.count == 2)
                let offset = sema.symbols.nominalLayout(for: choice)?.fieldOffsets[field] ?? 0
                try #require(load.index > 0)
                #expect(function.body[load.index - 1] == .constValue(result: load.arguments[1], value: .intLiteral(Int64(offset))))
            }
            let typeQueries = kirCalls(to: .objectTypeID, in: function.body, interner: ctx.interner)
            #expect(typeQueries.count == 1)
            #expect(typeQueries.first?.arguments == [result])
            #expect(typeQueries.first.map { $0.index > load.index } == true)
        }
    }
}
#endif
