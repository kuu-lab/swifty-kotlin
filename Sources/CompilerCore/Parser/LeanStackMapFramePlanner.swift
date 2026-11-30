public enum LeanStackMapFramePlanner {
    public static func frames(_ pcs: [UInt64]) -> [(pc: Int, delta: Int)]? {
        LeanParser.stackMapFrames(Array(Set(pcs)))
    }
}
