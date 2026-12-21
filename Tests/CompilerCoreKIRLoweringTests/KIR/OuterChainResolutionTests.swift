#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct OuterChainResolutionTests {
    @Test
    func labeledThisLoadsTwoOuterLinksWhenInnerIsAnOwnerSubtype() throws {
        let context = try kirContext(from: """
        open class Owner {
            inner class Middle {
                inner class Inner : Owner() {
                    fun enclosingOwner(): Owner = this@Owner
                }
            }
        }
        """, includeStdlib: false)
        let module = try #require(context.kir)
        let function = try findKIRFunction(named: "enclosingOwner", in: module, interner: context.interner)
        let reads = kirCalls(to: .arrayGetInbounds, in: function.body, interner: context.interner)
        try #require(reads.count == 2)
        #expect(reads[0].result == reads[1].arguments.first)
    }

    @Test
    func lexicalValueUsedOnlyByInnerClassLoadsThroughItsOuterCaptureSlot() throws {
        let context = try kirContext(from: """
        fun captureThroughInnerOnly(): String {
            var holder: Any? = null
            var result = ""
            for (innerOnlyValue in arrayOf("1", "2", "3")) {
                val unrelatedValue = "not captured"
                class CaptureOwner {
                    inner class CaptureReader {
                        fun readCapturedOnlyInInner(): String = innerOnlyValue
                    }
                }
                if (holder == null) holder = CaptureOwner()
                result += (holder as CaptureOwner).CaptureReader().readCapturedOnlyInInner()
            }
            return result
        }
        """, includeStdlib: true)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let symbols = sema.symbols.allSymbols()
        func symbol(named name: String) throws -> SymbolID {
            let internedName = context.interner.intern(name)
            return try #require(symbols.first { $0.name == internedName }).id
        }
        let owner = try symbol(named: "CaptureOwner")
        let inner = try symbol(named: "CaptureReader")
        let captured = try symbol(named: "innerOnlyValue")
        let unrelated = try symbol(named: "unrelatedValue")
        let ownerLayout = try #require(sema.symbols.nominalLayout(for: owner))
        let innerLayout = try #require(sema.symbols.nominalLayout(for: inner))
        let captureOffset = try #require(ownerLayout.fieldOffsets[captured])
        let outerField = try #require(sema.symbols.outerInstanceFieldSymbol(for: inner))
        let outerOffset = try #require(innerLayout.fieldOffsets[outerField])
        #expect(sema.bindings.objectLiteralCaptureSymbols(for: owner).contains(captured))
        #expect(!sema.bindings.objectLiteralCaptureSymbols(for: owner).contains(unrelated))
        #expect(ownerLayout.fieldOffsets[unrelated] == nil)
        #expect(innerLayout.fieldOffsets[captured] == nil)
        let function = try findKIRFunction(named: "readCapturedOnlyInInner", in: module, interner: context.interner)
        let reads = kirCalls(to: .arrayGetInbounds, in: function.body, interner: context.interner)
        try #require(reads.count == 2)
        #expect(reads[0].arguments.count == 2)
        #expect(reads[1].arguments.count == 2)
        let outerArgument = try #require(reads[0].arguments.last)
        let captureArgument = try #require(reads[1].arguments.last)
        #expect(module.arena.expr(outerArgument) == .intLiteral(Int64(outerOffset)))
        #expect(reads[0].result == reads[1].arguments.first)
        #expect(module.arena.expr(captureArgument) == .intLiteral(Int64(captureOffset)))
    }

    @Test
    func captureUsesFirstExactReceiverBeforeSubtypeAndIgnoresOrdinaryLocal() throws {
        let context = try semaContext(from: """
        open class Owner {}
        class Sub : Owner()
        class Host {}
        val ordinary = Owner()
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let interner = context.interner
        let owner = try #require(sema.symbols.lookup(fqName: [interner.intern("Owner")]))
        let subtype = try #require(sema.symbols.lookup(fqName: [interner.intern("Sub")]))
        let host = try #require(sema.symbols.lookup(fqName: [interner.intern("Host")]))
        let ordinary = try #require(sema.symbols.lookup(fqName: [interner.intern("ordinary")]))
        let firstExact = SyntheticSymbolScheme.receiverParameterSymbol(for: owner)
        let secondExact = SyntheticSymbolScheme.receiverParameterSymbol(for: host)
        let ownerType = nominalType(owner, sema)
        let subtypeType = nominalType(subtype, sema)
        sema.bindings.bindCapturedLocalType(ordinary, type: ownerType)
        sema.bindings.bindCapturedLocalType(firstExact, type: ownerType)
        sema.bindings.bindCapturedLocalType(secondExact, type: ownerType)
        sema.symbols.setNominalLayout(NominalLayout(
            objectHeaderWords: 2, instanceFieldCount: 4, instanceSizeWords: 6,
            fieldOffsets: [subtype: 2, ordinary: 3, firstExact: 4, secondExact: 5],
            vtableSlots: [:], itableSlots: [:], superClass: nil
        ), for: host)
        let arena = KIRArena()
        let receiver = arena.appendTemporary(type: nominalType(host, sema))
        var instructions: [KIRInstruction] = []

        sema.bindings.bindObjectLiteralCaptureSymbols(host, symbols: [subtype, ordinary, firstExact, secondExact])
        let exact = try #require(resolveOuterChainValue(
            from: receiver, to: owner, sema: sema, arena: arena, interner: interner, instructions: &instructions
        ))
        let exactReads = kirCalls(to: .arrayGetInbounds, in: instructions, interner: interner)
        try #require(exactReads.count == 1)
        #expect(exactReads[0].result == exact)
        #expect(exactReads[0].arguments.first == receiver)
        #expect(arena.expr(exactReads[0].arguments[1]) == .intLiteral(4))
        #expect(arena.exprType(exact) == ownerType)

        sema.bindings.bindObjectLiteralCaptureSymbols(host, symbols: [subtype, ordinary])
        instructions.removeAll()
        #expect(resolveOuterChainValue(
            from: receiver, to: owner, allowSubtypeMatch: false,
            sema: sema, arena: arena, interner: interner, instructions: &instructions
        ) == nil)
        #expect(instructions.isEmpty)
        let relaxed = try #require(resolveOuterChainValue(
            from: receiver, to: owner, sema: sema, arena: arena, interner: interner, instructions: &instructions
        ))
        let relaxedReads = kirCalls(to: .arrayGetInbounds, in: instructions, interner: interner)
        try #require(relaxedReads.count == 1)
        #expect(arena.expr(relaxedReads[0].arguments[1]) == .intLiteral(2))
        #expect(arena.exprType(relaxed) == subtypeType)

        instructions.removeAll()
        let subtypeReceiver = arena.appendTemporary(type: subtypeType)
        #expect(resolveOuterChainValue(
            from: subtypeReceiver, to: owner, sema: sema, arena: arena,
            interner: interner, instructions: &instructions
        ) == subtypeReceiver)
        #expect(instructions.isEmpty)
    }

    @Test
    func unreachablePropertyOwnerRetainsOriginalReceiverWithoutLoads() throws {
        let context = try semaContext(from: """
        class Owner {
            inner class Inner {}
        }
        class Unrelated(val number: Int)
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let interner = context.interner
        let ownerPath = [interner.intern("Owner")]
        let inner = try #require(sema.symbols.lookup(fqName: ownerPath + [interner.intern("Inner")]))
        let property = try #require(sema.symbols.lookup(fqName: [interner.intern("Unrelated"), interner.intern("number")]))
        let arena = KIRArena()
        let receiver = arena.appendTemporary(type: nominalType(inner, sema))
        var instructions: [KIRInstruction] = []
        #expect(resolvePropertyOwnerReceiver(
            receiver, ownerOf: property, sema: sema, arena: arena, interner: interner, instructions: &instructions
        ) == receiver)
        #expect(instructions.isEmpty)
    }

    @Test
    func cyclicOuterLinkEmitsNoLoads() throws {
        let context = try semaContext(from: "class Unrelated {}", includeStdlib: false)
        let sema = try #require(context.sema)
        let interner = context.interner
        let unrelated = try #require(sema.symbols.lookup(fqName: [interner.intern("Unrelated")]))
        let fieldName = interner.intern("outerField")
        let field = sema.symbols.define(
            kind: .field, name: fieldName, fqName: [fieldName], declSite: nil, visibility: .private
        )
        let nextSymbol = SymbolID(rawValue: Int32(sema.symbols.symbolCount))
        // Install the cycle before defining the symbol because name invalidation walks its registered children.
        sema.symbols.setParentSymbol(nextSymbol, for: nextSymbol)
        let name = interner.intern("Cyclic")
        let cyclic = sema.symbols.define(
            kind: .class, name: name, fqName: [name], declSite: nil, visibility: .private, flags: .innerClass
        )
        try #require(cyclic == nextSymbol)
        sema.symbols.setOuterInstanceFieldSymbol(field, for: cyclic)
        sema.symbols.setNominalLayout(NominalLayout(
            objectHeaderWords: 2, instanceFieldCount: 1, instanceSizeWords: 3,
            fieldOffsets: [field: 2], vtableSlots: [:], itableSlots: [:], superClass: nil
        ), for: cyclic)
        let arena = KIRArena()
        let receiver = arena.appendTemporary(type: nominalType(cyclic, sema))
        var instructions: [KIRInstruction] = []
        #expect(resolveOuterChainValue(
            from: receiver, to: unrelated, sema: sema, arena: arena, interner: interner, instructions: &instructions
        ) == nil)
        #expect(instructions.isEmpty)
    }

    private func nominalType(_ symbol: SymbolID, _ sema: SemaModule) -> TypeID {
        sema.types.make(.classType(ClassType(classSymbol: symbol, args: [], nullability: .nonNull)))
    }
}
#endif
