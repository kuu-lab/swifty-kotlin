package struct KlibFunctionTypeShape {
    package let arity: Int
    package let isSuspend: Bool

    package init?(classifierName: String) {
        guard let shape = LeanParser.klibFunctionTypeShape(classifierName) else { return nil }
        self.arity = shape.arity
        self.isSuspend = shape.isSuspend
    }
}
