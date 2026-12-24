#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ArrayOfTypeSafetyTests {

    @Test
    func testArrayOfTypeSafetyClean() throws {

        let sources: [String] = [
            """
            package sample0

                    fun main() {
                        val arr = arrayOf(1, 2, 3)
                        val x = arr.get(0)
                        println(x)
                    }

            """,
            """
            package sample1

                    fun main() {
                        val arr = arrayOf("a", "b", "c")
                        val s = arr.size
                        println(s)
                    }

            """,
            """
            package sample2

                    fun main() {
                        val values: Array<String?> = arrayOfNulls<String>(3)
                        val first: String? = values[0]
                        println(first == null)
                    }

            """,
            """
            package sample3

                    fun main() {
                        val arr = arrayOf(1, 2, 3)
                        val b = arr.contains(2)
                        println(b)
                    }

            """,
            """
            package sample4

                    fun main() {
                        val arr = arrayOf(1, 2, 3, 4)
                        val idx = arr.binarySearch(3, compareBy<Int> { it })
                        println(idx)
                    }

            """,
            """
            package sample5

                    fun main(values: Array<out Int>) {
                        val idx = values.binarySearch(3, compareBy<Int> { it })
                        println(idx)
                    }

            """,
            """
            package sample6

                    fun main() {
                        val stringArray = arrayOf("a", "c", "e", "g")
                        val stringIndex = stringArray.binarySearch("c")
                        val stringRangeIndex = stringArray.binarySearch("d", 1, 4)

                        val boolArray = arrayOf(false, true)
                        val boolIndex = boolArray.binarySearch(false)

                        val intArray = intArrayOf(10, 20, 30, 40)
                        val intIndex = intArray.binarySearch(20)
                        val intFromIndex = intArray.binarySearch(30, 1)

                        val uintArray = uintArrayOf(10u, 20u, 30u, 40u)
                        val uintIndex = uintArray.binarySearch(30u)

                        val ulongArray = ulongArrayOf(10uL, 20uL, 30uL, 40uL)
                        val ulongRangeIndex = ulongArray.binarySearch(40uL, 1, 4)

                        println(stringIndex)
                        println(stringRangeIndex)
                        println(boolIndex)
                        println(intIndex)
                        println(intFromIndex)
                        println(uintIndex)
                        println(ulongRangeIndex)
                    }

            """,
            """
            package sample7

                    fun main() {
                        val arr = arrayOf(1, 2, 3)
                        val x = arr.get(0)
                    }

            """,
            """
            package sample8

                    fun main() {
                        val arr = intArrayOf(10, 20, 30)
                        val x = arr.get(0)
                        println(x)
                    }

            """,
            """
            package sample9

                    fun main() {
                        val arr = UShortArray(3) { it.toUShort() }
                        val x = arr.get(0)
                        println(x)
                    }

            """,
            """
            package sample10

                    fun main() {
                        val arr = UByteArray(3) { it.toUByte() }
                        val x = arr.get(0)
                        println(x)
                    }

            """,
            """
            package sample11

                    fun main() {
                        val arr = ushortArrayOf(1.toUShort(), 2.toUShort(), 65535.toUShort())
                        val x = arr[2]
                        println(x)
                    }

            """,
            """
            package sample12

                    fun main() {
                        val arr = ubyteArrayOf(1.toUByte(), 2.toUByte(), 255.toUByte())
                        val x = arr.get(1)
                        println(x)
                    }

            """,
            """
            package sample13

                    fun main() {
                        val arr = arrayOf(1, 3, 4, 7, 9)
                        val index = arr.binarySearch(4, 1, 4)
                        println(index)
                    }

            """,
            """
            package sample14

                    fun main() {
                        val arr = ULongArray(3) { it.toULong() }
                        val index = arr.binarySearch(1uL, 0, 3)
                        println(index)
                    }

            """,
            """
            package sample15

                    fun main() {
                        val a: Array<List<Int>> = arrayOf(listOf(4, 5), listOf(6))
                        println(a[0][0])
                        println(a[1][0])
                    }

            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            #expect(!ctx.diagnostics.hasError, "Expected array type safety tests to type-check cleanly, got: \(ctx.diagnostics.diagnostics)")

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let interner = ctx.interner
            let names = KnownCompilerNames(interner: interner)
            let arrayName = interner.intern("arr")
            let elementName = interner.intern("x")
            let ushortArray = try #require(sema.symbols.lookup(fqName: names.kotlinUShortArrayFQName))
            let ubyteArray = try #require(sema.symbols.lookup(fqName: names.kotlinUByteArrayFQName))

            do {

                assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)

            }

            do {

                assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)

            }

            do {

                assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)

            }

            do {

                assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)

            }

            do {

                assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)

            }

            do {

                assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)

            }

            do {

                let samplePath = paths[6]

                assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)

                let mainBody = try #require(findMainBodyStatements(in: ast, path: samplePath, ctx: ctx, interner: interner))
                let expectedNames = Set([
                    "stringIndex",
                    "stringRangeIndex",
                    "boolIndex",
                    "intIndex",
                    "intFromIndex",
                    "uintIndex",
                    "ulongRangeIndex",
                ].map(interner.intern))
                var seenNames: Set<InternedString> = []
                for exprID in mainBody {
                    guard let expr = ast.arena.expr(exprID),
                          case let .localDecl(name, _, _, initializer, _, _, _) = expr,
                          let initializer,
                          let boundType = sema.bindings.exprType(for: initializer)
                    else { continue }

                    guard expectedNames.contains(name) else { continue }

                    #expect(
                        boundType == sema.types.intType,
                        "Expected \(interner.resolve(name)) to be typed as Int."
                    )
                    seenNames.insert(name)
                }
                #expect(seenNames == expectedNames)

            }

            do {

                let samplePath = paths[7]



                let mainBody = try #require(findMainBodyStatements(in: ast, path: samplePath, ctx: ctx, interner: interner))
                var foundGetResult = false
                for exprID in mainBody {
                    guard let expr = ast.arena.expr(exprID),
                          case let .localDecl(_, _, _, initializer, _, _, _) = expr,
                          let initializer,
                          let boundType = sema.bindings.exprType(for: initializer)
                    else { continue }
                    if boundType == sema.types.intType {
                        foundGetResult = true
                    }
                }
                #expect(foundGetResult, "Expected arr.get(0) to be typed as Int, not Any.")

            }

            do {

                assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)

            }

            do {

                let samplePath = paths[9]

                assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)

                let mainBody = try #require(findMainBodyStatements(in: ast, path: samplePath, ctx: ctx, interner: interner))

                var foundUShortArray = false
                var foundUShortGet = false
                for exprID in mainBody {
                    guard let expr = ast.arena.expr(exprID),
                          case let .localDecl(name, _, _, initializer, _, _, _) = expr,
                          let initializer,
                          let boundType = sema.bindings.exprType(for: initializer)
                    else { continue }

                    if name == arrayName,
                       case let .classType(classType) = sema.types.kind(of: boundType)
                    {
                        foundUShortArray = classType.classSymbol == ushortArray
                    }

                    if name == elementName {
                        foundUShortGet = boundType == sema.types.ushortType
                    }
                }

                #expect(foundUShortArray, "Expected arr to be typed as UShortArray.")
                #expect(foundUShortGet, "Expected arr.get(0) to be typed as UShort.")

            }

            do {

                let samplePath = paths[10]

                assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)

                let mainBody = try #require(findMainBodyStatements(in: ast, path: samplePath, ctx: ctx, interner: interner))

                var foundUByteArray = false
                var foundUByteGet = false
                for exprID in mainBody {
                    guard let expr = ast.arena.expr(exprID),
                          case let .localDecl(name, _, _, initializer, _, _, _) = expr,
                          let initializer,
                          let boundType = sema.bindings.exprType(for: initializer)
                    else { continue }

                    if name == arrayName,
                       case let .classType(classType) = sema.types.kind(of: boundType)
                    {
                        foundUByteArray = classType.classSymbol == ubyteArray
                    }

                    if name == elementName {
                        foundUByteGet = boundType == sema.types.ubyteType
                    }
                }

                #expect(foundUByteArray, "Expected arr to be typed as UByteArray.")
                #expect(foundUByteGet, "Expected arr.get(0) to be typed as UByte.")

            }

            do {

                let samplePath = paths[11]

                assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)

                let mainBody = try #require(findMainBodyStatements(in: ast, path: samplePath, ctx: ctx, interner: interner))

                var foundUShortArray = false
                var foundIndexedUShort = false
                for exprID in mainBody {
                    guard let expr = ast.arena.expr(exprID),
                          case let .localDecl(name, _, _, initializer, _, _, _) = expr,
                          let initializer,
                          let boundType = sema.bindings.exprType(for: initializer)
                    else { continue }

                    if name == arrayName,
                       case let .classType(classType) = sema.types.kind(of: boundType)
                    {
                        foundUShortArray = classType.classSymbol == ushortArray
                    }

                    if name == elementName {
                        foundIndexedUShort = boundType == sema.types.ushortType
                    }
                }

                #expect(foundUShortArray, "Expected ushortArrayOf(...) to produce UShortArray.")
                #expect(foundIndexedUShort, "Expected indexed access to produce UShort.")

            }

            do {

                let samplePath = paths[12]

                assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)

                let mainBody = try #require(findMainBodyStatements(in: ast, path: samplePath, ctx: ctx, interner: interner))

                var foundUByteArray = false
                var foundIndexedUByte = false
                for exprID in mainBody {
                    guard let expr = ast.arena.expr(exprID),
                          case let .localDecl(name, _, _, initializer, _, _, _) = expr,
                          let initializer,
                          let boundType = sema.bindings.exprType(for: initializer)
                    else { continue }

                    if name == arrayName,
                       case let .classType(classType) = sema.types.kind(of: boundType)
                    {
                        foundUByteArray = classType.classSymbol == ubyteArray
                    }

                    if name == elementName {
                        foundIndexedUByte = boundType == sema.types.ubyteType
                    }
                }

                #expect(foundUByteArray, "Expected ubyteArrayOf(...) to produce UByteArray.")
                #expect(foundIndexedUByte, "Expected indexed access to produce UByte.")

            }

            do {

                assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)

            }

            do {

                assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)

            }

            do {

                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)

                let samplePath = paths[15]
                let mainBody = try #require(findMainBodyStatements(in: ast, path: samplePath, ctx: ctx, interner: interner))
                let arrayElementTypes = mainBody.compactMap { exprID -> TypeID? in
                    guard let expr = ast.arena.expr(exprID),
                          case let .localDecl(name, _, _, initializer, _, _, _) = expr,
                          name == interner.intern("a"),
                          let initializer
                    else { return nil }
                    guard case let .classType(arrayType) = sema.types.kind(of: sema.bindings.exprType(for: initializer) ?? sema.types.errorType),
                          let firstArg = arrayType.args.first
                    else { return nil }
                    return switch firstArg {
                    case let .invariant(type), let .out(type), let .in(type): type
                    case .star: nil
                    }
                }
                #expect(arrayElementTypes.count == 1)
                if let elementType = arrayElementTypes.first {
                    let listSymbol = sema.symbols.lookup(fqName: names.kotlinCollectionsListFQName)
                    #expect(
                        listSymbol.map { symbol in
                            guard case let .classType(listType) = sema.types.kind(of: elementType),
                                  listType.classSymbol == symbol,
                                  let listArg = listType.args.first
                            else { return false }
                            return switch listArg {
                            case let .invariant(type), let .out(type), let .in(type): type == sema.types.intType
                            case .star: false
                            }
                        } ?? false,
                        "Expected Array element type List<Int>."
                    )
                }

            }

        }

    }

    @Test
    func testArrayOfTypeSafetyErrors() throws {

        let sources: [String] = [
            """
            package sample0

                    fun test(x: Any) {
                        x.get(0)
                    }

            """,
            """
            package sample1

                    fun test(x: Any) {
                        x.size
                    }

            """,
            """
            package sample2

                    fun main() {
                        val arr = intArrayOf(1, 2, 3)
                        val idx = arr.binarySearch(2, compareBy<Int> { it })
                        println(idx)
                    }

            """,
            """
            package sample3

                    fun main() {
                        val arr = booleanArrayOf(true, false)
                        val idx = arr.binarySearch(true)
                        println(idx)
                    }

            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            do {

                assertHasDiagnostic("KSWIFTK-SEMA-0024", in: ctx)

            }

            do {

                let hasDiag = ctx.diagnostics.diagnostics.contains {
                    $0.code == "KSWIFTK-SEMA-0024" || $0.code == "KSWIFTK-SEMA-FIELD"
                }
                #expect(hasDiag, "Expected unresolved member diagnostic for .size on Any, got: \(ctx.diagnostics.diagnostics.map(\.code))")

            }

            do {

                assertHasDiagnostic("KSWIFTK-SEMA-0473", in: ctx)

            }

            do {

                let hasArrayBinarySearchDiag = ctx.diagnostics.diagnostics.contains {
                    $0.code == "KSWIFTK-SEMA-0002" || $0.code == "KSWIFTK-SEMA-0024" || $0.code == "KSWIFTK-SEMA-BOUND"
                }
                #expect(
                    hasArrayBinarySearchDiag,
                    "Expected booleanArrayOf().binarySearch(...) to be rejected, got: \(ctx.diagnostics.diagnostics.map(\.code))"
                )

            }

        }

    }

    private func findMainBodyStatements(
        in ast: ASTModule,
        path: String,
        ctx: CompilationContext,
        interner: StringInterner
    ) -> [ExprID]? {
        let names = KnownCompilerNames(interner: interner)
        for file in ast.files {
            guard ctx.sourceManager.path(of: file.fileID) == path else { continue }
            for declID in file.topLevelDecls {
                guard let decl = ast.arena.decl(declID),
                      case let .funDecl(function) = decl,
                      function.name == names.main,
                      case let .block(statements, _) = function.body
                else { continue }
                return statements
            }
        }
        return nil
    }

    @Test
    func bootstrapArrayGetBindsToAnOperatorMember() throws {
        let path = "bootstrap-array-operator.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data("""
        fun generic(values: Array<Int>): Int = values.get(index = 0)
        fun projected(values: Array<out CharSequence>): CharSequence = values.get(0)
        fun star(values: Array<*>): Any? = values.get(0)
        fun contra(values: Array<in String>): Any? = values.get(0)
        fun safe(values: Array<String>?): String? = values?.get(0)
        fun safePrimitive(values: IntArray?): Int? = values?.get(index = 0)
        fun small(values: ByteArray): Byte = values.get(0)
        fun narrow(values: ShortArray): Short = values.get(0)
        fun <T> param(values: Array<T>): T = values.get(0)
        fun lexical(values: Array<Int>): Int {
            fun Array<Int>.get(key: String): Int = 42
            return values.get("a")
        }
        """.utf8))
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "BootstrapArrayGet", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")

        let sema = try #require(context.sema)
        let kotlin = context.interner.intern("kotlin")
        let get = context.interner.intern("get")
        let bindings = sema.bindings.callBindings.values.compactMap(\.chosenCallee)
        let owners = ["Array", "ByteArray", "ShortArray", "IntArray"]
        let members = try owners.map { owner in
            try #require(sema.symbols.lookup(fqName: [kotlin, context.interner.intern(owner), get]))
        }
        for member in members {
            let symbol = try #require(sema.symbols.symbol(member))
            #expect(symbol.flags.contains(.operatorFunction))
            #expect(sema.symbols.externalLinkName(for: member) == nil)
            let signature = try #require(sema.symbols.functionSignature(for: member))
            #expect(signature.parameterTypes == [sema.types.intType])
        }
        #expect(bindings.filter { $0 == members[0] }.count == 6)
        #expect(bindings.filter { $0 == members[1] }.count == 1)
        #expect(bindings.filter { $0 == members[2] }.count == 1)
        #expect(bindings.filter { $0 == members[3] }.count == 1)
        let intrinsicNames = Set(owners.flatMap { ["kotlin.\($0).get", "kotlin.\($0).get.index"] })
        for (includeSynthetic, reflectionOnly) in [(false, false), (true, true)] {
            let metadata = MetadataEncoder().buildRecords(
                symbols: sema.symbols, types: sema.types, moduleName: "BootstrapArrayGet",
                interner: context.interner, functionLinkNames: [:], includeNonPublic: true,
                includeSynthetic: includeSynthetic, runtimeReflectionOnly: reflectionOnly
            )
            #expect(intrinsicNames.isDisjoint(with: metadata.map(\.fqName)))
            #expect(metadata.contains { $0.kind == .function && $0.fqName == "generic" })
        }
        #expect(bindings.contains { binding in
            guard !members.contains(binding), let symbol = sema.symbols.symbol(binding) else { return false }
            return symbol.name == get && symbol.declSite != nil
        })
    }

    @Test
    func bootstrapArrayGetRequiresValidIndexArgument() throws {
        let path = "bootstrap-array-get.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data("""
        fun good(values: Array<Int>, index: Int): Int = values.get(index)
        fun goodPrimitive(values: IntArray, index: Int): Int = values.get(index = index)
        fun bad(values: Array<Int>): Int = values.get("not-an-index")
        fun badPrimitive(values: IntArray): Int = values.get(true)
        fun badLabel(values: Array<Int>): Int = values.get(notIndex = 0)
        """.utf8))
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "BootstrapArrayGet", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0473", "KSWIFTK-SEMA-0473", "KSWIFTK-SEMA-0002"])
    }

}
@Suite
struct ArrayDeclaredMembershipTests {
    @Test
    func standardAndUserDeclaredArrayMembershipBindNormally() throws {
        let context = try semaContext(from: """
            operator fun FloatArray.contains(value: Float): Boolean = value == 42f
            fun generic(values: Array<String>): Boolean = values.contains("ok")
            fun primitive(values: IntArray): Boolean = values.contains(1)
            fun operatorCall(values: IntArray): Boolean = 1 in values
            fun custom(values: FloatArray): Boolean = values.contains(42f)
            """, includeStdlib: true)
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let interner = context.interner
        let contains = interner.intern("contains")
        var directOwners: [String] = []
        var operatorCount = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  context.sourceManager.origin(of: range.start.file) == .user else { continue }
            switch expr {
            case let .memberCall(_, name, _, _, _) where name == contains:
                let callee = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
                let declaration = try #require(sema.symbols.symbol(callee))
                let receiver = try #require(sema.symbols.functionSignature(for: callee)?.receiverType)
                guard case let .classType(type) = sema.types.kind(of: receiver),
                      let nominal = sema.symbols.symbol(type.classSymbol) else {
                    Issue.record("Expected a real array receiver")
                    continue
                }
                #expect(sema.symbols.isSourceBackedSymbol(callee))
                let owner = interner.resolve(nominal.name)
                directOwners.append(owner)
                let kotlinContains = ["kotlin", "collections", "contains"].map(interner.intern)
                #expect((declaration.fqName == kotlinContains) == (owner != "FloatArray"))
            case .inExpr:
                let callee = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
                #expect(sema.symbols.isSourceBackedSymbol(callee))
                #expect(sema.symbols.symbol(callee)?.fqName == ["kotlin", "collections", "contains"].map(interner.intern))
                operatorCount += 1
            default:
                continue
            }
        }
        #expect(directOwners.sorted() == ["Array", "FloatArray", "IntArray"])
        #expect(operatorCount == 1)
    }

    @Test(arguments: [false, true])
    func unavailableMembershipReportsASourceDiagnostic(includeStdlib: Bool) throws {
        let source = includeStdlib ? """
            fun floats(values: FloatArray): Boolean = values.contains(1.0f)
            fun doubles(values: DoubleArray): Boolean = values.contains(1.0)
            """ : """
            fun ints(values: IntArray): Boolean = values.contains(1)
            """
        let context = makeContextFromSource(source, includeStdlib: includeStdlib)
        try runSema(context)
        let lines = Set(context.errorDiagnostics.compactMap { diagnostic -> Int? in
            guard let location = diagnostic.primaryRange?.start,
                  context.sourceManager.origin(of: location.file) == .user else { return nil }
            return context.sourceManager.lineColumn(of: location).line
        })
        #expect(lines == (includeStdlib ? [1, 2] : [1]))
    }
}

#endif
