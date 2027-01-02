import CompilerSyntaxModel

/// Owns JVM grammar validation of user source files. Core supplies lexer
/// services and a diagnostic sink without selecting or stepping the grammar.
package enum JVMSourceValidation {
    package static let phaseName = "JVMSourceValidation"

    package static func run(
        files: [(FileID, [Token])], services: JVMSourceGrammar.Services,
        isUserSource: (FileID) -> Bool,
        reportError: (String, String, SourceRange) -> Void
    ) {
        for file in files.filter({ isUserSource($0.0) }).sorted(by: { $0.0.rawValue < $1.0.rawValue }) {
            var grammar = JVMSourceGrammar(tokens: file.1, services: services)
            do { try grammar.file() }
            catch {
                reportError("KSWIFTK-JVM-0001", "Unsupported or invalid syntax in JVM M11 source.", grammar.currentRange)
            }
        }
    }
}
