@testable import CompilerCore
import Testing

@Suite struct JVMScalarConstantLeanMigrationTests {
    enum LegacyForm: Equatable {
        case int32, long64, float32, double64
    }

    struct LegacyPlan: Equatable {
        let form: LegacyForm
        let type: JVMValueType
        let bits: UInt64
    }

    // The pre-migration selection, kept bit exact: same companion stripping,
    // origin rule, member order, truncation and sign extension as the former
    // Swift implementation, with the emitted constant reduced to its bit
    // pattern in emission width.
    private static func legacyPlan(components: [String], member: String, nonUserOrigin: Bool) -> LegacyPlan? {
        var fqName = components
        if fqName.last == "Companion" { fqName.removeLast() }
        if fqName == ["java", "lang", "Math"], nonUserOrigin {
            switch member {
            case "PI": return LegacyPlan(form: .double64, type: .double, bits: Double.pi.bitPattern)
            case "E": return LegacyPlan(form: .double64, type: .double, bits: (2.718281828459045 as Double).bitPattern)
            default: return nil
            }
        }
        guard fqName.count == 2, fqName[0] == "kotlin",
              let primitive = [PrimitiveType.char, .byte, .short, .uint, .ulong, .ubyte, .ushort, .int, .long, .float, .double]
                .first(where: { $0.kotlinName == fqName[1] }) else { return nil }
        let type = JVMValueType.primitive(primitive)
        let bits = [.byte, .ubyte].contains(type) ? 8 : ([.char, .short, .ushort].contains(type) ? 16 : (type.width == 2 ? 64 : 32))
        if member == "SIZE_BITS" || member == "SIZE_BYTES" {
            return LegacyPlan(form: .int32, type: .int, bits: UInt64(member == "SIZE_BITS" ? bits : bits / 8))
        }
        if type == .float || type == .double {
            let number: Double
            switch member {
            case "NaN": number = .nan
            case "POSITIVE_INFINITY": number = .infinity
            case "NEGATIVE_INFINITY": number = -.infinity
            case "MIN_VALUE": number = type == .float ? Double(Float.leastNonzeroMagnitude) : Double.leastNonzeroMagnitude
            case "MAX_VALUE": number = type == .float ? Double(Float.greatestFiniteMagnitude) : Double.greatestFiniteMagnitude
            default: return nil
            }
            if type == .float {
                return LegacyPlan(form: .float32, type: type, bits: UInt64(Float(number).bitPattern))
            }
            return LegacyPlan(form: .double64, type: type, bits: number.bitPattern)
        }
        let surrogates: [String: Int32] = [
            "MIN_HIGH_SURROGATE": 0xD800, "MAX_HIGH_SURROGATE": 0xDBFF,
            "MIN_LOW_SURROGATE": 0xDC00, "MAX_LOW_SURROGATE": 0xDFFF,
            "MIN_SURROGATE": 0xD800, "MAX_SURROGATE": 0xDFFF,
        ]
        if type == .char, let surrogate = surrogates[member] {
            return LegacyPlan(form: .int32, type: type, bits: UInt64(UInt32(bitPattern: surrogate)))
        }
        guard member == "MIN_VALUE" || member == "MAX_VALUE" else { return nil }
        let minimum = member == "MIN_VALUE"
        let unsigned = type.unsignedName != nil || type == .char
        let number: Int64
        if unsigned { number = minimum ? 0 : (bits == 64 ? -1 : Int64((UInt64(1) << bits) - 1)) } else if bits == 64 { number = minimum ? Int64.min : Int64.max } else { number = minimum ? -(Int64(1) << (bits - 1)) : (Int64(1) << (bits - 1)) - 1 }
        if type.width == 2 { return LegacyPlan(form: .long64, type: type, bits: UInt64(bitPattern: number)) }
        let raw = type == .ubyte
            ? Int32(Int8(truncatingIfNeeded: number))
            : (type == .ushort ? Int32(Int16(truncatingIfNeeded: number)) : Int32(truncatingIfNeeded: number))
        return LegacyPlan(form: .int32, type: type, bits: UInt64(UInt32(bitPattern: raw)))
    }

