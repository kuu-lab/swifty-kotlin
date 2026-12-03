
extension BuildASTPhase {
    final class ExpressionRecursionState {
        var depth = 0
        var depthLimitReported = false
    }

    struct BracketDepth {
        var angle: Int = 0
        var paren: Int = 0
        var bracket: Int = 0
        var brace: Int = 0
        var template: Int = 0

        var isAtTopLevel: Bool {
            angle == 0 && paren == 0 && bracket == 0 && brace == 0
        }

        /// Deliberately excludes `angle`, matching `hasUnclosedStatementDelimiter`
        /// (`BuildASTPhase+BodyParsing.swift`): an unmatched `<`/`>` from a
        /// comparison operator (`x < 0`) is indistinguishable at this token-depth
        /// level from a generic type-argument list, so it must not block a
        /// statement-boundary decision — otherwise every later top-level `;` or
        /// newline in the same body is wrongly treated as still "inside brackets"
        /// and gets merged into the wrong statement.
        var isBracketBraceParenTopLevel: Bool {
            paren == 0 && bracket == 0 && brace == 0
        }

        mutating func track(_ kind: TokenKind) {
            switch kind {
            case .symbol(.lessThan): angle += 1
            case .symbol(.greaterThan): angle = max(0, angle - 1)
            case .symbol(.lParen): paren += 1
            case .symbol(.rParen): paren = max(0, paren - 1)
            case .symbol(.lBracket): bracket += 1
            case .symbol(.rBracket): bracket = max(0, bracket - 1)
            case .symbol(.lBrace): brace += 1
            case .symbol(.rBrace): brace = max(0, brace - 1)
            case .templateExprStart: template += 1
            case .templateExprEnd: template = max(0, template - 1)
            default: break
            }
        }
    }

    final class ExpressionParser {
        let tokens: ArraySlice<Token>
        let interner: StringInterner
        let astArena: ASTArena
        let diagnostics: DiagnosticEngine?
        var index: Int
        var allowAnnotationArrayLiterals = false

        /// `parse()` normally diagnoses a `=`/`+=`/... left over after the
        /// expression (assignments are not expressions). Callers that
        /// speculatively reparse the same tokens as a statement-level
        /// assignment — a legal form their fallback handles — disable it.
        var reportsTrailingAssignmentOperator = true

        var allowsTrailingWhenBranchElse = false

        private(set) var hasIncompleteExpression = false

        var strayElseToken: Token?

        static let maxRecursionDepth = 64

        let recursionState: ExpressionRecursionState

        var recursionDepth: Int {
            get { recursionState.depth }
            set { recursionState.depth = newValue }
        }

        private var incDecTempCounter = 0

        func nextIncDecTempID() -> Int {
            incDecTempCounter += 1
            return incDecTempCounter
        }

        /// Callers must pair this with `defer { leaveRecursion() }`.
        func enterRecursion() -> Bool {
            recursionState.depth += 1
            guard recursionDepth > Self.maxRecursionDepth else { return true }
            if !recursionState.depthLimitReported {
                recursionState.depthLimitReported = true
                diagnostics?.error(
                    "KSWIFTK-PARSE-0012",
                    "Expression nesting is too deep (exceeded maximum depth of \(Self.maxRecursionDepth)).",
                    range: current()?.range
                )
            }
            return false
        }

        func leaveRecursion() {
            recursionState.depth -= 1
        }

        init(
            tokens: ArraySlice<Token>,
            interner: StringInterner,
            astArena: ASTArena,
            diagnostics: DiagnosticEngine? = nil,
            recursionState: ExpressionRecursionState? = nil
        ) {
            self.tokens = tokens
            self.interner = interner
            self.astArena = astArena
            self.diagnostics = diagnostics
            self.recursionState = recursionState ?? ExpressionRecursionState()
            index = tokens.startIndex
        }

        convenience init(
            tokens: [Token],
            interner: StringInterner,
            astArena: ASTArena,
            diagnostics: DiagnosticEngine? = nil,
            recursionState: ExpressionRecursionState? = nil
        ) {
            self.init(
                tokens: tokens[...],
                interner: interner,
                astArena: astArena,
                diagnostics: diagnostics,
                recursionState: recursionState
            )
        }

