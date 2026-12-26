@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import RuntimeABI

@Suite
struct BufferedReaderCallbackABIContractTests {
    enum Form: CaseIterable {
        case raw, captured, multiCapture, opaque, boxed
    }

    @Test(arguments: ["__kk_buffered_reader_forEachLine", "__kk_buffered_reader_useLines"], Form.allCases)
    func knownRawCallbackKeepsEnvironmentAndOpaqueCallbackKeepsRuntimeDispatch(
        link: String, form: Form
    ) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let callee = fixture.interner.intern(link)
        let functionType = fixture.types.make(.functionType(FunctionType(
            params: [fixture.types.stringType], returnType: fixture.types.unitType
        )))
        let symbol = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["callback"])
        let source = appendTypedExpr(.intLiteral(0, makeRange()), type: functionType, fixture: fixture)
        let receiver = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let callback = fixture.kirArena.appendExpr(.symbolRef(symbol), type: functionType)
        let result = fixture.kirArena.appendTemporary(type: fixture.types.unitType)
        let thrown = fixture.kirArena.appendTemporary(type: fixture.types.nullableAnyType)
        let captures = switch form {
        case .captured, .boxed: [fixture.kirArena.appendTemporary(type: fixture.types.intType)]
        case .multiCapture: (0..<2).map { _ in fixture.kirArena.appendTemporary(type: fixture.types.intType) }
        default: [KIRExprID]()
        }
        if form != .opaque {
            fixture.driver.ctx.registerCallableValue(
                callback, symbol: symbol, callee: fixture.interner.intern("callback"),
                captureArguments: captures, hasClosureParam: true, isFunctionValueBox: form == .boxed
            )
        }
        var arguments = [receiver, callback]
        var instructions: [KIRInstruction] = []
        fixture.driver.callLowerer.adaptBufferedReaderRuntimeCallback(
            callee: callee, sourceArgExprs: [source], arguments: &arguments,
            sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner,
            instructions: &instructions
        )
        let abi = try #require(RuntimeABISpec.byName[link])
        #expect(abi.parameters.last?.isThrownResult == true)
        let isExpanded = form != .opaque && form != .boxed
        #expect(arguments.count == (isExpanded ? 3 : 2))
        if form == .captured, arguments.count == 3 {
            #expect(arguments[2] == captures[0])
        }
        if form == .multiCapture, arguments.count == 3 {
            let environment = arguments[2]
            #expect(instructions.contains {
                guard case let .call(_, _, _, produced, _, _, _, _) = $0 else { return false }
                return produced == environment
            })
        }
        if !isExpanded {
            #expect(arguments == [receiver, callback])
            #expect(instructions.isEmpty)
        }

        let module = KIRModule(files: [], arena: fixture.kirArena)
        let pass = CollectionLiteralConstructionLoweringPass(
            sourceBackedPreservation: SourceBackedCallPreservationPolicy()
        )
        let lookup = CollectionLiteralLookupTables(interner: fixture.interner)
        var lowered = KIRLoweringEmitContext()
        let didRewrite = pass.rewriteFileCall(
            symbol: nil, callee: callee, arguments: arguments, result: result,
            canThrow: true, thrownResult: thrown, module: module,
            lookup: lookup, loweredBody: &lowered
        )
        #expect(didRewrite == !isExpanded)
        if isExpanded {
            #expect(lowered.isEmpty)
            #expect(arguments.count == abi.parameters.count - 1)
        } else {
            guard case let .call(_, _, operands, returned, canThrow, thrownResult, _, _) = try #require(lowered.last) else {
                Issue.record("Expected compatibility call")
                return
            }
            #expect(operands.count == abi.parameters.count - 1)
            #expect(operands.prefix(2).elementsEqual(arguments))
            #expect(returned == result && canThrow && thrownResult == thrown)
            #expect(fixture.kirArena.expr(operands[2]) == .intLiteral(0))
        }
    }
}
