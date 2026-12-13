@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct JavaLinkedListPlatformReturnTests {
    @Test
    func genericAndConcreteJavaReturnsAreAccepted() throws {
        let ctx = try semaContext(from: """
        import java.util.LinkedList
        fun <T> tail(q: LinkedList<T>): T = q.peekLast()
        fun <T : Any> bounded(q: LinkedList<T>): T = q.peekLast()
        fun concrete(q: LinkedList<String>): String = q.peekLast()
        fun nullable(q: LinkedList<Int?>): Int? = q.peekLast()
        fun safe(q: LinkedList<String>?): String? = q?.peekLast()
        fun <T> identity(value: T): T = value
        fun ordinaryWhen(): Int = when (1) { identity(1) -> 3; else -> 4 }
        fun platformWhen(q: LinkedList<Boolean>): Int = when { q.peekLast() -> 1; else -> 0 }
        fun console(q: LinkedList<String>) { println(q.peekLast()); print(q.peekLast()) }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let symbol = try #require(ctx.symbol("java.util.LinkedList.peekLast"))
        let signature = try #require(sema.symbols.functionSignature(for: symbol))
        #expect(sema.types.nullability(of: signature.returnType) == .platformType)
        let ast = try #require(ctx.ast)
        var consoleCalls = 0
        for (id, binding) in sema.bindings.callBindings where isUserSourceExpr(id, in: ctx) {
            guard case let .call(callee, _, args, _) = ast.arena.expr(id),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ["print", "println"].map(ctx.interner.intern).contains(name)
            else { continue }
            consoleCalls += 1
            #expect(sema.symbols.functionSignature(for: binding.chosenCallee)?.parameterTypes == [sema.types.nullableAnyType])
            #expect(args.allSatisfy { sema.bindings.platformNullAssertionTypes[$0.expr] == nil })
        }
        #expect(consoleCalls == 2)
    }

    @Test
    func invalidNullableAndWrongElementReturnsStayRejected() throws {
        let sources = [
        "fun <T> bad(value: T?): T = value",
        "fun bad(value: Int?): Int = value",
        "fun bad(value: String?): String = value",
        "fun bad(q: LinkedList<Int?>): Int = q.peekLast()",
        "fun bad(q: LinkedList<String?>): String = q.peekLast()",
        "fun bad(q: LinkedList<Int>?): Int = q?.peekLast()",
        "fun bad(q: LinkedList<String>): Int = q.peekLast()",
        "class KotlinList<T> { fun peekLast(): T? = null }; fun <T> bad(q: KotlinList<T>): T = q.peekLast()",
        ]
        let source = sources.enumerated().map { index, source in
            source.replacingOccurrences(of: "bad(", with: "bad\(index)(")
        }.joined(separator: "\n")
        let ctx = try semaContext(from: "import java.util.LinkedList\n" + source, expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)], includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0469" }.count == sources.count, "\(errors)")
    }

    @Test
    func booleanPlatformReturnIsNullCheckedBeforeUnaryNot() throws {
        let ctx = try semaContext(from: """
        import java.util.LinkedList
        fun inverted(values: LinkedList<Boolean>): Boolean = !values.peekLast()
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let unary = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> (ExprID, ExprID)? in
            guard case let .unaryExpr(.not, operand, range) = expression,
                  isUserSourceRange(range, in: ctx)
            else { return nil }
            return (ExprID(rawValue: Int32(index)), operand)
        }.first)
        #expect(sema.types.nullability(of: try #require(sema.bindings.exprType(for: unary.1))) == .platformType)
        #expect(sema.bindings.platformNullAssertionTypes[unary.1] == sema.types.booleanType)
    }

    @Test
    func userJavaPackageDeclarationDoesNotAcquirePlatformContract() throws {
        let ctx = try semaContext(
            from: """
        package java.util
        class LinkedList<T> { fun peekLast(): T? = null }
        fun <T> bad(q: LinkedList<T>): T = q.peekLast()
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)],
            includeStdlib: false
        )
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0469" })
    }

    @Test
    func elvisLhsPlatformReturnSkipsNullAssertion() throws {
        let ctx = try semaContext(from: """
        import java.util.Properties
        fun pick(p: Properties): String = p.getProperty("x") ?: "d"
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let elvisLhs = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .binary(.elvis, lhs, _, range) = expression,
                  isUserSourceRange(range, in: ctx)
            else { return nil }
            return lhs
        }.first)
        // The elvis branch null-checks its LHS itself: the platform assertion
        // recorded from the propagated non-null expected type must not survive,
        // or `Properties.getProperty(key) ?: default` throws NPE on a missing
        // key before the fallback runs (KUU-4451).
        #expect(sema.bindings.platformNullAssertionTypes[elvisLhs] == nil)
    }

    @Test
    func metadataKeepsPlatformNullabilityWithoutChangingLinkNames() throws {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let interner = StringInterner()
        let name = interner.intern("platform")
        let function = symbols.define(kind: .function, name: name, fqName: [name],
                                      declSite: nil, visibility: .public)
        let platformInt = types.withNullability(.platformType, for: types.intType)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: platformInt), for: function)
        let mangler = NameMangler()
        let symbol = try #require(symbols.symbol(function))
        #expect(mangler.mangledSignature(for: symbol, symbols: symbols, types: types) == "F0<Q<I>>")
        let records = MetadataEncoder().buildRecords(symbols: symbols, types: types,
            moduleName: "JavaContract", interner: interner, functionLinkNames: [:])
        let token = try #require(records.first { $0.fqName == "platform" }?.typeSignature)
        #expect(token == "F0<P<I>>")
        let imported = try #require(DataFlowSemaPhase().decodeImportedTypeSignature(
            token: token, symbols: symbols, types: types, interner: interner,
            diagnostics: DiagnosticEngine(), metadataPath: "platform.kklib", ownerFQName: [name]
        ))
        guard case let .functionType(signature) = types.kind(of: imported) else {
            Issue.record("Expected imported callable type")
            return
        }
        #expect(signature.returnType == platformInt)
    }
}