        func parse() -> ExprID? {
            let expression = parseAssignmentOrExpression()
            if let expression,
               let unexpected = current(),
               let expressionRange = astArena.exprRange(expression),
               isUnexpectedTokenAfterExpression(unexpected, expressionEnd: expressionRange.end.offset)
                || (reportsTrailingAssignmentOperator
                    && isAssignmentOperatorToken(unexpected))
            {
                diagnostics?.error(
                    "KSWIFTK-PARSE-0018",
                    "Unexpected token after expression.",
                    range: unexpected.range
                )
            }
            if expression == nil, let first = tokens.first {
                switch first.kind {
                case .keyword(.else):
                    diagnostics?.error(
                        "KSWIFTK-PARSE-0018",
                        "Unexpected 'else' after if expression.",
                        range: first.range
                    )
                case .symbol(.plus), .symbol(.minus), .symbol(.star), .symbol(.slash), .symbol(.percent),
                     .symbol(.equalEqual), .symbol(.bangEqual), .symbol(.tripleEqual), .symbol(.notTripleEqual),
                     .symbol(.lessThan), .symbol(.greaterThan), .symbol(.lessOrEqual), .symbol(.greaterOrEqual),
                     .symbol(.assign), .symbol(.plusAssign), .symbol(.minusAssign), .symbol(.starAssign),
                     .symbol(.slashAssign), .symbol(.percentAssign), .symbol(.dotDot), .symbol(.dotDotLt),
                     .symbol(.arrow), .symbol(.plusPlus), .symbol(.minusMinus), .symbol(.bang),
                     .symbol(.question),
                     .keyword(.in), .keyword(.is), .keyword(.as):
                    diagnostics?.error("KSWIFTK-PARSE-0001", "Expected expression.", range: first.range)
                default:
                    break
                }
            }
            if let strayElseToken, !isAllowedTrailingWhenBranchElse() {
                diagnostics?.error(
                    "KSWIFTK-PARSE-0018",
                    "Unexpected 'else' after if expression.",
                    range: strayElseToken.range
                )
            }
            return expression
        }

        private func parseAssignmentOrExpression() -> ExprID? {
            parseExpression(minPrecedence: 0)
        }

        private func isAllowedTrailingWhenBranchElse() -> Bool {
            guard allowsTrailingWhenBranchElse else {
                return false
            }
            if current()?.kind == .keyword(.else), peek(1)?.kind == .symbol(.arrow) {
                return true
            }
            return current()?.kind == .symbol(.semicolon)
                && peek(1)?.kind == .keyword(.else)
                && peek(2)?.kind == .symbol(.arrow)
        }

        func parseExpression(minPrecedence: Int, implicitLambdaLabel: InternedString? = nil) -> ExprID? {
            defer { leaveRecursion() }
            guard enterRecursion(), let lhs = parsePrefixUnary(implicitLambdaLabel: implicitLambdaLabel) else {
                hasIncompleteExpression = true
                return nil
            }
            return parseInfixOperators(lhs: lhs, minPrecedence: minPrecedence)
        }

        func parseInfixOperators(lhs initialLHS: ExprID, minPrecedence: Int) -> ExprID {
            var lhs = initialLHS
            while true {
                if let next = tryParseIsCheck(lhs: lhs, minPrecedence: minPrecedence) { lhs = next; continue }
                if let next = tryParseInCheck(lhs: lhs, minPrecedence: minPrecedence) { lhs = next; continue }
                if let next = tryParseAsCast(lhs: lhs, minPrecedence: minPrecedence) { lhs = next; continue }
                if let next = tryParseBinaryOp(lhs: lhs, minPrecedence: minPrecedence) { lhs = next; continue }
                if let next = tryParseInfixCall(lhs: lhs, minPrecedence: minPrecedence) { lhs = next; continue }
                break
            }
            return lhs
        }

