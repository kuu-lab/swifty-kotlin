@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SyntheticOperatorCallableThunkTests {
    @Test(arguments: ["plus", "and", "not", "toString"], [false, true])
    func operandsLoadBeforeNormalizationAndClosureMetadataStaysPerRoute(operation: String, hof: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let binary = operation == "plus" || operation == "and"
        let operandType = operation == "plus" ? fixture.types.intType
            : operation == "toString" ? fixture.types.anyType : fixture.types.booleanType
        let returnType = operation == "toString" ? fixture.types.stringType : operandType
        let callableType = fixture.types.make(.functionType(FunctionType(
            params: Array(repeating: operandType, count: binary ? 2 : 1), returnType: returnType
        )))
        let name = fixture.interner.intern(operation)
        let expr = appendTypedExpr(.callableRef(receiver: nil, member: name, range: makeRange()),
                                   type: callableType, fixture: fixture)
        switch operation {
        case "plus": fixture.bindings.bindPrimitiveOperatorCallableRef(expr, op: .add)
        case "and": fixture.bindings.bindPrimitiveOperatorCallableRef(expr, op: .bitwiseAnd)
        case "not": fixture.bindings.bindPrimitiveUnaryOperatorCallableRef(expr, op: .not)
        default: fixture.bindings.bindAnyToStringCallableRef(expr)
        }
        if hof { fixture.bindings.markCollectionHOFLambdaExpr(expr) }
        var emitted = KIRLoweringEmitContext()
        let value = fixture.driver.lambdaLowerer.lowerCallableRefExpr(
            expr, receiverExpr: nil, memberName: name, shared: fixture.makeShared(), emit: &emitted
        )
        let info = try #require(fixture.driver.ctx.callableValueInfo(for: value))
        #expect(info.hasClosureParam == (binary && hof))
        #expect(info.captureArguments.isEmpty)
        let thunk = try #require(fixture.kirArena.function(for: info.symbol))
        #expect(thunk.params.count == (binary ? 2 : 1) + (hof ? 1 : 0))
        #expect(thunk.returnType == returnType)
        let loaded = thunk.body.dropFirst().prefix(binary ? 2 : 1).compactMap { instruction -> SymbolID? in
            if case let .constValue(_, .symbolRef(symbol)) = instruction { return symbol }
            return nil
        }
        #expect(loaded == thunk.params.dropFirst(hof ? 1 : 0).map(\.symbol))
        #expect(thunk.body.first == .beginBlock && thunk.body.last == .endBlock)
        let returned = try #require(thunk.body.dropLast().last)
        guard case let .returnValue(result) = returned else {
            Issue.record("operator thunk must return a value")
            return
        }
        #expect(fixture.kirArena.exprType(result) == returnType)
    }
}