/// KUU-3996: bundled java.util.Queue/ArrayDeque/PriorityQueue API surface —
/// Queue-typed receivers over the FIFO shims, the Queue.remove() head
/// operation, and the PriorityQueue Collection/PriorityQueue/SortedSet
/// constructors. End-to-end heap ordering is pinned by the
/// kuu_3996_javautil_queue_surface diff case; these tests pin the
/// compile-time surface (the KSWIFTK-TYPE-0001 / SEMA-0002 diagnostics the
/// ticket reported).
@Suite
struct JavaUtilQueueApiSurfaceTests {
    @Test
    func queueTypedReceiversAcceptFifoShims() throws {
        let context = makeContextFromSource("""
        import java.util.Queue
        import java.util.ArrayDeque
        import java.util.LinkedList
        import java.util.PriorityQueue
        import java.util.concurrent.ConcurrentLinkedQueue

        fun drain(q: Queue<Int>) {
            while (!q.isEmpty()) {
                val head = q.remove()
                q.offer(head)
            }
        }

        fun main() {
            val deque: Queue<Int> = ArrayDeque<Int>()
            deque.offer(1)
            println(deque.element())
            println(deque.peek())
            println(deque.poll())
            println(deque.remove())
            drain(deque)

            val list: Queue<String> = LinkedList<String>()
            list.offer("a")
            println(list.element())
            println(list.poll())
            println(list.remove())

            val heap: Queue<Int> = PriorityQueue<Int>()
            heap.offer(2)
            println(heap.element())
            println(heap.poll())
            println(heap.remove())

            val clq: Queue<Int> = ConcurrentLinkedQueue<Int>()
            clq.offer(3)
            println(clq.element())
            println(clq.poll())
            println(clq.remove())
        }
        """, includeStdlib: true)
        do { try runSema(context) } catch {}
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func priorityQueueCollectionConstructorsResolve() throws {
        let context = makeContextFromSource("""
        import java.util.PriorityQueue
        import java.util.TreeSet

        fun main() {
            val natural = PriorityQueue(listOf(3, 1, 2))
            println(natural.poll())

            val typed = PriorityQueue<Int>(listOf(4, 0))
            println(typed.element())

            val source = PriorityQueue<Int>()
            source.offer(5)
            val copied = PriorityQueue(source)
            println(copied.poll())

            val sorted = TreeSet<Int>()
            sorted.add(6)
            val fromSet = PriorityQueue(sorted)
            println(fromSet.poll())

            // SortedSet/PriorityQueue arguments keep their ordering even
            // through a Collection-typed reference (JDK instanceof
            // dispatch inside the Collection constructor).
            val erasedSet: Collection<Int> = sorted
            val fromErasedSet = PriorityQueue(erasedSet)
            println(fromErasedSet.poll())
            val erasedQueue: Collection<Int> = source
            val fromErasedQueue = PriorityQueue(erasedQueue)
            println(fromErasedQueue.poll())
        }
        """, includeStdlib: true)
        do { try runSema(context) } catch {}
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }
}

@Suite
struct JavaCollectionsSignaturesTests {
    private static let collectionDeclarations = """
    package kotlin.collections
    interface MutableMap<K, V>
    interface MutableSet<E>
    """

