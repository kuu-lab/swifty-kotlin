@testable import CompilerCore
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionDestinationResolutionTests {
    @Test func applicableDeclaredDestinationBeatsCollectionRecovery() throws {
        let ctx = try semaContext(from: [
            """
            package imported
            fun Sequence<Int>.toCollection(destination: String, suffix: String = "!"): String =
                destination + suffix
            """,
            """
            package witness
            import imported.toCollection
            private fun Sequence<Int>.toCollection(destination: String): String = "package"
            fun literal(values: Sequence<Int>): String = values.toCollection(destination = "literal")
            fun typed(values: Sequence<Int>?, value: String): String? = values?.toCollection(value)
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let memberName = ctx.interner.intern("toCollection")
        let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                guard name == memberName else { return nil }
                return ExprID(rawValue: Int32(index))
            default:
                return nil
            }
        }
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(callee.fqName == ["imported", "toCollection"].map(ctx.interner.intern))
            #expect(binding.parameterMapping == [0: 0])
        }
    }
}

extension CollectionDestinationResolutionTests {
    @Test func bundledDestinationFactoryUsesDeclaredTypeConstraints() throws {
        let library = """
        package kotlin.sequences
        public external fun <E> mutableListOf(): MutableList<E>
        public fun <T, C : MutableCollection<in T>> Sequence<T>.toCollection(destination: C): C =
            destination
        """
        let source = """
        fun exact(values: Sequence<Int>): Int {
            val copy = values.toCollection(destination = mutableListOf())
            copy.add(42)
            return copy[0]
        }
        fun widened(values: Sequence<Int>): MutableList<Number> =
            values.toCollection(mutableListOf())
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let file = ctx.sourceManager.addFile(
                path: "__bundled_sequence_destination.kt", contents: Data(library.utf8), origin: .bundledStdlib
            )
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let selected = sema.bindings.callBindings.values.filter {
                sema.symbols.sourceFileID(for: $0.chosenCallee) == file
                    && sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("toCollection")
            }
            #expect(selected.count == 2)
            #expect(selected.allSatisfy { $0.parameterMapping == [0: 0] })
        }
    }

    @Test(arguments: [
        "fun invalid(xs: List<Int>, dest: MutableList<Int>) = xs.flatMapTo(dest,1)",
        "fun invalid(xs: Set<Int>, dest: MutableList<Int>) = xs.flatMapTo(dest,1)",
        "fun invalid(xs: List<Int>, dest: MutableList<Int>, f:(Int)->Int) = xs.flatMapTo(dest,f)",
        "fun invalid(xs: Set<Int>, dest: MutableList<Int>, f:(Int)->Int) = xs.flatMapTo(dest,f)",
        "fun invalid(xs: List<Int>, dest: MutableList<Int>) = xs.flatMapIndexedTo(dest,1)",
        "fun invalid(xs: Set<Int>, dest: MutableList<Int>) = xs.flatMapIndexedTo(dest,1)",
        "fun invalid(xs: List<Int>, dest: MutableList<Int>, f:(Int,Int)->Int) = xs.flatMapIndexedTo(dest,f)",
        "fun invalid(xs: Set<Int>, dest: MutableList<Int>, f:(Int,Int)->Int) = xs.flatMapIndexedTo(dest,f)",
    ])
    func flatMapDestinationRequiresFlattenableTransform(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test(arguments: [false, true])
    func flatMapDestinationPreservesSourceAndLexicalTransforms(indexed: Bool) throws {
        let member = indexed ? "flatMapIndexedTo" : "flatMapTo"
        let params = indexed ? "Int,Int" : "Int"
        let invoke = indexed ? "f(1,3)" : "f(3)"
        let lambdaParams = indexed ? "i, value" : "value"
        let lambdaValue = indexed ? "i + value" : "value"
        let ctx = try semaContext(from: """
            package probe
            fun List<Int>.\(member)(dest: MutableList<Int>, a:Int): String = "list:"+a
            fun Set<Int>.\(member)(dest: MutableList<Int>, f:(\(params))->Int): String = "set:"+\(invoke)
            fun a(xs: List<Int>, dest: MutableList<Int>, f:(\(params))->List<Int>): MutableList<Int> =
                xs.\(member)(dest,f)
            fun b(xs: Set<Int>, dest: MutableList<Int>, f:(\(params))->Iterable<Int>): MutableList<Int> =
                xs.\(member)(dest,f)
            fun l(xs: List<Int>, dest: MutableList<Int>): String = xs.\(member)(dest,3)
            fun s(xs: Set<Int>, dest: MutableList<Int>, f:(\(params))->Int): String = xs.\(member)(dest,f)
            fun lambdaList(xs: List<Int>, dest: MutableList<Int>): MutableList<Int> =
                xs.\(member)(dest) { \(lambdaParams) -> listOf(\(lambdaValue)) }
            fun lambdaSet(xs: Set<Int>, dest: MutableList<Int>): MutableList<Int> =
                xs.\(member)(dest) { \(lambdaParams) -> listOf(\(lambdaValue)) }
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ctx.interner.resolve(name) == member
        }
        var targets: [String] = []
        var literalCount = 0
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(callee.fqName.map(ctx.interner.resolve).joined(separator: "."))
            if case let .memberCall(_, _, _, args, _) = ast.arena.expr(call),
               let lambda = args.last?.expr, case .lambdaLiteral = ast.arena.expr(lambda)
            {
                let type = try #require(sema.bindings.exprType(for: lambda))
                guard case let .functionType(function) = sema.types.kind(of: type) else {
                    Issue.record("Expected destination lambda function type")
                    continue
                }
                #expect(function.params == Array(repeating: sema.types.intType, count: indexed ? 2 : 1))
                #expect(binding.parameterMapping == [0: 0, 1: 1])
                literalCount += 1
            }
        }
        #expect(literalCount == 2)
        #expect(targets.sorted() == [
            "kotlin.collections.\(member)", "kotlin.collections.\(member)",
            "kotlin.collections.\(member)", "kotlin.collections.\(member)",
            "probe.\(member)", "probe.\(member)",
        ])
    }

    @Test(arguments: ["List", "Set"], [false, true])
    func destinationSequenceTransformValueRejectsWrongSignature(receiver: String, indexed: Bool) throws {
        let member = indexed ? "flatMapIndexedTo" : "flatMapTo"
        let params = indexed ? "Int,Int" : "Int"
        let wrongParams = indexed ? "String,Int" : "String"
        for transform in ["(\(params))->Sequence<Int>?", "(\(wrongParams))->Sequence<Int>"] {
            _ = try semaContext(from: """
                fun invalid(xs: \(receiver)<Int>, dest: MutableList<Int>, f:\(transform)) =
                    xs.\(member)(dest,f)
                """, expecting: [.error(atLeast: true)], includeStdlib: true)
        }
    }

    @Test(arguments: ["List", "Set"], [false, true])
    func destinationSequenceTransformValueBindsSequenceOverload(receiver: String, indexed: Bool) throws {
        let member = indexed ? "flatMapIndexedTo" : "flatMapTo"
        let params = indexed ? "Int,Int" : "Int"
        let ctx = try semaContext(from: """
            fun check(xs: \(receiver)<Int>, dest: MutableList<Int>, f:(\(params))->Sequence<Int>): MutableList<Int> =
                xs.\(member)(dest,f)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ctx.interner.resolve(name) == member
        }
        #expect(calls.count == 1)
        let call = try #require(calls.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        let receiverType = try #require(signature.receiverType)
        let owner = try #require(resolveClassTypeSymbol(receiverType, sema: sema)?.symbol)
        #expect(owner.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "Iterable"])
        let parameter = try #require(signature.parameterTypes.last)
        guard case let .functionType(transform) = sema.types.kind(of: parameter) else {
            Issue.record("Expected Sequence transform")
            return
        }
        let returned = try #require(resolveClassTypeSymbol(transform.returnType, sema: sema)?.symbol)
        #expect(returned.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "Sequence"])
    }

    @Test(arguments: ["List", "Set"], [
        "mapTo", "filterTo", "mapNotNullTo",
        "mapIndexedTo", "filterIndexedTo", "mapIndexedNotNullTo",
    ])
    func eagerDestinationRejectsScalarCallback(receiver: String, member: String) throws {
        _ = try semaContext(from: """
            fun invalid(xs: \(receiver)<Int>, dest: MutableList<Int>) = xs.\(member)(dest,1)
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test(arguments: [false, true])
    func eagerDestinationPreservesTypedCallbacksAndLexicalScalarOverloads(indexed: Bool) throws {
        let map = indexed ? "mapIndexedTo" : "mapTo"
        let filter = indexed ? "filterIndexedTo" : "filterTo"
        let nullableMap = indexed ? "mapIndexedNotNullTo" : "mapNotNullTo"
        let params = indexed ? "Int,Int" : "Int"
        let lambdaParams = indexed ? "i, value" : "value"
        let lambdaValue = indexed ? "i + value" : "value"
        let ctx = try semaContext(from: """
            package probe
            fun List<Int>.\(map)(dest: MutableList<Int>, a:Int): String = "listMap:"+a
            fun Set<Int>.\(filter)(dest: MutableList<Int>, a:Int): String = "setFilter:"+a
            fun List<Int>.\(nullableMap)(dest: MutableList<Int>, a:Int): String = "listNotNull:"+a
            fun a(xs:List<Int>, dest:MutableList<Int>, f:(\(params))->Int): MutableList<Int> = xs.\(map)(dest,f)
            fun b(xs:List<Int>, dest:MutableList<Int>, f:(\(params))->Boolean): MutableList<Int> = xs.\(filter)(dest,f)
            fun c(xs:List<Int>, dest:MutableList<Int>, f:(\(params))->Int?): MutableList<Int> = xs.\(nullableMap)(dest,f)
            fun d(xs:Set<Int>, dest:MutableList<Int>, f:(\(params))->Int): MutableList<Int> = xs.\(map)(dest,f)
            fun e(xs:Set<Int>, dest:MutableList<Int>, f:(\(params))->Boolean): MutableList<Int> = xs.\(filter)(dest,f)
            fun f(xs:Set<Int>, dest:MutableList<Int>, f:(\(params))->Int?): MutableList<Int> = xs.\(nullableMap)(dest,f)
            fun l(xs:List<Int>, dest:MutableList<Int>): String = xs.\(map)(dest,3)
            fun s(xs:Set<Int>, dest:MutableList<Int>): String = xs.\(filter)(dest,4)
            fun n(xs:List<Int>, dest:MutableList<Int>): String = xs.\(nullableMap)(dest,5)
            fun listLambda(xs: List<Int>, dest: MutableList<Int>) {
                val mapped: MutableList<Int> = xs.\(map)(dest) { \(lambdaParams) -> \(lambdaValue) }
                val filtered: MutableList<Int> = xs.\(filter)(dest) { \(lambdaParams) -> \(lambdaValue) > 0 }
                val nonNull: MutableList<Int> = xs.\(nullableMap)(dest) { \(lambdaParams) -> if (value > 0) \(lambdaValue) else null }
            }
            fun setLambda(xs: Set<Int>, dest: MutableList<Int>) {
                val mapped: MutableList<Int> = xs.\(map)(dest) { \(lambdaParams) -> \(lambdaValue) }
                val filtered: MutableList<Int> = xs.\(filter)(dest) { \(lambdaParams) -> \(lambdaValue) > 0 }
                val nonNull: MutableList<Int> = xs.\(nullableMap)(dest) { \(lambdaParams) -> if (value > 0) \(lambdaValue) else null }
            }
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return [map, filter, nullableMap].contains(ctx.interner.resolve(name))
        }
        var names: [String] = []
        var literalCount = 0
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            names.append(callee.fqName.map(ctx.interner.resolve).joined(separator: "."))
            if case let .memberCall(_, _, _, args, _) = ast.arena.expr(call),
               let lambda = args.last?.expr, case .lambdaLiteral = ast.arena.expr(lambda)
            {
                let type = try #require(sema.bindings.exprType(for: lambda))
                guard case let .functionType(function) = sema.types.kind(of: type) else {
                    Issue.record("Expected destination lambda function type")
                    continue
                }
                #expect(function.params == Array(repeating: sema.types.intType, count: indexed ? 2 : 1))
                #expect(binding.parameterMapping == [0: 0, 1: 1])
                if callee.name == ctx.interner.intern(filter) {
                    #expect(function.returnType == sema.types.booleanType)
                }
                literalCount += 1
            }
        }
        #expect(literalCount == 6)
        #expect(names.sorted() == [
            "kotlin.collections.\(filter)", "kotlin.collections.\(filter)",
            "kotlin.collections.\(filter)", "kotlin.collections.\(filter)",
            "kotlin.collections.\(nullableMap)", "kotlin.collections.\(nullableMap)",
            "kotlin.collections.\(nullableMap)", "kotlin.collections.\(nullableMap)",
            "kotlin.collections.\(map)", "kotlin.collections.\(map)",
            "kotlin.collections.\(map)", "kotlin.collections.\(map)",
            "probe.\(filter)", "probe.\(nullableMap)", "probe.\(map)",
        ])
    }

    @Test(arguments: [
        "fun invalid(xs: List<Int>, dest: MutableList<Int>, f:(Int)->Int) = xs.filterTo(dest,f)",
        "fun invalid(xs: Set<Int>, dest: MutableList<Int>, f:(String)->Boolean) = xs.filterTo(dest,f)",
        "fun invalid(xs: List<Int>, dest: MutableList<Int>, f:(Int,Int)->Int) = xs.filterIndexedTo(dest,f)",
        "fun invalid(xs: Set<Int>, dest: MutableList<Int>, f:(String,Int)->Boolean) = xs.filterIndexedTo(dest,f)",
    ])
    func eagerDestinationPredicateValueRequiresApplicableSignature(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test(arguments: [false, true])
    func eagerDestinationPredicateValuesResolveLexicalAndCanonicalOverloads(indexed: Bool) throws {
        let member = indexed ? "filterIndexedTo" : "filterTo"
        let params = indexed ? "Int,Int" : "Int"
        let wrongParams = indexed ? "String,Int" : "String"
        let listCall = indexed ? "f(1,3)" : "f(3)"
        let setCall = indexed ? #"f("abc",3)"# : #"f("abc")"#
        let ctx = try semaContext(from: """
            package probe
            fun List<Int>.\(member)(dest:MutableList<Int>, f:(\(params))->Int):String = "list:" + \(listCall)
            fun Set<Int>.\(member)(dest:MutableList<Int>, f:(\(wrongParams))->Boolean):String = "set:" + \(setCall)
            fun a(xs:List<Int>, dest:MutableList<Int>, f:(\(params))->Boolean): MutableList<Int> =
                xs.\(member)(dest,f)
            fun b(xs:Set<Int>, dest:MutableList<Int>, f:(\(params))->Boolean): MutableList<Int> =
                xs.\(member)(dest,f)
            fun e(xs:List<Int>, dest:MutableList<Int>, f:(\(params))->Int): String =
                xs.\(member)(dest,f)
            fun f(xs:Set<Int>, dest:MutableList<Int>, f:(\(wrongParams))->Boolean): String =
                xs.\(member)(dest,f)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ctx.interner.resolve(name) == member
        }
        var names: [String] = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            names.append(callee.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(names.sorted() == [
            "kotlin.collections.\(member)", "kotlin.collections.\(member)",
            "probe.\(member)", "probe.\(member)",
        ])
    }

    @Test(arguments: ["List", "Set"], [false, true])
    func eagerDestinationMapValueRequiresApplicableSignature(receiver: String, indexed: Bool) throws {
        let params = indexed ? "String,Int" : "String"
        let map = indexed ? "mapIndexedTo" : "mapTo"
        let nullableMap = indexed ? "mapIndexedNotNullTo" : "mapNotNullTo"
        for (member, result) in [(map, "Int"), (nullableMap, "Int?")] {
            _ = try semaContext(from: """
                fun invalid(xs: \(receiver)<Int>, dest: MutableList<Int>, f:(\(params))->\(result)) =
                    xs.\(member)(dest,f)
                """, expecting: [.error(atLeast: true)], includeStdlib: true)
        }
    }

    @Test(arguments: [false, true])
    func eagerDestinationMapValuesResolveTypedCanonicalAndLexicalOverloads(indexed: Bool) throws {
        let map = indexed ? "mapIndexedTo" : "mapTo"
        let nullableMap = indexed ? "mapIndexedNotNullTo" : "mapNotNullTo"
        let params = indexed ? "Int,Int" : "Int"
        let wrongParams = indexed ? "String,Int" : "String"
        let call = indexed ? #"f("abc",3)"# : #"f("abc")"#
        let ctx = try semaContext(from: """
            package probe
            fun List<Int>.\(map)(dest:MutableList<Int>, f:(\(wrongParams))->Int):String = "map:" + \(call)
            fun Set<Int>.\(nullableMap)(dest:MutableList<Int>, f:(\(wrongParams))->Int?):String = "notNull:" + \(call)
            fun a(xs:List<Int>, dest:MutableList<Int>, f:(\(params))->Int): MutableList<Int> = xs.\(map)(dest,f)
            fun b(xs:Set<Int>, dest:MutableList<Int>, f:(\(params))->Int): MutableList<Int> = xs.\(map)(dest,f)
            fun c(xs:List<Int>, dest:MutableList<Int>, f:(\(params))->Int?): MutableList<Int> = xs.\(nullableMap)(dest,f)
            fun d(xs:Set<Int>, dest:MutableList<Int>, f:(\(params))->Int?): MutableList<Int> = xs.\(nullableMap)(dest,f)
            fun e(xs:List<Int>, dest:MutableList<Int>, f:(\(wrongParams))->Int): String = xs.\(map)(dest,f)
            fun f(xs:Set<Int>, dest:MutableList<Int>, f:(\(wrongParams))->Int?): String = xs.\(nullableMap)(dest,f)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return [map, nullableMap].contains(ctx.interner.resolve(name))
        }
        var names: [String] = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            names.append(callee.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(names.sorted() == [
            "kotlin.collections.\(nullableMap)", "kotlin.collections.\(nullableMap)",
            "kotlin.collections.\(map)", "kotlin.collections.\(map)",
            "probe.\(nullableMap)", "probe.\(map)",
        ])
    }

    @Test(arguments: ["List", "Set"], [false, true])
    func destinationIterableTransformValueRejectsWrongSignature(receiver: String, indexed: Bool) throws {
        let member = indexed ? "flatMapIndexedTo" : "flatMapTo"
        let params = indexed ? "Int,Int" : "Int"
        let wrongParams = indexed ? "String,Int" : "String"
        for returned in ["Iterable", "List", "Collection", "Set", "Bag"] {
            let resultType = returned == "Bag" ? "Bag" : "\(returned)<Int>"
            let declaration = returned == "Bag" ? "interface Bag : Iterable<Int>" : ""
            for transform in ["(\(params))->\(resultType)?", "(\(wrongParams))->\(resultType)"] {
                _ = try semaContext(from: """
                    \(declaration)
                    fun invalid(xs: \(receiver)<Int>, dest: MutableList<Int>, f:\(transform)) =
                        xs.\(member)(dest,f)
                    """, expecting: [.error(atLeast: true)], includeStdlib: true)
            }
        }
    }

    @Test(arguments: [false, true], ["Iterable", "List", "Collection", "Set", "Bag"])
    func destinationIterableTransformValuesUseApplicableSourceAndLexicalOverloads(indexed: Bool, returned: String) throws {
        let member = indexed ? "flatMapIndexedTo" : "flatMapTo"
        let params = indexed ? "Int,Int" : "Int"
        let wrongParams = indexed ? "String,Int" : "String"
        let invoke = indexed ? #"f("abc",3)"# : #"f("abc")"#
        let resultType = returned == "Bag" ? "Bag" : "\(returned)<Int>"
        let declaration = returned == "Bag" ? "interface Bag : Iterable<Int>" : ""
        let ctx = try semaContext(from: """
            package probe
            \(declaration)
            fun List<Int>.\(member)(dest:MutableList<Int>, f:(\(wrongParams))->\(resultType)):String =
                "list:" + \(invoke).toList().size
            fun Set<Int>.\(member)(dest:MutableList<Int>, f:(\(wrongParams))->\(resultType)):String =
                "set:" + \(invoke).toList().size
            fun a(xs:List<Int>, dest:MutableList<Int>, f:(\(params))->\(resultType)):MutableList<Int> = xs.\(member)(dest,f)
            fun b(xs:Set<Int>, dest:MutableList<Int>, f:(\(params))->\(resultType)):MutableList<Int> = xs.\(member)(dest,f)
            fun c(xs:List<Int>, dest:MutableList<Int>, f:(\(wrongParams))->\(resultType)):String = xs.\(member)(dest,f)
            fun d(xs:Set<Int>, dest:MutableList<Int>, f:(\(wrongParams))->\(resultType)):String = xs.\(member)(dest,f)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ctx.interner.resolve(name) == member
        }
        var targets: [String] = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(callee.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == [
            "kotlin.collections.\(member)", "kotlin.collections.\(member)",
            "probe.\(member)", "probe.\(member)",
        ])
    }
}

@Suite
struct SequenceDestinationOverloadResolutionTests {
    @Test
    func preservesConcreteDestinationAndNamedBinding() throws {
        let ctx = try semaContext(from: """
        fun collect(values: Sequence<Int>, destination: MutableSet<Number>): MutableSet<Number> =
            values.toCollection(destination = destination)
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ids = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            if case let .memberCall(_, name, _, _, _) = expression {
                return ctx.interner.resolve(name) == "toCollection"
            }
            return false
        }
        let id = try #require(ids.first)
        let binding = try #require(sema.bindings.callBinding(for: id))
        let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(selected.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "toCollection"])
        #expect(binding.parameterMapping == [0: 0])
        let collect = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("collect")]))
        #expect(sema.bindings.exprType(for: id) == sema.symbols.functionSignature(for: collect)?.returnType)
    }

    @Test(arguments: [false, true])
    func rejectsUnknownLabelAndIncompatibleTypedDestination(incompatibleType: Bool) throws {
        let label = incompatibleType ? "destination" : "unknown"
        let destinationType = incompatibleType ? "String" : "Int"
        _ = try semaContext(from: """
        fun invalid(values: Sequence<Int>, destination: MutableList<\(destinationType)>) =
            values.toCollection(\(label) = destination)
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test(arguments: ["List", "Sequence"])
    func rejectsInapplicableBundledDestinationsEvenForNestedFactories(receiver: String) throws {
        _ = try semaContext(from: """
        fun wrongLabel(values: \(receiver)<Int>) =
            values.toCollection(wrong = mutableListOf<Int>())
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        _ = try semaContext(from: """
        fun incompatible(values: \(receiver)<Int>) =
            values.toCollection(destination = mutableListOf<String>())
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }
}

@Suite
struct MapCollectionDestinationDeclarationTests {
    @Test
    func mapTransformsBindReorderedArgumentsAndInferDestination() throws {
        let ctx = try semaContext(from: """
            fun transform(input: Map<out Number, String?>, destination: MutableList<Any?>) {
                val result: MutableList<Any?> =
                    input.mapTo(transform = { it.value?.length }, destination = destination)
                val nonNull = input.mapNotNullTo(mutableListOf()) { it.value?.length }
            }
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (name, mapping) in [("mapTo", [0: 1, 1: 0]), ("mapNotNullTo", [0: 0, 1: 1])] {
            let calls = memberCallExprIDs(named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", name])
            #expect(binding.parameterMapping == mapping)
            #expect(binding.substitutedTypeArguments.count == 4)
        }
    }

    @Test
    func inappropriateDestinationElementTypeDoesNotBind() throws {
        let ctx = try semaContext(from: """
            fun transform(input: Map<Int, String?>, destination: MutableList<String>) {
                input.mapTo(destination) { it.value?.length }
                input.mapNotNullTo(destination = destination, transform = { it.value?.length })
            }
            """, expecting: [.error(count: 2)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["mapTo", "mapNotNullTo"] {
            let calls = memberCallExprIDs(named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            #expect(sema.bindings.callBinding(for: call) == nil)
        }
    }
}

@Suite
struct MapFilterDestinationDeclarationTests {
    @Test
    func mapFiltersBindRealSignatureWithReorderedLabelsAndNestedDestination() throws {
        let ctx = try semaContext(from: """
            fun filter(input: Map<out Number, String?>, destination: MutableMap<Any, String?>) {
                val keep: MutableMap<Any, String?> = input.filterTo(
                    predicate = { it.value != null }, destination = destination
                )
                val excluded = input.filterNotTo(mutableMapOf()) { it.value != null }
            }
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (name, mapping) in [("filterTo", [0: 1, 1: 0]), ("filterNotTo", [0: 0, 1: 1])] {
            let calls = memberCallExprIDs(named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", name])
            #expect(binding.parameterMapping == mapping)
            #expect(binding.substitutedTypeArguments.count == 3)
        }
    }

    @Test
    func incompatibleMapDestinationIsRejectedBeforeLowering() throws {
        let ctx = try semaContext(from: """
            fun filter(input: Map<Int, String>, destination: MutableMap<Int, Int>) {
                input.filterTo(destination) { true }
                input.filterNotTo(destination = destination, predicate = { false })
            }
            """, expecting: [.error(count: 2)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["filterTo", "filterNotTo"] {
            let calls = memberCallExprIDs(named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            #expect(sema.bindings.callBinding(for: call) == nil)
        }
    }
}

@Suite
struct MapTransformDestinationDeclarationTests {
    @Test
    func inferredDestinationAndReorderedLabelsUseDeclaredSignatures() throws {
        let ctx = try semaContext(from: """
            fun transform(input: Map<out Number, String?>, destination: MutableMap<Any, String?>) {
                val keys: MutableMap<Any, String?> = input.mapKeysTo(
                    transform = { "key:" + it.key.toString() }, destination = destination
                )
                val values: MutableMap<Number, Int?> = input.mapValuesTo(mutableMapOf()) { it.value?.length }
            }
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (name, mapping) in [("mapKeysTo", [0: 1, 1: 0]), ("mapValuesTo", [0: 0, 1: 1])] {
            let calls = memberCallExprIDs(named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", name])
            #expect(binding.parameterMapping == mapping)
            #expect(binding.substitutedTypeArguments.count == 4)
        }
    }

    @Test
    func incompatibleDestinationTypeDoesNotBind() throws {
        let ctx = try semaContext(from: """
            fun transform(input: Map<Int, String>, keys: MutableMap<Int, String>, values: MutableMap<Int, String>) {
                input.mapKeysTo(destination = keys, transform = { it.key.toString() })
                input.mapValuesTo(destination = values, transform = { it.value.length })
            }
            """, expecting: [.error(count: 2)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["mapKeysTo", "mapValuesTo"] {
            let calls = memberCallExprIDs(named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            #expect(sema.bindings.callBinding(for: call) == nil)
        }
    }
}
