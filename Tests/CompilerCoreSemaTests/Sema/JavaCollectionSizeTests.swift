@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct JavaCollectionSizeTests {
    @Test
    func javaCollectionListSizes() throws {
        let source = """
        import java.util.Collections
        import java.util.LinkedList
        fun <L : List<Int>> bounded(values: L) = Collections.checkedList(values, Int::class.java).size
        fun bundledGetter(list: LinkedList<Int>): Boolean = list.isEmpty
        fun ordinaryCall(list: LinkedList<Int>): Boolean = list.isEmpty()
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
        let errors = context.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let getter = context.interner.intern("isEmpty")
        var calls: [SymbolID] = []
        var explicit = Set<Bool>()
        for (index, expression) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, name, _, _, range) = expression, name == getter,
                  context.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            let id = ExprID(rawValue: Int32(index))
            calls.append(try #require(sema.bindings.callBinding(for: id)?.chosenCallee))
            explicit.insert(ast.arena.isExplicitCall(id))
            #expect(sema.bindings.exprType(for: id) == sema.types.booleanType)
        }
        #expect(calls.count == 2)
        #expect(Set(calls).count == 1)
        #expect(explicit == [false, true])
    }

    @Test
    func checkedListRetainsInvariantElementType() throws {
        let context = makeContextFromSource("""
        import java.util.Collections
        fun wrong(values: MutableList<Int>) = Collections.checkedList(values, String::class.java)
        fun widened(values: MutableList<String>) = Collections.checkedList(values, Any::class.java)
        """, includeStdlib: true)
        do { try runSema(context) } catch {}
        let errors = context.errorDiagnostics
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
            let errors = context.errorDiagnostics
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

extension JavaCollectionSizeTests {
    @Test
    func checkedListSelectsLastPushedCompatibleBoundThroughCaptureAndCycle() throws {
        let context = try semaContext(from: """
        package java.util
        object Collections {
            fun <T> checkedList(list: MutableList<T>, type: T): MutableList<T> = list
        }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let interner = context.interner
        let checkedList = try #require(sema.symbols.lookup(
            fqName: KnownCompilerNames(interner: interner).javaUtilCollectionsCheckedListFQName
        ))
        let symbol = try #require(sema.symbols.symbol(checkedList))
        let signature = try #require(sema.symbols.functionSignature(for: checkedList))
        sema.bundledIndex.insert(BundledMemberKey(
            ownerFQName: Array(symbol.fqName.dropLast()), name: symbol.name, arity: 2
        ))
        let list = try #require(sema.symbols.lookup(fqName: ["kotlin", "collections", "List"].map(interner.intern)))
        let mutableList = try #require(sema.symbols.lookup(
            fqName: ["kotlin", "collections", "MutableList"].map(interner.intern)
        ))

        let parameterName = interner.intern("Cycle")
        let parameter = sema.symbols.define(
            kind: .typeParameter, name: parameterName, fqName: [parameterName],
            declSite: nil, visibility: .private
        )
        let cycle = sema.types.make(.typeParam(TypeParamType(symbol: parameter)))
        let left = sema.types.make(.classType(ClassType(classSymbol: list, args: [.invariant(sema.types.intType)])))
        let rightArguments: [TypeArg] = [.out(sema.types.stringType)]
        let right = sema.types.make(.classType(ClassType(classSymbol: list, args: rightArguments)))
        let wrongArity = sema.types.make(.classType(ClassType(
            classSymbol: list, args: [.invariant(sema.types.intType), .star]
        )))
        sema.symbols.setTypeParameterUpperBounds([left, right, cycle, wrongArity], for: parameter)
        let upper = sema.types.make(.intersection([left, cycle]))
        let capture = sema.types.makeNullable(sema.types.makeCapturedType(
            parameter: try #require(signature.typeParameterSymbols.first), lower: sema.types.nothingType, upper: upper
        ))

        let location = CompilerCore.SourceLocation(file: FileID(rawValue: 0), offset: 0)
        let call = CallExpr(
            range: SourceRange(start: location, end: location),
            calleeName: symbol.name,
            args: [CallArg(type: capture), CallArg(type: signature.parameterTypes[1])]
        )
        let resolver = OverloadResolver()
        let mapped = resolver.javaCheckedListCall(call, symbol: symbol, signature: signature, ctx: sema)
        #expect(sema.types.kind(of: mapped.args[0].type) == .classType(ClassType(
            classSymbol: mutableList, args: rightArguments, nullability: .nullable
        )))

        sema.symbols.setTypeParameterUpperBounds([cycle, wrongArity], for: parameter)
        let rejected = call.replacingArgumentTypes([0: cycle])
        let unchanged = resolver.javaCheckedListCall(rejected, symbol: symbol, signature: signature, ctx: sema)
        #expect(unchanged.args[0].type == cycle)
    }
}
