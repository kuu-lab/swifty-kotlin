extension LeanParser {
    // ABI tags shared with AnnotationUseSiteTargetFFI.lean.
    enum AnnotationDeclCategory: UInt8 {
        case classLike = 0, function = 1, property = 2, typeAlias = 3, enumEntry = 4
    }

    enum ExplicitAnnotationUsageSite: UInt8 {
        case property = 1, field = 2, delegate = 3, getter = 4, setter = 5, extensionReceiver = 6
    }

    enum AnnotationUseSiteTargetCode: UInt8 {
        case unsupported = 0, property = 1, field = 2, delegate = 3
        case getter = 4, setter = 5, receiver = 6
    }

    enum TokenCode: UInt32 {
        case other = 0, openAngle, closeAngle, at, dot, colon
        case openParen, closeParen, openBracket, closeBracket, openBrace, closeBrace
        case templateStart, templateEnd, context, modifier, declaration, varianceIn, eof
        case identifier, star, varianceOut, comma, question, questionDot, doubleColon
        case assign, funKeyword, objectKeyword, semicolon
        case bang, bangBang, isKeyword, literal, expressionKeyword, plus, minus, stringStart
        case catchKeyword, finallyKeyword, elseKeyword, asKeyword, byKeyword
        case slash, percent, ampAmp, barBar, equalEqual, bangEqual
        case tripleEqual, notTripleEqual, lessOrEqual, greaterOrEqual
        case plusAssign, minusAssign, starAssign, slashAssign, percentAssign
        case dotDot, dotDotLt, questionQuestion, questionColon, arrow
        case enumKeyword, importKeyword, returnKeyword, companionKeyword, packageKeyword
        case classKeyword, interfaceKeyword, propertyKeyword, typeAliasKeyword, constructorKeyword, accessorKeyword
        case loopKeyword, whenKeyword, softWhenKeyword, companionNameKeyword, whereKeyword
        case constructorDelegationKeyword, nonToken
        case ifKeyword, forKeyword, whileKeyword, doKeyword
        case backtickedIdentifier = 85
        case thisKeyword = 86, superKeyword
        case booleanLiteral = 88, nullLiteral
        case tryKeyword = 90
        case suspendModifier
    }
}
