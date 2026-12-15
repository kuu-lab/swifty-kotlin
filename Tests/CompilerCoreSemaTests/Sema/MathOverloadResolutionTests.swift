#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

// STDLIB-MATH-001 / STDLIB-MATH-002
// Sema-level overload resolution tests for kotlin.math.
// Verifies that the correct overload is selected for each argument type
// (Double, Float, Int, Long) across every overload family.
// No runtime edits; these tests only exercise the sema pipeline.

@Suite
struct MathOverloadResolutionTests {

    private static let sharedSource = #"""
    import kotlin.math.*

    fun absInt(x: Int): Int = abs(x)
    fun absLong(x: Long): Long = abs(x)
    fun absDouble(x: Double): Double = abs(x)
    fun absFloat(x: Float): Float = abs(x)
    fun sqrtDouble(x: Double): Double = sqrt(x)
    fun sqrtFloat(x: Float): Float = sqrt(x)
    fun powDouble(x: Double, y: Double): Double = x.pow(y)
    fun powFloat(x: Float, y: Float): Float = x.pow(y)
    fun powDoubleInt(x: Double, n: Int): Double = x.pow(n)
    fun powFloatInt(x: Float, n: Int): Float = x.pow(n)
    fun ieeeRemDouble(x: Double, y: Double): Double = x.IEEErem(y)
    fun ieeeRemFloat(x: Float, y: Float): Float = x.IEEErem(y)
    fun nextTowardsDouble(x: Double, y: Double): Double = x.nextTowards(y)
    fun nextTowardsFloat(x: Float, y: Float): Float = x.nextTowards(y)
    fun withSignDoubleDouble(x: Double, y: Double): Double = x.withSign(y)
    fun withSignDoubleInt(x: Double, sign: Int): Double = x.withSign(sign)
    fun withSignFloatFloat(x: Float, y: Float): Float = x.withSign(y)
    fun withSignFloatInt(x: Float, sign: Int): Float = x.withSign(sign)
    fun roundDouble(x: Double): Double = round(x)
    fun roundFloat(x: Float): Float = round(x)
    fun ceilDouble(x: Double): Double = ceil(x)
    fun ceilFloat(x: Float): Float = ceil(x)
    fun floorDouble(x: Double): Double = floor(x)
    fun floorFloat(x: Float): Float = floor(x)
    fun trigDouble(x: Double): Double {
        val a = sin(x); val b = cos(x); val c = tan(x)
        val d = asin(x); val e = acos(x); val f = atan(x)
        return a + b + c + d + e + f
    }
    fun trigFloat(x: Float): Float {
        val a = sin(x); val b = cos(x); val c = tan(x)
        val d = asin(x); val e = acos(x); val f = atan(x)
        return a + b + c + d + e + f
    }
    fun atan2Double(y: Double, x: Double): Double = atan2(y, x)
    fun atan2Float(y: Float, x: Float): Float = atan2(y, x)
    fun hyperbolicDouble(x: Double): Double {
        val a = sinh(x); val b = cosh(x); val c = tanh(x)
        return a + b + c
    }
    fun hyperbolicFloat(x: Float): Float {
        val a = sinh(x); val b = cosh(x); val c = tanh(x)
        return a + b + c
    }
    fun inverseHyperbolicDouble(x: Double): Double {
        val a = acosh(x); val b = asinh(x); val c = atanh(x)
        return a + b + c
    }
    fun inverseHyperbolicFloat(x: Float): Float {
        val a = acosh(x); val b = asinh(x); val c = atanh(x)
        return a + b + c
    }
    fun logExpDouble(x: Double): Double {
        val a = exp(x); val b = ln(x); val c = log2(x)
        val d = log10(x); val e = expm1(x); val f = ln1p(x)
        return a + b + c + d + e + f
    }
    fun logExpFloat(x: Float): Float {
        val a = exp(x); val b = ln(x); val c = log2(x)
        val d = log10(x); val e = expm1(x); val f = ln1p(x)
        return a + b + c + d + e + f
    }
    fun logTwoArgDouble(x: Double, base: Double): Double = log(x, base)
    fun logTwoArgFloat(x: Float, base: Float): Float = log(x, base)
    fun hypotDouble(x: Double, y: Double): Double = hypot(x, y)
    fun hypotFloat(x: Float, y: Float): Float = hypot(x, y)
    fun maxDouble(a: Double, b: Double): Double = max(a, b)
    fun maxFloat(a: Float, b: Float): Float = max(a, b)
    fun maxInt(a: Int, b: Int): Int = max(a, b)
    fun maxLong(a: Long, b: Long): Long = max(a, b)
    fun maxUInt(a: UInt, b: UInt): UInt = max(a, b)
    fun maxULong(a: ULong, b: ULong): ULong = max(a, b)
    fun minDouble(a: Double, b: Double): Double = min(a, b)
    fun minFloat(a: Float, b: Float): Float = min(a, b)
    fun minInt(a: Int, b: Int): Int = min(a, b)
    fun minLong(a: Long, b: Long): Long = min(a, b)
    fun minUInt(a: UInt, b: UInt): UInt = min(a, b)
    fun minULong(a: ULong, b: ULong): ULong = min(a, b)
    fun cbrtDouble(x: Double): Double = cbrt(x)
    fun cbrtFloat(x: Float): Float = cbrt(x)
    fun signDouble(x: Double): Double = sign(x)
    fun signFloat(x: Float): Float = sign(x)
    fun truncateDouble(x: Double): Double = truncate(x)
    fun truncateFloat(x: Float): Float = truncate(x)
    fun roundToIntDouble(x: Double): Int = x.roundToInt()
    fun roundToIntFloat(x: Float): Int = x.roundToInt()
    fun roundToLongDouble(x: Double): Long = x.roundToLong()
    fun roundToLongFloat(x: Float): Long = x.roundToLong()
    fun ulpDouble(x: Double): Double = x.ulp
    fun ulpFloat(x: Float): Float = x.ulp
    fun nextUpDouble(x: Double): Double = x.nextUp()
    fun nextUpFloat(x: Float): Float = x.nextUp()
    fun nextDownDouble(x: Double): Double = x.nextDown()
    fun nextDownFloat(x: Float): Float = x.nextDown()
    fun absDistinct(i: Int, l: Long, d: Double, flt: Float) {
        val ai = abs(i); val al = abs(l); val ad = abs(d); val af = abs(flt)
    }
    fun fqnAbsInt(x: Int): Int = kotlin.math.abs(x)
    fun fqnAbsDouble(x: Double): Double = kotlin.math.abs(x)
    fun fqnSqrtDouble(x: Double): Double = kotlin.math.sqrt(x)
    fun fqnPI(): Double = kotlin.math.PI
    fun fqnIntMax(): Int = kotlin.Int.MAX_VALUE
    fun fqnDurationZero(): kotlin.time.Duration = kotlin.time.Duration.ZERO
    """#

    private static nonisolated(unsafe) var _sharedCtx: CompilationContext?

    private func sharedCtx() throws -> CompilationContext {
        if let cached = Self._sharedCtx { return cached }
        var result: CompilationContext?
        try withTemporaryFile(contents: Self.sharedSource) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            result = ctx
        }
        let ctx = try #require(result)
        Self._sharedCtx = ctx
        return ctx
    }

    // MARK: - Helpers

    /// Bundled stdlib sources share the AST arena with the test input, so call
    /// lookups must be restricted to the user file (always the last one).
    private func isInUserFile(_ exprID: ExprID, ast: ASTModule) -> Bool {
        guard let userFileID = ast.sortedFiles.last?.fileID else { return false }
        return ast.arena.exprRange(exprID)?.start.file == userFileID
    }

    private func functionDecl(named name: String, in ast: ASTModule, interner: StringInterner) -> FunDecl? {
        for file in ast.files {
            for declID in file.topLevelDecls {
                guard case let .funDecl(function) = ast.arena.decl(declID),
                      interner.resolve(function.name) == name else { continue }
                return function
            }
        }
        return nil
    }

    private func bodyRange(of function: FunDecl) -> SourceRange? {
        switch function.body {
        case .block(_, let range), .expr(_, let range): return range
        case .unit: return nil
        }
    }

    private func functionBodyRange(
        named name: String,
        in ast: ASTModule,
        interner: StringInterner
    ) throws -> SourceRange {
        let function = try #require(functionDecl(named: name, in: ast, interner: interner))
        return try #require(bodyRange(of: function))
    }

    private func renderedSignature(for symbol: SymbolID, sema: SemaModule) -> String? {
        guard let signature = sema.symbols.functionSignature(for: symbol) else { return nil }
        let parameters = signature.parameterTypes
            .map { sema.types.renderType($0) }
            .joined(separator: ", ")
        return "(\(parameters)) -> \(sema.types.renderType(signature.returnType))"
    }

    private func sourceBackedSignature(for symbol: SymbolID, sema: SemaModule) -> String? {
        guard sema.symbols.externalLinkName(for: symbol) == nil else { return nil }
        return renderedSignature(for: symbol, sema: sema)
    }

    private func sourceMatchesSignature(_ source: String, _ signature: String) -> Bool {
        ["Double", "Float", "Int", "Long", "UInt", "ULong"].allSatisfy { type in
            signature.range(of: "\\b\(type)\\b", options: .regularExpression) == nil
                || source.range(of: "\\b\(type)\\b", options: .regularExpression) != nil
        }
    }

    private func matchingCallExpressions(
        named callName: String,
        source: String,
        inFunction functionName: String,
        in ctx: CompilationContext
    ) throws -> [(ExprID, SymbolID)] {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let functionRange = try functionBodyRange(named: functionName, in: ast, interner: ctx.interner)
        var matches: [(ExprID, SymbolID)] = []
        for exprIndex in ast.arena.exprs.indices {
            let exprID = ExprID(rawValue: Int32(exprIndex))
            guard let expr = ast.arena.expr(exprID),
                  let exprRange = ast.arena.exprRange(exprID),
                  functionRange.contains(exprRange)
            else { continue }
            let name: String
            switch expr {
            case let .call(calleeExpr, _, _, _):
                guard case let .nameRef(calleeName, _) = ast.arena.expr(calleeExpr) else { continue }
                name = ctx.interner.resolve(calleeName)
            case let .memberCall(_, calleeName, _, _, _):
                name = ctx.interner.resolve(calleeName)
            default:
                continue
            }
            guard name == callName,
                  let chosen = sema.bindings.callBinding(for: exprID)?.chosenCallee,
                  let signature = renderedSignature(for: chosen, sema: sema),
                  sourceMatchesSignature(source, signature) else { continue }
            matches.append((exprID, chosen))
        }
        return matches
    }

    private func resolvedLink(
        forCall callName: String,
        inFunction functionName: String,
        withSource source: String,
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws -> String? {
        let ctx = try sharedCtx()
        #expect(
            !(ctx.diagnostics.hasError),
            "Unexpected sema error for '\(callName)': \(ctx.diagnostics.diagnostics.map(\.message))",
            sourceLocation: sourceLocation
        )
        let sema = try #require(ctx.sema, sourceLocation: sourceLocation)
        let matches = try matchingCallExpressions(
            named: callName,
            source: source,
            inFunction: functionName,
            in: ctx
        )
        #expect(!matches.isEmpty, "Expected \(callName) in shared function \(functionName)", sourceLocation: sourceLocation)
        return matches.first.flatMap { sema.symbols.externalLinkName(for: $0.1) }
    }

    /// Kotlin-source backed overloads carry no runtime link, so the
    /// selected overload is identified by its resolved signature instead.
    private func resolvedSourceBackedSignature(
        forCall callName: String,
        inFunction functionName: String,
        withSource source: String
    ) throws -> String? {
        let ctx = try sharedCtx()
        #expect(!(ctx.diagnostics.hasError), "Unexpected sema error for '\(callName)'")
        let sema = try #require(ctx.sema)
        let matches = try matchingCallExpressions(
            named: callName,
            source: source,
            inFunction: functionName,
            in: ctx
        )
        #expect(!matches.isEmpty, "Expected \(callName) in shared function \(functionName)")
        for (_, chosenCallee) in matches {
            if let signature = sourceBackedSignature(for: chosenCallee, sema: sema) {
                return signature
            }
        }
        return nil
    }

    private func resolvedLinkForFirstMatchingCall(
        names: Set<String>,
        inFunction functionName: String,
        withSource source: String,
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws -> [String: String] {
        let ctx = try sharedCtx()
        #expect(!(ctx.diagnostics.hasError), "Unexpected sema error", sourceLocation: sourceLocation)
        let sema = try #require(ctx.sema, sourceLocation: sourceLocation)
        var results: [String: String] = [:]
        for name in names {
            guard let chosenCallee = try matchingCallExpressions(
                named: name,
                source: source,
                inFunction: functionName,
                in: ctx
            ).first?.1 else {
                #expect(Bool(false), "Expected \(name) in shared function \(functionName)", sourceLocation: sourceLocation)
                continue
            }
            results[name] = sema.symbols.externalLinkName(for: chosenCallee) ?? "<source>"
        }
        return results
    }

    @Test(arguments: [
        ("abs", "absInt", "fun f(x: Int): Int = abs(x)", "(Int) -> Int"),
        ("abs", "absLong", "fun f(x: Long): Long = abs(x)", "(Long) -> Long"),
        ("abs", "absDouble", "fun f(x: Double): Double = abs(x)", "(Double) -> Double"),
        ("abs", "absFloat", "fun f(x: Float): Float = abs(x)", "(Float) -> Float"),
        ("sqrt", "sqrtDouble", "fun f(x: Double): Double = sqrt(x)", "(Double) -> Double"),
        ("sqrt", "sqrtFloat", "fun f(x: Float): Float = sqrt(x)", "(Float) -> Float"),
        ("sign", "signDouble", "fun f(x: Double): Double = sign(x)", "(Double) -> Double"),
        ("sign", "signFloat", "fun f(x: Float): Float = sign(x)", "(Float) -> Float"),
    ])
    func testSourceBackedMathSignatures(callName: String, functionName: String, source: String, expected: String) throws {
        let signature = try resolvedSourceBackedSignature(forCall: callName, inFunction: functionName, withSource: source)
        #expect(signature == expected)
    }

    @Test(arguments: [
        ("sqrt", "sqrtDouble", "fun f(x: Double): Double = sqrt(x)"),
        ("sqrt", "sqrtFloat", "fun f(x: Float): Float = sqrt(x)"),
        ("pow", "powDouble", "fun f(x: Double, y: Double): Double = x.pow(y)"),
        ("pow", "powFloat", "fun f(x: Float, y: Float): Float = x.pow(y)"),
        ("pow", "powDoubleInt", "fun f(x: Double, n: Int): Double = x.pow(n)"),
        ("pow", "powFloatInt", "fun f(x: Float, n: Int): Float = x.pow(n)"),
        ("IEEErem", "ieeeRemDouble", "fun f(x: Double, y: Double): Double = x.IEEErem(y)"),
        ("IEEErem", "ieeeRemFloat", "fun f(x: Float, y: Float): Float = x.IEEErem(y)"),
        ("nextTowards", "nextTowardsDouble", "fun f(x: Double, y: Double): Double = x.nextTowards(y)"),
        ("nextTowards", "nextTowardsFloat", "fun f(x: Float, y: Float): Float = x.nextTowards(y)"),
        ("withSign", "withSignDoubleDouble", "fun f(x: Double, y: Double): Double = x.withSign(y)"),
        ("withSign", "withSignDoubleInt", "fun f(x: Double, sign: Int): Double = x.withSign(sign)"),
        ("withSign", "withSignFloatFloat", "fun f(x: Float, y: Float): Float = x.withSign(y)"),
        ("withSign", "withSignFloatInt", "fun f(x: Float, sign: Int): Float = x.withSign(sign)"),
        ("round", "roundDouble", "fun f(x: Double): Double = round(x)"),
        ("round", "roundFloat", "fun f(x: Float): Float = round(x)"),
        ("ceil", "ceilDouble", "fun f(x: Double): Double = ceil(x)"),
        ("ceil", "ceilFloat", "fun f(x: Float): Float = ceil(x)"),
        ("floor", "floorDouble", "fun f(x: Double): Double = floor(x)"),
        ("floor", "floorFloat", "fun f(x: Float): Float = floor(x)"),
        ("atan2", "atan2Double", "fun f(y: Double, x: Double): Double = atan2(y, x)"),
        ("atan2", "atan2Float", "fun f(y: Float, x: Float): Float = atan2(y, x)"),
        ("log", "logTwoArgDouble", "fun f(x: Double, base: Double): Double = log(x, base)"),
        ("log", "logTwoArgFloat", "fun f(x: Float, base: Float): Float = log(x, base)"),
        ("hypot", "hypotDouble", "fun f(x: Double, y: Double): Double = hypot(x, y)"),
        ("hypot", "hypotFloat", "fun f(x: Float, y: Float): Float = hypot(x, y)"),
        ("cbrt", "cbrtDouble", "fun f(x: Double): Double = cbrt(x)"),
        ("cbrt", "cbrtFloat", "fun f(x: Float): Float = cbrt(x)"),
        ("truncate", "truncateDouble", "fun f(x: Double): Double = truncate(x)"),
        ("truncate", "truncateFloat", "fun f(x: Float): Float = truncate(x)"),
        ("roundToInt", "roundToIntDouble", "fun f(x: Double): Int = x.roundToInt()"),
        ("roundToInt", "roundToIntFloat", "fun f(x: Float): Int = x.roundToInt()"),
        ("roundToLong", "roundToLongDouble", "fun f(x: Double): Long = x.roundToLong()"),
        ("roundToLong", "roundToLongFloat", "fun f(x: Float): Long = x.roundToLong()"),
        ("ulp", "ulpDouble", "fun f(x: Double): Double = x.ulp"),
        ("ulp", "ulpFloat", "fun f(x: Float): Float = x.ulp"),
        ("nextUp", "nextUpDouble", "fun f(x: Double): Double = x.nextUp()"),
        ("nextUp", "nextUpFloat", "fun f(x: Float): Float = x.nextUp()"),
        ("nextDown", "nextDownDouble", "fun f(x: Double): Double = x.nextDown()"),
        ("nextDown", "nextDownFloat", "fun f(x: Float): Float = x.nextDown()"),
    ])
    func testSourceBackedMathOverloads(callName: String, functionName: String, source: String) throws {
        let link = try resolvedLink(forCall: callName, inFunction: functionName, withSource: source)
        #expect(link == nil)
    }

    @Test(arguments: [
        ("trig", ["sin", "cos", "tan", "asin", "acos", "atan"]),
        ("hyperbolic", ["sinh", "cosh", "tanh"]),
        ("inverseHyperbolic", ["acosh", "asinh", "atanh"]),
        ("logExp", ["exp", "ln", "log2", "log10", "expm1", "ln1p"]),
    ], ["Double", "Float"])
    func testMathFunctionFamiliesAreSourceBacked(family: (String, [String]), type: String) throws {
        let (prefix, names) = family
        let links = try resolvedLinkForFirstMatchingCall(
            names: Set(names),
            inFunction: "\(prefix)\(type)",
            withSource: "fun f(x: \(type)): \(type)"
        )
        for name in names {
            #expect(links[name] == "<source>")
        }
    }

    @Test func testMinMaxOverloadMatrix() throws {
        for name in ["max", "min"] {
            for type in ["Double", "Float", "Int", "Long", "UInt", "ULong"] {
                let source = "fun f(a: \(type), b: \(type)): \(type) = \(name)(a, b)"
                let signature = try resolvedSourceBackedSignature(
                    forCall: name,
                    inFunction: "\(name)\(type)",
                    withSource: source
                )
                #expect(
                    signature == "(\(type), \(type)) -> \(type)",
                    "\(name)(\(type), \(type)) should resolve to the matching overload, got \(signature ?? "nil")"
                )
            }
        }
    }

    @Test func testFloatingMemberOnlyMathFunctionsRejectTopLevelCalls() throws {
        let source = """
        import kotlin.math.*