        private func tryParseIsCheck(lhs: ExprID, minPrecedence: Int) -> ExprID? {
            guard let token = current() else { return nil }
            let negated: Bool
            switch (token.kind, peek(1)?.kind) {
            case (.keyword(.is), _): negated = false
            case (.symbol(.bang), .some(.keyword(.is))): negated = true
            default: return nil
            }
            guard minPrecedence <= 85 else { return nil }
            _ = consume()
            if negated { _ = consume() }
            guard let typeRef = parseTypeReference(token.range, allowFunctionType: true) else {
                diagnostics?.error(
                    "KSWIFTK-PARSE-0005",
                    "Expected type after 'is'.",
                    range: current()?.range ?? token.range
                )
                return nil
            }
            let range = mergeRanges(astArena.exprRange(lhs), nil, fallback: token.range)
            return astArena.appendExpr(.isCheck(expr: lhs, type: typeRef, negated: negated, range: range))
        }

        private func tryParseInCheck(lhs: ExprID, minPrecedence: Int) -> ExprID? {
            guard let token = current() else { return nil }
            let negated: Bool
            switch (token.kind, peek(1)?.kind) {
            case (.keyword(.in), _): negated = false
            case (.symbol(.bang), .some(.keyword(.in))): negated = true
            default: return nil
            }
            guard minPrecedence <= 85 else { return nil }
            _ = consume()
            if negated { _ = consume() }
            guard let rhs = parseExpression(minPrecedence: 86) else {
                diagnostics?.error(
                    "KSWIFTK-PARSE-0001",
                    "Expected expression after 'in'.",
                    range: current()?.range ?? token.range
                )
                return nil
            }
            let range = mergeRanges(astArena.exprRange(lhs), astArena.exprRange(rhs), fallback: token.range)
            return negated
                ? astArena.appendExpr(.notInExpr(lhs: lhs, rhs: rhs, range: range))
                : astArena.appendExpr(.inExpr(lhs: lhs, rhs: rhs, range: range))
        }

        private func tryParseAsCast(lhs: ExprID, minPrecedence: Int) -> ExprID? {
            guard let token = current(), token.kind == .keyword(.as) else { return nil }
            guard minPrecedence <= 130 else { return nil }
            _ = consume()
            let isSafe = consumeIf(.symbol(.question)) != nil
            guard let typeRef = parseTypeReference(token.range, allowFunctionType: true) else {
                diagnostics?.error(
                    "KSWIFTK-PARSE-0005",
                    "Expected type after 'as'.",
                    range: current()?.range ?? token.range
                )
                return nil
            }
            let range = mergeRanges(astArena.exprRange(lhs), nil, fallback: token.range)
            return astArena.appendExpr(.asCast(expr: lhs, type: typeRef, isSafe: isSafe, range: range))
        }

        private func tryParseBinaryOp(lhs: ExprID, minPrecedence: Int) -> ExprID? {
            guard let binOp = binaryOperator(at: current()),
                  precedence(of: binOp) >= minPrecedence
            else { return nil }
            guard let opToken = consume() else { return nil }
            let assoc = associativity(of: binOp)
            let nextMin = assoc == .right ? precedence(of: binOp) : precedence(of: binOp) + 1
            guard let rhs = parseExpression(minPrecedence: nextMin) else {
                hasIncompleteExpression = true
                diagnostics?.error(
                    "KSWIFTK-PARSE-0001",
                    "Expected expression.",
                    range: current()?.range ?? opToken.range
                )
                return nil
            }
            let range = mergeRanges(astArena.exprRange(lhs), astArena.exprRange(rhs), fallback: opToken.range)
            return astArena.appendExpr(.binary(op: binOp, lhs: lhs, rhs: rhs, range: range))
        }

