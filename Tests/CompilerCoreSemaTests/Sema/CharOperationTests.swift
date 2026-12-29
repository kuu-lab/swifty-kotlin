@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct CharIdentifierIgnorableSourceTests {
    @Test(arguments: [false, true])
    func resolvesToBundledKotlinWithoutSyntheticOverlap(useArtifact: Bool) throws {
        if useArtifact {
            TestStdlibCache.shared.prepare()
            _ = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        let ctx = makeContextFromSource(
            """
            import kotlin.text.directionality
            import kotlin.text.directionality as bidi
            fun direct(value: Char): Boolean = value.isIdentifierIgnorable()
            fun directionalityDirect(value: Char): CharDirectionality = value.directionality
            fun directionalityAliased(value: Char): CharDirectionality = value.bidi
            fun Char.implicitDirectionality(): CharDirectionality = directionality
            """,
            emit: useArtifact ? .executable : .kirDump,
            includeStdlib: true,
            allowDefaultStdlibLibrary: useArtifact
        )
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(ctx.diagnostics.diagnostics.allSatisfy {
            $0.code != "KSWIFTK-SEMA-0102" || !$0.message.contains("isIdentifierIgnorable")
        })

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "isIdentifierIgnorable", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        let call = try #require(calls.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(calls.count == 1)
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
        #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) != "kk_char_isIdentifierIgnorable")
        #expect(sema.symbols.functionSignature(for: binding.chosenCallee)?.returnType == sema.types.booleanType)

        let directionality = ["kotlin", "text", "directionality"].map(ctx.interner.intern)
        let declarations = sema.symbols.lookupAll(fqName: directionality)
        #expect(!declarations.contains { sema.symbols.functionSignature(for: $0)?.receiverType == sema.types.charType })
        let properties = declarations.filter {
            sema.symbols.symbol($0)?.kind == .property
                && sema.symbols.extensionPropertyReceiverType(for: $0) == sema.types.charType
        }
        #expect(properties.count == 1)
        let property = try #require(properties.first)
        let enumSymbol = try #require(ctx.symbol("kotlin.text.CharDirectionality"))
        let enumType = sema.types.make(.classType(ClassType(classSymbol: enumSymbol, args: [], nullability: .nonNull)))
        #expect(sema.symbols.propertyType(for: property) == enumType)
        #expect(sema.symbols.isSourceBackedSymbol(property))
        #expect(!sema.symbols.isSyntheticStubSymbol(property))
        if useArtifact {
            #expect(sema.symbols.isImportedStdlibSymbol(property))
        }
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
        for name in ["directionality", "bidi"] {
            let reads = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(reads.count == 1)
            let read = try #require(reads.first)
            #expect(sema.bindings.extensionPropertyGetterCalls[read]?.chosenCallee == getter)
        }
        #expect(sema.bindings.identifierSymbols.contains { expr, symbol in
            symbol == property && isUserSourceExpr(expr, in: ctx)
                && sema.bindings.implicitReceiverMemberReceiverType(for: expr) == sema.types.charType
        })
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("directionality")
        })
    }

    @Test func directionalityKeepsDeclarationFreeFacade() throws {
        let ctx = try semaContext(from: """
            fun direct(value: Char): CharDirectionality = value.directionality
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let declarations = sema.symbols.lookupAll(fqName: ["kotlin", "text", "directionality"].map(ctx.interner.intern))
        let facades = declarations.filter { sema.symbols.functionSignature(for: $0)?.receiverType == sema.types.charType }
        #expect(facades.count == 1)
        let facade = try #require(facades.first)
        #expect(sema.symbols.isSyntheticStubSymbol(facade))
        #expect(sema.symbols.symbol(facade)?.visibility == .public)

        let booleanOwner = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", "Boolean"].map(ctx.interner.intern)))
        let booleanOperators: [(String, [TypeID])] = [
            ("not", []),
            ("and", [sema.types.booleanType]),
            ("or", [sema.types.booleanType]),
            ("xor", [sema.types.booleanType]),
        ]
        for (name, parameterTypes) in booleanOperators {
            let fqName = ["kotlin", "Boolean", name].map(ctx.interner.intern)
            let member = try #require(sema.symbols.lookupAll(fqName: fqName).first { id in
                sema.symbols.functionSignature(for: id)?.receiverType == sema.types.booleanType
                    && sema.symbols.functionSignature(for: id)?.parameterTypes == parameterTypes
            })
            #expect(sema.symbols.parentSymbol(for: member) == booleanOwner)
            #expect(sema.symbols.symbol(member)?.visibility == .public)
            #expect(sema.symbols.functionSignature(for: member)?.returnType == sema.types.booleanType)
        }
    }
}

@Suite
struct CharArraySumOfSelectorTypeTests {
    private func context(_ source: String, useStdlibLibrary: Bool) -> CompilationContext {
        if useStdlibLibrary {
            TestStdlibCache.shared.prepare()
        }
        let ctx = makeContextFromSource(
            source,
            emit: useStdlibLibrary ? .executable : .kirDump,
            includeStdlib: true,
            allowDefaultStdlibLibrary: useStdlibLibrary
        )
        #expect((ctx.options.stdlibLibraryPath != nil) == useStdlibLibrary)
        return ctx
    }

    @Test
    func intSelectorsBindToExactCharArraySourceOverload() throws {
        let ctx = context("""
        fun main() {
            println(charArrayOf('O', '.', 'O').sumOf { c -> if (c == 'O') 2 else 0 })
            val selector: (Char) -> Int = { it.code }
            println(charArrayOf('A').sumOf(selector))
        }
        """, useStdlibLibrary: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "sumOf", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 2)
        let charArray = try #require(ctx.symbol("kotlin.CharArray"))
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.returnType == sema.types.intType)
            let receiver = try #require(signature.receiverType)
            guard case let .classType(receiverClass) = sema.types.kind(of: receiver) else {
                Issue.record("Expected a nominal CharArray receiver")
                continue
            }
            #expect(receiverClass.classSymbol == charArray)
            let parameter = try #require(signature.parameterTypes.first)
            guard case let .functionType(selector) = sema.types.kind(of: parameter) else {
                Issue.record("Expected a function selector")
                continue
            }
            #expect(selector.params == [sema.types.charType])
            #expect(selector.returnType == sema.types.intType)
        }
    }

    @Test
    func unsupportedSelectorsProduceDiagnostics() throws {
        let ctx = context("""
        fun main() {
            println(charArrayOf('A').sumOf { it.toString() })
            println(charArrayOf('A').sumOf { it.code.toFloat() })
            println(charArrayOf('A').sumOf { it == 'A' })
            val selector: (Char) -> String = { it.toString() }
            println(charArrayOf('A').sumOf(selector))
        }
        """, useStdlibLibrary: true)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let errorLines = Set(ctx.diagnostics.diagnostics.compactMap { diagnostic -> Int? in
            guard diagnostic.severity == .error, let range = diagnostic.primaryRange else { return nil }
            return ctx.sourceManager.lineColumn(of: range.start).line
        })
        #expect(errorLines == [2, 3, 4, 6], "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "sumOf", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 4)
        for call in calls {
            if let binding = sema.bindings.callBinding(for: call) {
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                #expect(signature.returnType == sema.types.intType)
            }
        }
    }

    @Test
    func lexicalUserOverloadKeepsPriority() throws {
        let ctx = context("""
        fun CharArray.sumOf(operation: (Char) -> Int): Int = 99
        fun CharArray.sumOf(seed: Int, selector: (Char) -> Int): Int = seed
        fun main() {
            println(charArrayOf('A').sumOf { it.code })
            println(charArrayOf('A').sumOf(7) { it.code })
            println(charArrayOf('A').sumOf(operation = { it.code }))
            println(charArrayOf('A').sumOf(selector = { it.code }))
        }
        """, useStdlibLibrary: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "sumOf", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 4)
        for (index, call) in calls.enumerated() {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let expectedName = index == 3
                ? ["kotlin", "collections", "sumOf"] : ["sumOf"]
            #expect(symbol.fqName == expectedName.map(ctx.interner.intern))
        }
    }

    @Test
    func inapplicableUserShapesKeepStdlibCandidates() throws {
        let ctx = context("""
        fun CharArray.sumOf(vararg selector: (Char) -> Int): Int = 99
        fun IntArray.fill(fromIndex: Int, value: Int, toIndex: Int) {}
        fun main() {
            println(charArrayOf('A').sumOf(selector = { it.code }))
            intArrayOf(1).fill(2, fromIndex = 0, toIndex = 1)
        }
        """, useStdlibLibrary: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["sumOf", "fill"] {
            let call = try #require(memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .first { isUserSourceExpr($0, in: ctx) })
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName == ["kotlin", "collections", name].map(ctx.interner.intern))
        }
    }
}

@Suite
struct CharProgressionSourceShellTests {
    @Test func nominalCompanionAndMembersAdoptBundledSource() throws {
        let ctx = try semaContext(from: """
            import kotlin.ranges.CharProgression
            import kotlin.ranges.CharRange
            fun makeProgression(): CharProgression = CharProgression.fromClosedRange('a', 'g', 2)
            fun makeRange(): CharRange = 'a'..'g'
            fun progressionIterator(p: CharProgression): CharIterator = p.iterator()
            fun rangeIterator(r: CharRange): CharIterator = r.iterator()
            """, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Char progression and range must still resolve: \(errors)")

        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "ranges", "CharProgression"].map(ctx.interner.intern)
        let progression = try #require(sema.symbols.lookup(fqName: fqName))
        let progressionInfo = try #require(sema.symbols.symbol(progression))
        #expect(!progressionInfo.flags.contains(.synthetic))
        #expect(progressionInfo.flags.contains(.openType))
        #expect(sema.symbols.isSourceBackedSymbol(progression))

        let companionFQName = fqName + [ctx.interner.intern("Companion")]
        #expect(sema.symbols.lookupAll(fqName: companionFQName).count == 1)
        let companion = try #require(sema.symbols.companionObjectSymbol(for: progression))
        let companionInfo = try #require(sema.symbols.symbol(companion))
        #expect(companionInfo.kind == .object)
        #expect(companionInfo.visibility == .public)
        #expect(companionInfo.declSite != nil)
        #expect(!companionInfo.flags.contains(.synthetic))
        #expect(sema.symbols.isSourceBackedSymbol(companion))

        for (member, expectedType) in [("first", sema.types.charType), ("last", sema.types.charType), ("step", sema.types.intType)] {
            let memberFQName = fqName + [ctx.interner.intern(member)]
            let properties = sema.symbols.lookupAll(fqName: memberFQName).filter {
                sema.symbols.symbol($0)?.kind == .property
            }
            #expect(properties.count == 1)
            let property = try #require(properties.first)
            #expect(sema.symbols.symbol(property)?.flags.contains(.synthetic) == false)
            #expect(sema.symbols.isSourceBackedSymbol(property))
            #expect(sema.symbols.parentSymbol(for: property) == progression)
            #expect(sema.symbols.propertyType(for: property) == expectedType)
        }

        for member in ["equals", "hashCode", "toString", "iterator"] {
            let members = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern(member)]).filter {
                sema.symbols.symbol($0)?.kind == .function
                    && sema.symbols.parentSymbol(for: $0) == progression
            }
            #expect(members.count == 1, "CharProgression.\(member) must have a single member owner")
            let function = try #require(members.first)
            #expect(sema.symbols.symbol(function)?.flags.contains(.synthetic) == false)
            #expect(sema.symbols.isSourceBackedSymbol(function))
            #expect(sema.symbols.externalLinkName(for: function) == nil)
        }
    }

    @Test func explicitCallsBindToProgressionMembers() throws {
        let source = """
        fun inspect(p: CharProgression) {
            p.equals(null)
            p.hashCode()
            p.toString()
            val iterator: CharIterator = p.iterator()
            iterator.nextChar()
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let owner = try #require(ctx.symbol("kotlin.ranges.CharProgression"))
        let expectedNames = Set(["equals", "hashCode", "toString", "iterator"])
        var seen = Set<String>()
        for offset in ast.arena.exprs.indices {
            let exprID = ExprID(rawValue: Int32(offset))
            guard let range = ast.arena.exprRange(exprID),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath(),
                  case let .memberCall(_, callee, _, _, _) = ast.arena.expr(exprID)
            else { continue }
            let name = ctx.interner.resolve(callee)
            guard expectedNames.contains(name) else { continue }
            let chosen = try #require(sema.bindings.callBinding(for: exprID)?.chosenCallee)
            #expect(sema.symbols.parentSymbol(for: chosen) == owner)
            #expect(sema.symbols.isSourceBackedSymbol(chosen))
            #expect(sema.symbols.externalLinkName(for: chosen) == nil)
            seen.insert(name)
        }
        #expect(seen == expectedNames)
    }
}

@Suite
struct CharSequenceRegexReplaceTransformTests {
    private let sourcePath = "__bundled_kotlin/text/StringHOF.kt"

    @Test
    func implicitItResolvesFromTransformParameter() throws {
        let source = #"""
        fun replaceMatches(): String {
            val regex = Regex("b")
            return "abcb".replace(regex) { it.value }
        }
        """#
        let ctx = try semaContext(from: source, includeStdlib: true)
        let diagnostics = ctx.diagnostics.diagnostics
            .map { "\($0.code): \($0.message)" }
            .joined(separator: " | ")
        #expect(!ctx.diagnostics.hasError, "Expected implicit `it` to resolve, got: \(diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        // Bundled sources contain their own replace calls, including other overloads.
        let replaceCalls = memberCallExprIDs(named: "replace", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        try #require(replaceCalls.count == 1)
        let replaceCall = try #require(replaceCalls.first)
        let binding = try #require(sema.bindings.callBinding(for: replaceCall))
        let sourceFile = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
        #expect(ctx.sourceManager.path(of: sourceFile) == sourcePath)
    }
}

@Suite
struct CharRangeValueMembersSourceTests {
    @Test
    func valueMembersAreSourceBackedOverrides() throws {
        let ctx = try semaContext(from: "fun noop() {}", includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected bundled source diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let classFQName = ["kotlin", "ranges", "CharRange"].map(interner.intern)
        let classSymbol = try #require(sema.symbols.lookup(fqName: classFQName))

        for (name, parameterCount) in [("equals", 1), ("hashCode", 0), ("toString", 0)] {
            let members = sema.symbols.lookupAll(fqName: classFQName + [interner.intern(name)])
                .filter { sema.symbols.parentSymbol(for: $0) == classSymbol }
            #expect(members.count == 1, "Expected a single CharRange.\(name) member")
            let member = try #require(members.first)
            #expect(sema.symbols.isSourceBackedSymbol(member))
            #expect(sema.symbols.externalLinkName(for: member) == nil)
            #expect(sema.symbols.functionSignature(for: member)?.parameterTypes.count == parameterCount)
            let fileID = try #require(sema.symbols.sourceFileID(for: member))
            #expect(ctx.sourceManager.path(of: fileID) == "__bundled_kotlin/ranges/CharRange.kt")
        }
    }
}
