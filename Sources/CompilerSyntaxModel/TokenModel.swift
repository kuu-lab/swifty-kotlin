public struct InternedString: RawInt32ID {
    public let rawValue: Int32

    public static let invalid = InternedString(rawValue: -1)

    public init(rawValue: Int32 = -1) {
        self.rawValue = rawValue
    }
}

public enum Keyword: String, CaseIterable, Sendable, Codable {
    case `as`
    case `break`
    case `class`
    case `catch`
    case `continue`
    case data
    case `do`
    case `else`
    case `false`
    case dynamic
    case `enum`
    case external
    case `for`
    case fun
    case `if`
    case infix
    case `in`
    case `is`
    case `import`
    case interface
    case finally
    case null
    case `operator`
    case object
    case package
    case `return`
    case `super`
    case this
    case `typealias`
    case `throw`
    case `true`
    case `try`
    case val
    case `var`
    case `while`
    case when
    case sealed
    case inner
    case reified
    case open
    case `private`
    case `public`
    case protected
    case `internal`
    case override
    case final
    case abstract
    case suspend
    case inline
    case expect
    case actual
    case constructor
    case companion
    case annotation
    case const
    case crossinline
    case lateinit
    case noinline
    case tailrec
    case vararg
    case value
}

public enum SoftKeyword: String, CaseIterable, Sendable, Codable {
    case by
    case get
    case set
    case field
    case property
    case receiver
    case param
    case setparam
    case delegate
    case file
    case context
    case `where`
    case `init`
    case constructor
    case out
    case when

    /// Not `allCases` — `.by`, `.context`, `.where`, etc. are soft keywords but never valid use-site targets.
    public static let useSiteTargets: [SoftKeyword] = [
        .get, .set, .field, .property, .receiver, .param, .setparam, .delegate, .file,
    ]

    public static let useSiteTargetNames: Set<String> = Set(useSiteTargets.map(\.rawValue))
}

public enum Symbol: String, CaseIterable, Sendable, Codable {
    case plus = "+"
    case minus = "-"
    case star = "*"
    case slash = "/"
    case percent = "%"
    case plusPlus = "++"
    case minusMinus = "--"
    case amp = "&"
    case ampAmp = "&&"
    case barBar = "||"
    case bang = "!"
    case equalEqual = "=="
    case bangEqual = "!="
    case tripleEqual = "==="
    case notTripleEqual = "!=="
    case lessThan = "<"
    case lessOrEqual = "<="
    case greaterThan = ">"
    case greaterOrEqual = ">="
    case assign = "="
    case plusAssign = "+="
    case minusAssign = "-="
    case starAssign = "*="
    case slashAssign = "/="
    case percentAssign = "%="
    case dotDot = ".."
    case dotDotLt = "..<"
    case questionQuestion = "??"
    case question = "?"
    case questionDot = "?."
    case questionColon = "?:"
    case bangBang = "!!"
    case doubleColon = "::"
    case comma = ","
    case dot = "."
    case semicolon = ";"
    case colon = ":"
    case arrow = "->"
    case fatArrow = "=>"
    case lParen = "("
    case rParen = ")"
    case lBracket = "["
    case rBracket = "]"
    case lBrace = "{"
    case rBrace = "}"
    case at = "@"
    case hash = "#"
}

public enum TriviaPiece: Equatable, Sendable, Codable {
    case spaces(Int)
    case tabs(Int)
    case newline
    case lineComment(String)
    case blockComment(String)
    case shebang(String)
}

public enum TokenKind: Equatable, Sendable, Codable {
    case identifier(InternedString)
    case backtickedIdentifier(InternedString)
    case keyword(Keyword)
    case softKeyword(SoftKeyword)
    case intLiteral(String)
    case longLiteral(String)
    case uintLiteral(String)
    case ulongLiteral(String)
    case floatLiteral(String)
    case doubleLiteral(String)
    case charLiteral(UInt32)
    case stringSegment(InternedString)
    case stringQuote
    case rawStringQuote
    case multiDollarStringQuote(dollarCount: Int)
    case multiDollarRawStringQuote(dollarCount: Int)
    case templateExprStart
    case templateExprEnd
    case templateSimpleNameStart
    case symbol(Symbol)
    case eof
    indirect case missing(expected: TokenKind)
}

public struct Token: Equatable, Sendable, Codable {
    public let kind: TokenKind
    public let range: SourceRange
    public let leadingTrivia: [TriviaPiece]
    public let trailingTrivia: [TriviaPiece]

    public init(
        kind: TokenKind,
        range: SourceRange,
        leadingTrivia: [TriviaPiece] = [],
        trailingTrivia: [TriviaPiece] = []
    ) {
        self.kind = kind
        self.range = range
        self.leadingTrivia = leadingTrivia
        self.trailingTrivia = trailingTrivia
    }
}
