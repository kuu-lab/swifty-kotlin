package enum LeanJVMMethodParameters {
    package enum Failure: Error {
        case countOverflow
        case unavailable
    }

    package static func encode(
        _ parameters: [JVMMethodParameter],
        internName: (String) throws -> UInt16
    ) throws -> [UInt8] {
        var nameBytes: [UInt8] = []
        for parameter in parameters {
            // 0xff cannot occur in UTF-8, even when the name contains U+0000.
            nameBytes.append(contentsOf: parameter.name.utf8)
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
            let index = valid == 1 ? try internName(parameter.name) : 0
            return UInt64(index) << 16 | UInt64(parameter.access)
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
