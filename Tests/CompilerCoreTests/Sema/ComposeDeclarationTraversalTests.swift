@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ComposeDeclarationTraversalTests {
    @Test
    func nestedDeclarationsKeepGetterAnnotationsAndDefaultParameterFlags() throws {
        let context = try loweringContext(from: """
        package androidx.compose.runtime

        annotation class Composable
        annotation class ReadOnlyComposable
        annotation class Immutable
        interface Composer

        interface Theme {
            @Immutable
            class Colors {
                object Defaults {
                    val color: Int
                        @Composable @ReadOnlyComposable get() = 1

                    @Composable
                    fun Draw(value: Int = 7) {}
                }
            }
        }
        """)
        let sema = try #require(context.sema)
        let colors = try #require(context.symbol("androidx.compose.runtime.Theme.Colors"))
        let color = try #require(context.symbol("androidx.compose.runtime.Theme.Colors.Defaults.color"))
        let draw = try #require(context.symbol("androidx.compose.runtime.Theme.Colors.Defaults.Draw"))
        #expect(sema.stableAnnotatedSymbols.contains(colors))
        for symbol in [color, SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: color)] {
            #expect(sema.composableFunctions.contains(symbol))
            #expect(sema.readonlyComposableFunctions.contains(symbol))
        }
        #expect(sema.composableFunctions.contains(draw))
        #expect(!sema.readonlyComposableFunctions.contains(draw))
        let signature = try #require(sema.symbols.functionSignature(for: draw))
        #expect(signature.valueParameterHasDefaultValues == [true, false, false])
    }
}
