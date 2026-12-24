public protocol RawInt32ID: Hashable, Sendable, Codable {
    var rawValue: Int32 { get }
    init(rawValue: Int32)
}

extension RawInt32ID {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(Int32.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
