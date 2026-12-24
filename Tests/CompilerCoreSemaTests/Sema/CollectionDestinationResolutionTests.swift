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
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return [map, filter, nullableMap].contains(ctx.interner.resolve(name))
        }
        var names: [String] = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            names.append(callee.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(names.sorted() == [
            "kotlin.collections.\(filter)", "kotlin.collections.\(filter)",
            "kotlin.collections.\(nullableMap)", "kotlin.collections.\(nullableMap)",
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
