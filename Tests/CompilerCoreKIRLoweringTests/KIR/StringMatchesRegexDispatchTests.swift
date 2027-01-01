@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StringMatchesExtensionDispatchTests {
    @Test(arguments: [false, true])
    func keepsSelectedMatchesExtensionAndResultType(lexical: Bool) throws {
        let path = "string-matches-user.kt"
        let manager = SourceManager()
        let source = lexical ? """
        package user
        fun String.matches(candidate: Int): Int = candidate + 1
        fun direct(value: String): Int = value.matches(41)
        fun safe(value: String?): Int? = value?.matches(41)
        """ : """
        fun direct(value: String, regex: Regex): Boolean = value.matches(regex)
        fun safe(value: String?, regex: Regex): Boolean? = value?.matches(regex)
        """
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        if !lexical {
            _ = manager.addFile(path: "__bundled_kotlin/text/MatchesFixture.kt", contents: Data("""
            package kotlin.text
            public class Regex
            public infix fun String.matches(regex: Regex): Boolean = true
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringMatchesDispatch", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runToKIR(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        for name in ["direct", "safe"] {
            let fn = try #require(kir.arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration,
                      function.name == context.interner.intern(name) else { return nil }
                return function
            }.first)
            let calls = fn.body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction,
                      let declaration = sema.symbols.symbol(symbol),
                      declaration.name == context.interner.intern("matches") else { return nil }
                return symbol
            }
            let target = try #require(calls.first)
            #expect(calls.count == 1)
            let declaration = try #require(sema.symbols.symbol(target))
            #expect(declaration.fqName.map(context.interner.resolve) ==
                (lexical ? ["user", "matches"] : ["kotlin", "text", "matches"]))
            let signature = try #require(sema.symbols.functionSignature(for: target))
            #expect(signature.returnType == (lexical ? sema.types.intType : sema.types.booleanType))
        }
    }
}

@Suite
struct StringRegexNominalFallbackTests {
    @Test(arguments: [false, true])
    func onlyKotlinRegexNominalSelectsDeclaredContains(isKotlinRegex: Bool) throws {
        let path = "string-contains-regex.kt"
        let manager = SourceManager()
        let source = isKotlinRegex ? """
        fun use(value: String, pattern: Regex): Boolean = value.contains(pattern)
        """ : """
        package example
        class Regex
        fun use(value: String, pattern: Regex): Boolean = value.contains(pattern)
        """
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        // Supply the ordinary bundled declaration, with its real delegation shape.
        // No synthetic Regex name or unbound compatibility dispatch is needed.
        _ = manager.addFile(path: "__bundled_kotlin/text/ContainsFixture.kt", contents: Data("""
        package kotlin.text
        public class Regex {
            public fun containsMatchIn(input: String): Boolean = true
        }
        public operator fun String.contains(regex: Regex): Boolean =
            regex.containsMatchIn(this)
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringContainsNominalDispatch", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        if !isKotlinRegex {
            try runFrontendSyntaxPhases(context)
            try SemaPhase().run(context)
            #expect(context.diagnostics.hasError, "Foreign Regex must not select kotlin.text.contains")
            return
        }
        try runToKIR(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let target = try #require(sema.symbols.lookup(
            fqName: ["kotlin", "text", "contains"].map(context.interner.intern)
        ))
        let signature = try #require(sema.symbols.functionSignature(for: target))
        #expect(signature.receiverType == sema.types.stringType)
        #expect(signature.returnType == sema.types.booleanType)
        let function = try findKIRFunction(named: "use", in: module, interner: context.interner)
        let calls = kirCalls(to: target, in: function.body)
        try #require(calls.count == 1)
        let call = try #require(calls.first)
        #expect(call.arguments.count == 2)
        #expect(call.arguments.compactMap(module.arena.expr) ==
            function.params.map { KIRExprKind.symbolRef($0.symbol) })
        let result = try #require(call.result)
        #expect(module.arena.exprType(result) == sema.types.booleanType)
        #expect(function.body.contains(.returnValue(result)))
        #expect(!call.canThrow)
        #expect(call.thrownResult == nil)
        #expect(kirCalls(in: function.body).allSatisfy {
            context.interner.resolve($0.callee) != "__kk_string_contains_regex_flat"
        })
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

