RUNTIME_MODULE_IMPORTS = {
    **{
        f"ParserProofs.Runtime.{name}": "ParserProofs.Runtime.FrontendLexerRuntime"
        for name in (
            "BacktickedIdentifierFFI",
            "BlockCommentScan",
            "LexerByteScans",
            "LexerTriviaFFI",
            "SemicolonScanning",
            "SourceLineStarts",
            "SourcePositionsFFI",
            "TopLevelSemicolons",
            "UnclosedStatementDelimiter",
        )
    },
    **{
        f"ParserProofs.Runtime.{name}": "ParserProofs.Runtime.FrontendLiteralsRuntime"
        for name in (
            "ArrayListConstructorPlan",
            "BracketLiterals",
            "CharacterLiteralRecoveryFFI",
            "CharacterLiteralScan",
            "CollectionLiteralOfFFI",
            "ComparableCharCompareTo",
            "ComparableCharComponents",
            "ComparableCharEscape",
            "FlatStringArgument",
            "FlatStringReturn",
            "IntegerLiteral",
            "LongBranchLiteralCandidatesFFI",
            "RawStringLineEndingsFFI",
            "RawStringQuoteRun",
            "TemplateScan",
        )
    },
    **{
        f"ParserProofs.Runtime.{name}": "ParserProofs.Runtime.FrontendOperatorsRuntime"
        for name in (
            "BalancedDelimiters",
            "BinaryOperator",
            "BinaryPrecedence",
            "BinaryRightAssociative",
            "BraceBody",
            "CompoundAssignmentFFI",
            "PendingInfixOperators",
            "PostfixDispatch",
        )
    },
}


def module_import_for_function(function):
    source_module = function.rsplit(".", 1)[0]
    return RUNTIME_MODULE_IMPORTS.get(source_module, source_module)
