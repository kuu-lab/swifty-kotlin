import Foundation

public struct DiagnosticTextEdit: Hashable, Sendable {
    public let range: SourceRange
    public let newText: String

    public init(range: SourceRange, newText: String) {
        self.range = range
        self.newText = newText
    }
}

public struct DiagnosticCodeAction: Hashable, Sendable {
    public let title: String
    public let kind: String
    public let edits: [DiagnosticTextEdit]

    public init(
        title: String,
        kind: String = "quickfix",
        edits: [DiagnosticTextEdit] = []
    ) {
        self.title = title
        self.kind = kind
        self.edits = edits
    }
}

struct DiagnosticDescriptor: Equatable, Sendable, CustomStringConvertible {
    let code: String
    let defaultSeverity: DiagnosticSeverity
    let summary: String
    let codeActions: [DiagnosticCodeAction]

    var description: String {
        return "[\(code)] \(defaultSeverity): \(summary)"
    }

    var pass: String {
        code.split(separator: "-", maxSplits: 2).dropFirst().first.map(String.init) ?? ""
    }

    static func error(_ code: String, _ summary: String, action: String? = nil) -> Self {
        Self(code, .error, summary, action: action)
    }

    static func warning(_ code: String, _ summary: String, action: String? = nil) -> Self {
        Self(code, .warning, summary, action: action)
    }

    private init(_ code: String, _ severity: DiagnosticSeverity, _ summary: String, action: String?) {
        self.code = code
        defaultSeverity = severity
        self.summary = summary
        codeActions = action.map { [DiagnosticCodeAction(title: $0)] } ?? []
    }
}

enum DiagnosticRegistry {
    static let descriptors: [String: DiagnosticDescriptor] = {
        var map: [String: DiagnosticDescriptor] = [:]
        for descriptor in allDescriptors {
            map[descriptor.code] = descriptor
        }
        return map
    }()

    static func lookup(_ code: String) -> DiagnosticDescriptor? {
        descriptors[code]
    }

