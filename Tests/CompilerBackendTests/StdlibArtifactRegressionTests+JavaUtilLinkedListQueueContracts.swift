@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {

    @Test
    func testJavaUtilLinkedListListEqualityInsideFreshStdlibArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        import java.util.LinkedList

        fun main() {
            val linked = LinkedList<Int>()
            linked.add(1)
            val erased: Any = linked
            println(erased is List<*>)
            println(listOf(1) == linked)
            println(mutableListOf(1) == linked)
            val deque = ArrayDeque<Int>()
            deque.add(1)
            println(deque.equals(erased))
            println(linked.equals(listOf(1)))
        }
        """
        let expected = """
        true
        true
        true
        true
        true

        """

        let output = try Self.runLinkedListSources(
            [source], optLevel: .O0, stdlibLibraryPath: artifactPath
        )
        #expect(output == expected, "fresh stdlib artifact at O0")
    }

    @Test
    func testJavaLinkedListPlatformUnitThroughSourceAndFreshArtifactAtO0AndO2() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = try diffCaseSource("java_util_linked_list_platform_unit.kt", file: #filePath)
        let expected = """
        kotlin.Unit
        size:1
        kotlin.Unit
        kotlin.Unit
        kotlin.Unit
        null
        null
        null
        kotlin.Unit
        kotlin.Unit
        kotlin.Unit
        kotlin.Unit
        kotlin.Unit
        npe:argument
        kotlin.Unit
        null
        npe:bounded-argument
        npe:local-argument
        npe:function
        npe:receiver
        npe:function-receiver
        null
        null
        null
        null
        null
        null
        null
        null
        null
        null
        null
        kotlin.Unit
        null

        """
        let negativeSource = """
        import java.util.LinkedList
        fun ordinary(value: Unit?): Unit = value
        fun nullableElement(q: LinkedList<Unit?>): Unit = q.peekLast()
        fun safeReceiver(q: LinkedList<Unit>?): Unit = q?.peekLast()
        """
        for stdlibLibraryPath in [nil, artifactPath] {
            let output = try Self.runLinkedListSources([source], optLevel: OptimizationLevel.O0,
                                                      stdlibLibraryPath: stdlibLibraryPath)
            #expect(output == expected, "Unit! at \(OptimizationLevel.O0), artifact: \(stdlibLibraryPath != nil)")
            try withTemporaryFiles(contents: [negativeSource]) { inputs in
                let options = CompilerOptions(
                    moduleName: "PlatformUnitNegative", inputs: inputs,
                    outputPath: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path,
                    emit: .kirDump, target: defaultTargetTriple(), optLevel: OptimizationLevel.O0,
                    includeStdlib: stdlibLibraryPath == nil, stdlibLibraryPath: stdlibLibraryPath,
                    allowDefaultStdlibLibrary: false
                )
                let ctx = CompilationContext(options: options, sourceManager: SourceManager(),
                    diagnostics: DiagnosticEngine(), interner: StringInterner())
                try runSema(ctx)
                let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
                #expect(errors.count == 3 && errors.allSatisfy { $0.code == "KSWIFTK-TYPE-0001" }, "\(errors)")
            }
        }
    }

    @Test
    func testJavaLinkedListPlatformReturnsThroughSourceAndFreshArtifactAtO0AndO2() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/JavaLinkedListPlatformReturn")
        let stack = try String(contentsOf: fixture.appendingPathComponent("Stack2.kt"), encoding: .utf8)
        let main = try String(contentsOf: fixture.appendingPathComponent("Main.kt"), encoding: .utf8)
        let reproducer = try diffCaseSource("java_util_linked_list_platform_return.kt", file: #filePath)
        let expectedReproducer = """
        7
        int:8:1
        unary:-7
        bool:true:false:false
        condition:false
        when:false
        long:2147483649
        double:2.0
        empty:null:0
        null
        null
        concat:null
        [1, null]
        string:5:hello:1
        clear:null:0
        nullable-empty:null
        nullable-value:9:1
        nullable-null:null:null:2
        npe:local
        npe:return
        npe:bound
        npe:argument
        npe:function
        npe:unary
        npe:boolean
        npe:boolean-not
        npe:condition
        npe:when
        short-circuit:false:true
        nullable-string:null:1

        """
        let expectedStack = """
        peek:Stack is empty!
        pop:Stack is empty!
        stack:true:0

        """
        for stdlibLibraryPath in [nil, artifactPath] {
            let output = try Self.runLinkedListSources(
                [stack,
                 main.replacingOccurrences(of: "fun main() {", with: "fun runStackRegression() {"),
                 reproducer.replacingOccurrences(of: "fun main() {", with: "fun runPlatformReturnRegression() {"),
                 "fun main() { runPlatformReturnRegression(); runStackRegression() }"],
                optLevel: OptimizationLevel.O0, stdlibLibraryPath: stdlibLibraryPath
            )
            #expect(output == expectedReproducer + expectedStack,
                    "platform return and unchanged Stack2 at \(OptimizationLevel.O0), artifact: \(stdlibLibraryPath != nil)")
            try withTemporaryFiles(contents: ["""
            import java.util.LinkedList
            fun <T> bad(value: T?): T = value
            fun badNullableElement(q: LinkedList<Int?>): Int = q.peekLast()
            """]) { inputs in
                let options = CompilerOptions(
                    moduleName: "KUU2022Negative", inputs: inputs,
                    outputPath: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path,
                    emit: .kirDump, target: defaultTargetTriple(), optLevel: OptimizationLevel.O0, includeStdlib: stdlibLibraryPath == nil,
                    stdlibLibraryPath: stdlibLibraryPath, allowDefaultStdlibLibrary: false
                )
                let ctx = CompilationContext(options: options, sourceManager: SourceManager(),
                    diagnostics: DiagnosticEngine(), interner: StringInterner())
                try runSema(ctx)
                let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
                #expect(errors.filter { $0.code == "KSWIFTK-TYPE-0001" }.count == 2, "\(errors)")
            }
        }
    }

    @Test
    func testJavaUtilLinkedListPeekLastThroughSourceAndFreshArtifactAtO0AndO2() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = try diffCaseSource("java_util_linked_list_peek_last.kt", file: #filePath)
        let expectedOutput = """
        null
        b
        2
        null
        string-empty:null:0
        string-single:head:1
        string-tail:4:tail:2:head
        string-pop:tail:head:1
        string-clear:null:0
        int-empty:null:0
        int-single:8:1
        int-tail:43:42:2:7
        int-pop:42:7:1
        int-clear:null:0
        nullable-int-empty:null:0
        nullable-int-single:null:1
        nullable-int-value:10:2
        nullable-int-tail:null:null:3
        nullable-int-pop:null:9:2
        nullable-int-clear:null:0
        nullable-string-empty:null:0
        nullable-string-single:1:1
        nullable-string-tail:null:null:2:a
        nullable-string-clear:null:0
        stack-peek:Stack is empty!
        stack-pop:Stack is empty!
        stack:true:0

        """

        for stdlibLibraryPath in [nil, artifactPath] {
            let output = try Self.runLinkedListSources(
                [source],
                optLevel: OptimizationLevel.O0,
                stdlibLibraryPath: stdlibLibraryPath
            )
            #expect(output == expectedOutput,
                    "peekLast at \(OptimizationLevel.O0), artifact: \(stdlibLibraryPath != nil)")
        }
    }

    @Test
    func testJavaUtilLinkedListConsumersThroughSourceAndFreshArtifactAtO0AndO2() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let reproducer = try diffCaseSource("java_util_linked_list.kt", file: #filePath)
            .replacingOccurrences(
                of: "fun main() {",
                with: "fun runLinkedListRegression() {"
            )
        #expect(reproducer.contains("fun runLinkedListRegression() {"))

        let queueSource = """
        package structures

        import java.util.LinkedList

        /**
         * Queue is a data structure that follows the FIFO (first in, first out) principle
         * LIFO implies that the element that is inserted first, comes out first
         * The main operations:
         * 1) enqueue - inserts an element at the end of the queue
         * 2) dequeue - removes an element from the beginning of the queue
         * All these operations performed in O(1) time.
         */
        class Queue<T> {
            private val data = LinkedList<T>()

            val isEmpty: Boolean
                get() = data.isEmpty()

            val size: Int
                get() = data.size

            fun enqueue(item: T) {
                data.add(item)
            }

            fun dequeue(): T {
                if (isEmpty) throw IllegalStateException("The queue is empty")
                return data.removeFirst()
            }

            fun peek(): T {
                if (isEmpty) throw IllegalStateException("The queue is empty")
                return data.first
            }

            fun clear() {
                data.clear()
            }
        }
        """
        let mainSource = """
        import structures.*

        fun main() {
            runLinkedListRegression()
            val queue = Queue<Int>()
            queue.enqueue(3)
            queue.enqueue(7)
            println(queue.peek())
            println(queue.dequeue())
            println(queue.dequeue())
            println(queue.isEmpty)
        }
        """
        let expectedOutput = """
        1
        3
        3
        7
        null
        true
        null
        remove:null
        first:null
        8
        4
        true 0
        2,3
        3
        3
        7
        true

        """

        let sourceOutput = try Self.runLinkedListSources(
            [reproducer, queueSource, mainSource],
            optLevel: OptimizationLevel.O0,
            stdlibLibraryPath: nil
        )
        #expect(sourceOutput == expectedOutput, "source stdlib at \(OptimizationLevel.O0)")

        let artifactOutput = try Self.runLinkedListSources(
            [reproducer, queueSource, mainSource],
            optLevel: OptimizationLevel.O0,
            stdlibLibraryPath: artifactPath
        )
        #expect(artifactOutput == expectedOutput, "fresh stdlib artifact at \(OptimizationLevel.O0)")
    }

    private static func runLinkedListSources(
        _ sources: [String],
        optLevel: OptimizationLevel,
        stdlibLibraryPath: String?,
        expectsDiagnosticErrors: Bool = false
    ) throws -> String {
        var normalizedOutput: String?
        try withTemporaryFiles(contents: sources) { inputs in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            defer { removeTestExecutable(atPath: outputPath) }

            let options = CompilerOptions(
                moduleName: "KUU1858LinkedList",
                inputs: inputs,
                outputPath: outputPath,
                emit: .executable,
                target: defaultTargetTriple(),
                optLevel: optLevel,
                includeStdlib: stdlibLibraryPath == nil,
                stdlibLibraryPath: stdlibLibraryPath,
                allowDefaultStdlibLibrary: false
            )
            let context = CompilationContext(
                options: options,
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            try runToKIR(context)
            try checkEarlyDiagnostics(context, expectsDiagnosticErrors: expectsDiagnosticErrors)
            try LoweringPhase().run(context)
            try CodegenPhase().run(context)
            try checkFinalDiagnostics(context, expectsDiagnosticErrors: expectsDiagnosticErrors)
            try LinkPhase().run(context)

            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            guard result.exitCode == 0 else {
                throw TestCompilationFailure(
                    description: "KUU-1858 executable failed at \(optLevel): \(result.stderr)"
                )
            }
            #expect(result.stderr.isEmpty, "LinkedList executable stderr: \(result.stderr)")
            normalizedOutput = result.stdout.replacingOccurrences(of: "\r\n", with: "\n")
        }
        guard let normalizedOutput else {
            throw TestCompilationFailure(description: "KUU-1858 fixture did not run")
        }
        return normalizedOutput
    }
}

extension StdlibArtifactRegressionTests {
    @Test
    func javaUtilQueueDequePlatformReturnsThroughSourceAndFreshArtifactAtO0AndO2() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = try diffCaseSource("java_util_queue_deque_platform_returns.kt", file: #filePath)
        let expected = """
        4
        false
        ax
        ay
        bz
        ap
        bq
        nullr
        empty-poll:true:null:null
        nullable-bind:null
        safe-chain:null
        npe:pollFirst
        npe:unbox
        deque:1:11:23
        deque-poll:2:3:4:0
        deque-empty:true:null
        pq:10:10
        pq-empty:true:true
        queue-iface:6:true
        clq:5:true
        navset:11:20:21:20
        navset-miss:true:true
        navset-poll:11:31
        navmap:2:2:1:false
        navmap-entry:1:one:two
        navmap-poll:1:two:0
        navmap-empty:true:true
        chm:a:true:true
        chm-replace:z!:true
        cm:y:true:false
        chm-compute:v4:v4
        props:v!:true
        take:1

        """
        for stdlibLibraryPath in [nil, artifactPath] {
            let output = try Self.runQueueDequeSources(
                [source], optLevel: OptimizationLevel.O0, stdlibLibraryPath: stdlibLibraryPath
            )
            #expect(output == expected,
                    "queue/deque platform returns at \(OptimizationLevel.O0), artifact: \(stdlibLibraryPath != nil)")
        }
    }

    private static func assertQueueSignatures(_ context: CompilationContext) throws {
        let sema = try #require(context.sema)
        let ends = ["peekFirst", "peekLast", "pollFirst", "pollLast"]
        for name in ["Queue", "LinkedList", "ArrayDeque", "PriorityQueue", "concurrent.ConcurrentLinkedQueue"] {
            let ownerName = "java.util." + name
            let owner = try #require(context.symbol(ownerName))
            let parameter = try #require(sema.types.nominalTypeParameterSymbols(for: owner).first)
            let element = sema.types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .platformType)))
            let methods = ["peek", "poll"] + (name == "LinkedList" || name == "ArrayDeque" ? ends : [])
            for method in methods {
                let member = try #require(context.symbol(ownerName + "." + method))
                let signature = try #require(sema.symbols.functionSignature(for: member))
                #expect(signature.returnType == element, "\(ownerName).\(method)")
            }
            if name == "PriorityQueue" {
                let member = try #require(context.symbol(ownerName + ".comparator"))
                let signature = try #require(sema.symbols.functionSignature(for: member))
                guard case let .classType(comparator) = sema.types.kind(of: signature.returnType) else {
                    Issue.record("Expected Comparator<in E!>!")
                    continue
                }
                #expect(comparator.classSymbol == context.symbol("kotlin.Comparator"))
                #expect(comparator.nullability == .platformType)
                #expect(comparator.args == [.in(element)])
            }
        }
    }

    private static func assertNavigableSignatures(_ context: CompilationContext) throws {
        let sema = try #require(context.sema)
        let comparator = try #require(context.symbol("kotlin.Comparator"))
        let entry = try #require(context.symbol("kotlin.collections.MutableMap.MutableEntry"))
        for name in ["SortedSet", "SortedMap", "NavigableSet", "NavigableMap"] {
            let ownerName = "java.util." + name
            let owner = try #require(context.symbol(ownerName))
            let parameters = sema.types.nominalTypeParameterSymbols(for: owner).map {
                sema.types.make(.typeParam(TypeParamType(symbol: $0, nullability: .platformType)))
            }
            let key = try #require(parameters.first)
            func check(_ method: String, _ expected: TypeID) throws {
                let symbol = try #require(context.symbol(ownerName + "." + method))
                let signature = try #require(sema.symbols.functionSignature(for: symbol))
                #expect(signature.returnType == expected, "\(ownerName).\(method)")
            }
            switch name {
            case "NavigableSet":
                for method in ["lower", "floor", "ceiling", "higher", "pollFirst", "pollLast"] {
                    try check(method, key)
                }
            case "NavigableMap":
                for method in ["lowerKey", "floorKey", "ceilingKey", "higherKey"] {
                    try check(method, key)
                }
                let projectedEntry = sema.types.make(.classType(ClassType(
                    classSymbol: entry, args: parameters.map(TypeArg.invariant), nullability: .platformType
                )))
                for method in ["firstEntry", "lastEntry", "pollFirstEntry", "pollLastEntry"] {
                    try check(method, projectedEntry)
                }
            default:
                try check("comparator", sema.types.make(.classType(ClassType(
                    classSymbol: comparator, args: [.in(key)], nullability: .platformType
                ))))
            }
        }
    }

    private static func assertJavaUtilitySignatures(_ context: CompilationContext) throws {
        let sema = try #require(context.sema)
        let types = sema.types
        func methods(_ name: String, arity: Int) -> [FunctionSignature] {
            let path = ("java.util." + name).split(separator: ".").map { context.interner.intern(String($0)) }
            return sema.symbols.lookupAll(fqName: path).compactMap {
                sema.symbols.functionSignature(for: $0)
            }.filter { $0.parameterTypes.count == arity }
        }
        let string = types.withNullability(.platformType, for: types.stringType)
        let any = types.withNullability(.platformType, for: types.anyType)
        for (method, arity, result) in [
            ("Properties.getProperty", 1, string), ("Properties.getProperty", 2, string),
            ("Properties.setProperty", 2, any),
            ("Objects.toString", 1, string), ("Objects.toString", 2, string),
            ("regex.Matcher.group", 0, string),
        ] {
            #expect(methods(method, arity: arity).map(\.returnType) == [result], "\(method)")
        }
        let groups = methods("regex.Matcher.group", arity: 1)
        #expect(Set(groups.flatMap(\.parameterTypes)) == [types.intType, types.stringType])
        #expect(groups.map(\.returnType) == [string, string])

        for ownerName in ["concurrent.ConcurrentMap", "concurrent.ConcurrentHashMap"] {
            let owner = try #require(context.symbol("java.util." + ownerName))
            let parameters = types.nominalTypeParameterSymbols(for: owner)
            let value = try #require(parameters.last)
            let nullable = types.make(.typeParam(TypeParamType(symbol: value, nullability: .nullable)))
            for name in ["putIfAbsent", "replace"] {
                #expect(methods(ownerName + "." + name, arity: 2).map(\.returnType) == [nullable])
            }
            #expect(methods(ownerName + ".replace", arity: 3).map(\.returnType) == [types.booleanType])
            if ownerName == "concurrent.ConcurrentHashMap" {
                let compute = try #require(methods(ownerName + ".computeIfAbsent", arity: 2).first)
                let expected = types.make(.typeParam(TypeParamType(symbol: value, nullability: .platformType)))
                #expect(compute.returnType == expected)
                guard case let .functionType(mapping) = types.kind(of: compute.parameterTypes[1]) else {
                    Issue.record("Expected a mapping function")
                    return
                }
                #expect(mapping.returnType == types.make(.typeParam(TypeParamType(symbol: value))))
            }
        }
    }

    private static func runQueueDequeSources(
        _ sources: [String],
        optLevel: OptimizationLevel,
        stdlibLibraryPath: String?
    ) throws -> String {
        var normalizedOutput: String?
        try withTemporaryFiles(contents: sources) { inputs in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            defer { removeTestExecutable(atPath: outputPath) }

            let options = CompilerOptions(
                moduleName: "KUU3869QueueDeque",
                inputs: inputs,
                outputPath: outputPath,
                emit: .executable,
                target: defaultTargetTriple(),
                optLevel: optLevel,
                includeStdlib: stdlibLibraryPath == nil,
                stdlibLibraryPath: stdlibLibraryPath,
                allowDefaultStdlibLibrary: false
            )
            let context = CompilationContext(
                options: options,
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            try runToKIR(context)
            try assertQueueSignatures(context)
            try assertNavigableSignatures(context)
            try assertJavaUtilitySignatures(context)
            try LoweringPhase().run(context)
            try CodegenPhase().run(context)
            try LinkPhase().run(context)

            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            guard result.exitCode == 0 else {
                throw TestCompilationFailure(
                    description: "KUU-3869 executable failed at \(optLevel): \(result.stderr)"
                )
            }
            #expect(result.stderr.isEmpty, "queue/deque executable stderr: \(result.stderr)")
            normalizedOutput = result.stdout.replacingOccurrences(of: "\r\n", with: "\n")
        }
        guard let normalizedOutput else {
            throw TestCompilationFailure(description: "KUU-3869 fixture did not run")
        }
        return normalizedOutput
    }
}