@Suite
struct StringToRegexBindingTests {
    @Test(arguments: ["toRegex", "matches"])
    func regexCallRespectsKotlinBindingWithoutInventingUnboundBridge(_ name: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let regexSymbol = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["kotlin", "text", "Regex"])
        let regexType = fixture.types.make(
            .classType(ClassType(classSymbol: regexSymbol, args: [], nullability: .nonNull))
        )
        let receiver = appendTypedExpr(.intLiteral(0, range), type: fixture.types.stringType, fixture: fixture)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: fixture.types.stringType)
        let calleeName = interner.intern(name)
        let resultType = name == "matches" ? fixture.types.booleanType : regexType
        let operand = appendTypedExpr(.intLiteral(1, range), type: regexType, fixture: fixture)
        let args = name == "matches" ? [CallArgument(expr: operand)] : []

        func lower(withBinding selected: SymbolID? = nil, recovered: Bool = false) throws -> (SymbolID?, InternedString) {
            let call = appendTypedExpr(
                .memberCall(receiver: receiver, callee: calleeName, typeArgs: [], args: args, range: range),
                type: resultType,
                fixture: fixture
            )
            if let selected {
                if recovered {
                    fixture.bindings.bindCallableTarget(call, target: .symbol(selected))
                } else {
                    fixture.bindings.bindCall(
                        call, binding: CallBinding(chosenCallee: selected, substitutedTypeArguments: [], parameterMapping: args.isEmpty ? [:] : [0: 0])
                    )
                }
            }

            var instructions: [KIRInstruction] = []
            let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
                call, receiverExpr: receiver, calleeName: calleeName, args: args, ast: fixture.ast,
                sema: fixture.sema, arena: fixture.kirArena, interner: interner,
                propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
                prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
                loweredReceiverOverride: loweredReceiver
            )
            let instruction = try #require(instructions.last)
            guard case let .call(symbol, name, arguments, returned, canThrow, thrown, _, _) = instruction else {
                Issue.record("Expected a call")
                return (nil, calleeName)
            }
            if symbol != nil {
                #expect(arguments.count == 1 + args.count)
                #expect(arguments.first == loweredReceiver)
            }
            #expect(!canThrow)
            #expect(thrown == nil)
            #expect(returned == result)
            return (symbol, name)
        }

        let (fallbackSymbol, fallbackName) = try lower()
        #expect(fallbackSymbol == nil)
        #expect(fallbackName == calleeName)

        let source = fixture.symbols.define(
            kind: .function, name: calleeName,
            fqName: [interner.intern("kotlin"), interner.intern("text"), calleeName],
            declSite: range, visibility: .public
        )
        fixture.symbols.setFunctionSignature(
            FunctionSignature(receiverType: fixture.types.stringType, parameterTypes: args.isEmpty ? [] : [regexType], returnType: resultType),
            for: source
        )
        for recovered in [false, true] {
            let (symbol, name) = try lower(withBinding: source, recovered: recovered)
            #expect(symbol == source)
            #expect(name == calleeName)
        }
    }

    @Test
    func missingRegexDeclarationsRemainSemaErrorsWithoutStdlib() throws {
        _ = try semaContext(from: """
        class Regex
        fun missing(s: String) = s.toRegex()
        fun missingMatches(s: String, regex: Regex) = s.matches(regex)
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 2)], includeStdlib: false)
    }

    @Test
    func userExtensionsUseTheirOwnDeclarationsWithoutStdlib() throws {
        let context = try kirContext(from: """
        fun String.toRegex(): Int = 1
        fun String.matches(value: Int): Boolean = value == 1
        fun local(s: String): Boolean = s.matches(s.toRegex())
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let local = try findKIRFunction(named: "local", in: try #require(context.kir), interner: context.interner)
        for (name, arity) in [("toRegex", 1), ("matches", 2)] {
            let target = try #require(sema.symbols.lookupAll(fqName: [context.interner.intern(name)]).first {
                sema.symbols.functionSignature(for: $0)?.receiverType == sema.types.stringType
            })
            #expect(local.body.contains { instruction in
                guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction else { return false }
                return symbol == target && arguments.count == arity
            })
        }
    }
}

@Suite
struct StringRegexExtensionBindingTests {
    @Test(arguments: ["option", "options", "contains"])
    func selectedKotlinExtensionUsesOrdinaryCallWithoutFabricatingUnboundBridge(_ overload: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        func nominalType(_ package: String, _ name: String) -> TypeID {
            let symbol = defineSemanticSymbol(
                in: fixture, kind: .class, fqName: ["kotlin", package, name]
            )
            return fixture.types.make(.classType(ClassType(classSymbol: symbol, args: [], nullability: .nonNull)))
        }
        let regexType = nominalType("text", "Regex")
        let argumentType = switch overload {
        case "option": nominalType("text", "RegexOption")
        case "options": nominalType("collections", "Set")
        default: regexType
        }
        let resultType = overload == "contains" ? fixture.types.booleanType : regexType
        let calleeName = interner.intern(overload == "contains" ? "contains" : "toRegex")
        let receiver = appendTypedExpr(.intLiteral(0, range), type: fixture.types.stringType, fixture: fixture)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: fixture.types.stringType)
        let operand = appendTypedExpr(.intLiteral(1, range), type: argumentType, fixture: fixture)
        let args = [CallArgument(expr: operand)]

