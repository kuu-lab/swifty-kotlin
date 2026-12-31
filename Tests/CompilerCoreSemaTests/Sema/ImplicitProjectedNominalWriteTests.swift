@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ImplicitProjectedNominalWriteTests {
    private static let negative = """
        interface Read<out E>
        class Sink<T> {
            fun put(source: Read<T>): Boolean = false
        }
        fun Sink<out Int>.badOut(b: Read<Int>): Boolean = put(b)
        fun Sink<*>.badStar(b: Read<Int>): Boolean = put(b)
        fun badDirect(s: Sink<out Int>, b: Read<Int>): Boolean = s.put(b)
        fun Sink<out Int>.badNamed(b: Read<Int>): Boolean = put(source = b)
        """

    private static let positive = """
        interface Read<out E>
        interface ValueRead<out T> { fun contains(value: @UnsafeVariance T): Boolean }
        class Sink<T> {
            fun put(source: Read<T>): Boolean = false
        }
        fun Sink<*>.put(source: Read<Int>): Boolean = true
        fun Sink<out Int>.extensionOut(b: Read<Int>): Boolean = put(b)
        fun Sink<*>.extensionStar(b: Read<Int>): Boolean = put(b)
        fun extensionDirect(s: Sink<out Int>, b: Read<Int>): Boolean = s.put(b)
        fun Sink<out Int>.extensionNamed(b: Read<Int>): Boolean = put(source = b)
        fun Sink<out Int>.memberBottom(b: Read<Nothing>): Boolean = put(b)
        fun Sink<Int>.memberNormal(b: Read<Int>): Boolean = put(b)
        fun Sink<in Int>.memberIn(b: Read<Int>): Boolean = put(b)
        fun ValueRead<out Int>.allowedUnsafe(v: Int): Boolean = contains(v)
        fun ValueRead<*>.allowedUnsafeStar(v: Int): Boolean = contains(v)
        """

    @Test
    func implicitAndExplicitWritesThroughProjectedMembersRejectNonBottom() throws {
        let ctx = try semaContext(from: Self.negative, expecting: [.error(count: 4)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-VAR-OUT" })
    }

    @Test
    func applicableExtensionsAndMembersRetainOrdinaryTowerPrecedence() throws {
        let ctx = try kirContext(from: Self.positive, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var checked = Set<String>()
        let expected: [String: String] = [
            "extensionOut": "put",
            "extensionStar": "put",
            "extensionDirect": "put",
            "extensionNamed": "put",
            "memberBottom": "Sink.put",
            "memberNormal": "Sink.put",
            "memberIn": "Sink.put",
            "allowedUnsafe": "ValueRead.contains",
            "allowedUnsafeStar": "ValueRead.contains",
        ]
        for (id, binding) in sema.bindings.callBindings {
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let callee = sema.symbols.symbol(binding.chosenCallee),
                  let last = callee.fqName.last,
                  ["put", "contains"].contains(ctx.interner.resolve(last))
            else { continue }
            let prefix = String(decoding: Self.positive.utf8.prefix(range.start.offset), as: UTF8.self)
            let line = prefix.split(separator: "\n", omittingEmptySubsequences: false).last ?? ""
            guard let function = expected.keys.first(where: { line.contains(".\($0)(") || line.contains("fun \($0)(") }),
                  let expectedOwner = expected[function]
            else {
                Issue.record("Unexpected source call at offset \(range.start.offset): \(line)")
                continue
            }
            #expect(callee.fqName.map(ctx.interner.resolve).joined(separator: ".") == expectedOwner,
                    "\(function)")
            checked.insert(function)
        }
        #expect(checked == Set(expected.keys))
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
    }
}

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

@Suite
struct InheritedContravariantExtensionProjectionTests {
    private static let declarations = """
        interface Read<out E>
        open class Parent<T>
        open class Child<X>: Parent<X>()
        class Grand<X>: Child<X>()
        class NullableChild<X>: Parent<X?>()
        class Bounded<X: Any>: Parent<X>()
        fun <T> Parent<in T>.write(source: Read<T>): Boolean = true
        """
    @Test
    func liftedProjectedReceiversKeepWritableLowerBounds() throws {
        let ctx = try kirContext(from: Self.declarations + "\n" + """
            fun out(c: Child<out Int>, e: Read<Nothing>) = c.write(e)
            fun star(c: Grand<*>, e: Read<Nothing>) = c.write(e)
            fun normal(c: Child<Int>, e: Read<Int>) = c.write(e)
            fun contravariant(c: Child<in Int>, e: Read<Int>) = c.write(e)
            fun nullable(c: NullableChild<out Int>, e: Read<Nothing?>) = c.write(e)
            fun nullableIn(c: Child<in Int?>, e: Read<Int?>) = c.write(e)
            fun bounded(c: Bounded<*>, e: Read<Nothing>) = c.write(e)
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let selected = sema.bindings.callBindings.compactMap { id, binding -> [TypeID]? in
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["write"]
            else { return nil }
            return binding.substitutedTypeArguments
        }
        #expect(selected.count == 7)
        #expect(selected.filter { $0 == [sema.types.nothingType] }.count == 3)
        #expect(selected.filter { $0 == [sema.types.nullableNothingType] }.count == 1)
        #expect(selected.filter { $0 == [sema.types.intType] }.count == 2)
        #expect(selected.filter { $0 == [sema.types.makeNullable(sema.types.intType)] }.count == 1)
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test
    func liftedProjectedReceiversRejectNonBottomWrites() throws {
        let ctx = try semaContext(from: Self.declarations + "\n" + """
            fun out(c: Child<out Int>, e: Read<Int>) = c.write(e)
            fun star(c: Grand<*>, e: Read<Int>) = c.write(e)
            fun nullableUpper(c: Child<out Int?>, e: Read<Nothing?>) = c.write(e)
            fun explicit(c: Grand<*>, e: Read<Int>) = c.write<Int>(e)
            fun invalidIn(c: Child<in Int>, e: Read<Nothing?>) = c.write(e)
            fun invalidBound(c: Bounded<*>, e: Read<Int>) = c.write(e)
            """, expecting: [.error(count: 6)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.count == 6)
    }

    @Test
    func nestedContravarianceRetainsNullableReadableUpperBound() throws {
        let declarations = """
            interface Read<out E>
            interface Consumer<in E>
            open class Parent<T>
            class Nested<X>: Parent<Consumer<X>>()
            fun <T> Parent<in T>.write(source: Read<T>) {}
            """
        _ = try kirContext(from: declarations + "\n" + """
            fun good(c: Nested<out Int?>, e: Read<Consumer<Any?>>) = c.write(e)
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        _ = try semaContext(from: declarations + "\n" + """
            fun bad(c: Nested<out Int?>, e: Read<Consumer<Any>>) = c.write(e)
            """, expecting: [.error(count: 1)], includeStdlib: false)
    }

    @Test
    func unrelatedInheritedReadAndInvariantExtensionPathsRetainTheirBindings() throws {
        _ = try kirContext(from: """
            interface Mark
            interface Source<out T> { val value: T }
            class Derived<out T: Mark>(override val value: T): Source<T>
            open class Container<T>
            class Nested<X>: Container<X>()
            fun <T> Source<T>.read(): T = value
            fun <T> Container<T>.preserve(): Container<T> = this
            fun readStar(source: Derived<*>): Mark = source.read()
            fun preserve(n: Nested<out Int>): Container<out Int> = n.preserve()
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
    }
}

@Suite
struct StarContravariantExtensionConstraintsTests {
    private static let declarations = """
        interface Read<out E>
        class Sink<T>
        class Bound<T: Any>
        class Contra<in E>
        fun <T> Sink<in T>.write(source: Read<T>) {}
        fun <T: Any> Bound<in T>.write(source: Read<T>) {}
        fun <T> Contra<T>.write(source: Read<T>) {}
        """

    @Test
    func starReceiversBindOrdinaryExtensionsWithBottomArguments() throws {
        let context = try kirContext(from: Self.declarations + "\n" + """
            fun star(s: Sink<*>, b: Read<Nothing>) { s.write(b); s.write<Nothing>(b) }
            fun bound(s: Bound<*>, b: Read<Nothing>) { s.write(b) }
            fun contra(s: Contra<*>, b: Read<Nothing>) { s.write(b) }
            fun Sink<*>.implicit(b: Read<Nothing>) { write(b) }
            fun out(s: Sink<out Int>, b: Read<Nothing>) { s.write(b) }
            fun ordinary(s: Sink<Int>, b: Read<Int>) { s.write(b) }
            fun acceptsIn(s: Sink<in Int>, b: Read<Int>) { s.write(b) }
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(context.sema)
        let receiverWrites = sema.bindings.callBindings.values.compactMap { binding -> [TypeID]? in
            guard let callee = sema.symbols.symbol(binding.chosenCallee),
                  callee.fqName.map(context.interner.resolve) == ["write"],
                  sema.symbols.functionSignature(for: binding.chosenCallee)?.receiverType != nil
            else { return nil }
            return binding.substitutedTypeArguments
        }
        #expect(receiverWrites.count == 8)
        #expect(receiverWrites.filter { $0 == [sema.types.nothingType] }.count == 6)
        #expect(receiverWrites.filter { $0 == [sema.types.intType] }.count == 2)
        try LoweringPhase().run(context)
        #expect(!context.diagnostics.hasError)
    }

    @Test
    func starReceiversRejectNonBottomAndNullableBottomArguments() throws {
        let source = Self.declarations + "\n" + """
            fun star(s: Sink<*>, b: Read<Int>) { s.write(b); s.write<Int>(b) }
            fun bound(s: Bound<*>, b: Read<Int>) { s.write(b) }
            fun contra(s: Contra<*>, b: Read<Int>) { s.write(b) }
            fun nullable(s: Sink<*>, b: Read<Nothing?>) { s.write(b) }
            fun Sink<*>.implicit(b: Read<Int>) { write(b) }
            """
        let context = try semaContext(from: source, expecting: [.error(count: 6)], includeStdlib: false)
        #expect(context.errorDiagnostics.allSatisfy {
            ["KSWIFTK-TYPE-0001", "KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0023", "KSWIFTK-SEMA-0024"].contains($0.code)
        })
    }
}
