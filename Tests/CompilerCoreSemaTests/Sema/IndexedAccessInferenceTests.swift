@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

/// Regression coverage for KUU-4012: indexed access on a class name
/// (`K[i]`, `Outer.K[i]`) denotes the companion object, so `operator fun
/// get`/`set` declared in the companion scope must resolve exactly like
/// `K.member` reads — never through the class's instance members.
@Suite
struct IndexedAccessClassNameReceiverTests {
    @Test
    func companionObjectGetResolvesThroughClassName() throws {
        let ctx = try semaContext(from: """
        class K { companion object { operator fun get(i: Int) = "got$i" } }
        fun probe(): String = K[1]
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let (sema, callee) = try indexedCallee(in: ctx)
        let owner = try #require(sema.symbols.parentSymbol(for: callee))
        #expect(sema.symbols.symbol(owner)?.name == ctx.interner.intern("Companion"))
    }

    @Test
    func enumCompanionGetResolvesThroughClassName() throws {
        let ctx = try semaContext(from: """
        enum class Month { JAN, FEB; companion object { operator fun get(i: Int) = "m$i" } }
        fun probe(): String = Month[0]
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let (sema, callee) = try indexedCallee(in: ctx)
        let owner = try #require(sema.symbols.parentSymbol(for: callee))
        #expect(sema.symbols.symbol(owner)?.name == ctx.interner.intern("Companion"))
    }

    @Test
    func qualifiedClassNameGetResolvesThroughCompanion() throws {
        let ctx = try semaContext(from: """
        class Outer { class Nested { companion object { operator fun get(i: Int) = i * 2 } } }
        fun probe(): Int = Outer.Nested[3]
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let indexed = try #require(firstIndexedAccess(in: ast, ctx: ctx))
        #expect(sema.bindings.callBinding(for: indexed)?.chosenCallee != nil)
    }

    @Test
    func companionGetWinsOverInstanceGet() throws {
        let ctx = try semaContext(from: """
        class Both {
            operator fun get(i: Int) = "inst$i"
            companion object { operator fun get(i: Int) = "comp$i" }
        }
        fun probe(): String = Both[1]
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let (sema, callee) = try indexedCallee(in: ctx)
        let owner = try #require(sema.symbols.parentSymbol(for: callee))
        #expect(sema.symbols.symbol(owner)?.name == ctx.interner.intern("Companion"))
    }

    @Test
    func instanceGetWithoutCompanionIsRejected() throws {
        let ctx = try semaContext(from: """
        class Only { operator fun get(i: Int) = "inst$i" }
        fun probe(): String = Only[1]
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" },
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func companionSetResolvesThroughClassName() throws {
        let ctx = try semaContext(from: """
        class Box {
            companion object {
                val items = mutableListOf("a", "b")
                operator fun set(i: Int, v: String) { items[i] = v }
            }
        }
        fun probe() { Box[1] = "z" }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        // The companion body's own `items[i] = v` is also an indexedAssign;
        // pick the one whose receiver is the `Box` class name.
        let boxName = ctx.interner.intern("Box")
        let assignment = try #require(firstExprID(in: ast) { _, expr in
            guard case let .indexedAssign(receiver, _, _, range) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(receiver),
                  name == boxName,
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { return false }
            return true
        })
        let callee = try #require(sema.bindings.callBinding(for: assignment)?.chosenCallee)
        let owner = try #require(sema.symbols.parentSymbol(for: callee))
        #expect(sema.symbols.symbol(owner)?.name == ctx.interner.intern("Companion"))
    }

    @Test
    func companionCompoundAssignResolvesGetAndSet() throws {
        let ctx = try semaContext(from: """
        class Counter {
            companion object {
                var value = 0
                operator fun get(i: Int) = value
                operator fun set(i: Int, v: Int) { value = v }
            }
        }
        fun probe() { Counter[0] += 2 }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let assignment = try #require(firstExprID(in: ast) { _, expr in
            guard case let .indexedCompoundAssign(_, _, _, _, range) = expr else { return false }
            return ctx.sourceManager.origin(of: range.start.file) == .user
        })
        let binding = try #require(sema.bindings.indexedCompoundAssignOperatorBinding(for: assignment))
        let owner = try #require(sema.symbols.parentSymbol(for: binding.setCall.chosenCallee))
        #expect(sema.symbols.symbol(owner)?.name == ctx.interner.intern("Companion"))
    }

    @Test
    func companionBlockGetResolvesThroughClassName() throws {
        let ctx = try semaContext(from: """
        class Host { companion { operator fun get(i: Int) = "b$i" } }
        fun probe(): String = Host[7]
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let (sema, callee) = try indexedCallee(in: ctx)
        let owner = try #require(sema.symbols.parentSymbol(for: callee))
        #expect(sema.symbols.symbol(owner)?.name == ctx.interner.intern("$CompanionBlocks"))
    }

    @Test
    func localValueShadowingClassNameKeepsInstanceLookup() throws {
        let ctx = try semaContext(from: """
        class Slots { operator fun get(i: Int) = i }
        fun probe(slots: Slots): Int {
            val Slots = listOf(4, 5, 6)
            return Slots[1]
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    private func firstIndexedAccess(in ast: ASTModule, ctx: CompilationContext) -> ExprID? {
        firstExprID(in: ast) { _, expr in
            guard case let .indexedAccess(_, _, range) = expr else { return false }
            return ctx.sourceManager.origin(of: range.start.file) == .user
        }
    }

    private func indexedCallee(in ctx: CompilationContext) throws -> (SemaModule, SymbolID) {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let indexed = try #require(firstIndexedAccess(in: ast, ctx: ctx))
        let callee = try #require(sema.bindings.callBinding(for: indexed)?.chosenCallee)
        return (sema, callee)
    }
}

@Suite
struct IndexedAccessTrailingLambdaInvokeTests {
    private func context(_ source: String) -> CompilationContext {
        makeContextFromSource(source, includeStdlib: false, allowDefaultStdlibLibrary: false)
    }

    @Test func callChainInvokeContextualizesTrailingLambda() throws {
        let ctx = context("""
        class A(val s: Int) {
            operator fun get(i: Int): A = A(s + i)
            operator fun invoke(builder: A.() -> Int): Int = builder()
        }
        fun x(y: Int): A = A(y)
        fun foo(): Int = x(1)[42] { s }

        class Box(val text: Int) {
            operator fun get(index: Int): Box = this
            operator fun invoke(block: Box.() -> Int): Int = block()
        }
        fun minimal(): Int = Box(7)[0] { text }
        fun explicitIndexedInvoke(): Int = Box(7)[0].invoke { text }
        fun explicitDirectInvoke(): Int = Box(7).invoke { text }
        fun directCallInvoke(): Int = Box(7)({ text })
        """)

        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let indexedInvokeCalls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, args, _) = ast.arena.expr(id),
                  case .indexedAccess = ast.arena.expr(callee),
                  args.last?.isTrailingLambda == true
            else {
                return nil
            }
            return id
        }
        #expect(indexedInvokeCalls.count == 2)
        #expect(indexedInvokeCalls.allSatisfy(sema.bindings.isInvokeOperatorCall))

        let directInvokeCall = try #require(ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, _, _) = ast.arena.expr(id),
                  case .call = ast.arena.expr(callee),
                  sema.bindings.isInvokeOperatorCall(id)
            else {
                return nil
            }
            return id
        }.first)
        #expect(sema.bindings.isInvokeOperatorCall(directInvokeCall))
    }
}

@Suite
struct IndexedSetExpectedTypeInferenceTests {
    @Test
    func setterLiteralUsesOrdinaryOverloadApplicabilityWhenContextDiffers() throws {
        let ctx = try semaContext(from: """
        class ByteBox {
            operator fun set(index: Int, value: Byte) {}
            operator fun set(index: Int, value: String) {}
        }
        class ShortBox {
            operator fun set(index: Int, value: Short) {}
            operator fun set(index: Int, value: Boolean) {}
        }
        class WidthBox {
            operator fun set(index: Int, value: Byte) {}
            operator fun set(index: Int, value: Int) {}
        }
        class UnsignedBox {
            operator fun set(index: Int, value: UByte) {}
            operator fun set(index: Int, value: Boolean) {}
        }
        fun probe(b: ByteBox, s: ShortBox, w: WidthBox, u: UnsignedBox, byte: Byte, int: Int, ub: UByte) {
            b[0] = 65
            b[1] = -1
            b[2] = -128
            b[3] = "x"
            s[0] = -30000
            s[1] = 123
            s[2] = 32767
            s[3] = true
            w[0] = 65
            w[1] = -1
            w[2] = byte
            w[3] = int
            u[0] = 0u
            u[1] = 255u
            u[2] = true
            u[3] = ub
        }
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let types = sema.types
        let expected = [types.byteType, types.byteType, types.byteType, types.stringType,
                        types.shortType, types.shortType, types.shortType, types.booleanType,
                        types.intType, types.intType, types.byteType, types.intType,
                        types.ubyteType, types.ubyteType, types.booleanType, types.ubyteType]
        let assignments = ast.arena.exprs.indices.compactMap { index -> (ExprID, ExprID, Int)? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .indexedAssign(_, _, value, range)? = ast.arena.expr(id) else { return nil }
            return (id, value, range.start.offset)
        }.sorted { $0.2 < $1.2 }
        try #require(assignments.count == expected.count)
        for ((id, value, _), type) in zip(assignments, expected) {
            let chosen = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            #expect(signature.parameterTypes == [types.intType, type])
            #expect(sema.bindings.exprType(for: value) == type)
        }
    }

    @Test(arguments: ["128", "int", "-129", "65L", "32768", "-32769", "shortInt", "256u", "uint"])
    func setterLiteralDoesNotAdmitOutOfRangeOrTypedInt(value: String) throws {
        let isShort = value == "32768" || value == "-32769" || value == "shortInt"
        let isUnsigned = value == "256u" || value == "uint"
        let type = isUnsigned ? "UByte" : isShort ? "Short" : "Byte"
        let expression = value == "shortInt" ? "int" : value
        _ = try semaContext(from: """
        class Box {
            operator fun set(index: Int, value: \(type)) {}
            operator fun set(index: Int, value: String) {}
        }
        fun bad(b: Box, int: Int, uint: UInt) { b[0] = \(expression) }
        """, expecting: [.error("KSWIFTK-SEMA-0002")], includeStdlib: false)
    }

    @Test
    func arrayExtensionsDoNotUseInapplicableBuiltinElementContext() throws {
        let ctx = try semaContext(from: """
        class Point
        operator fun Array<CharArray>.set(point: Point, value: Char) {}
        operator fun Array<CharArray>.set(index: Int, value: Char) {}
        operator fun Array<CharArray>.set(x: Int, y: Int, value: Char) {}
        fun character(): Char = 'x'
        fun use(grid: Array<CharArray>) {
            grid[Point()] = character()
            grid[0] = character()
            grid[0, 0] = character()
            var other = grid
            grid[0, 0] = run { other = grid; 'y' }
        }
        operator fun Array<Array<Int>>.set(point: Point, value: Char) {}
        fun builtin(grid: Array<Array<Int>>) { grid[0] = emptyArray() }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func genericExtensionSetContextualizesNestedConstructorArgument() throws {
        let source = """
        class Inv1<T>
        class Inv2<K, V>
        operator fun <K, V> Inv2<K, V>.set(key: K, value: V) { }
        class Something {
            val guilds = Inv2<Int, Inv1<String>>()
            fun test() { guilds[0] = Inv1() }
        }
        fun <T> assign(guilds: Inv2<Int, Inv1<T>>) { guilds[0] = Inv1() }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected the setter value type to infer Inv1<String>: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let constructor = try #require(nameRefCallExprID(named: "Inv1", in: ast, interner: ctx.interner))
        guard case let .classType(inferredType) = sema.types.kind(of: try #require(sema.bindings.exprType(for: constructor))) else {
            Issue.record("Expected Inv1() to have a class type")
            return
        }
        let inv1 = try #require(ctx.symbol("Inv1"))
        #expect(inferredType.classSymbol == inv1)
        #expect(inferredType.args == [.invariant(sema.types.stringType)])
    }

    @Test
    func ifExpressionIndexParsesAsIndexedSet() throws {
        // KUU-4458: the `<` inside the if condition used to leak angle depth,
        // hiding the top-level `=` from the assignment scan. The statement then
        // fell back to expression parsing, where the else branch swallowed
        // `] = v` as a local assignment (SEMA-0014) and the leftover get-index
        // failed the Int constraint (SEMA-0473).
        let ctx = try semaContext(from: """
        class Box {
            operator fun set(index: Int, value: Int) {}
        }
        fun check(x: Int) {
            val box = Box()
            box[if (x < 0) 0 else x] = 9
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct IndexedMetadataFileTests {
    @Test func shortNameIndexPreservesUnicodeAndOriginalOverloadOrder() throws {
        let names = [
            "demo.z", "demo.call", "other.call", "call", "demo.日本語",
            "demo.é", "other.e\u{301}", "demo.a", "demo.call",
        ]
        let records = names.enumerated().map { index, name in
            MetadataRecord(kind: .function, mangledName: "call_\(index)", fqName: name)
        }
        let encoder = MetadataEncoder()
        let file = try #require(IndexedMetadataFile(data: encoder.serializeCompactIndexed(records)))
        for (query, expected) in [
            ("call", [1, 2, 3, 8]), ("é", [5, 6]), ("e\u{301}", [5, 6]),
            ("日本語", [4]), ("a", [7]), ("z", [0]), ("missing", []),
        ] {
            let actual = file.shortNameRange(matching: query).map {
                file.entryIndex(sortedByShortNameAt: $0)
            }
            #expect(actual == expected)
        }
        #expect(file.fQNameRange(matching: "demo.call").map {
            file.entryIndex(sortedByFQNameAt: $0)
        } == [1, 8])
    }

    @Test
    func exactRangesKeepWideCanonicalOverloadsInOriginalOrder() throws {
        let names = ["a"] + (0 ..< 96).map { $0.isMultiple(of: 2) ? "é" : "e\u{301}" } + ["z"]
        let records = names.enumerated().map { index, name in
            MetadataRecord(kind: .function, mangledName: "call_\(index)", fqName: "demo." + name,
                           receiverOwnerFQName: "owner." + name)
        }
        let expected = Array(1 ... 96)
        let encoder = MetadataEncoder()
        let file = try #require(IndexedMetadataFile(data: encoder.serializeCompactIndexed(records)))
        for name in ["é", "e\u{301}"] {
            #expect(file.fQNameRange(matching: "demo." + name).map { file.entryIndex(sortedByFQNameAt: $0) } == expected)
            #expect(file.shortNameRange(matching: name).map { file.entryIndex(sortedByShortNameAt: $0) } == expected)
            #expect(file.receiverOwnerRange(matching: "owner." + name).map { file.entryIndex(sortedByReceiverOwnerAt: $0) } == expected)
        }
        #expect(file.fQNameRange(matching: "demo.zz").isEmpty)
        #expect(file.shortNameRange(matching: "z").map { file.entryIndex(sortedByShortNameAt: $0) } == [97])
    }

    @Test(arguments: [
        "function _ fq=demo.call schema=v1 arity=2 suspend=true inline=1 operator=true infix=true override=true memberExtension=true receiverFq=demo.Owner",
        "class _ fq=demo.C schema=v1 openClass=true modality=open companionFq=demo.C.Companion typeParamsSig=Ldemo.C<T1>;",
        "property _ fq=demo.p schema=v1 visibility=internal recv=Ldemo.C; getterLink=get mutable=true link=external",
        "function _ fq=old fq=demo.call arity=bad arity=7 visibility=unknown visibility=private schema=bad schema=v1 inline=1 inline=0",
        "function _ fq=demo.call schema=v1 arity=9223372036854775808 receiverFq= link= defaultLink= unknown=future",
        "function _ fq=demo.overflow schema=v1 arity=3 unsafeVarianceParams=0:3;\(Int.max):7;\(Int.min):9;bad:8;2:4;0:5",
        "class _ fq=demo.C schema=v1 fields=3 sig=I annotations=demo.Mark(a) valueUnderlying=I sealedSubs=demo.D",
        "class fq=demo.C schema=v1",
        " \tclass _ fq=demo.C schema=v1\t ",
        " \t\u{3000}class _ fq=demo.C schema=v1\u{3000}\t ",
        "function _first fq=demo.first schema=v1 arity=1\nfunction _second fq=demo.second schema=v1 arity=2",
        "function _first fq=demo.first schema=v1 arity=1\r\nfunction _second fq=demo.second schema=v1 arity=2",
        "function _first fq=demo.first schema=v1 arity=1\u{0085}function _second fq=demo.second schema=v1 arity=2",
        "function _first fq=demo.first schema=v1 arity=1\u{2028}function _second fq=demo.second schema=v1 arity=2",
        "function _first fq=demo.first schema=v1 arity=1\u{2029}function _second fq=demo.second schema=v1 arity=2",
        "function _first fq=demo.first schema=v1 arity=1\r\n\t ",
        "function _first fq=demo.caf\u{00E9} schema=v1 arity=1", // UTF-8 A9 is not a newline here
        "class _ fq=demo.C schema=v2",
        "class _ fq=demo.MissingSchema",
        "unknown _ fq=demo.C",
        "class _ fq=",
    ])
    func compactParserPreservesLegacyFieldSemantics(line: String) {
        let expected = MetadataDecoder().decode(line).first
        let actual = Data(line.utf8).withUnsafeBytes {
            MetadataDecoder().decodeIndexRecordLine($0.bindMemory(to: UInt8.self))
        }
        #expect((actual == nil) == (expected == nil))
        if line.contains("fq=demo.overflow") {
            #expect(actual?.valueParameterUnsafeVarianceTypeParameterIndices == [[5], [], [4]])
        }
        if let actual, let expected {
            #expect(MetadataEncoder().serialize([actual]) == MetadataEncoder().serialize([expected]))
            #expect(actual.arity == expected.arity)
            #expect(actual.mangledName == expected.mangledName)
            #expect(actual.visibility == expected.visibility)
        }
    }

    @Test(arguments: ["\n", "\r\n", "\u{2028}"])
    func overlongIndexedBodyKeepsFirstOrdinaryRecord(newline: String) throws {
        let first = "function _first fq=demo.first schema=v1 arity=1"
        let second = "function _second fq=demo.second schema=v1 arity=2"
        let body = first + newline + second + "\n"
        let shell = MetadataRecord(kind: .function, mangledName: "_first", fqName: "demo.first", arity: 1)
        let data = MetadataEncoder().serializeCompactIndexedFixture([shell], recordBodies: [Data(body.utf8)])
        let file = try #require(IndexedMetadataFile(data: data))
        let record = try #require(file.record(for: file.entries[0]))
        #expect(record.fqName == "demo.first")
        #expect(record.mangledName == "_first")
        #expect(record.arity == 1)

        var invalid = data
        invalid[invalid.count - 1] = 0xFF
        let invalidFile = try #require(IndexedMetadataFile(data: invalid))
        #expect(invalidFile.record(for: invalidFile.entries[0]) == nil)

        let rejected = first + newline + second + " schema=v2"
        let rejectedRecord = Data(rejected.utf8).withUnsafeBytes {
            MetadataDecoder().decodeIndexRecordLine($0.bindMemory(to: UInt8.self))
        }
        #expect(rejectedRecord == nil)
    }

    @Test func readsCRLFAndUnicodeWithByteOffsetsAndSlicedData() throws {
        let body = "\u{3000}property _ fq=demo.日本語 schema=v1 sig=I\u{3000}\r\n"
        let shell = MetadataRecord(kind: .property, mangledName: "_", fqName: "demo.日本語", typeSignature: "I")
        var data = Data("padding".utf8)
        data.append(MetadataEncoder().serializeCompactIndexedFixture([shell], recordBodies: [Data(body.utf8)]))
        let file = try #require(IndexedMetadataFile(data: data.dropFirst(7)))
        let entry = try #require(file.entries.first)
        #expect(entry.record.fqName == "demo.日本語")
        #expect(try #require(file.record(for: entry)).typeSignature == "I")
    }

    @Test func emptyEncodedIndexIsReadable() throws {
        let file = try #require(IndexedMetadataFile(data: MetadataEncoder().serializeCompactIndexed([])))
        #expect(file.entries.isEmpty)
    }

    @Test func unusedInvalidUTF8BodyRemainsLazy() throws {
        let first = "property _ fq=demo.日本語 schema=v1 sig=I\n"
        let shells = [
            MetadataRecord(kind: .property, mangledName: "_", fqName: "demo.日本語", typeSignature: "I"),
            MetadataRecord(kind: .class, mangledName: "_", fqName: "demo.Unused"),
        ]
        let data = MetadataEncoder().serializeCompactIndexedFixture(
            shells, recordBodies: [Data(first.utf8), Data([0xFF])]
        )
        let file = try #require(IndexedMetadataFile(data: data))
        #expect(file.entries.count == 2)
        #expect(try #require(file.record(for: file.entries[0])).fqName == "demo.日本語")
        #expect(file.record(for: file.entries[1]) == nil)
        #expect(try #require(file.record(for: file.entries[0])).typeSignature == "I")
        #expect(file.record(for: MetadataIndexEntry(offset: 0, length: Int.max, compactRecord: file.entries[0].compactRecord)) == nil)
    }

    @Test(arguments: [
        "", "kklib-metadata-v2\n", "kklib-metadata-v2\nrecords=-1\nindex\nbody\n",
        "kklib-metadata-v2\nrecords=bad\nindex\nbody\n",
        "kklib-metadata-v2\nrecords=1\nindex\n0\t1\tclass _ fq=demo.C\n",
        "kklib-metadata-v2\nrecords=1\nindex\n-1\t1\tclass _ fq=demo.C\nbody\n",
        "kklib-metadata-v2\nrecords=1\nindex\n0\t0\tclass _ fq=demo.C\nbody\n",
        "kklib-metadata-v2\nrecords=1\nindex\n0\t1\tclass _ fq=demo.C schema=v2\nbody\n",
        "kklib-metadata-v2\nrecords=1\nindex\n0\t9223372036854775808\tclass _ fq=demo.C\nbody\n",
    ])
    func rejectsMalformedIndex(content: String) {
        #expect(IndexedMetadataFile(data: Data(content.utf8)) == nil)
    }

    @Test func outOfBoundsBodyRangesDoNotOverflow() throws {
        let shell = MetadataRecord(kind: .class, mangledName: "_", fqName: "demo.C")
        let data = MetadataEncoder().serializeCompactIndexedFixture([shell], recordBodies: [Data("x".utf8)])
        let file = try #require(IndexedMetadataFile(data: data))
        let entry = try #require(file.entries.first)
        // The encoded compact table rejects impossible extents up front.
        let header = CompactMetadataIndex.magic.count
        let stringBytes = data.withUnsafeBytes {
            Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: header + 8, as: UInt32.self)))
        }
        let table = header + 16 + stringBytes
        var corrupt = data
        corrupt.replaceSubrange(table ..< table + 16, with: repeatElement(UInt8(0xFF), count: 16))
        #expect(IndexedMetadataFile(data: corrupt) == nil)
        // Direct extent queries must independently guard before adding offsets.
        #expect(file.record(for: MetadataIndexEntry(offset: Int.max, length: Int.max, compactRecord: entry.compactRecord)) == nil)
        #expect(file.record(for: MetadataIndexEntry(offset: 0, length: Int.max, compactRecord: entry.compactRecord)) == nil)
    }
}
