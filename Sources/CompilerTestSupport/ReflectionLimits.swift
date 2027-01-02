import CompilerCore

public protocol OpaqueInTestFailures: CustomReflectable, CustomDebugStringConvertible {}

extension OpaqueInTestFailures {
    public var customMirror: Mirror {
        Mirror(self, children: [Mirror.Child]())
    }

    public var debugDescription: String {
        "\(Self.self)"
    }
}

extension ASTArena: OpaqueInTestFailures {}
extension ASTModule: OpaqueInTestFailures {}
extension BindingTable: OpaqueInTestFailures {}
extension CompilationContext: OpaqueInTestFailures {}
extension DiagnosticEngine: OpaqueInTestFailures {}
extension KIRArena: OpaqueInTestFailures {}
extension KIRModule: OpaqueInTestFailures {}
extension SemaModule: OpaqueInTestFailures {}
extension SourceManager: OpaqueInTestFailures {}
extension StringInterner: OpaqueInTestFailures {}
extension SymbolTable: OpaqueInTestFailures {}
extension TypeSystem: OpaqueInTestFailures {}