        private func tryParseInfixCall(lhs: ExprID, minPrecedence: Int) -> ExprID? {
            let infixPrecedence = precedence(of: .downTo)
            guard infixPrecedence >= minPrecedence,
                  let token = current(),
                  isInfixIdentifierToken(token),
                  let lhsRange = astArena.exprRange(lhs),
                  lhsRange.end.offset < token.range.start.offset,
                  newlineBeforeInfixContinuesExpression(token),
                  let nextToken = peek(1),
                  canStartExpression(nextToken)
            else { return nil }
            guard let calleeName = simpleIdentifierFromToken(token) else { return nil }
            _ = consume()
            guard let rhs = parseExpression(
                minPrecedence: infixPrecedence + 1,
                implicitLambdaLabel: calleeName
            ) else { return nil }
            let range = mergeRanges(astArena.exprRange(lhs), astArena.exprRange(rhs), fallback: token.range)
            let call = astArena.appendExpr(.memberCall(
                receiver: lhs,
                callee: calleeName,
                typeArgs: [],
                args: [CallArgument(expr: rhs)],
                range: range
            ))
            astArena.markInfixCall(call)
            return call
        }

        private func prefixUnaryTokenWord(_ token: Token?) -> UInt64 {
            guard let token else { return 0 }
            var word: UInt64 = 0
            func set(_ bit: Int) { word |= UInt64(1) << UInt64(bit) }
            switch token.kind {
            case .symbol(.at): set(0)
            case .symbol(.bangBang): set(1)
            case .symbol(.bang): set(2)
            case .symbol(.minus): set(3)
            case .symbol(.plus): set(4)
            case .symbol(.plusPlus): set(5)
            case .symbol(.minusMinus): set(6)
            case .keyword(.is): set(7)
            case .keyword(.in): set(8)
            case let .intLiteral(text):
                if case .intMinOperand(true) = LeanParser.decodeIntegerLiteral(text, as: .intMinOperand) {
                    set(9)
                }
            default:
                break
            }
            return word
        }

        private func leanPrefixUnaryAction(current token: Token) -> UInt64? {
            let input = [UInt64(2), prefixUnaryTokenWord(token), prefixUnaryTokenWord(peek(1))]
            guard let action = LeanParser.prefixUnaryDispatch(input), action <= 7 else { return nil }
            return action
        }