@Suite
struct CallableReflectionParameterPlanTests {
    @Test func parameterMetadataDoesNotReplaceLookalikeUserProperties() throws {
        let ctx = try kirContext(from: """
        package sample
        class KParameter(val index: Int, val name: String?, val isOptional: Boolean)
        fun check(value: KParameter): String = "${value.index}/${value.name}/${value.isOptional}"
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "check", in: module, interner: ctx.interner)
        #expect(!kirCalls(in: body).contains { ctx.interner.resolve($0.callee).hasPrefix("__kk_kparameter_") })
    }

    @Test
    func unboundReceiverAndContextParametersSelectSymbolsAndFlags() throws {
        let plans = try #require(CallableReflectionParameterPlanner.plan(
            parameterCount: 4,
            receiverCount: 1,
            contextParameterCount: 1,
            contextParameterSymbolCount: 2,
            valueParameterSymbolCount: 2,
            optionalFlags: [true, false],
            varargFlags: [false, true],
            isSetter: false,
            hasReceiverTargetInfo: true,
            receiverMatchesContext: false,
            isExtensionPropertyReceiver: false,
            receiverOwnerIsClassLike: true
        ))

        #expect(plans.map(\.nameSource) == [.none, .context, .value, .value])
        #expect(plans.map(\.nameIndex) == [nil, 1, 0, 1])
        #expect(plans.map(\.valueParameterIndex) == [nil, nil, 0, 1])
        #expect(plans.map(\.isOptional) == [false, false, true, false])
        #expect(plans.map(\.isVararg) == [false, false, false, true])
        #expect(plans.map(\.kind) == [0, 3, 2, 2])
    }

    @Test
    func setterFinalNameOverridesParameterSymbolAndReceiverKindUsesFacts() throws {
        let plans = try #require(CallableReflectionParameterPlanner.plan(
            parameterCount: 2,
            receiverCount: 1,
            contextParameterCount: 0,
            contextParameterSymbolCount: 0,
            valueParameterSymbolCount: 1,
            optionalFlags: [false],
            varargFlags: [false],
            isSetter: true,
            hasReceiverTargetInfo: true,
            receiverMatchesContext: true,
            isExtensionPropertyReceiver: true,
            receiverOwnerIsClassLike: true
        ))

        #expect(plans.map(\.nameSource) == [.none, .setter])
        #expect(plans.map(\.kind) == [3, 2])
        #expect(plans.map(\.valueParameterIndex) == [nil, 0])
    }

    @Test
    func receiverDefaultsToInstanceWhenTargetInfoIsUnavailable() throws {
        let plans = try #require(CallableReflectionParameterPlanner.plan(
            parameterCount: 1,
            receiverCount: 1,
            contextParameterCount: 0,
            contextParameterSymbolCount: 0,
            valueParameterSymbolCount: 0,
            optionalFlags: [],
            varargFlags: [],
            isSetter: false,
            hasReceiverTargetInfo: false,
            receiverMatchesContext: true,
            isExtensionPropertyReceiver: true,
            receiverOwnerIsClassLike: true
        ))

        #expect(plans.map(\.kind) == [0])
    }

    @Test
    func memberExtensionReceiversPrecedeContextsAndValueFlags() throws {
        let plans = try #require(CallableReflectionParameterPlanner.plan(
            parameterCount: 5,
            receiverCount: 2,
            contextParameterCount: 1,
            contextParameterSymbolCount: 2,
            valueParameterSymbolCount: 2,
            optionalFlags: [true, false],
            varargFlags: [false, true],
            isSetter: false,
            hasReceiverTargetInfo: true,
            receiverMatchesContext: false,
            isExtensionPropertyReceiver: false,
            receiverOwnerIsClassLike: true
        ))

        #expect(plans.map(\.nameSource) == [.none, .none, .context, .value, .value])
        #expect(plans.map(\.nameIndex) == [nil, nil, 1, 0, 1])
        #expect(plans.map(\.kind) == [0, 1, 3, 2, 2])
        #expect(plans.map(\.isOptional) == [false, false, false, true, false])
        #expect(plans.map(\.isVararg) == [false, false, false, false, true])
    }

    @Test
    func memberExtensionLayoutKeepsDefaultMaskIndicesInPhysicalABIOrder() {
        let layout = CallableReflectionArgumentLayout(
            parameterCount: 6, receiverCount: 2, contextParameterCount: 2, unboundMemberFunction: true
        )
        #expect(layout.publicOrder.map(\.abiIndex) == [0, 2, 3, 1, 4, 5])
        #expect(layout.abiOrder.map(\.publicIndex) == [0, 3, 1, 2, 4, 5])
        #expect(layout.abiOrder.map(\.valueParameterIndex) == [nil, nil, nil, nil, 0, 1])
    }

    @Test
    func nonExtensionContextMemberKeepsPublicAndPhysicalOrderEqual() {
        let layout = CallableReflectionArgumentLayout(
            parameterCount: 5, receiverCount: 1, contextParameterCount: 2, unboundMemberFunction: true
        )
        #expect(layout.publicOrder == layout.abiOrder)
        #expect(layout.abiOrder.map(\.valueParameterIndex) == [nil, nil, nil, 0, 1])
    }

    @Test
    func memberExtensionReflectionRegistrationPlacesContextBeforeExtensionReceiver() throws {
        let ctx = try kirContext(from: """
        class MemberExtensionHost {
            context(suffix: String)
            fun String.decorate(prefix: String = "", vararg suffixes: String) {}
        }
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let rows = findAllKIRFunctions(in: module).flatMap { function in
            function.body.compactMap { instruction -> [Int]? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == "__kk_kparameter_create_typed",
                      arguments.count >= 5
                else { return nil }
                func integer(_ expression: KIRExprID) -> Int? {
                    for definition in function.body {
                        guard case let .constValue(result, .intLiteral(value)) = definition,
                              result == expression else { continue }
                        return Int(exactly: value)
                    }
                    return nil
                }
                guard let index = integer(arguments[0]),
                      let flags = integer(arguments[3]),
                      let kind = integer(arguments[4]) else { return nil }
                return [index, flags, kind]
            }
        }

        #expect(rows.contains([0, 0, 0]))
        #expect(rows.contains([1, 0, 3]))
        #expect(rows.contains([2, 0, 1]))
        #expect(rows.contains([3, 1, 2]))
        #expect(rows.contains([4, 2, 2]))
        let expectedParameterOrder = [[0, 0, 0], [1, 0, 3], [2, 0, 1], [3, 1, 2], [4, 2, 2]]
        #expect(rows.indices.contains { index in
            let end = index + expectedParameterOrder.count
            return end <= rows.count && Array(rows[index ..< end]) == expectedParameterOrder
        })
    }
}

