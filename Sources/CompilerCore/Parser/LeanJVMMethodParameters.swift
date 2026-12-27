package enum LeanJVMMethodParameters {
    package enum Failure: Error {
        case countOverflow
        case unavailable
    }

    /// Project scalar fields without importing backend IR or copying parameter rows.
    package static func encode<Parameter>(
        _ parameters: [Parameter],
        name: (Parameter) -> String,
        access: (Parameter) -> UInt16,
        internName: (String) throws -> UInt16
    ) throws -> [UInt8] {
        var nameBytes: [UInt8] = []
        for parameter in parameters {
            // 0xff cannot occur in UTF-8, even when the name contains U+0000.
            nameBytes.append(contentsOf: name(parameter).utf8)
            nameBytes.append(0xff)
        }
        guard let plan = LeanParser.runScan(
            JVMMethodParameterNamesInput(bytes: nameBytes),
            capacityBoost: parameters.count
        ) else {
            throw Failure.unavailable
        }
        guard plan.fits else { throw Failure.countOverflow }
        guard plan.validity.count == parameters.count else { throw Failure.unavailable }

        let pairs = try zip(parameters, plan.validity).map { parameter, valid in
            let index = valid == 1 ? try internName(name(parameter)) : 0
            return UInt64(index) << 16 | UInt64(access(parameter))
        }
        guard let result = LeanParser.runScan(
            JVMMethodParameterEncodingInput(pairs: pairs),
            capacityBoost: 3 * pairs.count
        ), !result.bytes.isEmpty else {
            throw Failure.unavailable
        }
        return result.bytes.map { UInt8($0) }
    }
}
