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

}