        func parsePrefixUnary(implicitLambdaLabel: InternedString? = nil) -> ExprID? {
            defer { leaveRecursion() }
            guard enterRecursion() else { return nil }
            guard let token = current() else {
                return nil
            }
            if let implicitLambdaLabel,
               let lambda = parseLambdaLiteralWithPostfixSuffixes(label: implicitLambdaLabel)
            {
                return lambda
            }
            if let action = leanPrefixUnaryAction(current: token) {
                switch action {
                case 1:
                    return parseAnnotatedExpression { self.parsePrefixUnary() }
                case 2:
                    _ = consume()
                    guard let operand = parsePrefixUnary() else { return nil }
                    let secondBangStart = SourceLocation(file: token.range.start.file, offset: token.range.start.offset + 1)
                    let secondBangRange = SourceRange(start: secondBangStart, end: token.range.end)
                    let innerRange = mergeRanges(secondBangRange, astArena.exprRange(operand), fallback: secondBangRange)
                    let inner = astArena.appendExpr(.unaryExpr(op: .not, operand: operand, range: innerRange))
                    let firstBangRange = SourceRange(start: token.range.start, end: secondBangStart)
                    let range = mergeRanges(firstBangRange, astArena.exprRange(inner), fallback: firstBangRange)
                    return astArena.appendExpr(.unaryExpr(op: .not, operand: inner, range: range))
                case 3:
                    _ = consume()
                    guard let operand = parsePrefixUnary() else { return nil }
                    let range = mergeRanges(token.range, astArena.exprRange(operand), fallback: token.range)
                    return astArena.appendExpr(.unaryExpr(op: .not, operand: operand, range: range))
                case 4:
                    guard let next = peek(1) else { return nil }
                    _ = consume()
                    _ = consume()
                    let range = mergeRanges(token.range, next.range, fallback: token.range)
                    return astArena.appendExpr(.intLiteral(Int64(Int32.min), range))
                case 5:
                    _ = consume()
                    guard let operand = parsePrefixUnary() else { return nil }
                    let range = mergeRanges(token.range, astArena.exprRange(operand), fallback: token.range)
                    return astArena.appendExpr(.unaryExpr(op: .unaryMinus, operand: operand, range: range))
                case 6:
                    _ = consume()
                    guard let operand = parsePrefixUnary() else { return nil }
                    let range = mergeRanges(token.range, astArena.exprRange(operand), fallback: token.range)
                    return astArena.appendExpr(.unaryExpr(op: .unaryPlus, operand: operand, range: range))
                case 7:
                    if let prefixMutation = tryParsePrefixIncrementDecrement() {
                        return prefixMutation
                    }
                    return parsePostfixOrPrimary()
                case 0:
                    return parsePostfixOrPrimary()
                default:
                    break
                }
            }

            switch token.kind {
            case .symbol(.at):
                return parseAnnotatedExpression { self.parsePrefixUnary() }
            case .symbol(.bangBang):
                // At prefix position, Kotlin parses `!!expr` as two logical-not
                // operators; postfix `!!` remains a null assertion after a value.
                _ = consume()
                guard let operand = parsePrefixUnary() else { return nil }
                let secondBangStart = SourceLocation(file: token.range.start.file, offset: token.range.start.offset + 1)
                let secondBangRange = SourceRange(start: secondBangStart, end: token.range.end)
                let innerRange = mergeRanges(secondBangRange, astArena.exprRange(operand), fallback: secondBangRange)
                let inner = astArena.appendExpr(.unaryExpr(op: .not, operand: operand, range: innerRange))
                let firstBangRange = SourceRange(start: token.range.start, end: secondBangStart)
                let range = mergeRanges(firstBangRange, astArena.exprRange(inner), fallback: firstBangRange)
                return astArena.appendExpr(.unaryExpr(op: .not, operand: inner, range: range))
            case .symbol(.bang):
                if let next = peek(1), next.kind == .keyword(.is) || next.kind == .keyword(.in) {
                    return parsePostfixOrPrimary()
                }
                _ = consume()
                guard let operand = parsePrefixUnary() else { return nil }
                let range = mergeRanges(token.range, astArena.exprRange(operand), fallback: token.range)
                return astArena.appendExpr(.unaryExpr(op: .not, operand: operand, range: range))
            case .symbol(.minus):
                if let next = peek(1),
                   case let .intLiteral(text) = next.kind,
                   case .intMinOperand(true) = LeanParser.decodeIntegerLiteral(text, as: .intMinOperand)
                {
                    _ = consume()
                    _ = consume()
                    let range = mergeRanges(token.range, next.range, fallback: token.range)
                    return astArena.appendExpr(.intLiteral(Int64(Int32.min), range))
                }
                _ = consume()
                guard let operand = parsePrefixUnary() else { return nil }
                let range = mergeRanges(token.range, astArena.exprRange(operand), fallback: token.range)
                return astArena.appendExpr(.unaryExpr(op: .unaryMinus, operand: operand, range: range))
            case .symbol(.plus):
                _ = consume()
                guard let operand = parsePrefixUnary() else { return nil }
                let range = mergeRanges(token.range, astArena.exprRange(operand), fallback: token.range)
                return astArena.appendExpr(.unaryExpr(op: .unaryPlus, operand: operand, range: range))
            case .symbol(.plusPlus), .symbol(.minusMinus):
                if let prefixMutation = tryParsePrefixIncrementDecrement() {
                    return prefixMutation
                }
                return parsePostfixOrPrimary()
            default:
                return parsePostfixOrPrimary()
            }
        }

        func mergeRanges(_ lhs: SourceRange?, _ rhs: SourceRange?, fallback: SourceRange) -> SourceRange {
            switch (lhs, rhs) {
            case let (lhs?, rhs?):
                SourceRange(start: lhs.start, end: rhs.end)
            case let (lhs?, nil):
                lhs
            case let (nil, rhs?):
                rhs
            default:
                fallback
            }
        }

