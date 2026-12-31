@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct PrimitiveArrayExtensionLexicalPrecedenceTests {
    private func context(_ user: String) -> CompilationContext {
        let ctx = makeContextFromSource(user, includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "__bundled_kotlin/collections/PrimitiveArrayHOF.kt", contents: Data("""
            package kotlin.collections
            public external fun <R> IntArray.flatMap(transform: (Int) -> Iterable<R>): List<R>
            public external fun IntArray.maxOf(selector: (Int) -> Int): Int
            public external fun <R> UIntArray.flatMap(transform: (UInt) -> Iterable<R>): List<R>
            public fun LongArray.sumOf(selector: (Long) -> Long): Long = 0L
            public fun IntArray.copyInto(destination: IntArray, destinationOffset: Int): IntArray = destination
            """.utf8), origin: .bundledStdlib)
        return ctx
    }

    @Test
    func applicableLexicalPrimitiveArrayExtensionsWinForDirectAndSafeCalls() throws {
        let ctx = context("""
            package probe
            fun IntArray.flatMap(transform: (Int) -> List<Int>): String = "local"
            fun IntArray.maxOf(selector: (Int) -> Int): String = "local"
            fun flat(a: IntArray, f: (Int) -> List<Int>): String = a.flatMap(f)
            fun max(a: IntArray, f: (Int) -> Int): String = a.maxOf(f)
            fun flatSafe(a: IntArray?, f: (Int) -> List<Int>): String? = a?.flatMap(f)
            fun maxSafe(a: IntArray?, f: (Int) -> Int): String? = a?.maxOf(f)
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertOwners(ctx, package: ["probe"], count: 4)
    }

    @Test
    func inapplicableLexicalExtensionsFallThroughToBundledDeclarations() throws {
        let ctx = context("""
            package probe
            fun IntArray.flatMap(transform: (String) -> List<Int>): String = "local"
            fun IntArray.maxOf(selector: (String) -> Int): String = "local"
            fun flat(a: IntArray, f: (Int) -> List<Int>): List<Int> = a.flatMap(f)
            fun max(a: IntArray, f: (Int) -> Int): Int = a.maxOf(f)
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertOwners(ctx, package: ["kotlin", "collections"], count: 2)
    }

    @Test
    func declaredPrimitiveArrayFunctionsRemainAvailableForDirectAndSafeCalls() throws {
        let ctx = context("""
            fun flat(a: IntArray, f: (Int) -> List<Int>): List<Int> = a.flatMap(f)
            fun max(a: IntArray, f: (Int) -> Int): Int = a.maxOf(f)
            fun flatSafe(a: IntArray?, f: (Int) -> List<Int>): List<Int>? = a?.flatMap(f)
            fun maxSafe(a: IntArray?, f: (Int) -> Int): Int? = a?.maxOf(f)
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertOwners(ctx, package: ["kotlin", "collections"], count: 4)
    }

    @Test
    func incompatibleCallbackTypesStillFail() throws {
        let ctx = context("""
            fun flat(a: IntArray, f: (String) -> List<Int>) = a.flatMap(f)
            fun max(a: IntArray, f: (String) -> Int) = a.maxOf(f)
            """)
        try? runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0473" }.count == 2)
    }

    @Test
    func namedLabelMismatchKeepsBundledArrayExtension() throws {
        let ctx = context("""
            package probe
            private fun LongArray.sumOf(operation: (Long) -> Long): Long = 9L
            fun standard(a: LongArray): Long = a.sumOf(selector = { 3L })
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertOwners(ctx, package: ["kotlin", "collections"], count: 1, names: ["sumOf"])
    }

    @Test(arguments: [true, false])
    func multipleArgumentsChooseTheViableLexicalTier(argumentFitsNearer: Bool) throws {
        let parameter = argumentFitsNearer ? "Int" : "String"
        let ctx = context("""
            package probe
            private fun IntArray.copyInto(
                destination: IntArray, destinationOffset: \(parameter), useDefaults: Boolean = true
            ): IntArray = destination
            fun use(a: IntArray, b: IntArray) = a.copyInto(b, destinationOffset = 1)
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertOwners(
            ctx, package: argumentFitsNearer ? ["probe"] : ["kotlin", "collections"],
            count: 1, names: ["copyInto"]
        )
    }

    @Test(arguments: [true, false])
    func suspendTierRetainsOrdinaryContextCheck(isSuspendCaller: Bool) throws {
        let modifier = isSuspendCaller ? "suspend " : ""
        let ctx = context("""
            package probe
            private suspend fun IntArray.copyInto(
                destination: IntArray, destinationOffset: Int, flag: Boolean = false
            ): IntArray = destination
            \(modifier)fun use(a: IntArray, b: IntArray): IntArray = a.copyInto(b, destinationOffset = 1)
            """)
        if isSuspendCaller {
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try assertOwners(ctx, package: ["probe"], count: 1, names: ["copyInto"])
        } else {
            try? runSema(ctx)
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0308" })
        }
    }

    @Test
    func unsignedPrimitiveArrayFlatMapBindsBundledDeclaration() throws {
        let ctx = context("""
            fun flat(a: UIntArray, f: (UInt) -> List<Int>): List<Int> = a.flatMap(f)
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertOwners(ctx, package: ["kotlin", "collections"], count: 1)
    }

    private func assertOwners(
        _ ctx: CompilationContext, package: [String], count: Int,
        names: Set<String> = ["flatMap", "maxOf"]
    ) throws {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var owners: [[String]] = []
        for (index, expression) in ast.arena.exprs.enumerated() {
            let name: InternedString
            let range: SourceRange
            switch expression {
            case let .memberCall(_, callee, _, _, site), let .safeMemberCall(_, callee, _, _, site):
                (name, range) = (callee, site)
            default:
                continue
            }
            guard ctx.sourceManager.origin(of: range.start.file) == .user,
                  names.contains(ctx.interner.resolve(name))
            else { continue }
            let id = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: id))
            let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
            owners.append(Array(selected.fqName.dropLast()).map(ctx.interner.resolve))
        }
        #expect(owners.count == count)
        #expect(owners.allSatisfy { $0 == package })
    }
}

@Suite(.serialized)
struct PrimitiveArrayInitializerTemplateResolutionTests {
    @Test
    func primitiveConstructorsRetainSourceMembersAndArityOverloads() throws {
        let types = ["Boolean", "Byte", "Char", "Double", "Float", "Long", "Short"]
        let common = "kotlin/PrimitiveArrayInitConstructors.kt"
        let catalog = try BundledStdlib.collectBundledStdlibSources()
        // Run the ordinary declaration controls identically before and after
        // moving the seven real source files into one virtual source.
        let initializerPaths = catalog.contains { $0.path == "__bundled_\(common)" }
            ? [common] : types.map { "kotlin/\($0)Array/Stdlib.kt" }
        let source = types.map { type in
            """
            fun direct\(type)(value: \(type)): \(type)Array = \(type)Array(2) { value }
            fun sizeRef\(type)(): (Int) -> \(type)Array = ::\(type)Array
            fun initRef\(type)(): (Int, (Int) -> \(type)) -> \(type)Array = ::\(type)Array
            fun nonLocal\(type)(value: \(type)): \(type) {
                \(type)Array(2) { return value }
                return value
            }
            """
        }.joined(separator: "\n")
        let ctx = try semaContext(from: source, includeStdlib: false,
            bundledStdlibFiles: initializerPaths + ["kotlin/PrimitiveArraySizeConstructors.kt", "kotlin/internal/Annotations.kt"])
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for type in types {
            let name = ctx.interner.intern(type + "Array")
            let fqName = [ctx.interner.intern("kotlin"), name]
            let initSymbol = try #require(sema.symbols.lookupAll(fqName: fqName).first {
                sema.symbols.isSourceBackedSymbol($0)
                    && sema.symbols.functionSignature(for: $0)?.parameterTypes.count == 2
            })
            let sizeSymbol = try #require(sema.symbols.lookupAll(fqName: fqName).first {
                sema.symbols.isSourceBackedSymbol($0)
                    && sema.symbols.functionSignature(for: $0)?.parameterTypes.count == 1
            })
            #expect(initSymbol != sizeSymbol)
            #expect(sema.symbols.symbol(initSymbol)?.flags.contains(.inlineFunction) == true)
            #expect(sema.symbols.externalLinkName(for: initSymbol) == nil)
            #expect(sema.symbols.externalLinkName(for: sizeSymbol) == "kk_array_new_checked")
            let direct = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
                guard case let .call(callee, _, args, _) = expression,
                      args.count == 2,
                      case let .nameRef(calleeName, _) = ast.arena.expr(callee)
                else { return false }
                return calleeName == name
            }
            #expect(direct.count == 2)
            for call in direct {
                #expect(sema.bindings.callBinding(for: call)?.chosenCallee == initSymbol)
            }
            let references = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
                if case let .callableRef(_, member, _) = expression { return member == name }
                return false
            }
            #expect(references.count == 2)
            let chosen = references.compactMap {
                sema.bindings.callableReferenceBinding(for: $0)?.chosenCallee ?? sema.bindings.identifierSymbol(for: $0)
            }
            #expect(Set(chosen) == [sizeSymbol, initSymbol])
        }
    }
}