        fun sample(d: Double, f: Float, i: Int) {
            IEEErem(d, d)
            IEEErem(f, f)
            nextTowards(d, d)
            nextTowards(f, f)
            withSign(d, d)
            withSign(d, i)
            withSign(f, f)
            withSign(f, i)
        }
        """

        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "Expected member-only math helpers to reject top-level calls.")
    }

    @Test func testMathExtensionsRequireExplicitImport() throws {
        let source = """
        fun roundToIntWithoutImport(x: Double): Int = x.roundToInt()
        fun roundToLongWithoutImport(x: Double): Long = x.roundToLong()
        fun absoluteValueWithoutImport(x: Int): Int = x.absoluteValue
        fun absWithoutImport(x: Double): Double = abs(x)
        """

        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        for name in ["roundToInt", "roundToLong", "absoluteValue", "abs"] {
            #expect(
                ctx.diagnostics.diagnostics.contains { $0.message.contains(name) },
                "\(name) must require an explicit import, got: \(ctx.diagnostics.diagnostics)"
            )
        }
    }

    @Test func testUnofficialRoundingModeHelpersAreNotResolvedFromKotlinMath() throws {
        let source = """
        fun f(x: Double): Double {
            val a = roundUp(x)
            val b = roundDown(x)
            val c = roundHalfEven(x)
            return a + b + c
        }
        """

        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code.hasPrefix("KSWIFTK-SEMA") })
    }

    @Test func testAbsSelectsDistinctOverloadsForDifferentTypes() throws {
        let ctx = try sharedCtx()
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let function = try #require(functionDecl(named: "absDistinct", in: ast, interner: ctx.interner))
        let functionRange = try #require(bodyRange(of: function))
        var chosenCallees: [SymbolID] = []
        for exprIndex in ast.arena.exprs.indices {
            let exprID = ExprID(rawValue: Int32(exprIndex))
            guard let expr = ast.arena.expr(exprID),
                  let exprRange = ast.arena.exprRange(exprID),
                  functionRange.contains(exprRange),
                  case let .call(calleeExpr, _, _, _) = expr,
                  case let .nameRef(calleeName, _) = ast.arena.expr(calleeExpr),
                  calleeName == ctx.interner.intern("abs"),
                  let chosenCallee = sema.bindings.callBinding(for: exprID)?.chosenCallee
            else { continue }
            chosenCallees.append(chosenCallee)
        }
        #expect(chosenCallees.count == 4, "Expected one chosen callee per abs call")
        #expect(Set(chosenCallees).count == 4, "Each abs overload should resolve to a different declaration")
    }

    private func resolvedLinkForFQNCall(
        lastComponent: String,
        inFunction functionName: String,
        withSource source: String,
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws -> String? {
        let ctx = try sharedCtx()
        #expect(!(ctx.diagnostics.hasError),
                "Unexpected sema error for FQN call '\(lastComponent)'",
                sourceLocation: sourceLocation)
        let ast = try #require(ctx.ast, sourceLocation: sourceLocation)
        let sema = try #require(ctx.sema, sourceLocation: sourceLocation)
        let functionRange = try functionBodyRange(named: functionName, in: ast, interner: ctx.interner)
        for exprIndex in ast.arena.exprs.indices {
            let exprID = ExprID(rawValue: Int32(exprIndex))
            guard let expr = ast.arena.expr(exprID),
                  let exprRange = ast.arena.exprRange(exprID),
                  case let .memberCall(_, calleeMember, _, _, _) = expr,
                  ctx.interner.resolve(calleeMember) == lastComponent,
                  functionRange.contains(exprRange),
                  isInUserFile(exprID, ast: ast),
                  let chosenCallee = sema.bindings.callBinding(for: exprID)?.chosenCallee,
                  let signature = renderedSignature(for: chosenCallee, sema: sema),
                  sourceMatchesSignature(source, signature)
            else { continue }
            return sema.symbols.externalLinkName(for: chosenCallee)
        }
        return nil
    }

    @Test(arguments: [
        ("abs", "fqnAbsInt", "fun f(x: Int): Int = kotlin.math.abs(x)"),
        ("abs", "fqnAbsDouble", "fun f(x: Double): Double = kotlin.math.abs(x)"),
        ("sqrt", "fqnSqrtDouble", "fun f(x: Double): Double = kotlin.math.sqrt(x)"),
    ])
    func testFQNMathOverloadsResolveWithoutRuntimeLink(name: String, functionName: String, source: String) throws {
        let link = try resolvedLinkForFQNCall(lastComponent: name, inFunction: functionName, withSource: source)
        #expect(link == nil)
    }

    @Test func testFQNTopLevelPropertyAndCompanionPropertyResolve() throws {
        let ctx = try sharedCtx()
        #expect(!ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)

        let durationSymbol = try #require(
            ctx.symbol("kotlin.time.Duration")
        )
        let durationType = sema.types.make(.classType(ClassType(
            classSymbol: durationSymbol,
            args: [],
            nullability: .nonNull
        )))

        for (functionName, propertyName, expectedType) in [
            ("fqnPI", "PI", sema.types.doubleType),
            ("fqnIntMax", "MAX_VALUE", sema.types.intType),
            ("fqnDurationZero", "ZERO", durationType),
        ] {
            let functionRange = try functionBodyRange(
                named: functionName,
                in: ast,
                interner: ctx.interner
            )
            let expression = try #require(ast.arena.exprs.indices.compactMap { index -> ExprID? in
                let exprID = ExprID(rawValue: Int32(index))
                guard let expr = ast.arena.expr(exprID),
                      let range = ast.arena.exprRange(exprID),
                      case let .memberCall(_, callee, _, _, _) = expr,
                      ctx.interner.resolve(callee) == propertyName,
                      functionRange.contains(range),
                      isInUserFile(exprID, ast: ast)
                else {
                    return nil
                }
                return exprID
            }.first)
            #expect(sema.bindings.exprType(for: expression) == expectedType)
            #expect(
                sema.bindings.identifierSymbol(for: expression) != nil
                    || sema.bindings.callBinding(for: expression)?.chosenCallee != nil,
                "Expected \(propertyName) to bind to a property or its getter"
            )
        }
    }
}
#endif
