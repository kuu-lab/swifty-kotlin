import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringRegexNominalFallbackTests {
    @Test(arguments: [false, true])
    func onlyKotlinRegexNominalClaimsCompatibilityBridge(isKotlinRegex: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let symbol = defineSemanticSymbol(
            in: fixture, kind: .class,
            fqName: isKotlinRegex ? ["kotlin", "text", "Regex"] : ["com", "example", "Regex"]
        )
        let patternType = fixture.types.make(.classType(ClassType(
            classSymbol: symbol, args: [], nullability: .nonNull
        )))
        let receiver = appendTypedExpr(.intLiteral(0, range), type: fixture.types.stringType, fixture: fixture)
        let pattern = appendTypedExpr(.intLiteral(1, range), type: patternType, fixture: fixture)
        let receiverID = fixture.kirArena.appendTemporary(type: fixture.types.stringType)
        let patternID = fixture.kirArena.appendTemporary(type: patternType)
        let result = fixture.kirArena.appendTemporary(type: fixture.types.booleanType)
        var instructions: [KIRInstruction] = []
        let lowered = fixture.driver.callLowerer.lowerLegacySingleArgStringMemberCall(
            receiverExpr: receiver, calleeName: interner.intern("contains"),
            args: [CallArgument(expr: pattern)], sema: fixture.sema,
            interner: interner, selectedCallee: nil, loweredReceiverID: receiverID,
            loweredArgIDs: [patternID], result: result, instructions: &instructions
        )
        if isKotlinRegex {
            #expect(lowered == result)
            #expect(instructions.count == 1)
            let instruction = try #require(instructions.first)
            guard case let .call(_, name, args, returned, canThrow, _, _, _) = instruction else {
                Issue.record("Expected Kotlin Regex compatibility call")
                return
            }
            #expect(interner.resolve(name) == "__kk_string_contains_regex_flat")
            #expect(args == [receiverID, patternID])
            #expect(returned == result)
            #expect(!canThrow)
        } else {
            #expect(lowered == nil)
            #expect(instructions.isEmpty)
        }
    }

    @Test
    func declaredUserRegexExtensionKeepsItsOwnCall() throws {
        let ctx = try kirContext(from: """
            package example
            class Regex
            fun String.contains(pattern: Regex): Boolean = true
            fun use(value: String, pattern: Regex): Boolean = value.contains(pattern)
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let chosen = try #require(sema.symbols.lookup(fqName: ["example", "contains"].map(ctx.interner.intern)))
        let body = try findKIRFunctionBody(named: "use", in: module, interner: ctx.interner)
        #expect(kirCalls(to: chosen, in: body).count == 1)
        #expect(kirCalls(in: body).allSatisfy { ctx.interner.resolve($0.callee) != "__kk_string_contains_regex_flat" })
    }

    @Test
    func unrelatedRegexRequiresAnApplicableDeclaration() throws {
        _ = try semaContext(from: """
            package example
            class Regex
            fun invalid(value: String, pattern: Regex): Boolean = value.contains(pattern)
            """, expecting: [.error(atLeast: true)], includeStdlib: false)
    }
}
