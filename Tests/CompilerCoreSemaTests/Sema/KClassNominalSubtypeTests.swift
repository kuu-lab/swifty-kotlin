@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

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
