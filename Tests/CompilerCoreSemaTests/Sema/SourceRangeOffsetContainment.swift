@testable import CompilerCore

extension SourceRange {
    func contains(_ offset: Int) -> Bool {
        start.offset <= offset && offset < end.offset
    }
}
