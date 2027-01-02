#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    @Test func testImplicitExtensionPropertySelectsCompatibleReceiver() throws {
        let ctx = try kirContext(from: """
        package test

        class Other
        interface Sender { val raw: Boolean }
        class Producer(override val raw: Boolean) : Sender

        val Other.closed: Boolean
            get() = false
        val Sender.closed: Boolean
            get() = raw

        fun Producer.inspect(): Boolean = closed
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let properties = sema.symbols.lookupAll(fqName: [ctx.interner.intern("test"), ctx.interner.intern("closed")])
        let senderProperty = try #require(properties.first { symbol in
            guard let receiver = sema.symbols.extensionPropertyReceiverType(for: symbol),
                  case let .classType(classType) = sema.types.kind(of: receiver)
            else { return false }
            return sema.symbols.symbol(classType.classSymbol)?.name == ctx.interner.intern("Sender")
        })
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: senderProperty))
        let inspect = try #require(findAllKIRFunctions(in: module).first {
            $0.name == ctx.interner.intern("inspect")
        })
        #expect(inspect.body.contains { instruction in
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction else { return false }
            return symbol == getter && arguments.count == 1
        })
        #expect(!inspect.body.contains { instruction in
            guard case let .loadGlobal(_, symbol) = instruction else { return false }
            return properties.contains(symbol)
        })
    }

    @Test func testExtensionPropertySiblingReferenceDispatchesToGetterOnImplicitReceiver() throws {
        let source = """
        package test

        class Box(val raw: Int)

        val Box.id: Int
            get() = raw

        val Box.label: String
            get() = "box $id"

        fun Box.describe(): String = "desc $label"
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let interner = ctx.interner
        let functions = findAllKIRFunctions(in: module)
        let package = [interner.intern("test")]

        func extensionProperty(named name: String) throws -> (property: SymbolID, getter: SymbolID) {
            let propName = interner.intern(name)
            let property = try #require(
                sema.symbols.lookupAll(fqName: package + [propName]).first(where: {
                    sema.symbols.symbol($0)?.kind == .property
                }),
                "extension property \(name) not found"
            )
            let getter = try #require(
                sema.symbols.extensionPropertyGetterAccessor(for: property),
                "extension property \(name) has no registered getter"
            )
            return (property, getter)
        }

        func functionBody(of symbol: SymbolID, named debugName: String) throws -> [KIRInstruction] {
            try #require(
                functions.first(where: { $0.symbol == symbol }),
                "KIR body for \(debugName) not found"
            ).body
        }

        func expectGetterCall(
            in body: [KIRInstruction],
            to getter: SymbolID,
            insteadOf property: SymbolID,
            context: String
        ) {
            #expect(
                body.contains { instruction in
                    guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction else {
                        return false
                    }
                    return symbol == getter && arguments.count == 1
                },
                "\(context) should call the sibling property's getter on the implicit receiver"
            )
            #expect(
                !body.contains { instruction in
                    guard case let .loadGlobal(_, symbol) = instruction else { return false }
                    return symbol == property
                },
                "\(context) must not loadGlobal the extension property symbol"
            )
        }

        let idProp = try extensionProperty(named: "id")
        let labelProp = try extensionProperty(named: "label")

        let labelGetterBody = try functionBody(of: labelProp.getter, named: "label$get")
        expectGetterCall(
            in: labelGetterBody,
            to: idProp.getter,
            insteadOf: idProp.property,
            context: "label getter's `id` read"
        )

        let describeSymbol = try #require(
            sema.symbols.lookupAll(fqName: package + [interner.intern("describe")]).first(where: {
                sema.symbols.symbol($0)?.kind == .function
            }),
            "Box.describe symbol not found"
        )
        let describeBody = try functionBody(of: describeSymbol, named: "describe")
        expectGetterCall(
            in: describeBody,
            to: labelProp.getter,
            insteadOf: labelProp.property,
            context: "describe's `label` read"
        )
    }

    @Test func testExtensionPropertyInsideReceiverLambdaCallsGetterOnCapturedReceiver() throws {
        let ctx = try kirContext(from: """
        package test

        class URLBuilder(var encodedUser: String = "", var encodedPassword: String = "")

        val URLBuilder.encodedUserAndPassword: String
            get() = buildString {
                append(encodedUser)
            }

        val URLBuilder.authority: String
            get() = buildString {
                append(encodedUserAndPassword)
                append(encodedUser)
            }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let urlBuilder = try #require(ctx.symbol("test.URLBuilder"))
        let property = try #require(
            sema.symbols.lookupAll(fqName: [
                ctx.interner.intern("test"), ctx.interner.intern("encodedUserAndPassword"),
            ]).first(where: { sema.symbols.symbol($0)?.kind == .property }),
            "encodedUserAndPassword extension property not found"
        )
        let getter = try #require(
            sema.symbols.extensionPropertyGetterAccessor(for: property),
            "encodedUserAndPassword has no registered getter"
        )
        let lambdas = try findKIRLambdaFunctions(in: ctx).filter { function in
            function.body.contains { instruction in
                guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction else { return false }
                return symbol == getter
            }
        }
        #expect(
            lambdas.count == 1,
            "Only authority's buildString lambda must invoke the sibling extension getter"
        )
        let lambda = try #require(lambdas.first)
        #expect(
            lambda.params.contains { parameter in
                guard case let .classType(type) = sema.types.kind(of: parameter.type) else {
                    return false
                }
                return type.classSymbol == urlBuilder
            },
            "The receiver lambda must capture the enclosing URLBuilder receiver"
        )
        #expect(
            lambda.body.contains { instruction in
                guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                      symbol == getter, arguments.count == 1,
                      let receiverType = module.arena.exprType(arguments[0]),
                      case let .classType(type) = sema.types.kind(of: receiverType)
                else { return false }
                return type.classSymbol == urlBuilder
            },
            "The sibling getter must be called on the captured URLBuilder receiver"
        )
        #expect(
            !lambda.body.contains { instruction in
                guard case let .loadGlobal(_, symbol) = instruction else { return false }
                return symbol == property
            },
            "The extension property must not be read through loadGlobal"
        )
    }

    @Test func testNestedReceiverLambdasTransitivelyCaptureOuterExtensionReceiver() throws {
        let ctx = try kirContext(from: """
        package test

        class Outer(val tag: String)

        val Outer.other: String
            get() = "other-" + tag

        fun Outer.nested(): String = with(StringBuilder()) {
            buildString {
                append(other)
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let outer = try #require(ctx.symbol("test.Outer"))
        let property = try #require(
            sema.symbols.lookupAll(fqName: [
                ctx.interner.intern("test"), ctx.interner.intern("other"),
            ]).first(where: { sema.symbols.symbol($0)?.kind == .property }),
            "other extension property not found"
        )
        let getter = try #require(
            sema.symbols.extensionPropertyGetterAccessor(for: property),
            "other has no registered getter"
        )
        let lambdas = try findKIRLambdaFunctions(in: ctx).filter { function in
            function.body.contains { instruction in
                guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction else { return false }
                return symbol == getter
            }
        }
        #expect(
            lambdas.count == 1,
            "Only the innermost buildString lambda must invoke the extension getter"
        )
        let lambda = try #require(lambdas.first)
        #expect(
            lambda.params.contains { parameter in
                guard case let .classType(type) = sema.types.kind(of: parameter.type) else {
                    return false
                }
                return type.classSymbol == outer
            },
            "The innermost lambda must transitively capture the Outer receiver"
        )
        #expect(
            lambda.body.contains { instruction in
                guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                      symbol == getter, arguments.count == 1,
                      let receiverType = module.arena.exprType(arguments[0]),
                      case let .classType(type) = sema.types.kind(of: receiverType)
                else { return false }
                return type.classSymbol == outer
            },
            "The extension getter must be called on the captured Outer receiver"
        )
        #expect(
            !lambda.body.contains { instruction in
                guard case let .loadGlobal(_, symbol) = instruction else { return false }
                return symbol == property
            },
            "The extension property must not be read through loadGlobal"
        )
    }
}

