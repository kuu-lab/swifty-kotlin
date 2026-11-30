public enum LeanGCRootFramePlanner {
    public static func slots(
        parameterIndices: [Int],
        expressionIDs: [Int32]
    ) -> (parameterSlots: [Int], expressionSlots: [Int])? {
        LeanParser.gcRootFrameSlots(parameterIndices: parameterIndices, expressionIDs: expressionIDs)
    }
}
