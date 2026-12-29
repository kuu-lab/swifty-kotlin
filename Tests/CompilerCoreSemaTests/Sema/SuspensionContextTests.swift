@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SuspensionContextTests {

    @Test
    func noStdlibPositiveFixtureKeepsSuspendAndInlineContextsAccepted() throws {
        let ctx = try semaContext(from: """
        suspend fun sf(): Int = 1
        inline fun direct(block: () -> Int): Int = block()
        fun ordinary(block: () -> Unit) { block() }

        suspend fun caller(): Int {
            direct { sf() }
            return sf()
        }

        fun lambdaOwner() {
            val block: suspend () -> Int = { sf() }
        }

        suspend fun nestedPositive() {
            ordinary {
                val nested: suspend () -> Int = { direct { sf() } }
            }
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "coroutines", "RestrictsSuspension"].map(ctx.interner.intern)
        let annotation = try #require(sema.symbols.lookupNominal(fqName: fqName))
        #expect(sema.symbols.symbol(annotation)?.kind == .annotationClass)
        let constructor = try #require(sema.symbols.lookupAll(
            fqName: fqName + [ctx.interner.intern("<init>")]
        ).first { id in
            sema.symbols.symbol(id)?.kind == .constructor
                && sema.symbols.functionSignature(for: id)?.parameterTypes.isEmpty == true
        })
        #expect(sema.symbols.parentSymbol(for: constructor) == annotation)
        #expect(sema.symbols.symbol(constructor)?.visibility == .public)
        let signature = try #require(sema.symbols.functionSignature(for: constructor))
        #expect(sema.types.kind(of: signature.returnType) == .classType(ClassType(
            classSymbol: annotation, args: [], nullability: .nonNull
        )))
        #expect(signature.typeParameterSymbols.isEmpty)
    }

    @Test
    func noStdlibNegativeFixtureKeepsNonInlineBoundariesRejected() throws {
        let context = try semaContext(from: """
        suspend fun sf(): Int = 1
        inline fun direct(block: () -> Int): Int = block()
        fun ordinary(block: () -> Unit) { block() }

        suspend fun nestedNegative() {
            ordinary {
                val nested: suspend () -> Int = {
                    ordinary { sf() }
                    1
                }
            }
        }

        fun plainCaller(): Int = sf()
        suspend fun inlineThroughNonInline() {
            ordinary { direct { sf() } }
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0308", containing: "can only be called from a coroutine or another suspend function", count: 3),
        ], includeStdlib: false)
        let offsets = context.diagnostics.diagnostics
            .filter { $0.code == "KSWIFTK-SEMA-0308" }
            .compactMap { $0.primaryRange?.start.offset }
        #expect(offsets.count == 3)
        for (earlier, later) in zip(offsets, offsets.dropFirst()) {
            #expect(earlier < later)
        }
    }

    @Test
    func noStdlibCoroutineContextFixtureKeepsPropertyDiagnosticEntryAndCode() throws {
        let context = try semaContext(from: """
        fun firstNegative() {
            kotlin.coroutines.coroutineContext
        }

        suspend fun positive() {
            kotlin.coroutines.coroutineContext
        }

        fun secondNegative() {
            kotlin.coroutines.coroutineContext
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0313", containing: "can only be accessed from a coroutine or suspend function", count: 2),
        ], includeStdlib: false)
        let offsets = context.diagnostics.diagnostics
            .filter { $0.code == "KSWIFTK-SEMA-0313" }
            .compactMap { $0.primaryRange?.start.offset }
        #expect(offsets.count == 2)
        for (earlier, later) in zip(offsets, offsets.dropFirst()) {
            #expect(earlier < later)
        }
    }
}