        private func binaryOperator(at token: Token?) -> BinaryOp? {
            guard let token else { return nil }
            switch token.kind {
            case .symbol(.plus):
                return .add
            case .symbol(.minus):
                return .subtract
            case .symbol(.star):
                return .multiply
            case .symbol(.slash):
                return .divide
            case .symbol(.percent):
                return .modulo
            case .symbol(.equalEqual):
                return .equal
            case .symbol(.bangEqual):
                return .notEqual
            case .symbol(.tripleEqual):
                return .identityEqual
            case .symbol(.notTripleEqual):
                return .notIdentityEqual
            case .symbol(.lessThan):
                return .lessThan
            case .symbol(.lessOrEqual):
                return .lessOrEqual
            case .symbol(.greaterThan):
                return .greaterThan
            case .symbol(.greaterOrEqual):
                return .greaterOrEqual
            case .symbol(.ampAmp):
                return .logicalAnd
            case .symbol(.barBar):
                return .logicalOr
            case .symbol(.questionColon):
                return .elvis
            case .symbol(.dotDot):
                return .rangeTo
            case .symbol(.dotDotLt):
                return .rangeUntil
            case let .identifier(name):
                let resolved = interner.resolve(name)
                if resolved == "downTo" { return .downTo }
                if resolved == "step" { return .step }
                return nil
            default:
                return nil
            }
        }

        private func precedence(of op: BinaryOp) -> Int {
            switch op {
            case .multiply, .divide, .modulo:
                120
            case .add, .subtract:
                110
            case .rangeTo, .rangeUntil:
                100
            case .downTo:
                95
            case .step:
                95
            case .shl, .shr, .ushr, .bitwiseAnd, .bitwiseXor, .bitwiseOr:
                95
            case .elvis:
                90
            case .lessThan, .lessOrEqual, .greaterThan, .greaterOrEqual:
                80
            case .equal, .notEqual, .identityEqual, .notIdentityEqual:
                70
            case .logicalAnd:
                60
            case .logicalOr:
                50
            }
        }

        private func associativity(of op: BinaryOp) -> Associativity {
            switch op {
            case .elvis:
                .right
            default:
                .left
            }
        }

        func tokenText(_ token: Token) -> InternedString? {
            guard token.kind.isLabelName else { return nil }
            switch token.kind {
            case let .identifier(name), let .backtickedIdentifier(name):
                return name
            case let .keyword(keyword):
                return interner.intern(keyword.rawValue)
            case let .softKeyword(keyword):
                return interner.intern(keyword.rawValue)
            default:
                return nil
            }
        }

        func labelNameFromToken(_ token: Token) -> InternedString? {
            simpleIdentifierFromToken(token)
        }

        func simpleIdentifierFromToken(_ token: Token) -> InternedString? {
            token.kind.isLabelName ? tokenText(token) : nil
        }

        func identifierFromToken(_ token: Token) -> InternedString? {
            switch token.kind {
            case let .identifier(name), let .backtickedIdentifier(name):
                name
            default:
                nil
            }
        }

        /// A leading newline normally ends the expression — at
        /// statement level `a\nor b` is `a` followed by a new statement that
        /// starts with `or`, matching kotlinc — but inside `(`/`[` (including
        /// call argument lists) newlines are not statement separators, so
        /// `or`/`and`/`shl` etc. at line start still extend the expression:
        /// `(a\n or b)` is `a or b`. `{`/`}` deliberately do not count:
        /// lambda and block bodies re-split their contents on newlines, so a
        /// brace interior keeps the same line-break semantics as top level.
        private func newlineBeforeInfixContinuesExpression(_ token: Token) -> Bool {
            let hasLeadingNewline = token.leadingTrivia.contains { piece in
                if case .newline = piece { return true }
                return false
            }
            guard hasLeadingNewline else { return true }
            var parenDepth = 0
            var bracketDepth = 0
            var templateDepth = 0
            var cursor = tokens.startIndex
            while cursor < index {
                switch tokens[cursor].kind {
                case .symbol(.lParen): parenDepth += 1
                case .symbol(.rParen): parenDepth = max(0, parenDepth - 1)
                case .symbol(.lBracket): bracketDepth += 1
                case .symbol(.rBracket): bracketDepth = max(0, bracketDepth - 1)
                case .templateExprStart: templateDepth += 1
                case .templateExprEnd: templateDepth = max(0, templateDepth - 1)
                default: break
                }
                cursor = tokens.index(after: cursor)
            }
            return parenDepth > 0 || bracketDepth > 0 || templateDepth > 0
        }

