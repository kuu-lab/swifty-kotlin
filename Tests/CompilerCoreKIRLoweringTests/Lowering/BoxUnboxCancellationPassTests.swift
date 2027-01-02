#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct BoxUnboxCancellationPassTests {
    private struct Fixture {
        let interner = StringInterner()
        let arena = KIRArena()

        func call(_ callee: String, _ argument: KIRExprID, _ result: KIRExprID) -> KIRInstruction {
            .call(
                symbol: nil, callee: interner.intern(callee), arguments: [argument], result: result,
                canThrow: false, thrownResult: nil
            )
        }

        func run(_ body: [KIRInstruction]) throws -> [KIRInstruction] {
            let module = KIRModule(files: [], arena: arena)
            _ = module.arena.appendDecl(.function(KIRFunction(
                symbol: SymbolID(rawValue: 1), name: interner.intern("probe"), params: [],
                returnType: TypeSystem().unitType, body: body, isSuspend: false, isInline: false
            )))
            try BoxUnboxCancellationPass().run(module: module, ctx: KIRContext(
                diagnostics: DiagnosticEngine(), options: makeCompilationContext(inputs: [], includeStdlib: false).options,
                interner: interner
            ))
            return try findKIRFunctionBody(named: "probe", in: module, interner: interner)
        }
    }

    private func callees(_ body: [KIRInstruction], _ interner: StringInterner) -> [String] {
        extractCallees(from: body, interner: interner)
    }

    @Test
    func directPairKeepsTheUnboxAndDropsTheBox() throws {
        let fixture = Fixture()
        let (x, boxed, y) = (fixture.arena.appendTemporary(), fixture.arena.appendTemporary(), fixture.arena.appendTemporary())
        let body = try fixture.run([
            fixture.call("__kk_box_int_static", x, boxed),
            fixture.call("__kk_unbox_int_static", boxed, y),
            .returnValue(y),
        ])
        #expect(callees(body, fixture.interner) == ["__kk_unbox_int_static"], "\(body)")
        guard case let .copy(source, snapshot) = body.first else {
            Issue.record("expected a snapshot: \(body)")
            return
        }
        #expect(source == x)
        #expect(body.contains(fixture.call("__kk_unbox_int_static", snapshot, y)), "\(body)")
    }

    @Test
    func sourceRedefinedAfterTheBoxIsReadFromTheSnapshot() throws {
        let fixture = Fixture()
        let (x, next) = (fixture.arena.appendTemporary(), fixture.arena.appendTemporary())
        let (boxed, y) = (fixture.arena.appendTemporary(), fixture.arena.appendTemporary())
        let body = try fixture.run([
            fixture.call("kk_box_long_nonnull", x, boxed),
            .copy(from: next, to: x),
            fixture.call("kk_unbox_long", boxed, y),
        ])
        guard case let .copy(_, snapshot) = body.first else {
            Issue.record("expected a snapshot: \(body)")
            return
        }
        #expect(snapshot != x)
        #expect(body.last == fixture.call("kk_unbox_long", snapshot, y), "\(body)")
    }

    @Test(arguments: [false, true])
    func boxThatIsStillUsedStays(nonLocalReturn: Bool) throws {
        let fixture = Fixture()
        let (x, boxed, y) = (fixture.arena.appendTemporary(), fixture.arena.appendTemporary(), fixture.arena.appendTemporary())
        let body = try fixture.run([
            fixture.call("kk_box_int", x, boxed),
            fixture.call("kk_unbox_int", boxed, y),
            nonLocalReturn ? .nonLocalReturn(boxed) : .returnValue(boxed),
        ])
        #expect(callees(body, fixture.interner) == ["kk_box_int", "kk_unbox_int"], "\(body)")
    }

    @Test
    func boxResultWithTwoDefinitionsIsLeftAlone() throws {
        let fixture = Fixture()
        let (x, boxed, y) = (fixture.arena.appendTemporary(), fixture.arena.appendTemporary(), fixture.arena.appendTemporary())
        let original: [KIRInstruction] = [
            fixture.call("kk_box_int", x, boxed),
            .copy(from: x, to: boxed),
            fixture.call("kk_unbox_int", boxed, y),
        ]
        #expect(try fixture.run(original) == original)
    }

    @Test
    func unboxOfAnotherPrimitiveIsLeftAlone() throws {
        let fixture = Fixture()
        let (x, boxed, y) = (fixture.arena.appendTemporary(), fixture.arena.appendTemporary(), fixture.arena.appendTemporary())
        let original = [
            fixture.call("kk_box_int", x, boxed),
            fixture.call("kk_unbox_long", boxed, y),
        ]
        #expect(try fixture.run(original) == original)
    }
}
#endif
