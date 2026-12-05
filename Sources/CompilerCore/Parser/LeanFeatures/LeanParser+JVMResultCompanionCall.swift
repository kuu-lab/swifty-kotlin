import Foundation

extension LeanParser {
    static func jvmResultCompanionCallDecision(
        ownerName: String,
        calleeName: String,
        isResolved: Bool,
        isUserDeclaration: Bool,
        argumentCount: UInt64,
        stdlibOnly: Bool
    ) -> JVMResultCompanionCallResult? {
        let names = Array(ownerName.utf8) + [0] + Array(calleeName.utf8)
        return runScan(JVMResultCompanionCallInput(
            names: names,
            isResolved: isResolved,
            isUserDeclaration: isUserDeclaration,
            argumentCount: argumentCount,
            stdlibOnly: stdlibOnly
        ))
    }
}