        private func isUnexpectedTokenAfterExpression(_ token: Token, expressionEnd: Int) -> Bool {
            switch token.kind {
            case .symbol(.plusPlus), .symbol(.minusMinus), .symbol(.question):
                return true
            case .symbol(.bang):
                // The lexer splits adjacent `!!is`/`!!in` so the second bang
                // remains the start of `!is`/`!in`. Do not silently discard
                // the first bang after an otherwise complete expression.
                guard let secondBang = peek(1), secondBang.kind == .symbol(.bang),
                      let negatedOperator = peek(2),
                      negatedOperator.kind == .keyword(.is) || negatedOperator.kind == .keyword(.in)
                else {
                    return false
                }
                return token.range.end.offset == secondBang.range.start.offset
                    && secondBang.range.end.offset == negatedOperator.range.start.offset
            default:
                return expressionEnd == token.range.start.offset && isInfixIdentifierToken(token)
            }
        }

        private func isAssignmentOperatorToken(_ token: Token) -> Bool {
            switch token.kind {
            case .symbol(.assign), .symbol(.plusAssign), .symbol(.minusAssign),
                 .symbol(.starAssign), .symbol(.slashAssign), .symbol(.percentAssign):
                true
            default:
                false
            }
        }

        private func isInfixIdentifierToken(_ token: Token) -> Bool {
            guard token.kind.isLabelName else { return false }
            if case let .identifier(name) = token.kind {
                let resolved = interner.resolve(name)
                if resolved == "downTo" || resolved == "step" {
                    return false
                }
            }
            return true
        }

        func canStartExpression(_ token: Token) -> Bool {
            switch token.kind {
            case .identifier, .backtickedIdentifier,
                 .intLiteral, .longLiteral, .uintLiteral, .ulongLiteral, .floatLiteral, .doubleLiteral, .charLiteral,
                 .keyword(.true), .keyword(.false), .keyword(.null),
                 .keyword(.if), .keyword(.when), .keyword(.try), .keyword(.throw), .keyword(.return),
                 .keyword(.for), .keyword(.while), .keyword(.do),
                 .keyword(.super), .keyword(.this), .keyword(.object),
                 .symbol(.lParen), .symbol(.lBrace), .symbol(.lBracket),
                 .symbol(.minus), .symbol(.plus), .symbol(.bang),
                 .symbol(.doubleColon),
                 .stringQuote, .rawStringQuote,
                 .multiDollarStringQuote, .multiDollarRawStringQuote,
                 .softKeyword:
                true
            case let .keyword(keyword):
                // Declaration-modifier keywords (`value`, `data`, `open`, `const`, ...) are
                // contextual: outside of a modifier-list position they are ordinary
                // identifiers (e.g. a local variable named `value`). Without this, an infix
                // call whose RHS starts with one of these names (e.g. `0 or value`) would
                // fail this lookahead and silently truncate to just the LHS.
                KotlinParser.isDeclarationModifierKeyword(keyword)
            default:
                false
            }
        }

        @discardableResult
        func current() -> Token? {
            if index >= tokens.startIndex, index < tokens.endIndex {
                return tokens[index]
            }
            return nil
        }

        func peek(_ offset: Int) -> Token? {
            let target = index + offset
            if target >= tokens.startIndex, target < tokens.endIndex {
                return tokens[target]
            }
            return nil
        }

        @discardableResult
        func consume() -> Token? {
            guard let token = current() else {
                return nil
            }
            index += 1
            return token
        }

        func matches(_ kind: TokenKind) -> Bool {
            current()?.kind == kind
        }

        @discardableResult
        func consumeIf(_ kind: TokenKind) -> Token? {
            guard matches(kind) else {
                return nil
            }
            return consume()
        }
    }

    private enum Associativity {
        case left
        case right
    }
}