    private static func leanPlan(components: [String], member: String, nonUserOrigin: Bool) throws -> LegacyPlan? {
        switch LeanJVMScalarConstant.plan(components: components, member: member, nonUserOrigin: nonUserOrigin) {
        case let .failure(error):
            Issue.record("Lean scalar constant planner unavailable: \(error)")
            return nil
        case let .success(plan):
            guard let plan else { return nil }
            let form: LegacyForm = switch plan.form {
            case .int32: .int32
            case .long64: .long64
            case .float32: .float32
            case .double64: .double64
            }
            return LegacyPlan(form: form, type: plan.type, bits: plan.bits)
        }
    }

    private static let primitiveNames = ["Char", "Byte", "Short", "UInt", "ULong", "UByte", "UShort", "Int", "Long", "Float", "Double"]

    private static let members = [
        "SIZE_BITS", "SIZE_BYTES", "NaN", "POSITIVE_INFINITY", "NEGATIVE_INFINITY",
        "MIN_VALUE", "MAX_VALUE", "MIN_HIGH_SURROGATE", "MAX_HIGH_SURROGATE",
        "MIN_LOW_SURROGATE", "MAX_LOW_SURROGATE", "MIN_SURROGATE", "MAX_SURROGATE",
        "PI", "E", "UNKNOWN", "max_value", "Max_Value", "MAX_VALUE ", "", "SIZE", "INFINITY", "MIN", "pi",
    ]

    private static var receiverShapes: [[String]] {
        var shapes: [[String]] = []
        for name in primitiveNames {
            shapes.append(["kotlin", name])
            shapes.append(["kotlin", name, "Companion"])
        }
        shapes.append(contentsOf: [
            ["java", "lang", "Math"], ["java", "lang", "Math", "Companion"],
            ["kotlin"], [], ["Companion"], ["Kotlin", "Int"], ["kotlin", "int"],
            ["foo", "Int"], ["kotlin", "Int", "Extra"], ["kotlin", "Int", "Companion", "Companion"],
            ["kotlin", "Boolean"], ["kotlin", "String"], ["kotlin", "Integer"],
            ["java", "lang"], ["kotlin", "UInt", "Companion", "Extra"],
        ])
        return shapes
    }

    @Test func matchesLegacyDecisionMatrix() throws {
        var comparisons = 0
        var mismatches: [String] = []
        for components in Self.receiverShapes {
            for member in Self.members {
                for origin in [false, true] {
                    let expected = Self.legacyPlan(components: components, member: member, nonUserOrigin: origin)
                    let actual = try Self.leanPlan(components: components, member: member, nonUserOrigin: origin)
                    comparisons += 1
                    if actual != expected {
                        mismatches.append("\(components) \(member) origin=\(origin): lean=\(String(describing: actual)) legacy=\(String(describing: expected))")
                    }
                }
            }
        }
        #expect(comparisons > 1400)
        #expect(mismatches.isEmpty, "\(mismatches.prefix(8))")
    }

    @Test func pinsExactBoundaryBitPatterns() throws {
        let cases: [(components: [String], member: String, bits: UInt64)] = [
            (["kotlin", "Byte"], "MIN_VALUE", 0xFFFFFF80),
            (["kotlin", "Byte"], "MAX_VALUE", 0x7F),
            (["kotlin", "Short"], "MIN_VALUE", 0xFFFF8000),
            (["kotlin", "Short"], "MAX_VALUE", 0x7FFF),
            (["kotlin", "Int"], "MIN_VALUE", 0x80000000),
            (["kotlin", "Int"], "MAX_VALUE", 0x7FFF_FFFF),
            (["kotlin", "Long"], "MIN_VALUE", 0x8000_0000_0000_0000),
            (["kotlin", "Long"], "MAX_VALUE", 0x7FFF_FFFF_FFFF_FFFF),
            (["kotlin", "UByte"], "MAX_VALUE", 0xFFFF_FFFF),
            (["kotlin", "UShort"], "MAX_VALUE", 0xFFFF_FFFF),
            (["kotlin", "UInt"], "MAX_VALUE", 0xFFFF_FFFF),
            (["kotlin", "ULong"], "MAX_VALUE", 0xFFFF_FFFF_FFFF_FFFF),
            (["kotlin", "Char"], "MIN_VALUE", 0),
            (["kotlin", "Char"], "MAX_VALUE", 0xFFFF),
        ]
        for (components, member, bits) in cases {
            let plan = try Self.leanPlan(components: components, member: member, nonUserOrigin: false)
            #expect(plan?.bits == bits, "\(components) \(member)")
        }
    }
}
