@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ProjectedCovariantBottomWriteTests {
    private static let declarations = """
        interface ReadBox<out E>
        interface Read2<out A, out B>
        interface Invariant<E>
        interface Consumer<in E>
        class Receiver<T> {
            fun put(value: ReadBox<T>) {}
            fun nested(value: ReadBox<ReadBox<T>>) {}
            fun mixed(value: Read2<T?, T>) {}
            fun invariant(value: Invariant<T>) {}
            fun contra(value: Consumer<T>) {}
            fun mapped(tag: Int = 1, value: ReadBox<T>) {}
            fun many(vararg value: ReadBox<T>) {}
        }
        """

    @Test
    func actualCovariantBottomCarriersUseOrdinaryProjectedMemberBindings() throws {
        let context = try kirContext(from: Self.declarations + "\n" + """
            fun acceptsOut(r: Receiver<out Int>, b: ReadBox<Nothing>, n: ReadBox<ReadBox<Nothing>>, m: Read2<Nothing?, Nothing>) {
                r.put(b)
                r.nested(n)
                r.mixed(m)
                r.mapped(value = b)
                r.mapped(value = b, tag = 2)
                r.many(b, b)
            }
            fun acceptsStar(r: Receiver<*>, b: ReadBox<Nothing>) { r.put(b) }
            fun acceptsIn(r: Receiver<in Int>, b: ReadBox<Int>) { r.put(b) }
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let actual = sema.bindings.callBindings.compactMap { id, binding -> String? in
            guard let range = ast.arena.exprRange(id), context.sourceManager.origin(of: range.start.file) == .user
            else { return nil }
            return sema.symbols.symbol(binding.chosenCallee)?.fqName.map(context.interner.resolve).joined(separator: ".")
        }
        for (name, count) in [("put", 3), ("nested", 1), ("mixed", 1), ("mapped", 2), ("many", 1)] {
            #expect(actual.filter { $0 == "Receiver." + name }.count == count)
        }
        try LoweringPhase().run(context)
        try #require(!context.diagnostics.hasError, "\(context.errorDiagnostics)")
        let module = try #require(context.kir)
        let functions = Set(findAllKIRFunctions(in: module).map { context.interner.resolve($0.name) })
        #expect(functions.isSuperset(of: ["acceptsOut", "acceptsStar", "acceptsIn"]))
    }

    @Test
    func unrelatedOrUnsafeCarrierTypesStillReceiveProjectionDiagnostics() throws {
        let source = Self.declarations + "\n" + """
            fun denied(r: Receiver<out Int>, b: ReadBox<Int>, n: Read2<Nothing?, Nothing?>,
                       i: Invariant<Nothing>, c: Consumer<Nothing>, empty: ReadBox<Nothing>) {
                r.put(b)
                r.mixed(n)
                r.invariant(i)
                r.contra(c)
                r.mapped(value = b)
                r.many(empty, b)
            }
            """
        let context = try semaContext(from: source, expecting: [.error(count: 6)], includeStdlib: false)
        #expect(context.errorDiagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-VAR-OUT" })
    }

    @Test
    func projectedCollectionMemberAcceptsOnlyProvablyEmptyCarrier() throws {
        _ = try kirContext(from: """
            fun emptyOut(c: MutableCollection<out Int>, e: Collection<Nothing>): Boolean = c.addAll(e)
            fun emptyStar(c: MutableCollection<*>, e: Collection<Nothing>): Boolean = c.addAll(e)
            fun allowedIn(c: MutableCollection<in Int>, e: Collection<Int>): Boolean = c.addAll(e)
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        _ = try semaContext(from: """
            fun invalidOut(c: MutableCollection<out Int>, e: Collection<Int>) { c.addAll(e) }
            fun invalidStar(c: MutableCollection<*>, e: Collection<Int>) { c.addAll(e) }
            fun invalidNullableOut(c: MutableCollection<out Int?>, e: Collection<Nothing?>) { c.addAll(e) }
            """, expecting: [.error(count: 3)], includeStdlib: false)
    }
}
