@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ConsolePrintRewriteLeanMigrationTests {
    enum Resolution: Sendable {
        case unresolved
        case invalid
        case missing
        case resolved(name: String, qualifier: [String])
    }

    struct Call: Sendable {
        let resolution: Resolution
        let callee: String
        let argumentCount: Int
        let shouldRewrite: Bool
        let stringArgument: Bool

        init(_ resolution: Resolution, _ callee: String, _ argumentCount: Int, shouldRewrite: Bool, stringArgument: Bool = false) {
            self.resolution = resolution
            self.callee = callee
            self.argumentCount = argumentCount
            self.shouldRewrite = shouldRewrite
            self.stringArgument = stringArgument
        }
    }

    static let calls: [Call] = [
        Call(.resolved(name: "print", qualifier: ["kotlin", "io"]), "alias", 0, shouldRewrite: true),
        Call(.resolved(name: "println", qualifier: ["kotlin", "io"]), "print", 0, shouldRewrite: true),
        Call(.resolved(name: "print", qualifier: ["kotlin", "io"]), "println", 1, shouldRewrite: true),
        Call(.resolved(name: "println", qualifier: ["kotlin", "io"]), "alias", 1, shouldRewrite: true),
        Call(.resolved(name: "println", qualifier: ["kotlin", "io"]), "println", 1, shouldRewrite: false, stringArgument: true),
        Call(.resolved(name: "println", qualifier: ["kotlin", "io"]), "println", 2, shouldRewrite: false),
        Call(.resolved(name: "println", qualifier: ["kotlin", "io", "Printer"]), "println", 1, shouldRewrite: false),
        Call(.resolved(name: "println", qualifier: ["example", "io"]), "println", 0, shouldRewrite: false),
        Call(.resolved(name: "print", qualifier: ["kotlin", "example"]), "print", 1, shouldRewrite: false),
        Call(.resolved(name: "println", qualifier: []), "println", 1, shouldRewrite: false),
        Call(.resolved(name: "render", qualifier: ["kotlin", "io"]), "print", 1, shouldRewrite: false),
        Call(.missing, "println", 0, shouldRewrite: false),
        Call(.invalid, "print", 1, shouldRewrite: true),
        Call(.unresolved, "println", 0, shouldRewrite: true),
        Call(.unresolved, "println", 1, shouldRewrite: true),
        Call(.unresolved, "println", 256, shouldRewrite: false),
        Call(.unresolved, "render", 1, shouldRewrite: false),
    ]

    @Test(arguments: calls)
    func followsRewritePlanInLowering(_ call: Call) throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let symbol: SymbolID? = switch call.resolution {
        case .unresolved: nil
        case .invalid: .invalid
        case .missing: SymbolID(rawValue: 100)
        case let .resolved(name, qualifier):
            symbols.define(
                kind: .function,
                name: interner.intern(name),
                fqName: (qualifier + [name]).map(interner.intern),
                declSite: nil,
                visibility: .public,
                flags: []
            )
        }
        let arena = KIRArena()
        let value = arena.appendTemporary(type: call.stringArgument ? types.stringType : types.intType)
        let result = arena.appendTemporary(type: types.unitType)
        let instruction = KIRInstruction.call(
            symbol: symbol,
            callee: interner.intern(call.callee),
            arguments: Array(repeating: value, count: call.argumentCount),
            result: result,
            canThrow: false
        )
        let function = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 101),
            name: interner.intern("probe"),
            params: [],
            returnType: types.unitType,
            body: [instruction, .returnValue(result)],
            isSuspend: false,
            isInline: false
        )))
        let module = KIRModule(files: [], arena: arena)
        try ConsolePrintLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))
        let lowered = try #require(arena.decl(function)?.function)

        if call.shouldRewrite {
            #expect(!lowered.body.contains(instruction))
            #expect(lowered.body.contains(.constValue(result: result, value: .unit)))
        } else {
            #expect(lowered.body == [instruction, .returnValue(result)])
        }
    }
}
