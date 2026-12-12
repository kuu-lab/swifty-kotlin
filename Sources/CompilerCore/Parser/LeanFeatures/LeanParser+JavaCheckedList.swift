extension LeanParser {
    private struct JavaCheckedListProjection {
        let liftArguments: (Int) -> [TypeArg]?
        var lastProjection: (index: Int, arguments: [TypeArg])?
    }

    private typealias JavaCheckedListArity = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt64
    private typealias JavaCheckedListSearch = @convention(c) (
        UnsafePointer<UInt64>, Int, UnsafeMutableRawPointer, JavaCheckedListArity
    ) -> UInt64

    private static let javaCheckedListEntry = featureSymbol(
        "kswiftk_lean_parser_java_checked_list", as: JavaCheckedListSearch.self
    )

    private static let javaCheckedListArity: JavaCheckedListArity = { pointer, index in
        let projection = pointer.assumingMemoryBound(to: JavaCheckedListProjection.self)
        guard let arguments = projection.pointee.liftArguments(index) else { return 0 }
        projection.pointee.lastProjection = (index, arguments)
        return UInt64(arguments.count)
    }

    static func javaCheckedListArguments(_ input: [UInt64], liftArguments: (Int) -> [TypeArg]?) -> [TypeArg]? {
        guard let entry = javaCheckedListEntry else {
            preconditionFailure("Lean Java checkedList argument selection is unavailable")
        }
        return withoutActuallyEscaping(liftArguments) { liftArguments in
            var projection = JavaCheckedListProjection(liftArguments: liftArguments)
            let result = withUnsafeMutablePointer(to: &projection) { pointer in
                input.withUnsafeBufferPointer { input in
                    entry(input.baseAddress!, input.count, pointer, javaCheckedListArity)
                }
            }
            if result == 0 { return nil }
            guard let selected = projection.lastProjection, result == UInt64(selected.index) + 1 else {
                preconditionFailure("Lean Java checkedList argument selection returned an invalid result")
            }
            return selected.arguments
        }
    }
}