    /// A user-defined Kotlin object with the Java FQN is still a Kotlin API.
    @Test
    func userDeclarationRetainsKotlinMapArguments() throws {
        let source = """
        package java.util
        object Collections {
            fun <E> newSetFromMap(map: MutableMap<E, out Boolean?>?): MutableSet<E> = throw null!!
        }
        """
        try withTemporaryFiles(contents: [Self.collectionDeclarations, source]) { inputs in
            let context = makeCompilationContext(inputs: inputs, includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runFrontend(context)
            try DataFlowSemaPhase().run(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let function = try #require(context.symbol("java.util.Collections.newSetFromMap"))
            let signature = try #require(sema.symbols.functionSignature(for: function))
            guard case let .classType(map) = sema.types.kind(of: signature.parameterTypes[0]),
                  case let .invariant(element) = map.args[0],
                  case let .out(value) = map.args[1] else {
                Issue.record("Expected the declared Kotlin MutableMap parameter")
                return
            }
            #expect(sema.types.nullability(of: element) == .nonNull)
            #expect(sema.types.nullability(of: value) == .nullable)
        }
    }

    /// Check the JVM acceptance boundary using a minimal bundled facade so
    /// this Sema regression does not rebuild the entire stdlib artifact.
    @Test
    func mapTypeParameterBoundsRetainTheBooleanValueConstraint() throws {
        let facade = """
        package java.util
        object Collections {
            fun <E> newSetFromMap(map: MutableMap<E, out Boolean?>?): MutableSet<E> = throw null!!
        }
        """
        let consumer = """
        import java.util.Collections
        interface Marker
        fun <M : MutableMap<String, Boolean>> bounded(map: M): MutableSet<String> = Collections.newSetFromMap(map)
        fun <M : MutableMap<String, Boolean?>> nullableBounded(map: M): MutableSet<String> = Collections.newSetFromMap(map)
        fun <M> intersection(map: M): MutableSet<String> where M : Marker, M : MutableMap<String, Boolean> = Collections.newSetFromMap(map)
        fun inferOut(map: MutableMap<out String, Boolean>) = Collections.newSetFromMap(map)
        fun inferIn(map: MutableMap<in String, Boolean>) = Collections.newSetFromMap(map)
        fun inferStar(map: MutableMap<*, Boolean>) = Collections.newSetFromMap(map)
        fun <B : Boolean, M : MutableMap<String, B>> rejected(map: M): MutableSet<String> = Collections.newSetFromMap(map)
        fun rejectOut(map: MutableMap<out String, Boolean>): MutableSet<String> = Collections.newSetFromMap(map)
        fun rejectIn(map: MutableMap<in String, Boolean>): MutableSet<String> = Collections.newSetFromMap(map)
        fun rejectStar(map: MutableMap<*, Boolean>): MutableSet<Any?> = Collections.newSetFromMap(map)
        fun rejectExplicit(map: MutableMap<out String, Boolean>) = Collections.newSetFromMap<String>(map)
        fun nullableArgument(map: MutableMap<String, Boolean>): MutableSet<String?> = Collections.newSetFromMap<String?>(map)
        fun nullableOutput(map: MutableMap<String?, Boolean>): MutableSet<String> = Collections.newSetFromMap<String?>(map)
        """
        try withTemporaryFiles(contents: [Self.collectionDeclarations, facade, consumer]) { inputs in
            let context = makeCompilationContext(inputs: inputs, includeStdlib: false, allowDefaultStdlibLibrary: false)
            _ = context.sourceManager.addFile(path: inputs[1], contents: Data(facade.utf8), origin: .bundledStdlib)
            do { try runSema(context) } catch {}
            let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0002" },
                    "The map with a Boolean-bounded value parameter must fail overload resolution: \(errors)")
            let rejectedLines: Set<Int> = [9, 10, 11, 12, 13]
            let lines = Set(errors.compactMap { diagnostic -> Int? in
                guard let location = diagnostic.primaryRange?.start,
                      context.sourceManager.path(of: location.file) == inputs[2] else { return nil }
                return context.sourceManager.lineColumn(of: location).line
            })
            #expect(rejectedLines.isSubset(of: lines), "Every rejected capture/value case must diagnose: \(errors)")
            #expect(errors.allSatisfy { diagnostic in
                guard let location = diagnostic.primaryRange?.start else { return false }
                return context.sourceManager.path(of: location.file) == inputs[2]
                    && rejectedLines.contains(context.sourceManager.lineColumn(of: location).line)
            }, "Only the capture and value-type-parameter controls must be rejected: \(errors)")
            #expect(context.diagnostics.diagnostics.contains {
                $0.severity == .warning && $0.code == "KSWIFTK-SEMA-0431"
            })
        }
    }

}

