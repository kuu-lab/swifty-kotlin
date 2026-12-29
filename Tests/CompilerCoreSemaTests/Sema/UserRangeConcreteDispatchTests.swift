@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct UserRangeConcreteDispatchTests {
    @Test
    func userOwnedOpenRangeClassKeepsOrdinaryVtableDispatch() throws {
        let ctx = try kirContext(from: """
            package kotlin.ranges
            open class IntRange {
                open fun answer(): Int = 1
            }
            class Child : IntRange() {
                override fun answer(): Int = 2
            }
            open class Plain {
                open fun answer(): Int = 3
            }
            class PlainChild : Plain() {
                override fun answer(): Int = 4
            }
            fun direct(r: IntRange): Int = r.answer()
            fun safe(r: IntRange?): Int? = r?.answer()
            fun concrete(r: Child): Int = r.answer()
            fun plain(r: Plain): Int = r.answer()
            fun plainSafe(r: Plain?): Int? = r?.answer()
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let prefix = ["kotlin", "ranges"].map(interner.intern)
        let range = try #require(sema.symbols.lookup(fqName: prefix + [interner.intern("IntRange")]))
        let plain = try #require(sema.symbols.lookup(fqName: prefix + [interner.intern("Plain")]))
        let rangeFile = try #require(sema.symbols.sourceFileID(for: range))
        #expect(ctx.sourceManager.origin(of: rangeFile) == .user)
        try LoweringPhase().run(ctx)
        let kir = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: kir)
        for (name, owner) in [("direct", range), ("safe", range), ("plain", plain), ("plainSafe", plain)] {
            let ownerInfo = try #require(sema.symbols.symbol(owner))
            let selected = try #require(sema.symbols.lookup(fqName: ownerInfo.fqName + [interner.intern("answer")]))
            let slot = try #require(sema.symbols.nominalLayout(for: owner)?.vtableSlots[selected])
            let memberFile = try #require(sema.symbols.sourceFileID(for: selected))
            #expect(ctx.sourceManager.origin(of: memberFile) == .user)
            let function = try #require(functions.first { interner.resolve($0.name) == name })
            let calls = function.body.enumerated().filter { _, instruction in
                guard case let .virtualCall(symbol, _, _, arguments, _, _, _, dispatch) = instruction else { return false }
                return symbol == selected && arguments.isEmpty && dispatch == .vtable(slot: slot)
            }
            #expect(calls.count == 1, "\(name)")
            #expect(!function.body.contains {
                if case let .call(symbol, _, _, _, _, _, _, _) = $0 { return symbol == selected }
                return false
            }, "\(name)")
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == selected })
            if name == "safe" || name == "plainSafe" {
                let branch = try #require(function.body.firstIndex {
                    if case .jumpIfNotNull = $0 { return true }
                    return false
                })
                if let call = calls.first { #expect(branch < call.offset) }
            }
        }
        let selected = try #require(sema.symbols.lookup(fqName: prefix + [interner.intern("Child"), interner.intern("answer")]))
        let function = try #require(functions.first { interner.resolve($0.name) == "concrete" })
        #expect(function.body.contains {
            if case let .call(symbol, _, _, _, _, _, _, _) = $0 { return symbol == selected }
            return false
        })
        #expect(!ctx.diagnostics.hasError)
    }
}
