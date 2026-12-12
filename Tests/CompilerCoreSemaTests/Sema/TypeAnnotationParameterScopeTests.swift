@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct TypeAnnotationParameterScopeTests {
    @Test func typeAnnotationsResolveAliasSignatureAndCapturedParameters() throws {
        let context = try semaContext(from: """
        @Target(AnnotationTarget.TYPE) annotation class Mark<T>
        class Box<T>
        typealias Tagged<AliasParam> = @Mark<AliasParam> Box<AliasParam>
        fun <SignatureParam> signature(x: @Mark<SignatureParam> Int): Int = x
        class Outer<OuterParam> {
            inner class Inner {
                fun use(x: @Mark<OuterParam> Int): Int = x
            }
            fun local() {
                class Local<LocalParam> {
                    fun use(x: @Mark<(OuterParam) -> LocalParam> Int): Int = x
                }
            }
        }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let local = try #require(sema.symbols.lookupByShortName(context.interner.intern("Local")).first)
        #expect(sema.symbols.symbol(local)?.flags.contains(.localDeclSynthetic) == true)
    }

    @Test func typeAnnotationsDiagnoseNamesBeyondNominalBoundaries() throws {
        _ = try semaContext(from: """
        @Target(AnnotationTarget.TYPE) annotation class Mark<T>
        class Outer<Hidden> {
            class Nested<Visible> {
                fun own(x: @Mark<Visible> Int): Int = x
                fun unavailable(x: @Mark<Hidden> Int): Int = x
                fun local() {
                    class Local {
                        fun own(x: @Mark<Visible> Int): Int = x
                        fun unavailable(x: @Mark<Hidden> Int): Int = x
                    }
                }
            }
            companion object {
                fun unavailable(x: @Mark<Hidden> Int): Int = x
            }
        }
        """, expecting: [.error("KSWIFTK-SEMA-0025", containing: "Unresolved type 'Hidden'", count: 3)],
            includeStdlib: false)
    }

    @Test func sameNameUsesTheLastVisibleBinding() throws {
        let context = try semaContext(from: """
        @Target(AnnotationTarget.TYPE) annotation class Mark<T>
        class Outer<T> {
            inner class Inner<T> {
                fun <T> use(x: @Mark<T> Int): Int = x
            }
            class Nested<T> {
                fun <T> use(x: @Mark<T> Int): Int = x
            }
        }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let symbols = sema.symbols
        let types = sema.types
        let name = context.interner.intern("T")
        let outer = try #require(symbols.lookup(fqName: ["Outer"].map(context.interner.intern)))
        let outerParameter = try #require(types.nominalTypeParameterSymbols(for: outer).first)
        let nested = try #require(symbols.lookup(fqName: ["Outer", "Nested"].map(context.interner.intern)))
        let nestedParameter = try #require(types.nominalTypeParameterSymbols(for: nested).first)

        for (scope, expected) in [("Inner", outerParameter), ("Nested", nestedParameter)] {
            let function = try #require(symbols.lookup(fqName: ["Outer", scope, "use"].map(context.interner.intern)))
            let functionParameter = try #require(symbols.functionSignature(for: function)?.typeParameterSymbols.last)
            #expect(functionParameter != expected)
            let bindings = try #require(LeanParser.typeAnnotationParameters(for: function, symbols: symbols, types: types))
            #expect(bindings == [name: expected])
        }
    }
}
