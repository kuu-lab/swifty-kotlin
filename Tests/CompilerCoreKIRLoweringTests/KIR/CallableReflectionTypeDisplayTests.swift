@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CallableReflectionTypeDisplayTests {
    @Test
    func callableReferencePassesDeclaredTypeNamesToRuntime() throws {
        let ctx = try kirContext(from: """
        package sample

        class 包<A, B, C>
        fun describe(
            box: 包<in String?, out Int, *>?,
            handler: (String.(Int) -> Boolean?)?,
            klass: kotlin.reflect.KClass<*>
        ): Int = 0

        fun <T> generic(value: T?): T? = value

        fun main() {
            println(::describe.parameters.size)
            println(::generic.parameters.size)
        }
        """)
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
            "kotlin.reflect.KClass<*>",
            "T?",
        ])
    }

    @Test
    func displayModesPreservePlatformAndIntersectionSpelling() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let interner = StringInterner()
        let sema = SemaModule(symbols: symbols, types: types, bindings: BindingTable(), diagnostics: DiagnosticEngine())
        let platformString = types.make(.stringStruct(.platformType))
        let platformUnit = types.make(.platformUnit)
        let parameter = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: 42), nullability: .nullable)))
        let intersection = types.make(.intersection([parameter, platformString]))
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
    }

    @Test
    func reflectionPreservesDiagnosticFallbackForMissingNominalName() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let interner = StringInterner()
        let sema = SemaModule(symbols: symbols, types: types, bindings: BindingTable(), diagnostics: DiagnosticEngine())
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
