@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct KClassNominalConstraintTests {
    @Test
    func declaredNominalImplementationsParticipateInInvariantInference() throws {
        let context = try semaContext(from: """
        import kotlin.reflect.KClass
        open class Delegated<T : Any>(base: KClass<T>) : KClass<T> by base
        class StringImpl : Delegated<String>(String::class)
        class Box<T>
        class NestedImpl(base: KClass<Box<out Any>>) : Delegated<Box<out Any>>(base)
        fun <T : Any> identify(x: KClass<T>): KClass<T> = x
        fun <T : Any> nullableIdentify(x: KClass<T>?): KClass<T>? = x
        fun inferred(x: StringImpl): KClass<String> = identify(x)
        fun inferredNoContext(x: StringImpl) = identify(x)
        fun explicit(x: StringImpl): KClass<String> = identify<String>(x)
        fun direct(x: Delegated<String>): KClass<String> = identify(x)
        fun nullable(x: StringImpl?): KClass<String>? = nullableIdentify(x)
        fun nested(x: NestedImpl): KClass<Box<out Any>> = identify(x)
        fun literal(): KClass<String> = identify(String::class)
        fun canonical(x: KClass<String>): KClass<String> = identify(x)
        fun canonicalProjected(x: KClass<out Any>): KClass<out Any> = identify(x)
        fun canonicalStar(x: KClass<*>): KClass<*> = identify(x)
        open class Base<T>(val item: T)
        class Child : Base<String>("x")
        fun <T> ordinary(x: Base<T>): T = x.item
        fun ordinaryControl(x: Child): String = ordinary(x)
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let types = sema.types
        let identify = try #require(sema.symbols.lookup(fqName: [context.interner.intern("identify")]))
        let nullableIdentify = try #require(sema.symbols.lookup(fqName: [context.interner.intern("nullableIdentify")]))
        let bindings = sema.bindings.callBindings.values.filter { $0.chosenCallee == identify }
        #expect(bindings.count == 9)
        #expect(bindings.filter { $0.substitutedTypeArguments == [types.stringType] }.count == 6)
        // String::class retains its nominal declaration target, but its KClass
        // argument and the enclosing identify substitution use canonical String.
        let stringClass = try #require(types.stringClassSymbol)
        let nominalString = types.make(.classType(ClassType(classSymbol: stringClass, args: [])))
        let ast = try #require(context.ast)
        let literalCalls = ast.arena.exprs.indices.compactMap { index -> (ExprID, ExprID)? in
            let call = ExprID(rawValue: Int32(index))
            guard sema.bindings.callBinding(for: call)?.chosenCallee == identify,
                  case let .call(_, _, arguments, _) = ast.arena.expr(call),
                  arguments.count == 1,
                  let literal = arguments.first?.expr,
                  sema.bindings.classRefTargetType(for: literal) != nil
            else { return nil }
            return (call, literal)
        }
        #expect(literalCalls.count == 1)
        let (literalCall, literal) = try #require(literalCalls.first)
        #expect(sema.bindings.classRefTargetType(for: literal) == nominalString)
        #expect(!sema.bindings.boundClassRefExprs.contains(literal))
        #expect(sema.bindings.exprType(for: literal) == types.makeKClassType(argument: types.stringType))
        #expect(sema.bindings.callBinding(for: literalCall)?.substitutedTypeArguments == [types.stringType])
        let captures = bindings.compactMap { binding -> CapturedTypeBounds? in
            guard let argument = binding.substitutedTypeArguments.first,
                  case let .typeParam(parameter) = types.kind(of: argument)
            else { return nil }
            return parameter.capture
        }
        #expect(captures.count == 2)
        #expect(Set(captures.map(\.identity)).count == 2)
        #expect(captures.allSatisfy {
            $0.lower == types.nothingType && $0.upper == types.anyType && $0.writeForbidden
        })
        #expect(sema.bindings.callBindings.values.contains {
            $0.chosenCallee == nullableIdentify && $0.substitutedTypeArguments == [types.stringType]
        })
        let box = try #require(sema.symbols.lookup(fqName: [context.interner.intern("Box")]))
        let projectedBox = types.make(.classType(ClassType(classSymbol: box, args: [.out(types.anyType)])))
        #expect(bindings.filter { $0.substitutedTypeArguments == [projectedBox] }.count == 1)
    }

    @Test
    func incompatibleNominalArgumentsAndBoundsRemainRejected() throws {
        let context = try semaContext(from: """
        import kotlin.reflect.KClass
        open class Delegated<T : Any>(base: KClass<T>) : KClass<T> by base
        class StringImpl : Delegated<String>(String::class)
        class Box<T>
        class NestedImpl(base: KClass<Box<out Any>>) : Delegated<Box<out Any>>(base)
        fun <T : Any> identify(x: KClass<T>): KClass<T> = x
        fun <T : Number> numeric(x: KClass<T>): KClass<T> = x
        fun wrong(x: StringImpl) = identify<Int>(x)
        fun mismatch(x: StringImpl): KClass<Any> = identify(x)
        fun nullable(x: StringImpl?) = identify(x)
        fun bound(x: StringImpl) = numeric(x)
        fun unrelated(x: Any) = identify(x)
        fun capturedWrong(x: Delegated<*>) = identify<String>(x)
        fun projectedOutWrong(x: Delegated<out Any>) = identify<Any>(x)
        fun projectedInWrong(x: Delegated<in String>) = identify<String>(x)
        fun nestedWrong(x: NestedImpl) = identify<Box<Any>>(x)
        """, expecting: [
            .error("KSWIFTK-TYPE-0001", containing: "Type constraint is not satisfied", count: 2),
            .error("KSWIFTK-SEMA-0469", containing: "Return type mismatch"),
            .error("KSWIFTK-SEMA-0473", containing: "Argument type mismatch", count: 5),
            .error("KSWIFTK-SEMA-BOUND", containing: "Type argument does not satisfy upper bound constraint")
        ], includeStdlib: false)
        #expect(context.errorDiagnostics.count == 9)
    }
}

@Suite
struct KClassNominalSubtypeTests {
    @Test
    func declaredImplementationsLiftToTheCanonicalKClassType() throws {
        let context = try semaContext(from: """
        import kotlin.reflect.KClass
        open class Delegated<T : Any>(base: KClass<T>) : KClass<T> by base
        class StringImpl : Delegated<String>(String::class)
        class Box<T>
        class NestedProjected(base: KClass<Box<out Any>>) : Delegated<Box<out Any>>(base)
        class NestedImpl(base: KClass<List<String>>) : Delegated<List<String>>(base)
        fun direct(x: Delegated<String>): KClass<String> = x
        fun transitive(x: StringImpl): KClass<String> = x
        fun nullable(x: StringImpl?): KClass<String>? = x
        fun projected(x: StringImpl): KClass<out Any> = x
        fun starred(x: StringImpl): KClass<*> = x
        fun projectedSource(x: Delegated<out String>): KClass<out Any> = x
        fun starSource(x: Delegated<*>): KClass<*> = x
        fun nested(x: NestedImpl): KClass<List<String>> = x
        fun nestedProjected(x: NestedProjected): KClass<Box<out Any>> = x
        fun genericNestedProjected(x: Delegated<Box<out Any>>): KClass<Box<out Any>> = x
        fun consume(x: KClass<String>): KClass<String> = x
        fun call(x: StringImpl): KClass<String> = consume(x)
        fun literal(): KClass<String> = String::class
        open class Base<T>(val item: T)
        class Child : Base<String>("x")
        fun ordinary(x: Child): Base<String> = x
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let types = sema.types
        let implementation = try #require(sema.symbols.lookup(fqName: [context.interner.intern("StringImpl")]))
        let kClass = try #require(types.kClassInterfaceSymbol)
        let left = ClassType(classSymbol: implementation, args: [], nullability: .nonNull)
        let leftType = types.make(.classType(left))
        let canonical = types.makeKClassType(argument: types.stringType)
        let nominal = types.make(.classType(ClassType(classSymbol: kClass, args: [.invariant(types.stringType)])))
        #expect(types.liftedNominalSupertypeArgs(from: left, to: kClass) == [.invariant(types.stringType)])
        #expect(types.isSubtype(leftType, nominal))
        #expect(types.isSubtype(leftType, canonical))
        #expect(!types.isSubtype(canonical, leftType))
        #expect(!types.isSubtype(leftType, types.makeKClassType(argument: types.anyType)))
        #expect(types.isSubtype(types.makeNullable(leftType), types.makeNullable(canonical)))
        #expect(!types.isSubtype(types.makeNullable(leftType), canonical))
        let consume = try #require(sema.symbols.lookup(fqName: [context.interner.intern("consume")]))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == consume })
    }

    @Test
    func wrongArgumentsAndNullableOrUnrelatedNominalTypesRemainRejected() throws {
        let context = try semaContext(from: """
        import kotlin.reflect.KClass
        open class Delegated<T : Any>(base: KClass<T>) : KClass<T> by base
        class StringImpl : Delegated<String>(String::class)
        class Box<T>
        class NestedProjected(base: KClass<Box<out Any>>) : Delegated<Box<out Any>>(base)
        fun wrong(x: StringImpl): KClass<Int> = x
        fun invariant(x: StringImpl): KClass<Any> = x
        fun wrongNullable(x: StringImpl?): KClass<String> = x
        fun wrongReverse(x: KClass<String>): StringImpl = x
        fun unrelated(x: Any): KClass<String> = x
        fun projectedWrong(x: Delegated<*>): KClass<String> = x
        fun projectedOutWrong(x: Delegated<out Any>): KClass<Any> = x
        fun projectedInWrong(x: Delegated<in String>): KClass<String> = x
        fun nestedWrong(x: NestedProjected): KClass<Box<Any>> = x
        fun genericNestedWrong(x: Delegated<Box<out Any>>): KClass<Box<Any>> = x
        """, expecting: [.error("KSWIFTK-SEMA-0469", containing: "Return type mismatch", count: 10)], includeStdlib: false)
        #expect(context.errorDiagnostics.map(\.code) == Array(repeating: "KSWIFTK-SEMA-0469", count: 10))
    }
}

@Suite
struct ArrayClassReferenceTests {
    private let classifiers = """
    package kotlin
    class Array<T>
    class List<T>
    class Pair<A, B>
    class Plain
    """

    @Test(arguments: [
        "Array<Int>", "kotlin.Array<String>", "Array<Array<String>>", "Array<out Int>", "Array<Int?>",
        "Array<Array<in Plain?>>", "Array<Array<String>?>", "Array<Unit>",
    ])
    func concreteArrayClassLiteralResolves(receiver: String) throws {
        let ctx = try semaContext(from: classifiers + "\nfun literal() = \(receiver)::class", includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let ref = try #require(firstExprID(in: ast) { id, expr in
            guard isUserSourceExpr(id, in: ctx), case .callableRef = expr else { return false }
            return true
        })
        let target = try #require(sema.bindings.classRefTargetType(for: ref))
        let owner = try #require(resolveClassType(target, sema: sema))
        let symbol = try #require(sema.symbols.symbol(owner.classSymbol))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "Array"])
        #expect(owner.args.count == 1)
        let result = try #require(sema.bindings.exprType(for: ref))
        #expect(result == sema.types.makeKClassType(argument: target))
        #expect(!sema.bindings.boundClassRefExprs.contains(ref))
    }

    @Test(arguments: [
        "List<Int>", "Array<*>", "Array<Int, String>", "Array<List<Int>>",
        "Array<Pair<Int, Int>>", "Array<(Int) -> String>", "Array<Int>?", "Array<Int>? ",
    ])
    func invalidTypeArgumentsRemainRejected(receiver: String) throws {
        let ctx = try semaContext(from: classifiers + "\nfun literal() = \(receiver)::class", expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }

    @Test(arguments: ["Array<T>", "Array<Array<out T?>>"])
    func reifiedArrayElementResolves(receiver: String) throws {
        _ = try semaContext(
            from: classifiers + "\ninline fun <reified T> literal() = \(receiver)::class",
            includeStdlib: false
        )
    }

    @Test(arguments: ["Array<Array<*>>", "Array<Array<T?>>", "Array<Nothing>", "Array<Unit?>"])
    func nonConcreteElementReportsClassLiteralDiagnostic(receiver: String) throws {
        _ = try semaContext(
            from: classifiers + "\nfun <T> literal() = \(receiver)::class",
            expecting: [.error("KSWIFTK-SEMA-0022", containing: "Only concrete Array types")],
            includeStdlib: false
        )
    }

    @Test func nonReifiedArrayElementIsRejected() throws {
        let ctx = try semaContext(from: classifiers + "\nfun <T> literal() = Array<T>::class", expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }
}

@Suite
struct PrimitiveClassReferenceTests {
    @Test(arguments: ["Int", "kotlin.Int", "ImportedInt"])
    func primitiveClassifierUsesCanonicalKClassArgument(receiver: String) throws {
        let ctx = try semaContext(from: "package consumer\nimport kotlin.Int as ImportedInt\nfun literal() = \(receiver)::class", includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let ref = try #require(firstExprID(in: ast) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })
        let type = try #require(sema.bindings.exprType(for: ref))
        guard case let .kClassType(klass) = sema.types.kind(of: type) else {
            Issue.record("Expected a KClass type")
            return
        }
        #expect(klass.argument == sema.types.intType)
        let target = try #require(sema.bindings.classRefTargetType(for: ref))
        let symbol = try #require(ctx.symbol("kotlin.Int"))
        #expect(target == sema.types.make(.classType(ClassType(classSymbol: symbol))))
        #expect(!sema.bindings.boundClassRefExprs.contains(ref))
    }

    @Test(arguments: ["Int", "consumer.Int", "UserInt"])
    func userClassifierWithPrimitiveNameRemainsNominal(receiver: String) throws {
        let ctx = try semaContext(
            from: """
        package consumer
        import consumer.Int as UserInt
        class Int
        fun literal() = \(receiver)::class
        """,
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let ref = try #require(firstExprID(in: ast) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })
        let type = try #require(sema.bindings.exprType(for: ref))
        guard case let .kClassType(klass) = sema.types.kind(of: type) else {
            Issue.record("Expected a KClass type")
            return
        }
        let symbol = try #require(ctx.symbol("consumer.Int"))
        #expect(klass.argument == sema.types.make(.classType(ClassType(classSymbol: symbol))))
        #expect(!sema.bindings.boundClassRefExprs.contains(ref))
    }
}