        func lower(with symbol: SymbolID? = nil, recovered: Bool = false) throws -> (SymbolID?, InternedString) {
            let expr = appendTypedExpr(
                .memberCall(receiver: receiver, callee: calleeName, typeArgs: [], args: args, range: range),
                type: resultType, fixture: fixture
            )
            if let symbol {
                if recovered {
                    fixture.bindings.bindCallableTarget(expr, target: .symbol(symbol))
                } else {
                    fixture.bindings.bindCall(
                        expr,
                        binding: CallBinding(chosenCallee: symbol, substitutedTypeArguments: [], parameterMapping: [0: 0])
                    )
                }
            }
            var instructions: [KIRInstruction] = []
            let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
                expr, receiverExpr: receiver, calleeName: calleeName, args: args, ast: fixture.ast,
                sema: fixture.sema, arena: fixture.kirArena, interner: interner,
                propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
                prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
                loweredReceiverOverride: loweredReceiver
            )
            let last = try #require(instructions.last)
            guard case let .call(symbol, name, args, returned, canThrow, thrown, _, _) = last else {
                Issue.record("Expected extension or unresolved name to produce a direct call")
                return (nil, calleeName)
            }
            if symbol != nil {
                #expect(args.count == 2)
                #expect(args.first == loweredReceiver)
            }
            #expect(returned == result)
            #expect(!canThrow)
            #expect(thrown == nil)
            return (symbol, name)
        }

        // This deliberately malformed direct KIR fixture has no Sema binding.
        // Do not invent an executable runtime ABI for an unresolved call.
        let (unboundSymbol, unboundName) = try lower()
        #expect(unboundSymbol == nil)
        #expect(unboundName == calleeName)

        let source = fixture.symbols.define(
            kind: .function, name: calleeName,
            fqName: [interner.intern("kotlin"), interner.intern("text"), calleeName],
            declSite: range, visibility: .public
        )
        fixture.symbols.setFunctionSignature(
            FunctionSignature(receiverType: fixture.types.stringType, parameterTypes: [argumentType], returnType: resultType),
            for: source
        )
        for recovered in [false, true] {
            let (boundSymbol, boundName) = try lower(with: source, recovered: recovered)
            #expect(boundSymbol == source)
            #expect(boundName == calleeName)
        }
    }

    @Test
    func missingRegexDeclarationsRemainSemaErrorsWithoutStdlib() throws {
        _ = try semaContext(from: """
        class RegexOption
        class Regex
        fun missingOption(s: String, option: RegexOption) = s.toRegex(option)
        fun missingContains(s: String, regex: Regex) = s.contains(regex)
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 2)], includeStdlib: false)
    }

    @Test
    func localStringExtensionLowersOrdinarilyWithoutStdlib() throws {
        let ctx = try kirContext(from: """
        fun String.toRegex(value: Int): Int = value + 1
        fun local(s: String): Int = s.toRegex(8)
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let target = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("toRegex")]).first {
            sema.symbols.functionSignature(for: $0)?.receiverType == sema.types.stringType
        })
        let kir = try #require(ctx.kir)
        let caller = try #require(kir.arena.declarations.compactMap { decl -> KIRFunction? in
            guard case let .function(function) = decl else { return nil }
            return function
        }.first { ctx.interner.resolve($0.name) == "local" })
        #expect(caller.body.contains { instruction in
            guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
            return symbol == target && args.count == 2
        })
    }

    @Test
    func sourceBackedMemberSelectionDistinguishesFunctionOwnershipAndKind() {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let lowerer = fixture.driver.callLowerer
        let name = interner.intern("selectionProbe")
        let source = fixture.symbols.define(
            kind: .function, name: name, fqName: [name],
            declSite: range, visibility: .public
        )
        let sourceSynthetic = fixture.symbols.define(
            kind: .function, name: name, fqName: [interner.intern("sourceSynthetic"), name],
            declSite: range, visibility: .public, flags: [.synthetic]
        )
        let imported = defineSemanticSymbol(
            in: fixture, kind: .function, fqName: ["imported", "selectionProbe"], flags: [.importedLibrary, .synthetic]
        )
        let stub = defineSemanticSymbol(
            in: fixture, kind: .function, fqName: ["stub", "selectionProbe"], flags: .synthetic
        )
        let property = fixture.symbols.define(
            kind: .property, name: name, fqName: [interner.intern("property"), name],
            declSite: range, visibility: .public
        )
        for id in [source, sourceSynthetic, imported] {
            let selection = lowerer.sourceBackedMemberFunctionSelection(id, sema: fixture.sema)
            #expect(selection?.0 == id)
            #expect(selection?.1.id == id)
        }
        for id in [nil, SymbolID.invalid, SymbolID(rawValue: Int32.max), stub, property] {
            #expect(lowerer.sourceBackedMemberFunctionSelection(id, sema: fixture.sema) == nil)
        }
    }
}
