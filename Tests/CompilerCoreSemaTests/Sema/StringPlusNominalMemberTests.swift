@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct StringPlusNominalMemberTests {
    private static let declarations = """
        class Own { override fun toString(): String = "OWN" }
        class Other
        operator fun Other.plus(s: String): String = "OTHER:$s"
        var calls = 0
        fun rhs(): String { calls++; return "b" }
        """

    @Test
    func applicableNominalMemberPrecedesLocalAndMemberExtensions() throws {
        let source = Self.declarations + "\n" + """
            fun direct(s: String): String {
                operator fun String.plus(other: String): Int = other.length
                return s.plus(rhs())
            }
            fun safe(s: String?): String? {
                operator fun String.plus(other: String): Int = other.length
                return s?.plus(rhs())
            }
            fun binary(s: String): String {
                operator fun String.plus(other: String): Int = other.length
                return s + rhs()
            }
            fun sameResult(s: String): String {
                operator fun String.plus(other: String): String = "WRONG"
                return s.plus("b")
            }
            class Host {
                operator fun String.plus(other: String): Int = other.length
                fun check(s: String): String = s.plus("b")
            }
            fun any(s: String, value: Any?): String = s.plus(value)
            fun nullArg(s: String): String = s.plus(null)
            fun charArg(s: String, value: Char): String = s.plus(value)
            fun own(s: String, value: Own): String = s.plus(value)
            """
        let ctx = try kirContext(from: source, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let nominal = try #require(sema.symbols.lookup(
            fqName: ["kotlin", "String", "plus"].map(ctx.interner.intern)
        ))
        let signature = try #require(sema.symbols.functionSignature(for: nominal))
        #expect(signature.receiverType == sema.types.stringType)
        #expect(signature.parameterTypes == [sema.types.nullableAnyType])
        #expect(signature.returnType == sema.types.stringType)
        #expect(sema.symbols.symbol(nominal)?.flags.contains(.compilerDefinedMember) == true)
        let calls = sema.bindings.callBindings.values.filter { $0.chosenCallee == nominal }
        #expect(calls.count == 9)
        #expect(calls.allSatisfy { $0.parameterMapping == [0: 0] })
        try LoweringPhase().run(ctx)
        let kir = try #require(ctx.kir)
        let rhsSymbol = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("rhs")]))
        for name in ["direct", "safe", "binary"] {
            let function = try #require(findAllKIRFunctions(in: kir).first {
                ctx.interner.resolve($0.name) == name
            })
            let rhsCalls = function.body.filter {
                guard case let .call(target, _, _, _, _, _, _, _) = $0 else { return false }
                return target == rhsSymbol
            }
            #expect(rhsCalls.count == 1, "\(name)")
        }
        #expect(!ctx.diagnostics.hasError)
    }

    @Test
    func inapplicableMemberAndNullableReceiverKeepLexicalExtension() throws {
        let ctx = try kirContext(from: """
            fun named(s: String): String {
                operator fun String.plus(user: String): String = "NAMED:$user"
                return s.plus(user = "b")
            }
            fun nullable(s: String?): String {
                operator fun String?.plus(other: String): String = "NULLABLE:$other"
                return s.plus("b")
            }
            fun nullableBinary(s: String?): String {
                operator fun String?.plus(other: String): String = "NULLABLE:$other"
                return s + "b"
            }
            fun nullableSafe(s: String?): String? {
                operator fun String?.plus(other: String): String = "WRONG"
                return s?.plus("b")
            }
            class Other
            operator fun Other.plus(s: String): String = "OTHER:$s"
            fun other(s: Other): String = s + "b"
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let nominal = try #require(sema.symbols.lookup(
            fqName: ["kotlin", "String", "plus"].map(ctx.interner.intern)
        ))
        let bindings = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("plus")
        }
        #expect(bindings.filter { $0.chosenCallee == nominal }.count == 1)
        #expect(bindings.filter { $0.chosenCallee != nominal }.count == 4)
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test
    func expectedReturnCannotSelectShadowingExtensionOverMember() throws {
        let ctx = try semaContext(from: """
            fun direct(s: String, t: String): Int {
                operator fun String.plus(other: String): Int = other.length
                return s.plus(t)
            }
            fun safe(s: String?, t: String): Int? {
                operator fun String.plus(other: String): Int = other.length
                return s?.plus(t)
            }
            fun binary(s: String, t: String): Int {
                operator fun String.plus(other: String): Int = other.length
                return s + t
            }
            """, expecting: [.error(count: 3)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.allSatisfy {
            $0.code == "KSWIFTK-SEMA-0469" || $0.code == "KSWIFTK-TYPE-0001"
        })
    }
}
