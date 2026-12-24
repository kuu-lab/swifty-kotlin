#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func genericSignaturesUseFinalTypeAwareVarianceSelection() throws {
        try withWorkspace { root in
            let source = """
            package fixture

            import kotlin.jvm.JvmWildcard

            open class OpenBox
            final class FinalBox
            interface Iface
            enum class SimpleEnum { A }
            annotation class Marker
            class InBox<in T>

            fun identity(values: List<String>): List<String> = values
            fun ints(values: List<Int>): List<Int> = values
            fun openImplicit(values: List<OpenBox>): List<OpenBox> = values
            fun finalImplicit(values: List<FinalBox>): List<FinalBox> = values
            fun ifaceImplicit(values: List<Iface>): List<Iface> = values
            fun enumImplicit(values: List<SimpleEnum>): List<SimpleEnum> = values
            fun annotationImplicit(values: List<Marker>): List<Marker> = values
            fun <T : FinalBox> typeParamImplicit(values: List<T>): List<T> = values
            fun explicitFinal(values: List<out FinalBox>): List<FinalBox> = values
            fun explicitOpen(values: List<out OpenBox>): List<OpenBox> = values
            fun invariantProjection(values: MutableList<out String>): MutableList<out String> = values
            fun finalContravariant(box: InBox<FinalBox>): InBox<FinalBox> = box
            fun forced(values: List<@JvmWildcard String>): List<String> = values
            fun forcedReturn(): List<@JvmWildcard String> = listOf()
            fun suppressed(values: List<@JvmSuppressWildcards OpenBox>): List<OpenBox> = values
            fun unsuppressedType(values: List<@JvmSuppressWildcards(false) OpenBox>): List<@JvmSuppressWildcards(false) OpenBox> = values
            @JvmSuppressWildcards(false) fun conflictTypeTrue(values: List<@JvmSuppressWildcards OpenBox>): List<@JvmSuppressWildcards OpenBox> = values
            @JvmSuppressWildcards fun conflictTypeFalse(values: List<@JvmSuppressWildcards(false) OpenBox>): List<@JvmSuppressWildcards(false) OpenBox> = values
            @JvmSuppressWildcards fun suppressedDeclaration(values: List<OpenBox>): List<OpenBox> = values
            @JvmSuppressWildcards(suppress = false) fun unsuppressedDeclaration(values: List<OpenBox>): List<OpenBox> = values
            @JvmSuppressWildcards(suppress = false) fun unsuppressedIn(box: InBox<OpenBox>): InBox<OpenBox> = box
            """
            let (app, status, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "app.jar")
            try #require(status == 0, "\(diagnostics.map(\.message))")
            let owner = try jvmTool("javap", ["-classpath", app.path, "fixture.MainKt"], root: root)

            #expect(owner.stdout.contains("java.util.List<java.lang.String> identity(java.util.List<java.lang.String>)"))
            #expect(owner.stdout.contains("java.util.List<java.lang.Integer> ints(java.util.List<java.lang.Integer>)"))
            #expect(owner.stdout.contains("java.util.List<fixture.OpenBox> openImplicit(java.util.List<? extends fixture.OpenBox>)"))
            #expect(owner.stdout.contains("java.util.List<fixture.FinalBox> finalImplicit(java.util.List<fixture.FinalBox>)"))
            #expect(owner.stdout.contains("java.util.List<fixture.Iface> ifaceImplicit(java.util.List<? extends fixture.Iface>)"))
            #expect(owner.stdout.contains("java.util.List<fixture.SimpleEnum> enumImplicit(java.util.List<? extends fixture.SimpleEnum>)"))
            #expect(owner.stdout.contains("java.util.List<fixture.Marker> annotationImplicit(java.util.List<? extends fixture.Marker>)"))
            #expect(owner.stdout.contains("java.util.List<T> typeParamImplicit(java.util.List<? extends T>)"))
            #expect(owner.stdout.contains("java.util.List<fixture.FinalBox> explicitFinal(java.util.List<fixture.FinalBox>)"))
            #expect(owner.stdout.contains("java.util.List<fixture.OpenBox> explicitOpen(java.util.List<? extends fixture.OpenBox>)"))
            #expect(owner.stdout.contains("java.util.List<? extends java.lang.String> invariantProjection(java.util.List<? extends java.lang.String>)"))
            #expect(owner.stdout.contains("fixture.InBox<fixture.FinalBox> finalContravariant(fixture.InBox<? super fixture.FinalBox>)"))
            #expect(owner.stdout.contains("java.util.List<java.lang.String> forced(java.util.List<? extends java.lang.String>)"))
            #expect(owner.stdout.contains("java.util.List<? extends java.lang.String> forcedReturn()"))
            #expect(owner.stdout.contains("java.util.List<? extends fixture.OpenBox> unsuppressedType(java.util.List<? extends fixture.OpenBox>)"))
            #expect(owner.stdout.contains("java.util.List<fixture.OpenBox> conflictTypeTrue(java.util.List<fixture.OpenBox>)"))
            #expect(owner.stdout.contains("java.util.List<? extends fixture.OpenBox> conflictTypeFalse(java.util.List<? extends fixture.OpenBox>)"))
            #expect(owner.stdout.contains("fixture.InBox<? super fixture.OpenBox> unsuppressedIn(fixture.InBox<? super fixture.OpenBox>)"))
            #expect(owner.stdout.contains("java.util.List<fixture.OpenBox> suppressed(java.util.List<fixture.OpenBox>)"))
            #expect(owner.stdout.contains("java.util.List<fixture.OpenBox> suppressedDeclaration(java.util.List<fixture.OpenBox>)"))
            #expect(owner.stdout.contains("java.util.List<? extends fixture.OpenBox> unsuppressedDeclaration(java.util.List<? extends fixture.OpenBox>)"))
        }
    }

    @Test
    func explicitWildcardAnnotationsReachFunctionBoundsAndNestedCallbackTypes() throws {
        try withWorkspace { root in
            let source = #"""
            import kotlin.jvm.JvmSuppressWildcards
            import kotlin.jvm.JvmWildcard

            fun <K, V, M : Map<out K, @JvmWildcard V>> M.observe(action: (Map.Entry<@JvmWildcard K, @JvmWildcard V>) -> @JvmSuppressWildcards Unit): M = this
            fun <K, V, M : Map<out K, @JvmWildcard V>> M.observeIndexed(action: (Int, Map.Entry<@JvmWildcard K, @JvmWildcard V>) -> @JvmSuppressWildcards Unit): M = this
            """#
            let (app, status, diagnostics) = try m22Build(root: root, sources: [("ExplicitObservers.kt", source)], name: "app.jar")
            try #require(status == 0, "\(diagnostics.map(\.message))")
            let owner = try jvmTool("javap", ["-v", "-classpath", app.path, "ExplicitObserversKt"], root: root)
            try #require(owner.exitCode == 0, "\(owner.stderr)")
            let bound = "<K:Ljava/lang/Object;V:Ljava/lang/Object;M::Ljava/util/Map<+TK;+TV;>;>(TM;"
            let entry = "Ljava/util/Map$Entry<+TK;+TV;>;"
            #expect(owner.stdout.contains(bound + "Lkotlin/jvm/functions/Function1<-" + entry + "Lkotlin/Unit;>;)TM;"))
            #expect(owner.stdout.contains(bound + "Lkotlin/jvm/functions/Function2<-Ljava/lang/Integer;-" + entry + "Lkotlin/Unit;>;)TM;"))
        }
    }
}
#endif