    static func suppressionCodes(for requestedCode: String) -> [String] {
        let normalized = requestedCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            return []
        }
        var expanded: Set<String> = [normalized]
        for key in [normalized, normalized.uppercased()] {
            expanded.formUnion(suppressionAliases[key] ?? [])
        }
        return expanded.sorted()
    }

    /// Severity constraint for a user-facing suppression name, or nil when the
    /// name suppresses the expanded codes at any severity. kotlinc keeps
    /// DEPRECATION (warning-level) and DEPRECATION_ERROR (error-level) as
    /// separate diagnostics, so `DEPRECATION` must not silence an error-level
    /// deprecation and `DEPRECATION_ERROR` must not silence a warning-level one.
    static func suppressionSeverityConstraint(for requestedCode: String) -> DiagnosticSeverity? {
        let normalized = requestedCode.trimmingCharacters(in: .whitespacesAndNewlines)
        return suppressionSeverityConstraints[normalized]
            ?? suppressionSeverityConstraints[normalized.uppercased()]
    }

    private static let suppressionSeverityConstraints: [String: DiagnosticSeverity] = [
        "DEPRECATION": .warning,
        "DEPRECATION_ERROR": .error,
        // kotlinc K2 splits the "check for instance is always 'false'"
        // diagnostic by severity: IMPOSSIBLE_IS_CHECK_ERROR is raised when the
        // subject's declared type is incompatible with the target, while
        // IMPOSSIBLE_IS_CHECK_WARNING covers checks that are impossible only
        // under a smart-cast type. Each name suppresses only its severity.
        "IMPOSSIBLE_IS_CHECK_ERROR": .error,
        "IMPOSSIBLE_IS_CHECK_DEPRECATION_ERROR": .error,
        "IMPOSSIBLE_IS_CHECK_WARNING": .warning,
        "IMPOSSIBLE_IS_CHECK_DEPRECATION": .warning,
    ]

    private static let suppressionAliases: [String: [String]] = [
        "UPPER_BOUND_VIOLATED_IN_TYPE_OPERATOR_OR_PARAMETER_BOUNDS_WARNING": ["KSWIFTK-SEMA-BOUND"],
        "UPPER_BOUND_VIOLATED_IN_TYPE_OPERATOR_OR_PARAMETER_BOUNDS_ERROR": ["KSWIFTK-SEMA-BOUND"],
        "IMPLICIT_NOTHING_RETURN_TYPE": ["KSWIFTK-SEMA-IMPLICIT-NOTHING-RETURN"],
        "UNCHECKED_CAST": ["KSWIFTK-SEMA-UNCHECKED-CAST"],
        "NON_SUSPEND_OVERRIDDEN_BY_SUSPEND": ["KSWIFTK-SEMA-NON-SUSPEND-OVERRIDDEN-BY-SUSPEND"],
        "SUSPEND_OVERRIDDEN_BY_NON_SUSPEND": ["KSWIFTK-SEMA-SUSPEND-OVERRIDDEN-BY-NON-SUSPEND"],
        "VIRTUAL_MEMBER_HIDDEN": ["KSWIFTK-SEMA-OVERRIDE"],
        "IMPLICIT_NOTHING_PROPERTY_TYPE": ["KSWIFTK-SEMA-IMPLICIT-NOTHING-PROPERTY"],
        // kotlinc reports every non-exhaustive `when` error as NO_ELSE_IN_WHEN:
        // sealed subjects name the missing branches (KSWIFTK-SEMA-0071) while
        // enum/Boolean/subject-less and other closed-domain subjects take the
        // generic KSWIFTK-SEMA-0004. NON_EXHAUSTIVE_WHEN is a distinct
        // warning-level upstream name and deliberately does not map here —
        // suppressing it does not silence the error in kotlinc either.
        "NO_ELSE_IN_WHEN": ["KSWIFTK-SEMA-0071", "KSWIFTK-SEMA-0004"],
        // kotlinc reports a non-Boolean `when`-branch condition (and `if`
        // condition) as CONDITION_TYPE_MISMATCH; only the subject-less `when`
        // form has a dedicated internal code — the `if` condition check goes
        // through the generic KSWIFTK-TYPE-0001 constraint diagnostic, which
        // is deliberately not mapped so the name cannot silence unrelated
        // constraint errors.
        "CONDITION_TYPE_MISMATCH": ["KSWIFTK-SEMA-0032", "KSWIFTK-SEMA-0467"],
        // kotlinc reports an impossible `is` check as IMPOSSIBLE_IS_CHECK_ERROR
        // (the pre-2.4 name was IMPOSSIBLE_IS_CHECK_DEPRECATION). The K1 name
        // INCOMPATIBLE_TYPES deliberately does not map here: kotlinc does not
        // let it suppress IMPOSSIBLE_IS_CHECK_ERROR.
        "IMPOSSIBLE_IS_CHECK_ERROR": ["KSWIFTK-SEMA-0415"],
        "IMPOSSIBLE_IS_CHECK_DEPRECATION_ERROR": ["KSWIFTK-SEMA-0415"],
        "IMPOSSIBLE_IS_CHECK_WARNING": ["KSWIFTK-SEMA-0415"],
        "IMPOSSIBLE_IS_CHECK_DEPRECATION": ["KSWIFTK-SEMA-0415"],
        "INVISIBLE_MEMBER": ["KSWIFTK-SEMA-0040", "KSWIFTK-SEMA-0041", "KSWIFTK-SEMA-0044"],
        "INVISIBLE_REFERENCE": ["KSWIFTK-SEMA-0040", "KSWIFTK-SEMA-0041", "KSWIFTK-SEMA-0044"],
        "NON_PUBLIC_CALL_FROM_PUBLIC_INLINE": ["KSWIFTK-SEMA-0045"],
        "PROTECTED_CALL_FROM_PUBLIC_INLINE": ["KSWIFTK-SEMA-0045"],
        "DEPRECATION": ["KSWIFTK-SEMA-DEPRECATED"],
        "DEPRECATION_ERROR": ["KSWIFTK-SEMA-DEPRECATED"],
        "API_VERSION": ["KSWIFTK-SEMA-API-VERSION"],
        "OPT_IN_USAGE": ["KSWIFTK-SEMA-OPT-IN"],
        "UNCHECKED_IS": ["KSWIFTK-SEMA-ERASED-TYPE"],
        "CANNOT_CHECK_FOR_ERASED": ["KSWIFTK-SEMA-ERASED-TYPE"],
        "REDECLARATION": ["KSWIFTK-TYPE-0002", "KSWIFTK-SEMA-0436", "KSWIFTK-SEMA-DESTRUCTURING-REDECLARATION"],
        "ANNOTATION_TARGET": ["KSWIFTK-SEMA-ANNOTATION-TARGET"],
        "INAPPLICABLE_OPERATOR_MODIFIER": ["KSWIFTK-SEMA-OPERATOR-RESULT-TYPE", "KSWIFTK-SEMA-OPERATOR-EQUALS-OVERRIDE"],
        "NON_REPEATABLE_ANNOTATION": ["KSWIFTK-SEMA-ANNOTATION-NOT-REPEATABLE"],
        "ANNOTATION_ARGUMENT_MUST_BE_CONST": ["KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST"],
        // kotlinc K2 position-specific type-mismatch names (verified against
        // kotlinc 2.4.20): each maps to the dedicated internal code emitted at
        // the matching position, not to the generic KSWIFTK-TYPE-0001
        // constraint code, so the name cannot silence unrelated failures.
        "INCOMPATIBLE_TYPES": ["KSWIFTK-SEMA-0466"],
        "INITIALIZER_TYPE_MISMATCH": ["KSWIFTK-SEMA-0468"],
        "RETURN_TYPE_MISMATCH": ["KSWIFTK-SEMA-0469"],
        "ASSIGNMENT_TYPE_MISMATCH": ["KSWIFTK-SEMA-0470"],
        "FORBIDDEN_VARARG_PARAMETER_TYPE": ["KSWIFTK-SEMA-FORBIDDEN-VARARG-TYPE"],
        "EQUALITY_NOT_APPLICABLE": ["KSWIFTK-SEMA-0471"],
        "FORBIDDEN_IDENTITY_EQUALS": ["KSWIFTK-SEMA-0472"],
        "ARGUMENT_TYPE_MISMATCH": [
            "KSWIFTK-SEMA-ANNOTATION-ARGUMENT-TYPE", "KSWIFTK-SEMA-0473",
        ],
        "EXTENSION_PROPERTY_WITH_BACKING_FIELD": ["KSWIFTK-SEMA-EXTENSION-PROPERTY-INITIALIZER"],
        "GETTER_VISIBILITY_DIFFERS_FROM_PROPERTY_VISIBILITY": ["KSWIFTK-SEMA-0476"],
        "DEFAULT_VALUE_NOT_ALLOWED_IN_OVERRIDE": ["KSWIFTK-SEMA-OVERRIDE-DEFAULT-ARGS"],
        "SETTER_VISIBILITY_INCONSISTENT_WITH_PROPERTY_VISIBILITY": ["KSWIFTK-SEMA-0477"],
        "CANNOT_WEAKEN_ACCESS_PRIVILEGE": ["KSWIFTK-SEMA-0478"],
        "REPEATED_BOUND": ["KSWIFTK-SEMA-REPEATED-BOUND"],
        "CANNOT_CHANGE_ACCESS_PRIVILEGE": ["KSWIFTK-SEMA-0479"],
        "TOO_MANY_ARGUMENTS": ["KSWIFTK-SEMA-ANNOTATION-ARGUMENT-ARITY"],
        "ANONYMOUS_FUNCTION_PARAMETER_WITH_DEFAULT_VALUE": ["KSWIFTK-SEMA-ANONYMOUS-DEFAULT-VALUE"],
        "NO_VALUE_FOR_PARAMETER": [
            "KSWIFTK-SEMA-ANNOTATION-ARGUMENT-ARITY", "KSWIFTK-SEMA-0480",
        ],
        "DATA_CLASS_COPY_VISIBILITY": ["KSWIFTK-SEMA-DATA-COPY-VISIBILITY"],
        "USELESS_VARARG_ON_PARAMETER": ["KSWIFTK-SEMA-USELESS-ANONYMOUS-VARARG"],
        "ILLEGAL_INLINE_PARAMETER_MODIFIER": ["KSWIFTK-SEMA-ILLEGAL-INLINE-PARAMETER-MODIFIER"],
        "NOT_YET_SUPPORTED_LOCAL_INLINE_FUNCTION": ["KSWIFTK-SEMA-0400"],
    ]


    static let lexDescriptors: [DiagnosticDescriptor] = [
        .error("KSWIFTK-LEX-0001", "Unterminated string literal.", action: "Close string literal with matching quote"),
        .error("KSWIFTK-LEX-0002", "Unexpected character in input.", action: "Remove unexpected character"),
        .error("KSWIFTK-LEX-0003", "Invalid numeric literal."),
        .error("KSWIFTK-LEX-0004", "Unescaped line break in string literal."),
        .error("KSWIFTK-LEX-0005", "Leading zeros are not allowed in integer literals."),
        .error("KSWIFTK-LEX-0006", "Malformed number literal (overflow or bad format)."),
        .error("KSWIFTK-LEX-0007", "String template nesting exceeds the supported depth."),
        .error("KSWIFTK-LEX-0008", "Unable to run the bundled Lean lexer."),
    ]


    static let parseDescriptors: [DiagnosticDescriptor] = [
        .error("KSWIFTK-PARSE-0001", "Expected keyword in declaration."),
        .error("KSWIFTK-PARSE-0002", "Expected declaration name.", action: "Insert placeholder name"),
        .error("KSWIFTK-PARSE-0003", "Expected name in package or import path."),
        .error("KSWIFTK-PARSE-0004", "Expected expression."),
        .error("KSWIFTK-PARSE-0005", "Expected type name or alias name."),
        .error("KSWIFTK-PARSE-0006", "Unexpected token in declaration."),
        .error("KSWIFTK-PARSE-0010", "Expected closing delimiter in statement."),
        .error("KSWIFTK-PARSE-0011", "Malformed statement."),
        .error("KSWIFTK-PARSE-0012", "Expression nesting exceeds the maximum supported depth."),
        .error("KSWIFTK-PARSE-0013", "Structured syntax nesting exceeds the maximum supported depth."),
        .error("KSWIFTK-PARSE-0014", "Expected an identifier after '::'."),
        .error("KSWIFTK-PARSE-0015", "Expected ',' or ')' after call argument."),
        .error("KSWIFTK-PARSE-0016", "Expected 'catch' or 'finally' after 'try' block."),
        .error("KSWIFTK-PARSE-0017", "Imports are only allowed in the beginning of file."),
        .error("KSWIFTK-PARSE-0018", "Unexpected token after expression."),
        .error("KSWIFTK-PARSE-0019", "Unexpected '?' after declaration name."),
        .error("KSWIFTK-PARSE-0020", "Expected type after ':'."),
        .error("KSWIFTK-PARSE-0021", "A for-loop variable cannot be declared with 'val' or 'var'."),
        .error("KSWIFTK-PARSE-0022", "Expected an argument."),
        .error("KSWIFTK-PARSE-0023", "Expecting member name after '.'."),
        .error("KSWIFTK-PARSE-0024", "Unexpected token after type reference."),
        .error("KSWIFTK-PARSE-0025", "Top-level statements are only allowed in '.kts' script files."),
        .error("KSWIFTK-PARSE-0026", "Expected '}' to close block."),
        .error("KSWIFTK-PARSE-0027", "The 'else' branch must be the last branch in a 'when' expression."),
        .error("KSWIFTK-PARSE-0028", "Malformed catch parameter declaration."),
        .error("KSWIFTK-PARSE-0029", "Expecting 'val' keyword in destructuring declaration."),
        .error("KSWIFTK-PARSE-0030", "Context parameters must be named or declared anonymous with '_'."),
        .error("KSWIFTK-PARSE-0031", "Getter cannot have parameters."),
        .error("KSWIFTK-PARSE-0032", "Unable to run the bundled Lean parser."),
        .error("KSWIFTK-PARSE-TYPE-DEPTH", "Type nesting exceeds the maximum supported depth."),
    ]


    static let semaDescriptors: [DiagnosticDescriptor] = [
        .error("KSWIFTK-SEMA-0002", "No matching overload found for call."),
        .error("KSWIFTK-SEMA-0003", "Ambiguous overload resolution."),
        .error("KSWIFTK-SEMA-0004", "Non-exhaustive when expression."),
        .error("KSWIFTK-SEMA-0005", "Missing return type annotation.", action: "Add explicit return type annotation"),
        .error("KSWIFTK-SEMA-0007", "Reserved bundled stdlib annotation used outside bundled stdlib."),
        .error("KSWIFTK-SEMA-0008", "Reserved external declaration used outside bundled stdlib."),
        .error("KSWIFTK-SEMA-PLATFORM-TYPE-ANNOTATION", "Invalid bundled flexible type-parameter annotation."),
        .error("KSWIFTK-SEMA-EXTERNAL-ACCESSOR", "Invalid linked external property accessor contract."),
        .error("KSWIFTK-SEMA-0009", "Function declaration requires a body."),
        .error("KSWIFTK-SEMA-0013", "Unresolved reference in local scope."),
        .error("KSWIFTK-SEMA-0014", "Type mismatch in assignment or initialization.", action: "Add explicit type cast"),
        .error("KSWIFTK-SEMA-0018", "Cannot apply unary operator to operand type."),
        .error("KSWIFTK-SEMA-0019", "Cannot apply binary operator to operand types."),
        .error("KSWIFTK-SEMA-0021", "Duplicate declaration in scope."),
        .error("KSWIFTK-SEMA-0022", "Unresolved reference.", action: "Check spelling or add import for symbol"),
        .error("KSWIFTK-SEMA-0023", "Unresolved type reference."),
        .error("KSWIFTK-SEMA-0024", "Unresolved member function call."),
        .error("KSWIFTK-SEMA-UNRESOLVED-IMPORT", "Unresolved import path."),
        .error("KSWIFTK-SEMA-0025", "Type mismatch in argument."),
        .error("KSWIFTK-SEMA-0026", "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver."),
        .error("KSWIFTK-SEMA-0027", "Cannot import on demand from an object."),
        .error("KSWIFTK-SEMA-0031", "Null safety violation on non-nullable type."),
        .error("KSWIFTK-SEMA-0032", "Incompatible types in when-branch condition."),
        .error("KSWIFTK-SEMA-0033", "An explicit type is required on a local function value parameter."),
        .error("KSWIFTK-SEMA-0040", "Cannot access private member.", action: "Change visibility to 'internal'"),
        .error("KSWIFTK-SEMA-0041", "Cannot access protected member.", action: "Change visibility to 'public'"),
        .error("KSWIFTK-SEMA-0430", "Worker.execute requires a non-capturing job."),
        .error("KSWIFTK-SEMA-0431", "'infix' modifier is inapplicable to this function."),
        .error("KSWIFTK-SEMA-0042", "Invalid operator application."),
        .error("KSWIFTK-SEMA-0044", "Cannot access internal member of the bundled stdlib."),
        .error("KSWIFTK-SEMA-0045", "Public-API inline function cannot access a non-public-API declaration."),
        .error("KSWIFTK-SEMA-0050", "Invalid is-check target type."),
        .error("KSWIFTK-SEMA-0051", "Invalid as-cast source type."),
        .error("KSWIFTK-SEMA-0052", "Invalid as-cast target type."),
        .error("KSWIFTK-SEMA-0053", "Unsafe cast requires 'as?' form."),
        .error("KSWIFTK-SEMA-0054", "Invalid is-check on non-class type."),
        .error("KSWIFTK-SEMA-0057", "'super' cannot be a callee."),
        .error("KSWIFTK-SEMA-0058", "Cannot access 'this' before the instance has been initialized."),
        .warning("KSWIFTK-SEMA-USELESS-ANONYMOUS-VARARG", "The vararg modifier is ignored on parameters of anonymous functions."),
        .warning("KSWIFTK-SEMA-UNCHECKED-CAST", "Unchecked cast to a generic type."),
        .warning("KSWIFTK-SEMA-ERASED-TYPE", "Cannot check for instance of erased generic type; type arguments are not available at runtime."),
        .warning("KSWIFTK-SEMA-DEPRECATED", "Reference to deprecated declaration."),
        .error("KSWIFTK-SEMA-API-VERSION", "Reference to an API unavailable in the selected Kotlin API version."),
        .error("KSWIFTK-SEMA-OPT-IN", "Use of API that requires an explicit opt-in annotation."),
        .error("KSWIFTK-SEMA-ANNOTATION-TARGET", "Annotation is not applicable to this declaration target."),
        .error("KSWIFTK-SEMA-ANNOTATION-NOT-REPEATABLE", "Annotation is not repeatable."),
        .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-ARITY", "Annotation argument count does not match its constructor."),
        .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-TYPE", "Annotation argument has an incompatible type."),
        .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST", "Annotation argument is not a compile-time constant."),
        .error("KSWIFTK-SEMA-0061", "Conflicting member declaration."),
        .error("KSWIFTK-SEMA-0062", "Type parameter constraint violation."),
        .error("KSWIFTK-SEMA-0063", "Cannot extract inner type from star projection."),
        .error("KSWIFTK-SEMA-0071", "Non-exhaustive when expression (missing branches)."),
        .warning("KSWIFTK-SEMA-0072", "Redundant branch in when expression."),
        .warning("KSWIFTK-SEMA-0073", "Unreachable branch in when expression."),
        .error("KSWIFTK-SEMA-0080", "Const property not initialized with compile-time constant.", action: "Remove 'const' modifier"),
        .error("KSWIFTK-SEMA-0081", "Const property must have an initializer."),
        .error("KSWIFTK-SEMA-0082", "Const property must be of a primitive type."),
        .error("KSWIFTK-SEMA-0083", "Const val initializer must be a compile-time constant expression."),
        .error("KSWIFTK-SEMA-0084", "Invalid use in constant context."),
        .error("KSWIFTK-SEMA-0085", "Unresolved exception type in catch clause."),
        .error("KSWIFTK-SEMA-DESTRUCTURING-REDECLARATION", "Conflicting destructuring declarations."),
        .error("KSWIFTK-SEMA-0086", "Destructuring declaration requires componentN() operator."),
        .error("KSWIFTK-SEMA-0087", "Iterable element type does not support destructuring with componentN()."),
        .warning("KSWIFTK-SEMA-0096", "Unnecessary safe call on non-nullable receiver."),
        .error("KSWIFTK-SEMA-0097", "Cannot apply prefix operator to operand type."),
        .error("KSWIFTK-SEMA-0098", "Cannot apply postfix operator to operand type."),
        .error("KSWIFTK-SEMA-0101", "Property in object literal must have a type annotation or initializer."),
        .warning("KSWIFTK-SEMA-0102", "Synthetic stdlib stub duplicates a bundled Kotlin source declaration."),
        .error("KSWIFTK-SEMA-0103", "Property delegate type is missing a 'getValue' operator function."),
        .error("KSWIFTK-SEMA-0104", "Mutable property delegate type is missing a 'setValue' operator function."),
        .error("KSWIFTK-SEMA-0105", "Callable references to properties with context parameters are unsupported."),
        .warning("KSWIFTK-SEMA-TAILREC", "Function marked 'tailrec' but last expression is not a self-recursive call."),
        .error("KSWIFTK-SEMA-SUPER-CYCLE", "Cyclic supertype reference detected during nominal layout synthesis."),
        .error("KSWIFTK-SEMA-SUPER-DEPTH", "Inheritance chain exceeds the maximum supported depth."),
        .error("KSWIFTK-SEMA-SUPER-COUNT", "Nominal type count exceeds the supported maximum."),
        .error("KSWIFTK-SEMA-0171", "Diamond inheritance conflict requires explicit override.", action: "Add explicit override to resolve diamond conflict"),
        .error("KSWIFTK-SEMA-FIELD", "Unresolved member access.", action: "Check member name spelling"),
        .error("KSWIFTK-SEMA-FINAL", "Cannot override final member.", action: "Remove 'final' modifier from base declaration"),
        .error("KSWIFTK-SEMA-IMPLICIT-NOTHING-PROPERTY", "Property type 'Nothing' needs to be specified explicitly."),
        .error("KSWIFTK-SEMA-INFER", "Type inference constraint failure."),
        .error("KSWIFTK-SEMA-OVERRIDE", "Missing 'override' keyword on overriding member.", action: "Add 'override' keyword"),
        .error("KSWIFTK-SEMA-OVERRIDE-DEFAULT-ARGS", "An overriding function is not allowed to specify default values for its parameters."),
        .error("KSWIFTK-SEMA-NON-SUSPEND-OVERRIDDEN-BY-SUSPEND", "Suspend function cannot override a non-suspend function."),
        .error("KSWIFTK-SEMA-SUSPEND-OVERRIDDEN-BY-NON-SUSPEND", "Non-suspend function cannot override a suspend function."),
        .error("KSWIFTK-SEMA-OVERRIDE-NOTHING", "Member marked 'override' does not override an inherited member."),
        .error("KSWIFTK-SEMA-DATA-INHERIT", "Cannot inherit from data class.", action: "Remove inheritance from data class"),
        .error("KSWIFTK-SEMA-DATA-CTOR", "Primary constructor of data class must only have property ('val' / 'var') parameters."),
        .error("KSWIFTK-SEMA-DATA-CTOR-VARARG", "Primary constructor vararg parameters are prohibited for data classes."),
        .warning("KSWIFTK-SEMA-DATA-COPY-VISIBILITY", "Data class copy() visibility does not match a non-public primary constructor.", action: "Add '@ConsistentCopyVisibility'"),
        .error("KSWIFTK-SEMA-REIFIED", "Cannot use non-reified type parameter in reified context."),
        .error("KSWIFTK-SEMA-BOUND", "Type argument does not satisfy upper bound constraint."),
        .error("KSWIFTK-SEMA-REPEATED-BOUND", "Type parameter already has this bound."),
        .error("KSWIFTK-SEMA-0305", "Type parameter's upper bounds combine two or more mutually exclusive class types."),
        .error("KSWIFTK-SEMA-0306", "Super-call omits an argument with a default value.", action: "Specify all arguments explicitly"),
        .error("KSWIFTK-SEMA-0307", "Infix notation requires the infix modifier."),
        .error("KSWIFTK-SEMA-0308", "Suspend function can only be called from a coroutine or another suspend function."),
        .error("KSWIFTK-SEMA-0309", "Function accessed with property syntax requires invocation parentheses."),
        .error("KSWIFTK-SEMA-0310", "Restricted SequenceScope suspension requires the same receiver."),
        .error("KSWIFTK-SEMA-0311", "Returns are not allowed for functions with expression body."),
        .error("KSWIFTK-SEMA-IMPLICIT-NOTHING-RETURN", "Return type 'Nothing' needs to be specified explicitly."),
        .error("KSWIFTK-SEMA-0312", "Returns are not allowed in initializer blocks."),
        .error("KSWIFTK-SEMA-0313", "Suspend property can only be accessed from a coroutine or suspend function."),
        .warning("KSWIFTK-SEMA-PLATFORM", "Platform-typed expression used without null check; may throw NullPointerException at runtime.", action: "Add null check before use"),
        .error("KSWIFTK-SEMA-DSLMARKER", "@DslMarker restriction: implicit access to outer receiver is prohibited when an inner receiver shares the same DSL marker."),
        .error("KSWIFTK-SEMA-0400", "Modifier is not applicable to this declaration kind."),
        .error("KSWIFTK-SEMA-0401", "Modifier is not applicable inside this declaration kind."),
        .error("KSWIFTK-SEMA-0402", "Two modifiers on the same declaration are mutually incompatible."),
        .error("KSWIFTK-SEMA-0403", "const 'val' is only allowed on top level, in named objects, in companion objects or companion blocks."),
        .error("KSWIFTK-SEMA-0404", "Data class must have at least one primary constructor parameter."),
        .error("KSWIFTK-SEMA-0405", "Enum classes cannot extend classes."),
        .error("KSWIFTK-SEMA-0406", "Functional interface must have exactly one abstract function."),
        .error("KSWIFTK-SEMA-0407", "Functional interface cannot have abstract properties."),
        .error("KSWIFTK-SEMA-0408", "Anonymous initializers in interfaces are prohibited."),
        .error("KSWIFTK-SEMA-0409", "Interfaces cannot have constructors."),
        .error("KSWIFTK-SEMA-0410", "actual declaration has no corresponding expected declaration."),
        .error("KSWIFTK-SEMA-0411", "Invalid type of annotation member."),
        .error("KSWIFTK-SEMA-0412", "There is a cycle in the delegation calls chain."),
        .error("KSWIFTK-SEMA-0413", "Catch parameter type is not a subtype of Throwable."),
        .error("KSWIFTK-SEMA-0414", "Throw operand type is not a subtype of Throwable."),
        .error("KSWIFTK-SEMA-0415", "Check for instance is always 'false' because the types are incompatible."),
        .error("KSWIFTK-SEMA-0416", "'operator' modifier is not applicable: illegal function name."),
        .error("KSWIFTK-SEMA-0417", "Constructors are not allowed for objects."),
        .error("KSWIFTK-SEMA-0418", "'lateinit' modifier is allowed only on mutable properties."),
        .error("KSWIFTK-SEMA-0419", "Members are prohibited in annotation classes."),
        .error("KSWIFTK-SEMA-0420", "Value class can be only final."),
        .error("KSWIFTK-SEMA-0421", "'val' keyword is missing in annotation parameter."),
        .error("KSWIFTK-SEMA-0422", "Value class cannot be local or inner."),
        .error("KSWIFTK-SEMA-0423", "Value class primary constructor must only have final read-only ('val') property parameters."),
        .error("KSWIFTK-SEMA-0424", "Property must be initialized or be abstract."),
        .error("KSWIFTK-SEMA-0425", "Extension property must have accessors or be abstract."),
        .error("KSWIFTK-SEMA-EXTENSION-PROPERTY-INITIALIZER", "Extension property cannot be initialized because it has no backing field."),
        .error("KSWIFTK-SEMA-0426", "Function is declared without a body where a body is required."),
        .error("KSWIFTK-SEMA-0427", "An annotation parameter cannot be 'var'."),
        .error("KSWIFTK-SEMA-0428", "Abstract members in interfaces cannot be private."),
        .error("KSWIFTK-SEMA-0429", "Declaration kind cannot be local."),
        .error("KSWIFTK-SEMA-0432", "Operator convention call requires the 'operator' modifier on the convention function."),
        .error("KSWIFTK-SEMA-0433", "Lambda parameter count does not match the expected function type."),
        .error("KSWIFTK-SEMA-0434", "'if' used as an expression must have an 'else' branch."),
        .error("KSWIFTK-SEMA-0435", "A declaration can have only one companion object."),
        .error("KSWIFTK-SEMA-0436", "Conflicting type parameter declarations."),
        .error("KSWIFTK-SEMA-0438", "An interface cannot extend a class."),
        .error("KSWIFTK-SEMA-OPERATOR-RESULT-TYPE", "Operator modifier is not applicable to a function with this return type."),
        .error("KSWIFTK-SEMA-0439", "An inner-class supertype requires a receiver of the containing class."),
        .error("KSWIFTK-SEMA-OPERATOR-EQUALS-OVERRIDE", "Equality operator must override 'equals()' in Any."),
        .error("KSWIFTK-SEMA-0440", "An enclosing this of a non-inner class cannot back an inner-class supertype."),
        .error("KSWIFTK-SEMA-0441", "Multiple vararg parameters are prohibited."),
        .error("KSWIFTK-SEMA-FORBIDDEN-VARARG-TYPE", "Prohibited vararg parameter type."),
        .error("KSWIFTK-SEMA-0442", "Generated data class componentN() conflicts with a supertype member."),
        .error("KSWIFTK-SEMA-ANONYMOUS-DEFAULT-VALUE", "Anonymous functions cannot specify default values for their parameters."),
        .error("KSWIFTK-SEMA-0443", "Variance annotations are only allowed for type parameters of classes and interfaces."),
        .error("KSWIFTK-SEMA-0444", "'val' and 'var' parameters are only allowed in primary constructors."),
        .error("KSWIFTK-SEMA-0445", "Type constraints are not allowed when no type parameters are declared."),
        .error("KSWIFTK-SEMA-0446", "A data class componentN() conflicts with a user-declared member."),
        .error("KSWIFTK-SEMA-0447", "A comma-separated list of conditions in a when branch cannot have a guard."),
        .error("KSWIFTK-SEMA-0448", "When branch guards are only allowed in 'when' with a subject."),
        .error("KSWIFTK-SEMA-0449", "Illegal usage of an inline function parameter that is not 'noinline'."),
        .error("KSWIFTK-SEMA-0450", "An inline parameter cannot be inlined in a context where non-local returns are not allowed."),
        .error("KSWIFTK-SEMA-ILLEGAL-INLINE-PARAMETER-MODIFIER", "Modifier is only allowed for function parameters of an inline function."),
        .error("KSWIFTK-SEMA-0451", "Declaration kind is prohibited here."),
        .error("KSWIFTK-SEMA-0448", "Modifier is repeated."),
        .error("KSWIFTK-SEMA-0449", "Modifier is only allowed for function parameters of an inline function."),
        .error("KSWIFTK-SEMA-0450", "Primary constructor properties cannot be abstract."),
        .error("KSWIFTK-SEMA-0451", "'expect' declaration cannot be private."),
        .error("KSWIFTK-SEMA-0452", "'expect' declaration cannot have a body."),
        .error("KSWIFTK-SEMA-0453", "'expect' property cannot have an initializer."),
        .error("KSWIFTK-SEMA-0454", "'expect' property cannot be delegated."),
        .error("KSWIFTK-SEMA-0455", "One of the overloads of operator 'of' must have a single 'vararg' parameter."),
        .error("KSWIFTK-SEMA-0460", "implementation by delegation in 'expect' classes is prohibited."),
        .error("KSWIFTK-SEMA-0461", "delegation cannot be used in interfaces."),
        .error("KSWIFTK-SEMA-0456", "'expect' class constructor cannot have a property parameter."),
        .error("KSWIFTK-SEMA-0457", "'expect' classes cannot initialize supertypes."),
        .error("KSWIFTK-SEMA-0458", "'expect' enum class cannot have a constructor."),
        .error("KSWIFTK-SEMA-0459", "'expect' enum entry cannot have a body."),
        .error("KSWIFTK-SEMA-0466", "Incompatible types in when branch condition."),
        .error("KSWIFTK-SEMA-0467", "Condition type mismatch: expected Boolean."),
        .error("KSWIFTK-SEMA-0468", "Initializer type mismatch."),
        .error("KSWIFTK-SEMA-0469", "Return type mismatch."),
        .error("KSWIFTK-SEMA-0470", "Assignment type mismatch."),
        .error("KSWIFTK-SEMA-0471", "Equality operator cannot be applied to incompatible types."),
        .error("KSWIFTK-SEMA-0472", "Identity equality is prohibited between these types."),
        .error("KSWIFTK-SEMA-0473", "Argument type mismatch."),
        .error("KSWIFTK-SEMA-0476", "getter visibility must be the same as property visibility."),
        .error("KSWIFTK-SEMA-0477", "setter visibility cannot be more permissive than property visibility."),
        .error("KSWIFTK-SEMA-0478", "An override cannot weaken the overridden member or accessor's visibility."),
        .error("KSWIFTK-SEMA-0479", "An override cannot change the overridden member or accessor's visibility."),
        .error("KSWIFTK-SEMA-0480", "No value passed for a required parameter."),
        .error("KSWIFTK-SEMA-0474", "supertype initialization is impossible without a primary constructor."),
        .error("KSWIFTK-SEMA-0475", "'expect' classes cannot initialize supertypes."),
        .error("KSWIFTK-SEMA-0481", "this type does not have a constructor."),
        .error("KSWIFTK-SEMA-0482", "interfaces cannot initialize supertypes."),
    ]


    static let typeDescriptors: [DiagnosticDescriptor] = [
        .error("KSWIFTK-TYPE-0002", "Duplicate function parameter name."),
        .error("KSWIFTK-TYPE-0003", "Unresolved type in declaration."),
    ]


    static let libDescriptors: [DiagnosticDescriptor] = [
        .warning("KSWIFTK-LIB-0001", "Library metadata format version mismatch."),
        .warning("KSWIFTK-LIB-0002", "Inline function body not available from library."),
        .warning("KSWIFTK-LIB-0003", "Library layout field not found."),
        .warning("KSWIFTK-LIB-0004", "Library layout size mismatch."),
        .warning("KSWIFTK-LIB-0005", "Library layout hint ignored."),
        .warning("KSWIFTK-LIB-0007", "Imported library symbol not resolved."),
        .error("KSWIFTK-LIB-0010", "Library discovery: unresolvable import."),
        .error("KSWIFTK-LIB-0011", "Library discovery: module not found."),
        .error("KSWIFTK-LIB-0012", "Library discovery: metadata parse failure."),
        .error("KSWIFTK-LIB-0013", "Library discovery: symbol conflict."),
        .warning("KSWIFTK-LIB-0014", "Library discovery: partial metadata."),
        .error("KSWIFTK-LIB-0015", "Library search path not found."),
        .warning("KSWIFTK-LIB-0016", "Library discovery: search path warning."),
        .error("KSWIFTK-LIB-0025", "Kotlin .klib container is unreadable."),
        .error("KSWIFTK-LIB-0026", "Kotlin .klib manifest is missing or invalid."),
        .error("KSWIFTK-LIB-0027", "Kotlin .klib version is unsupported."),
        .warning("KSWIFTK-LIB-0028", "Kotlin .klib recognized; declaration import pending."),
        .warning("KSWIFTK-LIB-0029", "Kotlin .klib body contains unsupported serialized IR."),
        .warning("KSWIFTK-LIB-0030", "Kotlin .klib dependency missing from the library search path."),
        .warning("KSWIFTK-LIB-0031", "Duplicate library declaration ignored; first on the search path wins."),
        .error("KSWIFTK-LIB-0035", "Stdlib artifact was built for a different --profile than this compilation uses."),
        .error("KSWIFTK-LIB-0036", "Import refers to a stdlib package excluded from the minimal profile."),
        .error("KSWIFTK-LIB-0037", "Unsupported inline KIR artifact format."),
        .error("KSWIFTK-LIB-0032", "A deferred inline body could not be registered into the stdlib Sema snapshot."),
        .error("KSWIFTK-LIB-0040", "Incompatible inherited vtable layout between project libraries; rebuild the dependent library."),
    ]


    static let kirDescriptors: [DiagnosticDescriptor] = [
        .warning("KSWIFTK-KIR-0001", "KIR generation encountered unsupported construct."),
        .error("KSWIFTK-KIR-PROPERTY-TOKEN", "External property getter requires an instantiated type argument token."),
        .error("KSWIFTK-KIR-0002", "emitDelegateInit called for a property without a delegate expression."),
        .error("KSWIFTK-KIR-0003", "KIR verifier detected a malformed function body."),
    ]


    static let coroDescriptors: [DiagnosticDescriptor] = [
        .error("KSWIFTK-CORO-0001", "Suspend function call outside coroutine context."),
        .error("KSWIFTK-CORO-0002", "Invalid coroutine state transition."),
        .error("KSWIFTK-CORO-0003", "Coroutine lowering failure."),
    ]


    static let inlDescriptors: [DiagnosticDescriptor] = [
        .error("KSWIFTK-INL-0001", "Mandatory inline expansion left an unexpanded call to a bodyless callee."),
    ]


    static let backendDescriptors: [DiagnosticDescriptor] = [
        .error("KSWIFTK-BACKEND-1006", "LLVM backend emission failure."),
        .error("KSWIFTK-BACKEND-1007", "LLVM backend bindings unavailable."),
    ]


    static let linkDescriptors: [DiagnosticDescriptor] = [
        .error("KSWIFTK-LINK-0001", "Linker invocation failed."),
        .error("KSWIFTK-LINK-0002", "Link input not available."),
        .error("KSWIFTK-LINK-0004", "Generated object file missing before link."),
    ]


    static let pipelineDescriptors: [DiagnosticDescriptor] = [
        .error("KSWIFTK-PIPELINE-0001", "Compiler pipeline failed while loading input sources."),
        .error("KSWIFTK-PIPELINE-0002", "Compiler pipeline received invalid intermediate state."),
        .error("KSWIFTK-PIPELINE-0003", "Compiler pipeline could not produce requested output."),
        .error("KSWIFTK-PIPELINE-0004", "Codegen phase failed to emit requested artifacts."),
        .error("KSWIFTK-PIPELINE-0005", "Per-file diagnostic limit reached; further diagnostics were suppressed."),
    ]


    static let iceDescriptors: [DiagnosticDescriptor] = [
        .error("KSWIFTK-ICE-0001", "Internal compiler error."),
    ]


    static let sourceDescriptors: [DiagnosticDescriptor] = [
        .error("KSWIFTK-SOURCE-0001", "No input files were specified."),
        .error("KSWIFTK-SOURCE-0002", "Cannot read input file."),
        .error("KSWIFTK-SOURCE-0101", "Bundled stdlib resource directory is missing."),
        .error("KSWIFTK-SOURCE-0102", "Failed to read bundled stdlib source."),
    ]


    static let allDescriptors: [DiagnosticDescriptor] =
        lexDescriptors
            + parseDescriptors
            + semaDescriptors
            + typeDescriptors
            + libDescriptors
            + kirDescriptors
            + inlDescriptors
            + coroDescriptors
            + backendDescriptors
            + linkDescriptors
            + pipelineDescriptors
            + iceDescriptors
            + sourceDescriptors
}