extension BuildKIRRegressionTests {
    @Test func testBuildKIRUsesPrimitiveContainsExtensionInWhenCondition() throws {
        let source = """
        operator fun Int.contains(value: Int): Boolean = this == 2 && value == 1
        fun matchIn(): Int = when (1) { in 2 -> 1; else -> 0 }
        fun matchNotIn(): Int = when (1) { !in 3 -> 1; else -> 0 }
        """
        let ctx = try kirContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let module = try #require(ctx.kir)
        for functionName in ["matchIn", "matchNotIn"] {
            let whenID = try #require(topLevelExpressionBodyExprID(
                named: functionName,
                ast: ast,
                interner: ctx.interner
            ))
            guard case let .whenExpr(_, branches, _, _) = ast.arena.expr(whenID),
                  let conditionID = branches.first?.conditions.first
            else {
                Issue.record("Expected \(functionName) to contain an in/not-in condition.")
                continue
            }
            let chosenCallee = try #require(sema.bindings.callBindings[conditionID]?.chosenCallee)
            let signature = try #require(sema.symbols.functionSignature(for: chosenCallee))
            #expect(signature.receiverType != nil, "Expected the scoped Int.contains extension to be bound.")

            let body = try findKIRFunctionBody(named: functionName, in: module, interner: ctx.interner)
            #expect(body.contains { instruction in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                return symbol == chosenCallee
            }, "Expected \(functionName) to call its resolved Int.contains extension.")
            #expect(!extractCallees(from: body, interner: ctx.interner).contains(runtimeCallee(.opContains)))
        }
    }

    @Test(arguments: ["plus", "times", "div", "rem"])
    func testBuildKIRUsesCharArithmeticExtensionForExplicitCall(name: String) throws {
        let rhsType = name == "plus" ? "Char" : "Int"
        let source = """
        operator fun Char.\(name)(other: \(rhsType)): Int = this.code + 7
        fun useMemberCall(c: Char, other: \(rhsType)): Int = c.\(name)(other)
        """
        let ctx = try semaContext(from: source, includeStdlib: true, checkBundledBodies: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let exprID = try #require(topLevelExpressionBodyExprID(named: "useMemberCall", ast: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBindings[exprID]?.chosenCallee)
        try BuildKIRPhase().run(ctx)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "useMemberCall", in: module, interner: ctx.interner)
        #expect(body.contains { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
            return symbol == chosen
        })
        #expect(!body.contains { instruction in
            if case .binary = instruction { return true }
            return false
        })
    }

    @Test(arguments: [
        "private fun Long.floorDiv(value: Int): Int = value + 100\nfun useMemberCall(n: Long, d: Int): Int = n.floorDiv(d)",
        "private fun Int.mod(value: Int): Int = value + 80\nfun useMemberCall(n: Int, d: Int): Int = n.mod(d)",
        "class Holder {\n    fun Long.mod(value: Int): Int = value + 40\n    fun useMemberCall(n: Long, d: Int): Int = n.mod(d)\n}",
    ])
    func testBuildKIRUsesUserNumericExtensionOverFloorIntrinsic(source: String) throws {
        let ctx = try semaContext(from: source, includeStdlib: true, checkBundledBodies: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        try BuildKIRPhase().run(ctx)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "useMemberCall", in: module, interner: ctx.interner)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let memberName = source.contains("floorDiv") ? "floorDiv" : "mod"
        let isMemberExtension = source.hasPrefix("class Holder")
        let expectedReceiver = source.contains("Long.") ? sema.types.longType : sema.types.intType
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let expression = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(expression, in: ctx),
                  case let .memberCall(_, callee, _, arguments, _) = ast.arena.expr(expression),
                  ctx.interner.resolve(callee) == memberName, arguments.count == 1
            else { return nil }
            return expression
        }
        try #require(calls.count == 1)
        let expression = try #require(calls.first)
        let binding = try #require(sema.bindings.callBinding(for: expression))
        let selected = binding.chosenCallee
        let declaration = try #require(sema.symbols.symbol(selected))
        let signature = try #require(sema.symbols.functionSignature(for: selected))
        #expect(declaration.fqName.map(ctx.interner.resolve) == (isMemberExtension ? ["Holder", memberName] : [memberName]))
        #expect(sema.symbols.isSourceBackedSymbol(selected))
        #expect(!sema.symbols.isSyntheticStubSymbol(selected))
        #expect(signature.receiverType == expectedReceiver)
        #expect(signature.parameterTypes == [sema.types.intType])
        #expect(signature.returnType == sema.types.intType)
        #expect(binding.parameterMapping == [0: 0])
        let selectedCalls = body.filter { instruction in
            guard case let .call(symbol, _, arguments, result, _, _, _, _) = instruction else { return false }
            return symbol == selected && arguments.count == (isMemberExtension ? 3 : 2) && result != nil
        }
        #expect(selectedCalls.count == 1)

        let callees = Set(extractCallees(from: body, interner: ctx.interner))
        #expect(!callees.isDisjoint(with: ["floorDiv", "mod"]), "Expected a call to the user extension, got \(callees)")
        #expect(callees.isDisjoint(with: ["kk_op_floor_div", "kk_op_floor_mod", "kk_op_lfloor_mod"]))
    }

    @Test
    func explicitCharPlusStringDoesNotLeaveUnresolvedPlusCall() throws {
        let ctx = try semaContext(from: "fun useMemberCall(c: Char, s: String): String = c.plus(s)", includeStdlib: true, checkBundledBodies: true)
        try BuildKIRPhase().run(ctx)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "useMemberCall", in: module, interner: ctx.interner)
        let sema = try #require(ctx.sema)
        let plusCalls = body.compactMap { instruction -> SymbolID?? in
            guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction,
                  ctx.interner.resolve(callee) == "plus"
            else { return nil }
            return .some(symbol)
        }
        #expect(plusCalls.count == 1)
        let selected = try #require(plusCalls.first.flatMap { $0 })
        let fqName = try #require(sema.symbols.symbol(selected)).fqName.map { ctx.interner.resolve($0) }
        #expect(fqName == ["kotlin", "text", "plus"])
        let signature = try #require(sema.symbols.functionSignature(for: selected))
        #expect(signature.receiverType == sema.types.charType)
        #expect(signature.parameterTypes == [sema.types.stringType])
    }

    @Test func testBuildKIRUsesExtensionOperatorSymbolForPrimitiveReceiverBinaryTimesExpression() throws {
        let source = """
        class Vec {
            operator fun times(k: Int): Vec = this
        }
        operator fun Int.times(v: Vec): Vec = v
        fun useOperator(n: Int, a: Vec): Vec = n * a
        """
        let ctx = try semaContext(from: source, includeStdlib: true, checkBundledBodies: true)

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)

        let operatorExprID = try #require(topLevelExpressionBodyExprID(
            named: "useOperator",
            ast: ast,
            interner: ctx.interner
        ))
        guard let operatorExpr = ast.arena.expr(operatorExprID),
              case let .binary(op, _, _, _) = operatorExpr
        else {
            Issue.record("Expected useOperator body to be a binary expression.")
            return
        }
        #expect(op == .multiply)
        let resolvedBinding = try #require(sema.bindings.callBindings[operatorExprID])
        let chosenSymbol = resolvedBinding.chosenCallee
        let chosenSemanticSymbol = try #require(sema.symbols.symbol(chosenSymbol))
        #expect(chosenSemanticSymbol.name == ctx.interner.intern(BinaryOp.multiply.kotlinFunctionName))
        let signature = try #require(sema.symbols.functionSignature(for: chosenSymbol))
        #expect(signature.receiverType != nil)

        try BuildKIRPhase().run(ctx)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "useOperator", in: module, interner: ctx.interner)

        #expect(body.contains { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
            return symbol == chosenSymbol
        })
        #expect(!extractCallees(from: body, interner: ctx.interner).contains(runtimeCallee(.opMul)))
    }

    @Test func testBuildKIRUsesExtensionOperatorSymbolForPrimitiveReceiverMemberCallTimesExpression() throws {
        let source = """
        class Vec {
            operator fun times(k: Int): Vec = this
        }
        operator fun Int.times(v: Vec): Vec = v
        fun useMemberCall(n: Int, a: Vec): Vec = n.times(a)
        """
        let ctx = try semaContext(from: source, includeStdlib: true, checkBundledBodies: true)

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)

        let memberExprID = try #require(topLevelExpressionBodyExprID(
            named: "useMemberCall",
            ast: ast,
            interner: ctx.interner
        ))
        guard let memberExpr = ast.arena.expr(memberExprID),
              case .memberCall = memberExpr
        else {
            Issue.record("Expected useMemberCall body to be a member call expression.")
            return
        }
        let resolvedBinding = try #require(sema.bindings.callBindings[memberExprID])
        let chosenSymbol = resolvedBinding.chosenCallee
        let chosenSemanticSymbol = try #require(sema.symbols.symbol(chosenSymbol))
        #expect(chosenSemanticSymbol.name == ctx.interner.intern(BinaryOp.multiply.kotlinFunctionName))
        let signature = try #require(sema.symbols.functionSignature(for: chosenSymbol))
        #expect(signature.receiverType != nil)

        try BuildKIRPhase().run(ctx)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "useMemberCall", in: module, interner: ctx.interner)

        #expect(body.contains { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
            return symbol == chosenSymbol
        })
        #expect(!extractCallees(from: body, interner: ctx.interner).contains(runtimeCallee(.opMul)))
    }

    @Test func testBuildKIRUsesExtensionOperatorSymbolForPrimitiveReceiverBinaryPlusStringExpression() throws {
        let source = """
        operator fun Int.plus(s: String): String = "$this+$s"
        fun useOperator(n: Int, s: String): String = n + s
        """
        let ctx = try semaContext(from: source, includeStdlib: true, checkBundledBodies: true)

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)

        let operatorExprID = try #require(topLevelExpressionBodyExprID(
            named: "useOperator",
            ast: ast,
            interner: ctx.interner
        ))
        guard let operatorExpr = ast.arena.expr(operatorExprID),
              case let .binary(op, _, _, _) = operatorExpr
        else {
            Issue.record("Expected useOperator body to be a binary expression.")
            return
        }
        #expect(op == .add)
        let resolvedBinding = try #require(sema.bindings.callBindings[operatorExprID])
        let chosenSymbol = resolvedBinding.chosenCallee
        let chosenSemanticSymbol = try #require(sema.symbols.symbol(chosenSymbol))
        #expect(chosenSemanticSymbol.name == KnownCompilerNames(interner: ctx.interner).plus)
        let signature = try #require(sema.symbols.functionSignature(for: chosenSymbol))
        #expect(signature.receiverType != nil)

        try BuildKIRPhase().run(ctx)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "useOperator", in: module, interner: ctx.interner)

        #expect(body.contains { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
            return symbol == chosenSymbol
        })
        #expect(!extractCallees(from: body, interner: ctx.interner).contains(runtimeCallee(.stringConcatFlat)))
    }

    @Test func testCoroutineContextLookalikeUsesOwnMembersAndOperator() throws {
        let source = """
        package kotlinx.coroutines.demo

        class CoroutineContext(val label: String) {
            fun cancel(): String = "custom:" + label
            operator fun plus(other: CoroutineContext): CoroutineContext =
                CoroutineContext(label + other.label)
        }
        fun ordinary(context: CoroutineContext): String = context.cancel()
        fun safe(context: CoroutineContext?): String? = context?.cancel()
        fun combine(left: CoroutineContext, right: CoroutineContext): CoroutineContext = left + right
        fun actual(left: kotlin.coroutines.CoroutineContext,
                   right: kotlin.coroutines.CoroutineContext): kotlin.coroutines.CoroutineContext =
            left + right
        """
        // The real bundled declaration must coexist with the user lookalike.
        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let interner = ctx.interner
        let owner = ["kotlinx", "coroutines", "demo", "CoroutineContext"].map(interner.intern)
        let cancel = try #require(sema.symbols.lookup(fqName: owner + [interner.intern("cancel")]))
        let plus = try #require(sema.symbols.lookup(fqName: owner + [interner.intern("plus")]))
        for (name, selected) in [("ordinary", cancel), ("safe", cancel), ("combine", plus)] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: interner)
            #expect(body.contains { instruction in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                return symbol == selected
            }, "\(name) must call the user's selected declaration")
        }
    }

}
#endif
