import CompilerSyntaxModel
import Foundation

package struct JVMSourceGrammar {
    let tokens: [Token]
    let services: Services

    package init(tokens: [Token], services: Services) {
        self.tokens = tokens
        self.services = services
    }

    /// Shared lexer/parser operations stay authoritative in Core. The JVM
    /// grammar owns its cursor, recursion, acceptance and source range.
    package struct Services {
        let contents: (FileID) -> Data
        let resolve: (InternedString) -> String
        let isLabelName: (TokenKind) -> Bool
        let isNullableReferenceMarker: (TokenKind) -> Bool
        let annotationNextIndex: ([Token], Int, Bool) -> Int?
        let endOfTypeArguments: ([Token], Int) -> Int?
        let continuesExpressionBeforeNewline: (Token) -> Bool
        let nullableReferenceSeparator: (ArraySlice<Token>) -> Int?

        package init(
            contents: @escaping (FileID) -> Data,
            resolve: @escaping (InternedString) -> String,
            isLabelName: @escaping (TokenKind) -> Bool,
            isNullableReferenceMarker: @escaping (TokenKind) -> Bool,
            annotationNextIndex: @escaping ([Token], Int, Bool) -> Int?,
            endOfTypeArguments: @escaping ([Token], Int) -> Int?,
            continuesExpressionBeforeNewline: @escaping (Token) -> Bool,
            nullableReferenceSeparator: @escaping (ArraySlice<Token>) -> Int?
        ) {
            self.contents = contents
            self.resolve = resolve
            self.isLabelName = isLabelName
            self.isNullableReferenceMarker = isNullableReferenceMarker
            self.annotationNextIndex = annotationNextIndex
            self.endOfTypeArguments = endOfTypeArguments
            self.continuesExpressionBeforeNewline = continuesExpressionBeforeNewline
            self.nullableReferenceSeparator = nullableReferenceSeparator
        }
    }
    var index = 0
    var inDelegationHeader = false
    var whenBranchBodyDepth = 0
    struct Unsupported: Error {}

    var currentToken: Token { tokens[min(index, tokens.count - 1)] }
    var kind: TokenKind { currentToken.kind }
    package var currentRange: SourceRange { currentToken.range }
    mutating func take(_ expected: TokenKind) -> Bool {
        guard kind == expected else { return false }
        index += 1
        return true
    }
    mutating func require(_ expected: TokenKind) throws {
        guard take(expected) else { throw Unsupported() }
    }
    mutating func name() throws {
        guard services.isLabelName(kind) else { throw Unsupported() }
        index += 1
    }
    mutating func semicolons() { while take(.symbol(.semicolon)) {} }
    func newlineBeforeCurrent() -> Bool {
        guard index > 0, index < tokens.count else { return false }
        let a = tokens[index - 1].range.end.offset
        let b = tokens[index].range.start.offset
        let data = services.contents(currentRange.start.file)
        guard a <= b, a >= 0, b <= data.count else { return false }
        let gap = data[(data.startIndex + a)..<(data.startIndex + b)]
        return gap.contains(10) || gap.contains(13)
    }
    mutating func separator() throws {
        if take(.symbol(.semicolon)) { semicolons(); return }
        guard kind == .eof || kind == .symbol(.rBrace) || newlineBeforeCurrent() else { throw Unsupported() }
    }
    mutating func type(nullable: Bool = true, receiverSuffix: Bool = true) throws {
        while kind == .symbol(.at) { try annotation(typeContext: true) }
        let isSuspend = take(.keyword(.suspend))
        let hasPostSuspendAnnotations = isSuspend && kind == .symbol(.at)
        if hasPostSuspendAnnotations {
            while kind == .symbol(.at) { try annotation(typeContext: true) }
        }
        if kind == .softKeyword(.context), tokens[min(index + 1, tokens.count - 1)].kind == .symbol(.lParen) {
            try contextualFunctionType(isSuspend: isSuspend)
            return
        }
        if hasPostSuspendAnnotations {
            try functionTypeWithOptionalReceiver()
            return
        }
        if kind == .symbol(.lParen) {
            try functionTypeParameterList()
            if take(.symbol(.arrow)) { try type() }
            if nullable { _ = take(.symbol(.question)) }
            if receiverSuffix, take(.symbol(.dot)) { try type() }
            return
        }
        try name()
        while kind == .symbol(.dot), tokens[min(index + 1, tokens.count - 1)].kind != .symbol(.lParen) { index += 1; try name() }
        try typeArgumentsIfPresent()
        if take(.symbol(.amp)) {
            let marker: InternedString? = switch kind {
            case let .identifier(name), let .backtickedIdentifier(name): name
            default: nil
            }
            guard let marker, services.resolve(marker) == "Any" else { throw Unsupported() }
            index += 1
        }
        if nullable, receiverSuffix, take(.symbol(.questionDot)) { try type(); return }
        if nullable { _ = take(.symbol(.question)) }
        if receiverSuffix, take(.symbol(.dot)) { try type() }
    }
    mutating func functionTypeParameterList() throws {
        try require(.symbol(.lParen))
        if !take(.symbol(.rParen)) {
            repeat {
                if services.isLabelName(kind), tokens[min(index + 1, tokens.count - 1)].kind == .symbol(.colon) {
                    index += 2
                }
                try type()
            } while take(.symbol(.comma)) && kind != .symbol(.rParen)
            try require(.symbol(.rParen))
        }
    }
    mutating func functionTypeTail() throws {
        try functionTypeParameterList()
        try require(.symbol(.arrow))
        try type()
    }
    mutating func typeArgumentsIfPresent(allowTrailingComma: Bool = true) throws {
        guard take(.symbol(.lessThan)) else { return }
        repeat {
            if !take(.symbol(.star)) {
                while kind == .symbol(.at) { try annotation(typeContext: true) }
                _ = take(.keyword(.in)) || take(.softKeyword(.out))
                try type()
            }
        } while take(.symbol(.comma)) && (!allowTrailingComma || kind != .symbol(.greaterThan))
        try require(.symbol(.greaterThan))
    }
    mutating func qualifiedContextReceiverSuffix() throws {
        while kind == .symbol(.dot), tokens[min(index + 1, tokens.count - 1)].kind != .symbol(.lParen) {
            index += 1
            try name()
            try typeArgumentsIfPresent()
        }
        _ = take(.symbol(.question))
    }
    func currentParenthesizedTypeIsReceiver() -> Bool {
        guard kind == .symbol(.lParen) else { return false }
        var depth = 0
        var probe = index
        while probe < tokens.count {
            if tokens[probe].kind == .symbol(.lParen) { depth += 1 }
            if tokens[probe].kind == .symbol(.rParen) {
                depth -= 1
                if depth == 0 {
                    var next = probe + 1
                    while next < tokens.count, tokens[next].kind == .symbol(.question) { next += 1 }
                    guard next < tokens.count else { return false }
                    return tokens[next].kind == .symbol(.dot) || tokens[next].kind == .symbol(.questionDot)
                }
            }
            if tokens[probe].kind == .eof { return false }
            probe += 1
        }
        return false
    }
    mutating func contextualFunctionType(isSuspend: Bool) throws {
        try require(.softKeyword(.context))
        try require(.symbol(.lParen))
        repeat {
            try type()
        } while take(.symbol(.comma)) && kind != .symbol(.rParen)
        try require(.symbol(.rParen))
        if !isSuspend { _ = take(.keyword(.suspend)) }
        try functionTypeWithOptionalReceiver()
    }
    mutating func functionTypeWithOptionalReceiver() throws {
        if kind == .symbol(.lParen), !currentParenthesizedTypeIsReceiver() {
            try functionTypeTail()
            return
        }
        try type(receiverSuffix: false)
        try qualifiedContextReceiverSuffix()
        guard take(.symbol(.dot)) || take(.symbol(.questionDot)) else { throw Unsupported() }
        try functionTypeTail()
    }
    mutating func annotation(typeContext: Bool = false) throws {
        if typeContext {
            guard let nextIndex = services.annotationNextIndex(tokens, index, true)
            else { throw Unsupported() }
            index = nextIndex
            return
        }
        try require(.symbol(.at)); try name()
        if take(.symbol(.colon)) { try name() }
        while take(.symbol(.dot)) { try name() }
        if kind == .symbol(.lessThan) {
            guard let typeArgumentsEnd = services.endOfTypeArguments(tokens, index) else {
                throw Unsupported()
            }
            index = typeArgumentsEnd
        }
        if take(.symbol(.lParen)) {
            var depth = 1
            while depth > 0 {
                guard kind != .eof else { throw Unsupported() }
                if take(.symbol(.lParen)) { depth += 1 }
                else if take(.symbol(.rParen)) { depth -= 1 }
                else { index += 1 }
            }
        }
    }
    mutating func typeParameters() throws {
        if take(.symbol(.lessThan)) {
            repeat {
                while kind == .symbol(.at) { try annotation() }
                _ = take(.keyword(.reified))
                _ = take(.keyword(.in)) || take(.softKeyword(.out))
                while kind == .symbol(.at) { try annotation() }
                try name()
                if take(.symbol(.colon)) { try type() }
            } while take(.symbol(.comma)) && kind != .symbol(.greaterThan)
            try require(.symbol(.greaterThan))
        }
    }
    mutating func whereConstraints() throws {
        guard take(.softKeyword(.where)) else { return }
        repeat {
            try name()
            try require(.symbol(.colon))
            try type()
        } while take(.symbol(.comma))
    }
    package mutating func file() throws {
        while kind == .symbol(.at) { try annotation() }
        if take(.keyword(.package)) {
            try name()
            while take(.symbol(.dot)) { try name() }
            try separator()
        }
        while take(.keyword(.import)) {
            try name()
            while take(.symbol(.dot)) {
                if take(.symbol(.star)) { break }
                try name()
            }
            if take(.keyword(.as)) { try name() }
            try separator()
        }
        while kind != .eof {
            semicolons()
            if kind == .eof { break }
            try declaration(member: false)
            try separator()
        }
    }
    mutating func modifiers() {
        while [.public, .private, .internal, .protected, .open, .final, .abstract, .override, .inline, .tailrec, .suspend, .sealed, .data, .enum, .companion, .inner, .operator, .infix, .lateinit, .annotation, .value, .const, .expect, .actual].contains(where: { kind == .keyword($0) }) {
            // "value" is also a valid parameter/property name.
            if kind == .keyword(.value), tokens[min(index + 1, tokens.count - 1)].kind != .keyword(.class) { break }
            index += 1
        }
    }
    mutating func parameterPrefix(properties: Bool) throws {
        while kind == .symbol(.at) { try annotation() }
        guard properties else {
            while take(.keyword(.noinline)) || take(.keyword(.crossinline)) || take(.keyword(.vararg)) {}
            return
        }
        while true {
            let before = index
            while take(.keyword(.noinline)) || take(.keyword(.crossinline)) || take(.keyword(.vararg)) {}
            modifiers()
            if take(.keyword(.val)) || take(.keyword(.var)) { break }
            guard index != before else { break }
        }
    }
    mutating func parameters(properties: Bool = false, requireTypes: Bool = true, allowDefaults: Bool = true) throws {
        try require(.symbol(.lParen))
        if !take(.symbol(.rParen)) {
            repeat {
                try parameterPrefix(properties: properties)
                try name()
                if requireTypes { try require(.symbol(.colon)); try type() }
                else if take(.symbol(.colon)) { try type() }
                if take(.symbol(.assign)) {
                    guard allowDefaults else { throw Unsupported() }
                    try expression()
                }
            } while take(.symbol(.comma)) && kind != .symbol(.rParen)
            try require(.symbol(.rParen))
        }
    }
    mutating func contextParameters() throws {
        try require(.softKeyword(.context))
        try require(.symbol(.lParen))
        repeat {
            while kind == .symbol(.at) { try annotation() }
            while take(.keyword(.crossinline)) || take(.keyword(.noinline)) {}
            try name()
            try require(.symbol(.colon))
            try type()
        } while take(.symbol(.comma)) && kind != .symbol(.rParen)
        try require(.symbol(.rParen))
    }
    mutating func argument() throws {
        if services.isLabelName(kind), tokens[min(index + 1, tokens.count - 1)].kind == .symbol(.assign) { index += 2 }
        _ = take(.symbol(.star))
        try expression(allowNewlines: true)
    }
    mutating func arguments() throws {
        try require(.symbol(.lParen))
        if !take(.symbol(.rParen)) {
            repeat { try argument() } while take(.symbol(.comma)) && kind != .symbol(.rParen)
            try require(.symbol(.rParen))
        }
    }
    mutating func propertyName() throws {
        let start = index
        do {
            try type()
            let finalSeparator = index - 2
            let nullableReceiverSeparator: Int? = start <= finalSeparator
                && tokens[finalSeparator].kind == .symbol(.questionDot)
                && services.isLabelName(tokens[finalSeparator + 1].kind)
                && !(start..<finalSeparator).contains(where: { tokens[$0].kind == .symbol(.questionDot) })
                ? finalSeparator : nil
            guard let receiverSeparator = nullableReceiverSeparator
                ?? (start..<index).last(where: { tokens[$0].kind == .symbol(.dot) }) else {
                index = start
                try name()
                return
            }
            index = receiverSeparator + 1
            try name()
        } catch {
            index = start
            try name()
        }
    }
    mutating func declaration(member: Bool) throws {
        let enclosingHeader = inDelegationHeader
        inDelegationHeader = false
        defer { inDelegationHeader = enclosingHeader }
        let declarationStart = index
        let hasContextParameters = kind == .softKeyword(.context)
        if hasContextParameters {
            try contextParameters()
        }
        while kind == .symbol(.at) { try annotation() }
        modifiers()
        while kind == .symbol(.at) { try annotation(); modifiers() }
        if !hasContextParameters, kind == .softKeyword(.context) {
            try contextParameters()
            modifiers()
            while kind == .symbol(.at) { try annotation(); modifiers() }
        }
        let isEnum = tokens[declarationStart..<index].contains { $0.kind == .keyword(.enum) }
        let isCompanion = tokens[declarationStart..<index].contains { $0.kind == .keyword(.companion) }
        let isExpect = tokens[declarationStart..<index].contains { $0.kind == .keyword(.expect) }
        if take(.keyword(.typealias)) {
            try name(); try typeParameters(); try require(.symbol(.assign)); try type(); return
        }
        if kind == .keyword(.fun), tokens[min(index + 1, tokens.count - 1)].kind != .keyword(.interface) {
            index += 1
            try typeParameters()
            let start = index
            do {
                while kind == .symbol(.at) { try annotation() }
                try type()
                guard kind == .symbol(.lParen) else { throw Unsupported() }
            } catch { index = start; try name() }
            try parameters()
            if take(.symbol(.colon)) { try type() }
            try whereConstraints()
            if take(.symbol(.assign)) { try expression() }
            else if kind == .symbol(.lBrace) { try block() }
            else if !member && !isExpect { throw Unsupported() }
        } else if kind == .keyword(.class) || kind == .keyword(.interface) || kind == .keyword(.fun) || kind == .keyword(.object) {
            _ = take(.keyword(.fun))
            let isInterface = take(.keyword(.interface))
            let isObject = take(.keyword(.object))
            if !isInterface && !isObject { try require(.keyword(.class)) }
            let hasObjectName = isCompanion ? services.isLabelName(kind) : kind != .symbol(.lBrace) && kind != .symbol(.colon)
            if !isObject || hasObjectName { try name() }
            let hasTypeParameters = kind == .symbol(.lessThan)
            try typeParameters()
            if !isInterface && !isObject {
                let constructorStart = index
                while kind == .symbol(.at) { try annotation() }
                modifiers()
                while kind == .symbol(.at) {
                    let annotationStart = index
                    do { try annotation(); modifiers() }
                    catch { index = annotationStart; break }
                }
                if !take(.keyword(.constructor)) && !take(.softKeyword(.constructor)) { index = constructorStart }
                if kind == .symbol(.lParen) { try parameters(properties: true) }
            }
            if take(.symbol(.colon)) {
                repeat {
                    try type(nullable: false)
                    if kind == .symbol(.lParen) { try arguments() }
                    if take(.softKeyword(.by)) { inDelegationHeader = true; try expression(); inDelegationHeader = false }
                } while take(.symbol(.comma))
            }
            if !isObject, !isEnum, hasTypeParameters { try whereConstraints() }
            if take(.symbol(.lBrace)) {
                if isEnum, kind != .symbol(.semicolon) && kind != .symbol(.rBrace) {
                    repeat {
                        while kind == .symbol(.at) { try annotation() }
                        try name()
                        if kind == .symbol(.lParen) { try arguments() }
                        if take(.symbol(.lBrace)) {
                            semicolons()
                            while !take(.symbol(.rBrace)) { try declaration(member: true); try separator(); semicolons() }
                        }
                    } while take(.symbol(.comma)) && kind != .symbol(.semicolon) && kind != .symbol(.rBrace)
                    guard kind == .symbol(.semicolon) || kind == .symbol(.rBrace) else { throw Unsupported() }
                }
                semicolons()
                while !take(.symbol(.rBrace)) {
                    guard kind != .eof else { throw Unsupported() }
                    try declaration(member: true); try separator(); semicolons()
                }
            }
        } else if (take(.keyword(.val)) || take(.keyword(.var))) {
            let hasTypeParameters = !member && kind == .symbol(.lessThan)
            if !member { try typeParameters() }
            try propertyName()
            if take(.symbol(.colon)) { try type() }
            if hasTypeParameters { try whereConstraints() }
            if take(.symbol(.assign)) || take(.softKeyword(.by)) { try expression() }
            var sawExplicitBackingField = false
            while true {
                let saved = index
                semicolons(); modifiers()
                while kind == .symbol(.at) {
                    try annotation()
                    modifiers()
                }
                if take(.softKeyword(.get)) {
                    guard kind == .symbol(.lParen) else { continue }
                    try parameters()
                    if take(.symbol(.colon)) { try type() }
                } else if take(.softKeyword(.set)) {
                    if take(.symbol(.lParen)) {
                        while kind == .symbol(.at) {
                            guard let nextIndex = services.annotationNextIndex(tokens, index, false),
                                  nextIndex > index else { throw Unsupported() }
                            index = nextIndex
                        }
                        try name()
                        if take(.symbol(.colon)) { try type() }
                        if kind == .symbol(.comma), tokens[min(index + 1, tokens.count - 1)].kind == .symbol(.rParen) {
                            index += 1
                        }
                        try require(.symbol(.rParen))
                    } else { continue }
                } else if take(.softKeyword(.field)) {
                    guard !sawExplicitBackingField else { throw Unsupported() }
                    sawExplicitBackingField = true
                    if take(.symbol(.colon)) { try type() }
                    try require(.symbol(.assign))
                    try expression()
                } else { index = saved; break }
                if take(.symbol(.assign)) { try expression() }
                else if kind == .symbol(.lBrace) { try block() }
            }
        } else if member && (take(.keyword(.constructor)) || take(.softKeyword(.constructor))) {
            try parameters()
            if take(.symbol(.colon)) {
                guard take(.keyword(.this)) || take(.keyword(.super)) else { throw Unsupported() }
                try arguments()
            }
            if kind == .symbol(.lBrace) { try block() }
        } else if member && take(.softKeyword(.`init`)) {
            try block()
        } else { throw Unsupported() }
    }
    mutating func block() throws {
        try require(.symbol(.lBrace))
        try statementsToClosingBrace()
    }
    mutating func statementsToClosingBrace() throws {
        semicolons()
        while !take(.symbol(.rBrace)) {
            guard kind != .eof else { throw Unsupported() }
            try statement(); try separator(); semicolons()
        }
    }
    mutating func body(allowNewlines: Bool = false) throws {
        while kind == .symbol(.at) { try annotation() }
        if kind == .symbol(.lBrace) {
            try lambda()
        } else { try statement(allowNewlines: allowNewlines) }
    }
    mutating func condition() throws {
        try require(.symbol(.lParen)); try expression(allowNewlines: true); try require(.symbol(.rParen))
    }
    mutating func statement(allowNewlines: Bool = false) throws {
        while kind == .symbol(.at) { try annotation() }
        if services.isLabelName(kind),
           tokens[min(index + 1, tokens.count - 1)].kind == .symbol(.at),
           [.keyword(.for), .keyword(.while), .keyword(.do)].contains(tokens[min(index + 2, tokens.count - 1)].kind) {
            try name()
            try require(.symbol(.at))
        }
        let late = take(.keyword(.lateinit))
        if late, kind != .keyword(.val), kind != .keyword(.var) { throw Unsupported() }
        if take(.keyword(.val)) || take(.keyword(.var)) {
            var hasTypeAnnotation = false
            if take(.symbol(.lParen)) {
                repeat { try name() } while take(.symbol(.comma)) && kind != .symbol(.rParen)
                try require(.symbol(.rParen))
            } else {
                try name()
                hasTypeAnnotation = take(.symbol(.colon))
                if hasTypeAnnotation { try type() }
            }
            if !late {
                if take(.symbol(.assign)) || take(.softKeyword(.by)) { try expression() }
                else if !hasTypeAnnotation { throw Unsupported() }
            }
        } else if kindAfterModifiers() == .keyword(.class) {
            try declaration(member: false)
        } else if kind == .keyword(.fun) {
            let start = index
            do { try anonymousFunction() }
            catch { index = start; try declaration(member: false) }
        } else if kindAfterModifiers() == .keyword(.fun) {
            try declaration(member: false)
        } else if take(.keyword(.while)) {
            try condition()
            if kind != .symbol(.semicolon) { try body() }
        } else if take(.keyword(.do)) {
            if kind != .keyword(.while) { try body() }
            try require(.keyword(.while)); try condition()
        } else if take(.keyword(.for)) {
            try require(.symbol(.lParen))
            if take(.symbol(.lParen)) {
                repeat { try loopVariable() } while take(.symbol(.comma)) && kind != .symbol(.rParen)
                try require(.symbol(.rParen))
            } else {
                while kind == .symbol(.at) {
                    guard let nextIndex = services.annotationNextIndex(tokens, index, false),
                          nextIndex > index else { throw Unsupported() }
                    index = nextIndex
                }
                try loopVariable()
            }
            try require(.keyword(.in))
            try expression(allowNewlines: true); try require(.symbol(.rParen))
            if kind != .symbol(.semicolon) { try body() }
        } else if take(.keyword(.return)) {
            if !newlineBeforeCurrent(), take(.symbol(.at)) { try name() }
            if kind != .symbol(.rBrace), kind != .symbol(.semicolon), !newlineBeforeCurrent() { try expression() }
        } else if take(.keyword(.break)) || take(.keyword(.continue)) {
            if !newlineBeforeCurrent(), take(.symbol(.at)) { try name() }
            return
        } else {
            try expression(allowNewlines: allowNewlines)
            if [.assign, .plusAssign, .minusAssign, .starAssign, .slashAssign, .percentAssign].contains(where: { kind == .symbol($0) }) {
                index += 1; try expression(allowNewlines: allowNewlines)
            }
        }
    }
    mutating func loopVariable() throws {
        try name()
        if take(.symbol(.colon)) { try type() }
    }
    func kindAfterModifiers() -> TokenKind {
        var lookahead = self
        lookahead.modifiers()
        return lookahead.kind
    }
    func precedence() -> Int? {
        switch kind {
        case .symbol(.questionColon): 0
        case .symbol(.barBar): 1
        case .symbol(.ampAmp): 2
        case .symbol(.equalEqual), .symbol(.bangEqual), .symbol(.tripleEqual), .symbol(.notTripleEqual): 3
        case .keyword(.as), .keyword(.is), .keyword(.in): 4
        case .symbol(.bang) where tokens.indices.contains(index + 1) && [TokenKind.keyword(.in), .keyword(.is)].contains(tokens[index + 1].kind): 4
        case .symbol(.lessThan), .symbol(.lessOrEqual), .symbol(.greaterThan), .symbol(.greaterOrEqual): 4
        case .symbol(.dotDot), .symbol(.dotDotLt): 5
        case .keyword(.companion) where index > 0 && tokens[index - 1].range.end.offset < currentRange.start.offset && !newlineBeforeCurrent(): 5
        case .identifier: 5
        case .backtickedIdentifier where index > 0 && tokens[index - 1].range.end.offset < currentRange.start.offset: 5
        case .symbol(.plus), .symbol(.minus): 6
        case .symbol(.star), .symbol(.slash), .symbol(.percent): 7
        default: nil
        }
    }
    mutating func expression(_ minimum: Int = 0, allowNewlines: Bool = false) throws {
        try primary(allowNewlines: allowNewlines)
        while let level = precedence(), level >= minimum,
              allowNewlines || !newlineBeforeCurrent()
                  || services.continuesExpressionBeforeNewline(currentToken)
        {
            if take(.keyword(.as)) { _ = take(.symbol(.question)); try type(); continue }
            if take(.keyword(.is)) { try type(); continue }
            if take(.symbol(.bang)) {
                if take(.keyword(.is)) { try type(); continue }
                try require(.keyword(.in))
            } else { index += 1 }
            try expression(level + 1, allowNewlines: allowNewlines)
        }
    }
    mutating func lambda() throws {
        if !scanLambdaSignature() { try require(.symbol(.lBrace)) }
        try statementsToClosingBrace()
    }

    mutating func scanLambdaSignature() -> Bool {
        let entry = index
        guard take(.symbol(.lBrace)) else { return false }
        if take(.symbol(.arrow)) { return true }
        do {
            repeat {
                if take(.symbol(.lParen)) {
                    repeat { try name() } while take(.symbol(.comma)) && kind != .symbol(.rParen)
                    try require(.symbol(.rParen))
                } else { try name() }
                if take(.symbol(.colon)) { try type() }
            } while take(.symbol(.comma)) && kind != .symbol(.arrow)
            guard take(.symbol(.arrow)) else { throw Unsupported() }
            return true
        } catch {
            index = entry
            return false
        }
    }
    mutating func anonymousFunction() throws {
        try require(.keyword(.fun))
        if kind != .symbol(.lParen) {
            try type(receiverSuffix: false)
            guard take(.symbol(.dot)) || take(.symbol(.questionDot)) else { throw Unsupported() }
        }
        try parameters(requireTypes: false, allowDefaults: false)
        if take(.symbol(.colon)) { try type() }
        if take(.symbol(.assign)) { try expression() }
        else { try block() }
    }
    func startsContextualAnonymousFunction() -> Bool {
        var lookahead = self
        do {
            try lookahead.contextParameters()
            guard lookahead.take(.keyword(.fun)) else { return false }
            if lookahead.kind == .symbol(.lParen) { return true }
            try lookahead.type(receiverSuffix: false)
            return lookahead.kind == .symbol(.dot) || lookahead.kind == .symbol(.questionDot)
        } catch {
            return false
        }
    }
    func startsTrailingLambda() -> Bool {
        guard !newlineBeforeCurrent(), !inDelegationHeader else { return false }
        if kind == .symbol(.lBrace) { return true }
        return services.isLabelName(kind) && tokens.indices.contains(index + 2)
            && tokens[index + 1].kind == .symbol(.at)
            && tokens[index + 2].kind == .symbol(.lBrace)
    }
    mutating func takeNullableReferenceSuffix() -> Bool {
        guard services.isNullableReferenceMarker(kind), !newlineBeforeCurrent(),
              let end = services.nullableReferenceSeparator(tokens[index...]),
              end + 1 < tokens.count, services.isLabelName(tokens[end + 1].kind)
        else { return false }
        index = end
        return true
    }

    func isDottedNameReceiver(from start: Int, to end: Int) -> Bool {
        guard end > start, (end - start) % 2 == 1 else { return false }
        for position in start..<end {
            let kind = tokens[position].kind
            if (position - start) % 2 == 0 {
                guard services.isLabelName(kind) else { return false }
            } else {
                guard kind == .symbol(.dot) else { return false }
            }
        }
        return true
    }

    mutating func primary(allowNewlines: Bool = false) throws {
        while kind == .symbol(.at) { try annotation() }
        let receiverStart = index
        if take(.keyword(.return)) {
            if !newlineBeforeCurrent(), take(.symbol(.at)) { try name() }
            if kind != .templateExprEnd, kind != .symbol(.rBrace), kind != .symbol(.semicolon), !newlineBeforeCurrent() { try expression() }
            return
        }
        if take(.keyword(.break)) || take(.keyword(.continue)) {
            if !newlineBeforeCurrent(), take(.symbol(.at)) { try name() }
            return
        }
        if take(.keyword(.throw)) { try expression(); return }
        if take(.keyword(.try)) {
            try block()
            var handled = false
            while take(.keyword(.catch)) {
                handled = true
                try require(.symbol(.lParen))
                while kind == .symbol(.at) { try annotation() }
                try name(); try require(.symbol(.colon)); try type()
                _ = take(.symbol(.comma))
                try require(.symbol(.rParen)); try block()
            }
            if take(.keyword(.finally)) { handled = true; try block() }
            guard handled else { throw Unsupported() }
        } else if take(.keyword(.when)) {
            let hasSubject = kind == .symbol(.lParen)
            if hasSubject {
                try require(.symbol(.lParen))
                if take(.keyword(.val)) { try name(); if take(.symbol(.colon)) { try type() }; try require(.symbol(.assign)) }
                try expression(allowNewlines: true); try require(.symbol(.rParen))
            }
            try require(.symbol(.lBrace)); semicolons()
            while !take(.symbol(.rBrace)) {
                if take(.keyword(.else)) {
                    if take(.keyword(.if)) { try expression(allowNewlines: true) }
                } else {
                    repeat {
                        if take(.keyword(.is)) { try type() }
                        else if hasSubject, take(.symbol(.bang)) {
                            if take(.keyword(.is)) { try type() }
                            else { try require(.keyword(.in)); try expression() }
                        }
                        else if hasSubject, take(.keyword(.in)) { try expression() }
                        else { try expression() }
                    } while take(.symbol(.comma)) && kind != .symbol(.arrow)
                    if take(.keyword(.if)) { try expression(allowNewlines: true) }
                }
                try require(.symbol(.arrow))
                whenBranchBodyDepth += 1
                try body()
                whenBranchBodyDepth -= 1
                semicolons()
            }
        } else if take(.keyword(.if)) {
            try condition(); try body(allowNewlines: allowNewlines)
            let elseStartsWhenBranch = whenBranchBodyDepth > 0
                && kind == .keyword(.else)
                && index + 1 < tokens.count
                && tokens[index + 1].kind == .symbol(.arrow)
            if !elseStartsWhenBranch, take(.keyword(.else)) { try body(allowNewlines: allowNewlines) }
        } else if [.plus, .minus, .bang, .plusPlus, .minusMinus].contains(where: { kind == .symbol($0) }) {
            index += 1; try primary(allowNewlines: allowNewlines); return
        } else if take(.symbol(.doubleColon)) { try name()
        } else if services.isLabelName(kind), tokens.indices.contains(index + 2),
                  tokens[index + 1].kind == .symbol(.at),
                  currentRange.end.offset == tokens[index + 1].range.start.offset,
                  tokens[index + 2].kind == .keyword(.fun) {
            index += 2
            try anonymousFunction()
        } else if kind == .softKeyword(.context), startsContextualAnonymousFunction() {
            try contextParameters()
            try anonymousFunction()
        } else if kind == .keyword(.fun) {
            try anonymousFunction()
        } else if kind == .keyword(.object) {
            try declaration(member: false)
        } else if take(.keyword(.super)) {
            if take(.symbol(.lessThan)) { try type(nullable: false); try require(.symbol(.greaterThan)) }
            if !newlineBeforeCurrent(), take(.symbol(.at)) { try name() }
        } else { switch kind {
        case .intLiteral, .longLiteral, .uintLiteral, .ulongLiteral, .charLiteral, .floatLiteral, .doubleLiteral, .keyword(.true), .keyword(.false), .keyword(.null): index += 1
        case .keyword(.this): index += 1; if !newlineBeforeCurrent(), take(.symbol(.at)) { try name() }
        case .identifier, .backtickedIdentifier, .softKeyword, .keyword(.value):
            try name()
        case .stringQuote, .rawStringQuote, .multiDollarStringQuote, .multiDollarRawStringQuote:
            let quote = kind
            index += 1
            while kind != quote {
                if case .stringSegment = kind { index += 1 }
                else if take(.templateSimpleNameStart) { try name() }
                else if take(.templateExprStart) { try expression(); try require(.templateExprEnd) }
                else { throw Unsupported() }
            }
            try require(quote)
        case .symbol(.lBracket):
            index += 1
            if !take(.symbol(.rBracket)) {
                repeat { try expression(allowNewlines: true) } while take(.symbol(.comma)) && kind != .symbol(.rBracket)
                try require(.symbol(.rBracket))
            }
        case .symbol(.lBrace): try lambda()
        case .symbol(.lParen):
            let header = inDelegationHeader; inDelegationHeader = false
            index += 1; try expression(allowNewlines: true); try require(.symbol(.rParen))
            inDelegationHeader = header
        default:
            guard services.isLabelName(kind) else { throw Unsupported() }
            try name()
        } }
        while true {
            if !allowNewlines, newlineBeforeCurrent(),
               kind == .symbol(.lParen) || kind == .symbol(.lBracket)
               || kind == .symbol(.plusPlus) || kind == .symbol(.minusMinus) { break }
            if services.isNullableReferenceMarker(kind), isDottedNameReceiver(from: receiverStart, to: index),
               takeNullableReferenceSuffix() {
                continue
            }
            if kind == .symbol(.lessThan) {
                let saved = index
                do {
                    index += 1
                    repeat { try type() } while take(.symbol(.comma)) && kind != .symbol(.greaterThan)
                    let trailingComma = tokens[index - 1].kind == .symbol(.comma)
                    try require(.symbol(.greaterThan))
                    if trailingComma {
                        guard kind == .symbol(.lParen) || startsTrailingLambda() else { throw Unsupported() }
                        continue
                    }
                    if isDottedNameReceiver(from: receiverStart, to: saved), takeNullableReferenceSuffix() {
                        continue
                    }
                    guard kind == .symbol(.lParen) || startsTrailingLambda()
                        || (kind == .symbol(.doubleColon) && tokens.indices.contains(index + 1)
                            && ((saved == receiverStart + 1 && services.isLabelName(tokens[receiverStart].kind)
                                && tokens[index + 1].kind == .keyword(.class))
                                || (services.isLabelName(tokens[index + 1].kind)
                                    && isDottedNameReceiver(from: receiverStart, to: saved)))) else { throw Unsupported() }
                } catch {
                    index = saved
                    guard isDottedNameReceiver(from: receiverStart, to: saved) else { break }
                    var reference = self
                    guard (try? reference.typeArgumentsIfPresent(allowTrailingComma: false)) != nil,
                          reference.kind == .symbol(.doubleColon),
                          tokens.indices.contains(reference.index + 1),
                          services.isLabelName(tokens[reference.index + 1].kind) else { break }
                    index = reference.index
                }
            } else if take(.symbol(.lBracket)) {
                repeat {
                    try expression(allowNewlines: true)
                } while take(.symbol(.comma)) && kind != .symbol(.rBracket)
                try require(.symbol(.rBracket))
            } else if kind == .symbol(.lParen) {
                let header = inDelegationHeader; inDelegationHeader = false
                try arguments()
                inDelegationHeader = header
            } else if startsTrailingLambda() {
                if services.isLabelName(kind) { index += 2 }
                try lambda()
            } else if kind == .symbol(.at), !newlineBeforeCurrent() { index += 1; try lambda()
            } else if take(.symbol(.dot)) || take(.symbol(.questionDot)) { try name()
            } else if take(.symbol(.doubleColon)) {
                if !take(.keyword(.class)) { try name() }
            } else if take(.symbol(.bangBang)) {
                continue
            } else if take(.symbol(.plusPlus)) || take(.symbol(.minusMinus)) {
                break
            } else { break }
        }
    }
}
