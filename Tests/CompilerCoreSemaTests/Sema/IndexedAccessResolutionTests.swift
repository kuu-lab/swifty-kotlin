@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct IndexedGetExtensionApplicabilityTests {
    @Test
    func genericNullableOperatorGetUsesExpectedReturnType() throws {
        let ctx = try semaContext(from: """
        interface Settings
        inline operator fun <reified T : Any> Settings.get(key: String): T? = null
        inline fun <reified T : Any> Settings.read(key: String): T? = null
        fun indexed(settings: Settings): Int? = settings["x"]
        fun directOperatorCall(settings: Settings): Int? = settings.get("x")
        fun ordinaryCall(settings: Settings): Int? = settings.read("x")
        fun explicitTypeArgument(settings: Settings): Int? = settings.get<Int>("x")
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let indexed = try #require(firstExprID(in: ast) { _, expr in
            guard case let .indexedAccess(_, _, range) = expr else { return false }
            return ctx.sourceManager.origin(of: range.start.file) == .user
        })
        #expect(sema.bindings.exprType(for: indexed) == sema.types.makeNullable(sema.types.intType))
    }

    @Test
    func integerLiteralIsContextualizedForFallbackExtension() throws {
        let ctx = try semaContext(from: """
        class LongSlots { operator fun get(index: String): Int = 0 }
        class ByteSlots { operator fun get(index: String): Int = 0 }
        class UIntSlots { operator fun get(index: String): Int = 0 }
        operator fun LongSlots.get(index: Long): Int = 1
        operator fun ByteSlots.get(index: Byte): Int = 1
        operator fun UIntSlots.get(index: UInt): Int = 1
        fun probe(a: LongSlots, b: ByteSlots, c: UIntSlots) {
            a[0]
            b[0]
            c[0u]
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let indices = ast.arena.exprs.compactMap { expr -> ExprID? in
            guard case let .indexedAccess(_, indices, range) = expr,
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { return nil }
            return indices.first
        }
        #expect(indices.map { sema.bindings.exprType(for: $0) } == [sema.types.longType, sema.types.byteType, sema.types.uintType])
    }

    @Test
    func applicableMemberKeepsPriority() throws {
        let ctx = try semaContext(from: """
        class Slots { operator fun get(index: Int): Int = index }
        operator fun Slots.get(index: Int): String = "extension"
        fun probe(slots: Slots): Int = slots[0]
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let callee = try indexedCallee(in: ctx)
        let owner = try #require(sema.symbols.parentSymbol(for: callee))
        #expect(sema.symbols.symbol(owner)?.name == ctx.interner.intern("Slots"))
    }

    @Test
    func inapplicableNearerExtensionDoesNotHideDefaultImport() throws {
        let ctx = try semaContext(from: """
        operator fun Map<Char, Char>.get(key: String): Int = 1
        fun probe(map: Map<Char, Char>, key: Char?): Char? = map[key]
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let callee = try indexedCallee(in: ctx)
        #expect(sema.symbols.symbol(callee)?.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "get"])
    }

    @Test
    func invalidKeysAndExtensionsAreRejected() throws {
        let ctx = try semaContext(from: """
        class MissingKey
        class ReceiverKey
        class NonOperatorKey
        class ArityKey
        class BoundKey
        operator fun List<String>.get(at: ReceiverKey): String = "wrong receiver"
        fun List<Int>.get(at: NonOperatorKey): Int = 1
        operator fun List<Int>.get(x: ArityKey, y: ArityKey): Int = 1
        operator fun <T : Number> List<T>.get(at: BoundKey): Int = 1
        fun wrongMapKey(map: Map<Char, Char>) = map[1]
        fun wrongMutableMapKey(map: MutableMap<Char, Char>) = map["wrong"]
        fun missingOperator(grid: List<List<Int>>) = grid[MissingKey()]
        fun wrongReceiver(grid: List<Int>) = grid[ReceiverKey()]
        fun nonOperator(grid: List<Int>) = grid[NonOperatorKey()]
        fun wrongArity(grid: List<Int>) = grid[ArityKey()]
        fun wrongBound(grid: List<String>) = grid[BoundKey()]
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var rejected = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .indexedAccess(_, _, range) = expr,
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            #expect(sema.bindings.exprType(for: ExprID(rawValue: Int32(index))) == sema.types.errorType,
                    "Expected indexed access at \(range) to be rejected")
            rejected += 1
        }
        #expect(rejected == 7)
    }

    @Test
    func receiverWithoutGetIsNotTreatedAsAnArray() throws {
        let ctx = try semaContext(from: """
        class Box<T>(val value: T)
        fun probe() {
            val scalar = 1
            scalar[0]
            val box = Box("value")
            box[0]
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)

        let diagnostics = ctx.diagnostics.diagnostics
        #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-0024" }.count == 2,
                "Expected unresolved get diagnostics: \(diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let indexedAccesses = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            guard case let .indexedAccess(_, _, range) = expr,
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(indexedAccesses.count == 2)
        #expect(indexedAccesses.allSatisfy { sema.bindings.exprType(for: $0) == sema.types.errorType })
    }

    @Test(arguments: ["private", "public"])
    func extensionVisibilityIsPreserved(visibility: String) throws {
        let ctx = try semaContext(from: [
            """
            package operators
            class Slots { operator fun get(index: Int): Int = index }
            \(visibility) operator fun Slots.get(index: String): Int = 1
            """,
            """
            package consumer
            import operators.Slots
            import operators.get
            fun probe(slots: Slots): Int = slots["key"]
            """,
        ], expecting: visibility == "private" ? [.error(atLeast: true)] : [], includeStdlib: true)
        #expect(ctx.diagnostics.hasError == (visibility == "private"), "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func ambiguousApplicableMembersAreNotReplacedByExtension() throws {
        let ctx = try semaContext(from: """
        interface Left
        interface Right
        class Key : Left, Right
        class Slots {
            operator fun get(index: Left): Int = 1
            operator fun get(index: Right): Int = 2
        }
        operator fun Slots.get(index: Key): Int = 3
        fun probe(slots: Slots): Int = slots[Key()]
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0003", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0003" },
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nullableMapKeyUsesProjectedExtension() throws {
        let ctx = try semaContext(from: """
        fun main() {
            val relations = mapOf('(' to ')')
            val key: Char? = null
            println(relations[key])
            println(relations.get(key))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [true, false])
    func nestedListExtensionInfersElement(generic: Bool) throws {
        let typeParameters = generic ? "<T> " : ""
        let element = generic ? "T" : "Int"
        let ctx = try semaContext(from: """
        data class Point(val x: Int, val y: Int)
        operator fun \(typeParameters)List<List<\(element)>>.get(at: Point): \(element) = this[at.y][at.x]
        fun \(typeParameters)List<List<\(element)>>.at(at: Point): \(element) = this[at.y][at.x]
        fun main() {
            val grid = listOf(listOf(7))
            println(2 + grid[Point(0, 0)])
            println(2 + grid.get(Point(0, 0)))
            println(2 + grid.at(Point(0, 0)))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    /// User overrides only inherit `operator` from the nearest overridden
    /// declaration, and bundled stdlib declarations keep exactly the modifiers
    /// they spell out, so `AbstractMutableList.get` must be an `operator` for
    /// `list[0]` on a subclass to resolve (it used to type as `Any`).
    @Test
    func abstractMutableListSubclassGetIsUsableThroughIndexSyntax() throws {
        let ctx = try semaContext(from: """
        class Probe : AbstractMutableList<Int>() {
            override val size: Int get() = 1
            override fun get(index: Int): Int = 7
            override fun add(index: Int, element: Int) {}
            override fun removeAt(index: Int): Int = 0
            override fun set(index: Int, element: Int): Int = 0
        }
        fun read(probe: Probe): Int = probe[0]
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let callee = try indexedCallee(in: ctx)
        let owner = try #require(sema.symbols.parentSymbol(for: callee))
        #expect(sema.symbols.symbol(owner)?.name == ctx.interner.intern("Probe"))
    }

    private func indexedCallee(in ctx: CompilationContext) throws -> SymbolID {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let indexed = try #require(firstExprID(in: ast) { _, expr in
            guard case let .indexedAccess(_, _, range) = expr else { return false }
            return ctx.sourceManager.origin(of: range.start.file) == .user
        })
        return try #require(sema.bindings.callBinding(for: indexed)?.chosenCallee)
    }
}

@Suite
struct IndexedAssignExtensionScopeTests {
    @Test
    func unrelatedArraySetFallsThroughToDefaultImportedMapSet() throws {
        let ctx = try semaContext(from: """
        data class Point(val x:Int,val y:Int)
        operator fun Array<CharArray>.set(at:Point,c:Char){this[at.y][at.x]=c}
        fun main(){val values=mutableMapOf<Point,Int>();values[Point(0,0)]=1;println(values.values)}
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let (sema, callee) = try mapSetter(in: ctx)
        let symbol = try #require(sema.symbols.symbol(callee))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "set"])
        #expect(sema.symbols.isSourceBackedSymbol(callee))
        #expect(!symbol.flags.contains(.synthetic))
    }

    @Test
    func applicableUserExtensionKeepsPriorityOverDefaultImport() throws {
        let ctx = try semaContext(from: """
        data class Point(val x: Int, val y: Int)
        operator fun MutableMap<Point, Int>.set(at: Point, value: Int) { put(at, value + 1) }
        fun main() { val values = mutableMapOf<Point, Int>(); values[Point(0, 0)] = 1 }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let (sema, callee) = try mapSetter(in: ctx)
        let file = try #require(sema.symbols.sourceFileID(for: callee))
        #expect(ctx.sourceManager.origin(of: file) == .user)
    }

    @Test
    func compoundAssignmentBindsTopLevelMutableMapSetExtension() throws {
        let ctx = try semaContext(from: """
        operator fun <K, V> MutableMap<K, V>.set(key: K, value: V) = put(key, value)
        fun main() {
            val commands: MutableMap<String, String> = HashMap()
            commands["c1"] = "239"
            commands["c1"] += "932"
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let (sema, callee) = try compoundMapSetter(in: ctx)
        let file = try #require(sema.symbols.sourceFileID(for: callee))
        #expect(ctx.sourceManager.origin(of: file) == .user)
    }

    @Test
    func compoundAssignmentKeepsApplicableMemberSetAheadOfExtension() throws {
        let ctx = try semaContext(from: """
        class Bucket {
            operator fun get(index: Int): String = "239"
            operator fun set(index: Int, value: String) {}
        }
        operator fun Bucket.set(index: Int, value: String) {}
        fun use(bucket: Bucket) { bucket[0] += "932" }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let assignment = try compoundAssignment(in: ctx, receiverName: "bucket")
        let binding = try #require(sema.bindings.indexedCompoundAssignOperatorBinding(for: assignment))
        let owner = try #require(sema.symbols.parentSymbol(for: binding.setCall.chosenCallee))
        #expect(sema.symbols.symbol(owner)?.name == ctx.interner.intern("Bucket"))
    }

    @Test
    func compoundAssignmentDoesNotUsePrivateSetterFromAnotherFile() throws {
        let declaration = """
        private operator fun <K, V> MutableMap<K, V>.set(key: K, value: V) = put(key, value)
        """
        let usage = """
        fun main() {
            val commands: MutableMap<String, String> = mutableMapOf()
            commands["c1"] += "932"
        }
        """
        try withTemporaryFile(contents: declaration) { privatePath in
            try withTemporaryFile(contents: usage) { usagePath in
                let ctx = makeCompilationContext(inputs: [privatePath, usagePath], includeStdlib: true)
                try runSema(ctx)
                #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

                let (sema, callee) = try compoundMapSetter(in: ctx)
                let privateFile = try #require(ctx.sourceManager.fileID(forPath: privatePath))
                let selectedFile = try #require(sema.symbols.sourceFileID(for: callee))
                #expect(selectedFile != privateFile)
                #expect(ctx.sourceManager.origin(of: selectedFile) == .bundledStdlib)
            }
        }
    }

    @Test
    func compoundAssignmentRejectsSetExtensionsWithIncompatibleArguments() throws {
        let ctx = try semaContext(from: """
        class Box { operator fun get(index: Int): String = "value" }
        class Other
        operator fun Box.set(index: Long, value: String) {}
        operator fun Other.set(index: Int, value: String) {}
        fun use(box: Box, index: Int) { box[index] += "!" }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)

        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
        let sema = try #require(ctx.sema)
        let assignment = try compoundAssignment(in: ctx, receiverName: "box")
        #expect(sema.bindings.indexedCompoundAssignOperatorBinding(for: assignment) == nil)
    }

    @Test(arguments: ["values[1] = 1", "values[Point(0, 0)] = 'x'"])
    func unrelatedArraySetDoesNotAcceptWrongMapKeyOrValue(assignment: String) throws {
        let ctx = try semaContext(from: """
        data class Point(val x: Int, val y: Int)
        operator fun Array<CharArray>.set(at: Point, c: Char) { this[at.y][at.x] = c }
        fun main() { val values = mutableMapOf<Point, Int>(); \(assignment) }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "Expected invalid map assignment to be rejected")
    }

    private func mapSetter(in ctx: CompilationContext) throws -> (SemaModule, SymbolID) {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let assignment = try #require(firstExprID(in: ast) { _, expr in
            guard case let .indexedAssign(receiver, _, _, range) = expr,
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .nameRef(name, _) = ast.arena.expr(receiver)
            else { return false }
            return ctx.interner.resolve(name) == "values"
        })
        let callee = try #require(sema.bindings.callBinding(for: assignment)?.chosenCallee)
        return (sema, callee)
    }

    private func compoundMapSetter(in ctx: CompilationContext) throws -> (SemaModule, SymbolID) {
        let sema = try #require(ctx.sema)
        let assignment = try compoundAssignment(in: ctx, receiverName: "commands")
        let binding = try #require(sema.bindings.indexedCompoundAssignOperatorBinding(for: assignment))
        return (sema, binding.setCall.chosenCallee)
    }

    private func compoundAssignment(in ctx: CompilationContext, receiverName: String) throws -> ExprID {
        let ast = try #require(ctx.ast)
        return try #require(firstExprID(in: ast) { _, expr in
            guard case let .indexedCompoundAssign(_, receiver, _, _, range) = expr,
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .nameRef(name, _) = ast.arena.expr(receiver)
            else { return false }
            return ctx.interner.resolve(name) == receiverName
        })
    }
}

@Suite
struct IndexedMemberExtensionScopeTests {
    @Test
    func memberExtensionGetAndSetResolveForIndexedPostfixIncrementInWithScope() throws {
        let ctx = try kirContext(from: """
        fun <T, R> with(receiver: T, block: T.() -> R): R = receiver.block()
        operator fun Long.inc() = 1L

        object ExtProvider {
            operator fun Long.get(i: Int) = this
            operator fun Long.set(i: Int, newValue: Long) {}
        }

        fun main() {
            with(ExtProvider) {
                var x = 0L
                val y = x[0]++
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let extensionCalls = sema.bindings.callBindings.compactMap { entry -> (String, SymbolID)? in
            let binding = entry.value
            guard let range = ast.arena.exprRange(entry.key),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath(),
                  let owner = sema.symbols.memberExtensionOwnerSymbol(for: binding.chosenCallee),
                  let symbol = sema.symbols.symbol(binding.chosenCallee)
            else {
                return nil
            }
            return (ctx.interner.resolve(symbol.name), owner)
        }
        #expect(extensionCalls.map(\.0).sorted() == ["get", "set"])
        #expect(extensionCalls.allSatisfy {
            sema.symbols.symbol($0.1)?.name == ctx.interner.intern("ExtProvider")
        })
    }
}

@Suite
struct IndexedLibraryPackageLookupTests {
    @Test
    func findsTopLevelFunctionExtensionsWithoutRelyingOnLegacyOverlapKeys() throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let receiver = ["demo", "Receiver"].map(interner.intern)
        let receiverFQName = "demo.Receiver"
        let records = [
            MetadataRecord(kind: .interface, fqName: receiverFQName),
            MetadataRecord(kind: .class, fqName: "demo.Owner"),
            MetadataRecord(kind: .function, fqName: "demo.Receiver.shared", receiverOwnerFQName: receiverFQName),
            MetadataRecord(kind: .function, fqName: "extensions.shared", arity: 1, receiverOwnerFQName: receiverFQName),
            MetadataRecord(kind: .function, fqName: "extensions.extensionFunction", receiverOwnerFQName: receiverFQName),
            MetadataRecord(kind: .function, fqName: "demo.Owner.memberExtension", isMemberExtension: true,
                           receiverOwnerFQName: receiverFQName),
            MetadataRecord(kind: .property, fqName: "extensions.extensionProperty", receiverOwnerFQName: receiverFQName),
            MetadataRecord(kind: .function, fqName: "extensions.wrongReceiver", receiverOwnerFQName: "demo.Other"),
            MetadataRecord(kind: .function, fqName: "extensions.rejected", receiverOwnerFQName: receiverFQName),
            MetadataRecord(kind: .function, fqName: "demo.Owner.oldMember", receiverOwnerFQName: receiverFQName),
            MetadataRecord(kind: .function, fqName: "extensions.noReceiverOwner"),
        ]
        let file = try #require(IndexedMetadataFile(data: MetadataEncoder().serializeCompactIndexed(records)))
        let provider = DataFlowSemaPhase.IndexedLibrarySource(
            importOrder: 0, indexedFile: file, interner: interner,
            moduleFQN: nil, symbols: symbols, rejectedEntryIndices: [8]
        ) { _, _ in
            Issue.record("A provenance lookup must not register a symbol")
            return nil
        }

        func matches(_ name: String, _ arity: Int = 0) -> Bool {
            provider.containsTopLevelFunctionExtension(
                receiverOwnerFQName: receiver, name: interner.intern(name), arity: arity
            )
        }

        let legacyIndex = try #require(PrecomputedBundledMemberIndex(
            data: BundledDeclarationIndex.precomputedMemberIndexData(records: records, interner: interner),
            interner: interner
        ))
        #expect(legacyIndex.contains(owner: receiver, name: interner.intern("shared"), arity: 0))
        #expect(legacyIndex.contains(owner: receiver, name: interner.intern("extensionFunction"), arity: 0))
        #expect(!matches("shared"))
        #expect(matches("shared", 1))
        #expect(matches("extensionFunction"))
        for name in ["memberExtension", "extensionProperty", "wrongReceiver", "rejected", "oldMember", "noReceiverOwner"] {
            #expect(!matches(name))
        }
    }

    @Test
    func eagerStdlibExtensionLookupRequiresDeclarationEvidence() {
        let interner = StringInterner()
        let owner = ["demo", "Collection"].map(interner.intern)
        let nominalParent = ["demo", "OtherOwner"].map(interner.intern)
        let lexicalParent = ["demo", "extensions"].map(interner.intern)
        func row(
            _ path: [InternedString], kind: SymbolKind = .function, receiver: [InternedString]? = nil,
            memberExtension: Bool = false, stdlib: Bool = true
        ) -> DataFlowSemaPhase.ImportedLibraryBinding {
            DataFlowSemaPhase.ImportedLibraryBinding(
                record: .init(kind: kind, fqName: path, isMemberExtension: memberExtension, receiverOwnerFQName: receiver),
                symbol: SymbolID(rawValue: 0), metadataPath: "", inlineKIRDir: nil, isStdlibArtifact: stdlib
            )
        }
        let work = DataFlowSemaPhase.LibraryImportDeferredWork(
            pendingSupertypeEdges: [],
            importedBindings: [
                row(nominalParent, kind: .interface),
                row(owner + [interner.intern("member")], receiver: owner),
                row(nominalParent + [interner.intern("underNominal")], receiver: owner),
                row(lexicalParent + [interner.intern("declaredExtension")], receiver: owner),
                row(lexicalParent + [interner.intern("missingReceiver")]),
                row(lexicalParent + [interner.intern("memberExtension")], receiver: owner, memberExtension: true),
                row(lexicalParent + [interner.intern("otherLibrary")], receiver: owner, stdlib: false),
            ],
            lazyLoaderState: nil, stdlibModuleName: interner.intern("stdlib"), klibModules: []
        )
        func matches(_ name: String) -> Bool {
            work.containsStdlibTopLevelFunctionExtension(
                BundledMemberKey(ownerFQName: owner, name: interner.intern(name), arity: 0)
            )
        }
        #expect(matches("declaredExtension"))
        for name in ["member", "underNominal", "missingReceiver", "memberExtension", "otherLibrary"] {
            #expect(!matches(name))
        }
    }

    @Test
    func repeatedChildQueriesPreserveOrderAndLazyDeclarations() throws {
        let records = [
            MetadataRecord(kind: .class, fqName: "demo.zebra.Inner"),
            MetadataRecord(kind: .function, fqName: "demo.alpha.call"),
            MetadataRecord(kind: .class, fqName: "demo.Box"),
            MetadataRecord(kind: .constructor, fqName: "demo.Box.<init>"),
            MetadataRecord(kind: .class, fqName: "demo.zebra.deep.Node"),
            MetadataRecord(kind: .function, fqName: "demo.rejected.call"),
            MetadataRecord(kind: .property, fqName: "demo.alpha.value"),
            MetadataRecord(kind: .function, fqName: "demo.日本語.call"),
        ]
        let file = try #require(IndexedMetadataFile(data: MetadataEncoder().serializeCompactIndexed(records)))
        let interner = StringInterner()
        let symbols = SymbolTable()
        var claimed: [Int] = []
        let provider = DataFlowSemaPhase.IndexedLibrarySource(
            importOrder: 0, indexedFile: file, interner: interner,
            moduleFQN: nil, symbols: symbols,
            rejectedEntryIndices: [5]
        ) { index, _ in
            claimed.append(index)
            return nil
        }
        let demo = ["demo"].map(interner.intern)
        let zebra = ["demo", "zebra"].map(interner.intern)
        let missing = ["demo", "missing"].map(interner.intern)
        func names(_ parent: [InternedString]) -> [String] {
            provider.packagePrefixes(under: parent).map {
                $0.map(interner.resolve).joined(separator: ".")
            }
        }
        for _ in 0..<1000 {
            #expect(names(demo) == ["demo.alpha", "demo.zebra", "demo.日本語"])
            #expect(names(zebra) == ["demo.zebra.deep"])
            #expect(names(missing).isEmpty)
        }
        #expect(claimed.isEmpty, "Package discovery must not materialize declarations")
        provider.drainChildren(parentFQName: ["demo", "alpha"].map(interner.intern))
        #expect(claimed == [1, 6])
        #expect(names(demo) == ["demo.alpha", "demo.zebra", "demo.日本語"])
        #expect(names(missing).isEmpty)
    }

    @Test
    func missingParentInOneProviderDoesNotHideAnotherProviderPackage() throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        func provider(_ fqName: String, order: Int) throws -> DataFlowSemaPhase.IndexedLibrarySource {
            let file = try #require(IndexedMetadataFile(data: MetadataEncoder().serializeCompactIndexed([
                MetadataRecord(kind: .class, fqName: fqName),
            ])))
            return DataFlowSemaPhase.IndexedLibrarySource(
                importOrder: order, indexedFile: file, interner: interner,
                moduleFQN: nil, symbols: symbols
            ) { _, _ in nil }
        }
        let first = try provider("other.Root", order: 0)
        let second = try provider("demo.child.Root", order: 1)
        let parent = ["demo"].map(interner.intern)
        #expect(first.packagePrefixes(under: parent).isEmpty)
        #expect(second.packagePrefixes(under: parent) == [["demo", "child"].map(interner.intern)])
        #expect(first.packagePrefixes(under: parent).isEmpty)
    }
}

@Suite
struct OrdinaryListGetResultTests {
    @Test
    func bareDirectImplicitAndSafeGetUseDeclaredReceiverArguments() throws {
        let ctx = try kirContext(from: """
        class UserBox<T>(val item: T) { fun get(index: Int): T = item }
        fun direct(values: List<Int>): Int = values.get(0)
        fun text(values: List<String>): String = values.get(0)
        fun nullableElement(values: List<Int?>): Int? = values.get(0)
        fun safe(values: List<Int>?): Int? = values?.get(0)
        fun <T> generic(values: List<T>): T = values.get(0)
        fun List<Int>.implicitGet(): Int = get(0)
        fun indexed(values: List<Int>): Int = values[0]
        fun user(box: UserBox<String>): String = box.get(0)
        """)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let path = ["kotlin", "collections", "List"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupNominal(fqName: path))
        let get = try #require(sema.symbols.lookup(fqName: path + [ctx.interner.intern("get")]))
        #expect(sema.symbols.parentSymbol(for: get) == owner)
        #expect(sema.symbols.externalLinkName(for: get) == "__kk_list_get")
        let selected = sema.bindings.callBindings.filter { $0.value.chosenCallee == get }
        #expect(selected.count >= 6)
        let directTypes = ast.arena.exprs.enumerated().compactMap { index, expr -> TypeID? in
            let id = ExprID(rawValue: Int32(index))
            guard selected[id] != nil else { return nil }
            switch expr {
            case .memberCall, .safeMemberCall:
                return sema.bindings.exprType(for: id)
            default:
                return nil
            }
        }
        #expect(directTypes.count == 5)
        #expect(directTypes.filter { $0 == sema.types.intType }.count == 1)
        #expect(directTypes.filter { $0 == sema.types.stringType }.count == 1)
        #expect(directTypes.filter { $0 == sema.types.makeNullable(sema.types.intType) }.count == 2)
        #expect(directTypes.contains { if case .typeParam = sema.types.kind(of: $0) { true } else { false } })
        let directFunction = try #require(ctx.kir?.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }.first { ctx.interner.resolve($0.name) == "direct" })
        let calls = directFunction.body.filter {
            if case let .call(_, name, args, _, _, _, _, _) = $0 {
                return ctx.interner.resolve(name) == "__kk_list_get" && args.count == 2
            }
            return false
        }
        #expect(calls.count == 1)
        let userCallee = try #require(sema.symbols.lookup(fqName: ["UserBox", "get"].map(ctx.interner.intern)))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == userCallee })
    }

    @Test
    func ordinaryExtensionGetRetainsItsDeclaredResult() throws {
        let ctx = try kirContext(from: """
        class Key
        fun List<Int>.get(key: Key): String = "extension"
        fun direct(values: List<Int>): Int = values.get(0)
        fun extension(values: List<Int>): String = values.get(Key())
        """)
        let sema = try #require(ctx.sema)
        let path = ["kotlin", "collections", "List", "get"].map(ctx.interner.intern)
        let member = try #require(sema.symbols.lookup(fqName: path))
        let extensionCallee = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("get")]))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == member })
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == extensionCallee })
        #expect(sema.symbols.functionSignature(for: extensionCallee)?.returnType == sema.types.stringType)
    }

    @Test(arguments: [
        "fun invalid(values: List<Int>): String = values.get(0)",
        "fun invalid(values: List<Int>): Int = values.get(\"not an index\")",
        "fun invalid(values: List<Int?>): Int = values.get(0)",
        "fun invalid(values: List<Int>?): Int = values.get(0)",
        "fun invalid(values: List<Int>) = values.get(0, 1)"
    ])
    func incompatibleCallsRemainRejected(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)])
        #expect(ctx.diagnostics.hasError)
    }
}
