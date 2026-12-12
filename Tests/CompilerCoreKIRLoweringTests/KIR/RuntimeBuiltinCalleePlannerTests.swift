#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RuntimeBuiltinCalleePlannerTests {
    private func loweredCallee(
        _ name: String,
        argumentCount: Int,
        argumentTypes: [TypeID],
        fixture: KIRDirectLoweringFixture
    ) -> String? {
        let result = fixture.driver.callSupportLowerer.loweredRuntimeBuiltinCallee(
            for: fixture.interner.intern(name),
            argumentCount: argumentCount,
            argumentTypes: argumentTypes,
            interner: fixture.interner,
            types: fixture.types,
            knownNames: KnownCompilerNames(interner: fixture.interner)
        )
        return result.map(fixture.interner.resolve)
    }

    @Test
    func routesBuiltinFamiliesByArityAndArgumentTypes() throws {
        let fixture = makeKIRDirectLoweringFixture()
        fixture.types.symbolTable = fixture.symbols

        #expect(loweredCallee("IntArray", argumentCount: 1, argumentTypes: [fixture.types.intType], fixture: fixture) == "kk_array_new")
        #expect(loweredCallee("IntArray", argumentCount: 2, argumentTypes: [fixture.types.intType, fixture.types.intType], fixture: fixture) == nil)
        #expect(loweredCallee("Regex", argumentCount: 1, argumentTypes: [fixture.types.stringType], fixture: fixture) == "__kk_regex_create_flat")
        #expect(loweredCallee("Regex", argumentCount: 0, argumentTypes: [], fixture: fixture) == nil)
        #expect(loweredCallee("Regex", argumentCount: 3, argumentTypes: [fixture.types.stringType, fixture.types.intType, fixture.types.intType], fixture: fixture) == nil)

        let optionResult = loweredCallee(
            "Regex",
            argumentCount: 2,
            argumentTypes: [fixture.types.stringType, fixture.types.anyType],
            fixture: fixture
        )
        #expect(optionResult == "__kk_regex_create_with_option_flat")

        let setSymbol = fixture.symbols.define(
            kind: .class,
            name: fixture.interner.intern("Set"),
            fqName: ["kotlin", "collections", "Set"].map(fixture.interner.intern),
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let setType = fixture.types.make(.classType(ClassType(
            classSymbol: setSymbol,
            args: [],
            nullability: .nonNull
        )))
        #expect(loweredCallee("Regex", argumentCount: 2, argumentTypes: [fixture.types.stringType, setType], fixture: fixture) == "__kk_regex_create_with_options_flat")

        let charSequenceSymbol = fixture.symbols.define(
            kind: .class,
            name: fixture.interner.intern("CharSequence"),
            fqName: ["kotlin", "CharSequence"].map(fixture.interner.intern),
            declSite: nil,
            visibility: .public,
            flags: []
        )
        fixture.types.charSequenceInterfaceSymbol = charSequenceSymbol
        let charSequenceType = fixture.types.make(.classType(ClassType(
            classSymbol: charSequenceSymbol,
            args: [],
            nullability: .nonNull
        )))
        #expect(loweredCallee("StringBuilder", argumentCount: 0, argumentTypes: [], fixture: fixture) == "__kk_string_builder_new")
        #expect(loweredCallee("StringBuilder", argumentCount: 1, argumentTypes: [fixture.types.stringType], fixture: fixture) == "__kk_string_builder_new_from_string_flat")
        #expect(loweredCallee("StringBuilder", argumentCount: 1, argumentTypes: [charSequenceType], fixture: fixture) == "__kk_string_builder_new_from_char_sequence")
        #expect(loweredCallee("StringBuilder", argumentCount: 1, argumentTypes: [setType], fixture: fixture) == "__kk_string_builder_new_capacity_checked")
        #expect(loweredCallee("StringBuilder", argumentCount: 1, argumentTypes: [fixture.types.intType], fixture: fixture) == "__kk_string_builder_new_capacity_checked")
        #expect(loweredCallee("StringBuilder", argumentCount: 1, argumentTypes: [], fixture: fixture) == "__kk_string_builder_new_from_string_flat")
        #expect(loweredCallee("StringBuilder", argumentCount: 2, argumentTypes: [fixture.types.stringType, fixture.types.intType], fixture: fixture) == nil)
    }

    @Test
    func routesCharSequenceAndDoesNotRewriteResolvedUserFunctionCalls() throws {
        let context = try kirContext(from: """
        fun Regex(seed: Int): String = "user:$seed"

        fun main() {
            IntArray(2)
            Regex("a")
            Regex("a", RegexOption.IGNORE_CASE)
            Regex("a", setOf(RegexOption.IGNORE_CASE))
            StringBuilder("text")
            val sequence: CharSequence = "sequence"
            StringBuilder(sequence)
            StringBuilder(2)
            Regex(7)
        }
        """, includeStdlib: true)
        let module = try #require(context.kir)
        let functions = findAllKIRFunctions(in: module)
        let mainFunction = try #require(
            functions.first { context.interner.resolve($0.name) == "main" }
        )
        let userRegexFunction = try #require(
            functions.first { context.interner.resolve($0.name) == "Regex" && $0.params.count == 1 }
        )
        let callees = extractCallees(from: mainFunction.body, interner: context.interner)
        #expect(callees.contains("kk_array_new"))
        #expect(callees.contains("__kk_regex_create_flat"))
        #expect(callees.contains("__kk_regex_create_with_option_flat"))
        #expect(callees.contains("__kk_regex_create_with_options_flat"))
        #expect(callees.contains("__kk_string_builder_new_from_string_flat"))
        #expect(callees.contains("__kk_string_builder_new_from_char_sequence"))
        #expect(callees.contains("__kk_string_builder_new_capacity_checked"))

        let callsResolvedRegex = mainFunction.body.contains { instruction in
            guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction,
                  symbol == userRegexFunction.symbol,
                  arguments.count == 1
            else {
                return false
            }
            return context.interner.resolve(callee) != "__kk_regex_create_flat"
        }
        #expect(callsResolvedRegex)
    }
}
#endif