@Suite
struct PrimitiveArrayElementClassificationTests {
    @Test
    func classifiesEveryPrimitiveArrayWithoutBundledStdlib() throws {
        let ctx = try semaContext(from: "fun marker() {}", includeStdlib: false)
        let sema = try #require(ctx.sema)
        let classifier = ReceiverClassifier(sema: sema, interner: ctx.interner)
        let types = sema.types
        let expected: [(String, TypeID)] = [
            ("IntArray", types.intType),
            ("LongArray", types.longType),
            ("ShortArray", types.intType),
            ("ByteArray", types.intType),
            ("UByteArray", types.ubyteType),
            ("UShortArray", types.ushortType),
            ("UIntArray", types.uintType),
            ("ULongArray", types.ulongType),
            ("DoubleArray", types.doubleType),
            ("FloatArray", types.floatType),
            ("BooleanArray", types.booleanType),
            ("CharArray", types.charType),
        ]
        for (name, element) in expected {
            #expect(classifier.primitiveArrayElementType(className: ctx.interner.intern(name)) == element)
        }
        for name in ["Array", "List", "String", "UnknownArray", ""] {
            #expect(classifier.primitiveArrayElementType(className: ctx.interner.intern(name)) == nil)
        }
    }

    @Test
    func annotationArrayLiteralSelectsPrimitiveFactoryWithoutBundledStdlib() throws {
        _ = try semaContext(from: ["""
            package kotlin
            fun intArrayOf(vararg elements: Int): IntArray = elements
            """, """
            annotation class Tag(val numbers: IntArray)
            @Tag([1, 2]) class Tagged
            """], includeStdlib: false)
    }

    @Test
    func primitiveArrayContainsFallbackWithoutBundledStdlib() throws {
        _ = try semaContext(from: """
            fun hasInt(value: Int, values: IntArray): Boolean = value in values
            fun hasChar(value: Char, values: CharArray): Boolean = value in values
            """, includeStdlib: false)
    }
}
