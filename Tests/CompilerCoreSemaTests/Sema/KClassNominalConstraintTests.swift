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