/// KUU-3989: bundled java.* `get`/`set` members must carry `operator` so the
/// JVM indexed-access conventions resolve — `bs[i] = v`, `bs[i, j]`,
/// `cal[field] = value`, `future[timeout, unit]`. Runtime behaviour is
/// pinned by the `kuu_3989_javautil_indexed_access` diff case; these tests
/// pin the compile-time surface (the KSWIFTK-SEMA-0432 diagnostics the
/// ticket reported).
@Suite
struct JavaUtilIndexedAccessConventionTests {
    @Test
    func javaUtilBitSetIndexedAccessCompiles() throws {
        let context = makeContextFromSource("""
        import java.util.BitSet

        fun probe() {
            val bs = BitSet(8)
            bs[0] = true
            bs[2] = true
            bs[2] = false
            val bit: Boolean = bs[0]
            val sub = bs[0, 3]
            bs[1, 4] = true
            bs[1, 4] = false
            val ranged = BitSet(16)
            ranged[2] = 5
            ranged.set(9)
            ranged.set(9, false)
        }
        """, includeStdlib: true)
        do { try runSema(context) } catch {}
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func javaUtilCalendarFieldIndexedAccessCompiles() throws {
        let context = makeContextFromSource("""
        import java.util.Calendar
        import java.util.GregorianCalendar

        fun probe() {
            val cal = GregorianCalendar(2024, 0, 15)
            cal[Calendar.MONTH] = 5
            val month: Int = cal[Calendar.MONTH]
            cal[Calendar.YEAR] = 2025
        }
        """, includeStdlib: true)
        do { try runSema(context) } catch {}
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func javaUtilFutureTimeoutIndexedAccessCompiles() throws {
        let context = makeContextFromSource("""
        import java.util.concurrent.Callable
        import java.util.concurrent.CompletableFuture
        import java.util.concurrent.FutureTask
        import java.util.concurrent.TimeUnit

        fun probe() {
            val task = FutureTask(Callable<Int> { 42 })
            val value: Int = task[5L, TimeUnit.SECONDS]
            val cf = CompletableFuture<Int>()
            val other: Int = cf[5L, TimeUnit.SECONDS]
        }
        """, includeStdlib: true)
        do { try runSema(context) } catch {}
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }
}

@Suite
struct JavaCollectionSizeTests {
    @Test
    func javaCollectionListSizes() throws {
        let source = """
        import java.util.Collections
        import java.util.LinkedList
        fun <L : List<Int>> bounded(values: L) = Collections.checkedList(values, Int::class.java).size
        fun main() {
            val checked = Collections.checkedList(listOf(1), Int::class.java)
            val backing = mutableListOf(1, 2)
            val synchronized = Collections.synchronizedList(backing)
            val unmodifiable = Collections.unmodifiableList(backing)
            println(checked.size)
            println(synchronized.size)
            println(unmodifiable.size)
            println(LinkedList(backing).size)
        }
        """
        let context = makeContextFromSource(source, includeStdlib: true)
        do { try runSema(context) } catch {}
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func checkedListRetainsInvariantElementType() throws {
        let context = makeContextFromSource("""
        import java.util.Collections
        fun wrong(values: MutableList<Int>) = Collections.checkedList(values, String::class.java)
        fun widened(values: MutableList<String>) = Collections.checkedList(values, Any::class.java)
        """, includeStdlib: true)
        do { try runSema(context) } catch {}
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        let lines = Set(errors.compactMap { error in
            error.primaryRange.map { context.sourceManager.lineColumn(of: $0.start).line }
        })
        #expect(lines.isSuperset(of: [2, 3]), "\(errors)")
    }

    @Test
    func userDefinedJavaPackageFunctionKeepsKotlinArgumentRules() throws {
        try withTemporaryFile(contents: """
        package java.util
        object Collections {
            fun <T> checkedList(list: MutableList<T>, type: T): MutableList<T> = list
        }
        fun bad(values: List<Int>) = Collections.checkedList(values, 1)
        """) { path in
            let context = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
            do { try runSema(context) } catch {}
            let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.count == 1 && errors[0].code == "KSWIFTK-SEMA-0473", "\(errors)")
        }
    }
}

/// KUU-4428: bundled java.util.Vector/Hashtable are JVM classes, not typealiases.
/// Modelling them as `typealias Vector<E> = ArrayList<E>` /
/// `typealias Hashtable<K, V> = HashMap<K, V>` forced `elements()`/`keys()`/
/// `contains(value)` to live in source-backed extensions that only resolved
/// through the importless atomic-stdlib fallback, so ordinary member calls
/// without an explicit extension import were rejected with SEMA-0024.
@Suite
struct JavaUtilVectorHashtableMemberTests {
    @Test
    func vectorAndHashtableMembersResolveWithoutExtensionImport() throws {
        let context = makeContextFromSource("""
        import java.util.Vector
        import java.util.Hashtable
        import java.util.Properties
        import java.util.Enumeration

        fun main() {
            val v = Vector<String>()
            v.add("a")
            val en: Enumeration<String> = v.elements()
            println(en.toList())
            println(Vector<Int>(listOf(1, 2)).size)
            println(v.firstElement())
            println(v.lastElement())

            val h = Hashtable<String, Int>()
            h["k"] = 1
            println(h.elements().toList())
            println(h.keys().toList())
            println(h.contains(1))
            println(h.containsValue(1))

            val p = Properties()
            p.setProperty("a", "b")
            println(p.propertyNames().toList())
        }
        """, includeStdlib: true)
        do { try runSema(context) } catch {}
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func arrayListReceiverStillRejectsElements() throws {
        let context = makeContextFromSource("""
        fun main() {
            val a = arrayListOf<String>()
            a.elements()
        }
        """, includeStdlib: true)
        do { try runSema(context) } catch {}
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0024" }, "\(errors)")
    }
}