@Suite
struct CallableReflectionTypeDisplayTests {
    @Test
    func callableReferencePassesDeclaredTypeNamesToRuntime() throws {
        let ctx = try kirContext(from: """
        package sample

        class 包<A, B, C>
        fun describe(
            box: 包<in String?, out Int, *>?,
            handler: (String.(Int) -> Boolean?)?
        ): Int = 0

        class Holder<T> {
            fun generic(value: T?): T? = value
        }

        fun main() {
            val description = ::describe
            val genericDescription = Holder<String>::generic
        }

        class SnapshotBox(val value: Int)
        fun snapshotTarget(box: SnapshotBox, delta: Int): Int = box.value + delta
        fun reflectiveSnapshot(flag: Boolean): Int {
            val reflected = ::snapshotTarget
            var box = SnapshotBox(10)
            return reflected.call(box, if (flag) { box = SnapshotBox(20); 15 } else 15)
        }
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let main = try findKIRFunction(named: "main", in: module, interner: ctx.interner)
        let parameters = main.body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  ctx.interner.resolve(callee) == "__kk_kparameter_create_typed",
                  arguments.indices.contains(2)
            else { return nil }
            return arguments[2]
        }
        let names = try parameters.map { argument in
            let expression = try #require(module.arena.expr(argument))
            guard case let .stringLiteral(name) = expression else {
                Issue.record("Expected a string literal for KParameter type name")
                return ""
            }
            return ctx.interner.resolve(name)
        }
        #expect(names == [
            "sample.包<in kotlin.String?, out kotlin.Int, *>?",
            "(kotlin.String.(kotlin.Int) -> kotlin.Boolean?)?",
            "sample.Holder<T>",
            "T?",
        ])

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let callExpr = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> (ExprID, ExprID, ExprID)? in
            guard case let .memberCall(receiver, name, _, arguments, _) = expression,
                  ctx.interner.resolve(name) == "call", arguments.count == 2 else { return nil }
            return (ExprID(rawValue: Int32(index)), receiver, arguments[0].expr)
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: callExpr.0))
        #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName == ["kotlin", "reflect", "KCallable", "call"].map(ctx.interner.intern))
        let callableType = try #require(sema.bindings.exprTypes[callExpr.1])
        guard case let .functionType(function) = sema.types.kind(of: callableType) else {
            Issue.record("Expected structural callable reference")
            return
        }
        #expect(function.isCallableReference)
        let boxType = try #require(sema.bindings.exprTypes[callExpr.2])
        let body = try findKIRFunctionBody(named: "reflectiveSnapshot", in: module, interner: ctx.interner)
        let stores = kirCalls(to: .arraySet, in: body, interner: ctx.interner).filter {
            $0.arguments.count == 3 && $0.arguments.last.flatMap(module.arena.exprType) == boxType
        }
        try #require(stores.count == 1)
        let store = try #require(stores.first)
        let saved = store.arguments[2]
        let snapshot = try #require(body[..<store.index].lastIndex {
            if case let .copy(_, to) = $0 { return to == saved }
            return false
        })
        guard case let .copy(storage, _) = body[snapshot] else {
            Issue.record("Expected saved reflective argument")
            return
        }
        #expect(storage != saved)
        #expect(module.arena.exprType(storage) == boxType)
        #expect(body[(snapshot + 1)..<store.index].contains {
            if case let .copy(_, to) = $0 { return to == storage }
            return false
        })
    }

    @Test
    func displayModesPreservePlatformAndIntersectionSpelling() {
        let (sema, symbols, types, interner) = makeSemaModule()
        let platformString = types.make(.stringStruct(.platformType))
        let platformUnit = types.make(.platformUnit)
        let parameter = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: 42), nullability: .nullable)))
        let intersection = types.make(.intersection([parameter, platformString]))
        let kClass = types.make(.kClassType(KClassType(argument: platformString, nullability: .nullable)))
        let function = types.make(.functionType(FunctionType(
            contextReceivers: [platformString, types.intType],
            receiver: types.longType,
            params: [intersection],
            returnType: platformUnit,
            isSuspend: true,
            nullability: .platformType
        )))
        #expect(types.renderDisplayName(of: function, symbols: symbols, interner: interner, reflectionModule: sema)
            == "context(kotlin.String, kotlin.Int) suspend kotlin.Long.(T? & kotlin.String) -> kotlin.Unit!")
        #expect(types.displayName(of: function, symbols: symbols, interner: interner)
            == "context(String!, Int) suspend Long.(T#42? & String!) -> Unit!!")
        #expect(types.renderDisplayName(of: kClass, symbols: symbols, interner: interner, reflectionModule: sema)
            == "kotlin.reflect.KClass<kotlin.String>?")
        #expect(types.displayName(of: kClass, symbols: symbols, interner: interner) == "KClass<String!>?")
    }

    @Test
    func reflectionPreservesDiagnosticFallbackForMissingNominalName() {
        let (sema, symbols, types, interner) = makeSemaModule()
        let missing = types.make(.classType(ClassType(
            classSymbol: SymbolID(rawValue: 42),
            args: [.out(types.intType)],
            nullability: .nullable
        )))
        #expect(types.displayName(of: missing, symbols: symbols, interner: interner) == "Class#42<out Int>?")
        #expect(types.renderDisplayName(of: missing, symbols: symbols, interner: interner, reflectionModule: sema)
            == "Class#42<out Int>?<out kotlin.Int>?")
    }
}

#if canImport(Testing)
@Suite
struct CallableReferenceDescriptionLeanTests {

    @Test
    func leanBoundaryRendersSelectedReferenceDescriptions() {
        let int = "kotlin.Int"
        let string = "kotlin.String"
        let named = "Named"

        // Exercise the generated Lean transport used by LambdaLowerer, without
        // compiling bundled stdlib. An unbound member's callable parameters
        // can include the receiver; the declared signature supplies parameters
        // for rendering and the owner supplies the member prefix.
        #expect(LeanParser.renderFunctionReferenceDescription(
            name: "top",
            targetKind: .other,
            targetIsMemberExtension: false,
            callableType: .init(parameterTypeNames: [int], returnTypeName: int, isSuspend: false),
            signature: .init(receiverTypeName: nil, parameterTypeNames: [int], returnTypeName: int),
            ownerReceiverTypeName: nil,
            innerConstructorOuterTypeName: nil
        ) == "fun top(kotlin.Int): kotlin.Int")
        #expect(LeanParser.renderFunctionReferenceDescription(
            name: "method",
            targetKind: .other,
            targetIsMemberExtension: false,
            callableType: .init(parameterTypeNames: [named, int], returnTypeName: int, isSuspend: false),
            signature: .init(receiverTypeName: nil, parameterTypeNames: [int], returnTypeName: int),
            ownerReceiverTypeName: named,
            innerConstructorOuterTypeName: nil
        ) == "fun Named.method(kotlin.Int): kotlin.Int")
        #expect(LeanParser.renderFunctionReferenceDescription(
            name: "<init>",
            targetKind: .constructor,
            targetIsMemberExtension: false,
            callableType: .init(parameterTypeNames: [int, string], returnTypeName: named, isSuspend: false),
            signature: .init(receiverTypeName: nil, parameterTypeNames: [int, string], returnTypeName: named),
            ownerReceiverTypeName: named,
            innerConstructorOuterTypeName: nil
        ) == "fun `<init>`(kotlin.Int, kotlin.String): Named")

        #expect(LeanParser.renderPropertyReferenceDescription(
            memberName: "value", isMutable: false, returnTypeName: int,
            hasPropertySymbol: true, ownerKind: .class, ownerQualifiedName: named,
            extensionReceiverTypeName: nil
        ) == "val Named.value: kotlin.Int")
        #expect(LeanParser.renderPropertyReferenceDescription(
            memberName: "mutable", isMutable: true, returnTypeName: string,
            hasPropertySymbol: true, ownerKind: .class, ownerQualifiedName: named,
            extensionReceiverTypeName: nil
        ) == "var Named.mutable: kotlin.String")
        #expect(LeanParser.renderPropertyReferenceDescription(
            memberName: "topMutable", isMutable: true, returnTypeName: int,
            hasPropertySymbol: true, ownerKind: .none, ownerQualifiedName: "",
            extensionReceiverTypeName: nil
        ) == "var topMutable: kotlin.Int")
        #expect(LeanParser.renderPropertyReferenceDescription(
            memberName: "extVal", isMutable: false, returnTypeName: int,
            hasPropertySymbol: true, ownerKind: .none, ownerQualifiedName: "",
            extensionReceiverTypeName: string
        ) == "val kotlin.String.extVal: kotlin.Int")
    }

    @Test
    func compiledKIREmitsLeanSelectedReferenceDescriptions() throws {
        let ctx = try kirContext(from: """
        class Named(val value: Int, var mutable: String) {
            fun method(x: Int): Int = x
        }
        var topMutable: Int = 7
        val String.extVal: Int get() = length
        fun top(x: Int): Int = x
        fun main() {
            val functionRef = ::top
            val memberRef = Named::method
            val constructorRef = ::Named
            val propertyRef = Named::value
            val mutableRef = Named::mutable
            val topPropertyRef = ::topMutable
            val extensionRef = String::extVal
        }
        """, includeStdlib: true)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let descriptions = kirCalls(to: .functionSetDescription, in: body, interner: ctx.interner).compactMap { call -> String? in
            guard call.arguments.count == 3,
                  case let .stringLiteral(text) = module.arena.expr(call.arguments[1])
            else { return nil }
            return ctx.interner.resolve(text)
        }
        let tags = kirCalls(to: .callableRefTagKfunction, in: body, interner: ctx.interner)
        #expect(!tags.isEmpty)
        for tag in tags {
            #expect(tag.arguments.count == 5)
            for argument in tag.arguments.suffix(2) {
                guard case let .intLiteral(value) = module.arena.expr(argument) else {
                    Issue.record("Expected integer arity/flags metadata")
                    continue
                }
                #expect(body.prefix(tag.index).contains {
                    if case let .constValue(id, .intLiteral(literal)) = $0 { return id == argument && literal == value }
                    return false
                })
            }
        }

        #expect(descriptions.contains("fun top(kotlin.Int): kotlin.Int"))
        #expect(descriptions.contains("fun Named.method(kotlin.Int): kotlin.Int"))
        #expect(descriptions.contains("fun `<init>`(kotlin.Int, kotlin.String): Named"))
        #expect(descriptions.contains("val Named.value: kotlin.Int"))
        #expect(descriptions.contains("var Named.mutable: kotlin.String"))
        #expect(descriptions.contains("var topMutable: kotlin.Int"))
        #expect(descriptions.contains("val kotlin.String.extVal: kotlin.Int"))
    }
}
#endif

@Suite
struct CallableReferenceThunkConstructionTests {
    @Test(arguments: [false, true])
    func unresolvedCallableThunksPreserveReturnShapeAndIgnoreHOFClosureParameter(hof: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let intType = fixture.types.intType
        let returns = [fixture.types.unitType, fixture.types.nothingType, fixture.types.nullableNothingType, intType]
        for returnType in returns {
            let callableType = fixture.types.make(.functionType(FunctionType(
                params: [intType], returnType: returnType, isSuspend: false, nullability: .nonNull
            )))
            let name = fixture.interner.intern("missing")
            let expression = appendTypedExpr(
                .callableRef(receiver: nil, member: name, range: makeRange()), type: callableType, fixture: fixture
            )
            if hof { fixture.bindings.markCollectionHOFLambdaExpr(expression) }
            var body = KIRLoweringEmitContext()
            _ = fixture.driver.lambdaLowerer.lowerCallableRefExpr(
                expression, receiverExpr: nil, memberName: name,
                shared: fixture.makeShared(), emit: &body
            )
            let symbol = fixture.driver.ctx.syntheticLambdaSymbol(for: expression)
            let thunk = try #require(fixture.kirArena.function(for: symbol))
            #expect(thunk.params.count == 1)
            #expect(thunk.params.first?.type == intType)
            #expect(thunk.returnType == returnType)
            #expect(!thunk.isSuspend && !thunk.isInline)
            if returnType == fixture.types.unitType || returnType == fixture.types.nothingType {
                #expect(thunk.body == [.beginBlock, .returnUnit, .endBlock])
            } else {
                try #require(thunk.body.count == 4)
                guard case let .constValue(result, value) = thunk.body[1] else {
                    Issue.record("missing fallback constant")
                    continue
                }
                #expect(value == (returnType == fixture.types.nullableNothingType ? .null : .intLiteral(0)))
                #expect(fixture.kirArena.exprType(result) == returnType)
                #expect(thunk.body == [.beginBlock, .constValue(result: result, value: value), .returnValue(result), .endBlock])
            }
        }
    }

    @Test(arguments: [false, true])
    func funInterfaceConstructorMissingSAMBindingDoesNotPublishPartialThunk(hof: Bool) {
        let fixture = makeKIRDirectLoweringFixture()
        let interfaceSymbol = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["Fixture"], flags: [.funInterface])
        let interfaceType = fixture.types.make(.classType(ClassType(
            classSymbol: interfaceSymbol, args: [], nullability: .nonNull
        )))
        let samFunction = FunctionType(params: [], returnType: fixture.types.intType)
        let samType = fixture.types.make(.functionType(samFunction))
        let callableType = fixture.types.make(.functionType(FunctionType(
            params: [samType], returnType: interfaceType
        )))
        let name = fixture.interner.intern("Fixture")
        let expression = appendTypedExpr(
            .callableRef(receiver: nil, member: name, range: makeRange()), type: callableType, fixture: fixture
        )
        if hof { fixture.bindings.markCollectionHOFLambdaExpr(expression) }
        let shared = fixture.makeShared()
        let previous = fixture.kirArena.appendTemporary()
        var instructions: [KIRInstruction] = []
        let result = fixture.driver.lambdaLowerer.lowerFunInterfaceConstructorCallableReference(
            expression, memberName: name, interfaceSymbol: interfaceSymbol,
            interfaceType: interfaceType, samFunctionType: samFunction, boundType: callableType,
            ast: shared.ast, sema: shared.sema, arena: shared.arena,
            interner: shared.interner, instructions: &instructions
        )
        #expect(result == nil)
        #expect(instructions.isEmpty)
        #expect(fixture.kirArena.declarations.isEmpty)
        // Only the attempted value parameter expression was appended.
        let next = fixture.kirArena.appendTemporary()
        #expect(next.rawValue == previous.rawValue + 2)
    }
}
