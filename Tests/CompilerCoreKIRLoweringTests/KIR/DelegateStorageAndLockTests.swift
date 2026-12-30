#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct DelegateHandleStorageContractTests {
    @Test
    func delegateStoragePlanEmitsExactReceiverResultAndLocation() throws {
        let cases: [(SymbolKind?, Bool, Bool, Bool, Bool, Bool, DelegateHandleStoragePlan)] = [
            (.class, false, true, true, true, true, .dispatchReceiverField),
            (.class, false, true, false, true, true, .implicitReceiverField),
            (.interface, false, true, true, true, true, .dispatchReceiverField),
            (.interface, false, true, false, true, true, .implicitReceiverField),
            (.object, true, true, true, true, true, .dispatchReceiverField),
            (.object, true, true, false, true, true, .implicitReceiverField),
            (.object, false, true, true, true, true, .global),
            (.enumClass, false, true, true, true, true, .enumPropertyHelper),
            (.enumClass, false, false, false, true, true, .enumPropertyHelper),
            (.enumClass, false, true, true, false, true, .global),
            (.enumClass, false, true, true, true, false, .global),
            (.class, false, false, true, true, true, .global),
            (.class, false, true, false, false, true, .global),
            (.package, false, true, true, true, true, .global),
            (nil, false, false, true, true, true, .global),
        ]
        for (kind, objectLiteral, field, hasDispatch, hasImplicit, hasStorage, expected) in cases {
            let fixture = makeKIRDirectLoweringFixture()
            let symbols = fixture.symbols, arena = fixture.kirArena, types = fixture.types
            let owner = kind.map { defineSemanticSymbol(in: fixture, kind: $0, fqName: ["Owner"]) }
            let property = defineSemanticSymbol(in: fixture, kind: .property, fqName: ["Owner", "property"])
            let storage = hasStorage
                ? defineSemanticSymbol(in: fixture, kind: .field, fqName: ["Owner", "storage"])
                : SymbolID(rawValue: Int32.max)
            if objectLiteral { fixture.bindings.markObjectLiteralPropertySymbol(property) }
            if field, let owner {
                symbols.setNominalLayout(NominalLayout(objectHeaderWords: 2, instanceFieldCount: 1, instanceSizeWords: 6,
                    fieldOffsets: [storage: 5], vtableSlots: [:], itableSlots: [:], superClass: nil), for: owner)
            }
            let dispatch = hasDispatch ? arena.appendTemporary(type: types.anyType) : nil
            let implicit = hasImplicit ? arena.appendTemporary(type: types.anyType) : nil
            var body = KIRLoweringEmitContext()
            let location = makeRange()
            body.currentSourceRange = location
            let result = fixture.driver.memberLowerer.loadDelegateHandle(
                delegateStorageSymbol: storage, propertySymbol: property, ownerSymbol: owner,
                dispatchReceiverExprID: dispatch, implicitReceiverExprID: implicit,
                sema: fixture.sema, arena: arena, interner: fixture.interner, body: &body
            )
            #expect(arena.exprType(result) == types.anyType)
            #expect(body.instructionLocations == Array(repeating: location as SourceRange?, count: body.count))
            switch expected {
            case .global:
                #expect(body.instructions == [.loadGlobal(result: result, symbol: storage)])
            case .enumPropertyHelper:
                let owner = try #require(owner)
                let receiver = try #require(implicit)
                let name = try #require(symbols.symbol(storage)?.name)
                let callee = EnumPropertyHelperNames.placeholder(prefix: EnumPropertyHelperNames.getterPrefix,
                    ownerSymbol: owner, propertyName: name, interner: fixture.interner)
                #expect(body.instructions == [.call(callee: callee, arguments: [receiver], result: result, canThrow: false)])
            case .dispatchReceiverField, .implicitReceiverField:
                let receiver = try #require(expected == .dispatchReceiverField ? dispatch : implicit)
                guard case let .constValue(offset, .intLiteral(5))? = body.instructions.first else {
                    Issue.record("missing delegate field offset"); continue
                }
                #expect(arena.exprType(offset) == types.intType)
                #expect(body.instructions == [
                    .constValue(result: offset, value: .intLiteral(5)),
                    .call(callee: KIRRuntimeFunction.arrayGetInbounds.name(in: fixture.interner),
                          arguments: [receiver, offset], result: result, canThrow: false),
                ])
            }
        }
    }

    @Test
    func topLevelDelegateAccessesKeepTheirOwnAccessorAcrossFunctions() throws {
        let ctx = try kirContext(from: """
        class Delegate {
            var current: Int = 0
            operator fun getValue(thisRef: Any?, property: Any?): Int = current
            operator fun setValue(thisRef: Any?, property: Any?, value: Int) { current = value }
        }
        var first: Int by Delegate()
        var second: Int by Delegate()
        fun updateFirst(): Int {
            first = 1
            return first
        }
        fun updateSecond(): Int {
            second = 2
            return second
        }
        fun readFirst(): Int = first
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let first = try #require(ctx.symbol("first"))
        let second = try #require(ctx.symbol("second"))
        for (name, property, writes) in [
            ("updateFirst", first, true),
            ("updateSecond", second, true),
            ("readFirst", first, false),
        ] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let getter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
            let setter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property)
            #expect(kirCalls(to: getter, in: body).count == 1)
            #expect(kirCalls(to: setter, in: body).count == (writes ? 1 : 0))
            let other = property == first ? second : first
            #expect(kirCalls(to: SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: other), in: body).isEmpty)
            #expect(kirCalls(to: SyntheticSymbolScheme.propertySetterAccessorSymbol(for: other), in: body).isEmpty)
        }
    }

    @Test
    func declaredDelegateStorageAndAccessorOrderIsUniqueAcrossOwners() throws {
        let context = try kirContext(from: """
        class Delegate {
            var current: Int = 0
            operator fun getValue(thisRef: Any?, property: Any?): Int = current
            operator fun setValue(thisRef: Any?, property: Any?, value: Int) { current = value }
        }
        var top: Int by Delegate()
        val readOnly: Int by Delegate()
        var String.repeated: Int by Delegate()
        var Int.repeated: Int by Delegate()
        class Holder {
            var member: Int by Delegate()
            val fixed: Int by Delegate()
            var String.repeated: Int by Delegate()
            var Int.repeated: Int by Delegate()
        }
        object Singleton { var member: Int by Delegate() }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let declarations = try #require(context.kir).arena.declarations
        let propertyNames = Set(["top", "readOnly", "repeated", "member", "fixed"].map(context.interner.intern))
        let properties = sema.symbols.allSymbols().filter {
            $0.kind == .property && propertyNames.contains($0.name)
                && sema.symbols.delegateStorageSymbol(for: $0.id) != nil
        }
        try #require(properties.count == 9)
        var storageSymbols: Set<SymbolID> = []
        for property in properties {
            let storage = try #require(sema.symbols.delegateStorageSymbol(for: property.id))
            #expect(storageSymbols.insert(storage).inserted)
            let globalIndices = declarations.indices.filter { index in
                guard case let .global(global) = declarations[index] else { return false }
                return global.symbol == storage && global.type == sema.types.anyType
            }
            let getter = sema.symbols.extensionPropertyGetterAccessor(for: property.id)
                ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property.id)
            let setter = sema.symbols.extensionPropertySetterAccessor(for: property.id)
                ?? SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property.id)
            func functionIndices(_ symbol: SymbolID) -> [Int] {
                declarations.indices.filter { declarations[$0].function?.symbol == symbol }
            }
            let getters = functionIndices(getter)
            let setters = functionIndices(setter)
            try #require(globalIndices.count == 1 && getters.count == 1,
                         "\(property.id) \(context.interner.resolve(property.name))")
            #expect(globalIndices[0] < getters[0])
            if property.flags.contains(.mutable) {
                try #require(setters.count == 1)
                #expect(getters[0] < setters[0])
            } else {
                #expect(setters.isEmpty)
            }
        }
    }

    @Test
    func memberAndGlobalAccessorsUseTheSelectedKIRStorageRoute() throws {
        let context = try kirContext(from: """
        class Delegate {
            var current: Int = 0
            operator fun getValue(thisRef: Any?, property: Any?): Int = current
            operator fun setValue(thisRef: Any?, property: Any?, value: Int) { current = value }
        }
        var topLevelValue: Int by Delegate()
        class Holder { var memberValue: Int by Delegate() }
        object Singleton { var objectValue: Int by Delegate() }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let arena = module.arena

        func property(_ path: [String]) throws -> SymbolID {
            try #require(sema.symbols.lookup(fqName: path.map(context.interner.intern)))
        }

        func accessor(_ property: SymbolID, getter: Bool) throws -> KIRFunction {
            let symbol = getter
                ? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
                : SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property)
            let function = arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration else { return nil }
                return function.symbol == symbol ? function : nil
            }.first
            return try #require(function)
        }

        func hasGlobalLoad(_ storage: SymbolID, in function: KIRFunction) -> Bool {
            function.body.contains { instruction in
                guard case let .loadGlobal(_, symbol) = instruction else { return false }
                return symbol == storage
            }
        }

        func calls(_ name: String, in function: KIRFunction) -> Bool {
            extractCallees(from: function.body, interner: context.interner).contains(name)
        }

        let topLevelProperty = try property(["topLevelValue"])
        let topLevelStorage = try #require(sema.symbols.delegateStorageSymbol(for: topLevelProperty))
        let topLevelGetter = try accessor(topLevelProperty, getter: true)
        let topLevelSetter = try accessor(topLevelProperty, getter: false)
        #expect(hasGlobalLoad(topLevelStorage, in: topLevelGetter))
        #expect(hasGlobalLoad(topLevelStorage, in: topLevelSetter))

        let objectProperty = try property(["Singleton", "objectValue"])
        let objectStorage = try #require(sema.symbols.delegateStorageSymbol(for: objectProperty))
        let objectGetter = try accessor(objectProperty, getter: true)
        let objectSetter = try accessor(objectProperty, getter: false)
        #expect(hasGlobalLoad(objectStorage, in: objectGetter))
        #expect(hasGlobalLoad(objectStorage, in: objectSetter))

        let owner = try property(["Holder"])
        let memberProperty = try property(["Holder", "memberValue"])
        let memberStorage = try #require(sema.symbols.delegateStorageSymbol(for: memberProperty))
        let fieldOffset = try #require(sema.symbols.nominalLayout(for: owner)?.fieldOffsets[memberStorage])
        for (function, operatorName) in [
            (try accessor(memberProperty, getter: true), "getValue"),
            (try accessor(memberProperty, getter: false), "setValue"),
        ] {
            #expect(calls(operatorName, in: function))
            #expect(!hasGlobalLoad(memberStorage, in: function))
            let fieldLoad = function.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      context.interner.resolve(callee) == "kk_array_get_inbounds"
                else { return nil }
                return arguments
            }.first
            let arguments = try #require(fieldLoad)
            #expect(arguments.count == 2)
            let receiver = try #require(arguments.first)
            let receiverSymbol = function.body.compactMap { instruction -> SymbolID? in
                guard case let .constValue(result, .symbolRef(symbol)) = instruction,
                      result == receiver
                else { return nil }
                return symbol
            }.first
            #expect(receiverSymbol.map { symbol in function.params.contains { $0.symbol == symbol } } == true)
            let offsetExpression = try #require(arguments.last)
            let encodedOffset = function.body.compactMap { instruction -> Int64? in
                guard case let .constValue(result, .intLiteral(value)) = instruction,
                      result == offsetExpression
                else { return nil }
                return value
            }.first
            #expect(encodedOffset == Int64(fieldOffset))
            #expect(!calls("getDelegate", in: function))
        }
    }
}
#endif

#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct LazyDelegateLockTests {
    @Test
    func selectsRightmostEligibleArgumentEvenWithoutAType() {
        let (sema, symbols, types, interner) = makeSemaModule()
        let arena = ASTArena()
        let ast = ASTModule(files: [], arena: arena, declarationCount: 0, tokenCount: 0)
        let range = makeRange()
        let modeName = interner.intern("LazyThreadSafetyMode")
        let modeSymbol = symbols.define(
            kind: .enumClass, name: modeName, fqName: [interner.intern("kotlin"), modeName],
            declSite: nil, visibility: .public
        )
        let modeType = types.make(.classType(ClassType(classSymbol: modeSymbol)))
        let callee = arena.appendExpr(.nameRef(interner.intern("lazy"), range))
        let mode = arena.appendExpr(.nameRef(interner.intern("mode"), range))
        let lock = arena.appendExpr(.nameRef(interner.intern("lock"), range))
        let untyped = arena.appendExpr(.nameRef(interner.intern("untyped"), range))
        let initializer = arena.appendExpr(.nameRef(interner.intern("initialize"), range))
        sema.bindings.bindExprType(mode, type: modeType)
        sema.bindings.bindExprType(lock, type: types.anyType)

        func select(_ args: [ExprID]) -> ExprID? {
            let call = arena.appendExpr(.call(
                callee: callee, typeArgs: [], args: args.map { CallArgument(expr: $0) }, range: range
            ))
            return LazyThreadSafetyModeLowering.lockExpression(from: call, ast: ast, sema: sema, interner: interner)
        }

        #expect(LazyThreadSafetyModeLowering.lockExpression(from: nil, ast: ast, sema: sema, interner: interner) == nil)
        #expect(LazyThreadSafetyModeLowering.lockExpression(from: callee, ast: ast, sema: sema, interner: interner) == nil)
        #expect(select([]) == nil)
        #expect(select([initializer]) == nil)
        #expect(select([mode, mode, initializer]) == nil)
        #expect(select([untyped, lock, mode, initializer]) == lock)
        #expect(select([lock, untyped, mode, initializer]) == untyped)
        #expect(select(Array(repeating: mode, count: 8) + [untyped, mode, initializer]) == untyped)
    }

    @Test(arguments: [0, 1, 2, 3])
    func delegateThunkForwardsReceiverAndCapturedParametersInOrder(captureMode: Int) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let property = defineSemanticSymbol(in: fixture, kind: .property, fqName: ["delegateProperty"])
        let receiverSymbol = defineSemanticSymbol(in: fixture, kind: .valueParameter, fqName: ["receiver"])
        let capturedSymbol = defineSemanticSymbol(in: fixture, kind: .valueParameter, fqName: ["captured"])
        let receiver = fixture.kirArena.appendExpr(.intLiteral(41), type: fixture.types.intType)
        let captured = fixture.kirArena.appendExpr(.intLiteral(42), type: fixture.types.intType)
        let hasReceiver = (captureMode & 1) != 0
        let hasCapturedParameter = (captureMode & 2) != 0
        if hasReceiver {
            fixture.driver.ctx.setImplicitReceiver(symbol: receiverSymbol, exprID: receiver)
        }
        let delegateBody: FunctionBody?
        if hasCapturedParameter {
            fixture.driver.ctx.setLocalValue(captured, for: capturedSymbol)
            let expr = appendTypedExpr(.nameRef(fixture.interner.intern("captured"), makeRange()),
                                       type: fixture.types.intType, fixture: fixture)
            fixture.bindings.bindIdentifier(expr, symbol: capturedSymbol)
            delegateBody = .expr(expr, makeRange())
        } else {
            delegateBody = nil
        }
        let expectedCaptures = (hasReceiver ? [receiver] : []) + (hasCapturedParameter ? [captured] : [])
        var emit = KIRLoweringEmitContext()
        let result = fixture.driver.lowerDelegateLambdaBody(
            delegateBody: delegateBody, propertySymbol: property, paramCount: 0,
            shared: fixture.makeShared(), emit: &emit
        )
        let functions = fixture.driver.ctx.drainGeneratedCallableDecls().compactMap { fixture.kirArena.decl($0)?.function }
        try #require(functions.count == 2)
        let inner = functions[0]
        let adapter = functions[1]
        #expect(inner.params.count == expectedCaptures.count)
        #expect(adapter.params.count == 1)
        let call = try #require(kirCalls(to: inner.symbol, in: adapter.body).first)
        #expect(call.arguments.count == expectedCaptures.count)
        let stores = kirCalls(in: emit.instructions).filter { $0.canThrow }
        #expect(stores.compactMap { $0.arguments.last } == expectedCaptures)
        let create = try #require(kirCalls(in: emit.instructions).last)
        #expect(create.result == result)
        #expect(create.arguments.count == 2)
        let pointer = try #require(create.arguments.first)
        #expect(fixture.kirArena.expr(pointer) == .symbolRef(adapter.symbol))
        if expectedCaptures.isEmpty {
            let environment = try #require(create.arguments.last)
            #expect(fixture.kirArena.expr(environment) == .intLiteral(0))
        } else {
            #expect(stores.allSatisfy { $0.arguments.first == create.arguments.last })
        }
        #expect(fixture.driver.ctx.activeImplicitReceiver()?.exprID == (hasReceiver ? receiver : nil))
        #expect(fixture.driver.ctx.localValue(for: capturedSymbol) == (hasCapturedParameter ? captured : nil))
    }

    @Test
    func passesLockToTopLevelAndMemberDelegateConstructors() throws {
        let source = """
        fun topLock(): Any = "top"
        fun memberLock(): Any = "member"
        val topWithLock: Int by lazy(topLock(), { 1 })
        val topWithMode: Int by lazy(LazyThreadSafetyMode.NONE, { 2 })
        class Holder {
            val memberWithLock: Int by lazy(memberLock(), { 3 })
            val memberWithMode: Int by lazy(LazyThreadSafetyMode.NONE, { 4 })
        }
        fun main() {}
        """
        let lazyDeclarations = """
        package kotlin
        enum class LazyThreadSafetyMode { SYNCHRONIZED, PUBLICATION, NONE }
        interface Lazy<out T> {
            operator fun getValue(thisRef: Any?, property: Any?): T
        }
        class LazyImpl<T>(
            private val initializer: () -> T, mode: LazyThreadSafetyMode, lock: Any?,
            initialValue: Any?, initialComputed: Boolean
        ) : Lazy<T> {
            override operator fun getValue(thisRef: Any?, property: Any?): T = initializer()
        }
        fun <T> lazy(lock: Any?, initializer: () -> T): Lazy<T> =
            LazyImpl(initializer, LazyThreadSafetyMode.SYNCHRONIZED, lock, null, false)
        fun <T> lazy(mode: LazyThreadSafetyMode, initializer: () -> T): Lazy<T> =
            LazyImpl(initializer, mode, null, null, false)
        """
        let ctx = try kirContext(from: [source, lazyDeclarations], includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let lazyConstructors = sema.symbols.lookupAll(fqName: ["kotlin", "LazyImpl", "<init>"].map(interner.intern))
        let topBody = try findKIRFunctionBody(named: "main", in: module, interner: interner)
        let memberConstructorName = ["Holder", "<init>"].map(interner.intern)
        let memberBody = try #require(findAllKIRFunctions(in: module).first {
            sema.symbols.symbol($0.symbol)?.fqName == memberConstructorName
        }).body

        for (body, producer) in [(topBody, "topLock"), (memberBody, "memberLock")] {
            let lock = try #require(body.compactMap { instruction -> KIRExprID? in
                guard case let .call(_, callee, _, result, _, _, _, _) = instruction,
                      interner.resolve(callee) == producer else { return nil }
                return result
            }.first)
            let constructorCalls = body.compactMap { instruction -> (arguments: [KIRExprID], result: KIRExprID)? in
                guard case let .call(symbol?, _, arguments, result?, false, nil, false, nil) = instruction,
                      lazyConstructors.contains(symbol), arguments.count == 6 else { return nil }
                return (arguments, result)
            }
            try #require(constructorCalls.count == 2)
            #expect(constructorCalls[0].arguments[3] == lock)
            #expect(module.arena.expr(constructorCalls[1].arguments[3]) == .null)
            for call in constructorCalls {
                // Preserve the legacy placeholder's arena representation and
                // the actual emitted null/false constructor arguments.
                #expect(module.arena.expr(call.arguments[4]) == .unit)
                #expect(module.arena.exprType(call.arguments[4]) == sema.types.anyType)
                #expect(module.arena.expr(call.arguments[5]) == .boolLiteral(false))
                #expect(body.contains(.constValue(result: call.arguments[4], value: .null)))
                #expect(body.contains(.constValue(result: call.arguments[5], value: .boolLiteral(false))))
                if producer == "topLock" {
                    #expect(body.contains { instruction in
                        guard case let .storeGlobal(value, _) = instruction else { return false }
                        return value == call.result
                    })
                } else {
                    #expect(body.contains { instruction in
                        guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction else { return false }
                        return interner.resolve(callee) == "kk_array_set" && arguments.last == call.result
                    })
                }
            }
        }
    }
}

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
