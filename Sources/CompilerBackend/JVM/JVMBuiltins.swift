import Foundation
import CompilerCore

enum JVMBuiltins {
    private final class Fragment {
        typealias Proto = JVMMetadata.Proto
        let package: String
        var strings: [String] = []
        struct Name: Equatable { let parent: Int; let short: Int; let kind: Int }
        var names: [Name] = []
        var classes: [Data] = []
        init(_ package: String) { self.package = package; _ = qualified(package, kind: 1) }
        func index(_ name: String) -> Int {
            if let i = strings.firstIndex(of: name) { return i }
            strings.append(name); return strings.count - 1
        }
        func qualified(_ name: String, kind: Int = 0) -> Int {
            var parts = name.split(separator: "/").map(String.init)
            let classifier = kind == 0 ? parts.removeLast().split(separator: ".").map(String.init) : []
            let packageCount = parts.count
            parts.append(contentsOf: classifier)
            var parent = -1
            for (i, part) in parts.enumerated() {
                let item = Name(parent: parent, short: index(part), kind: i < packageCount ? 1 : 0)
                if let existing = names.firstIndex(of: item) { parent = existing }
                else { names.append(item); parent = names.count - 1 }
            }
            return parent
        }
        func type(_ name: String, _ arguments: [Data] = [], nullable: Bool = false, outArguments: Set<Int> = []) -> Data {
            var p = Proto(); p.int(6, qualified(name)); if nullable { p.int(3, 1) }
            for (index, argument) in arguments.enumerated() { var a = Proto(); a.int(1, outArguments.contains(index) ? 1 : 2); a.data(2, argument); p.data(2, a.bytes) }
            return p.bytes
        }
        func parameterType(_ id: Int, nullable: Bool = false) -> Data {
            var p = Proto(); p.int(7, id); if nullable { p.int(3, 1) }; return p.bytes
        }
        func function(_ name: String, _ result: Data, _ parameters: [(String, Data)] = [], flags: Int = 38) -> Data {
            var p = Proto(); p.int(9, flags); p.int(2, index(name)); p.data(3, result)
            for (name, type) in parameters { var a = Proto(); a.int(2, index(name)); a.data(3, type); p.data(6, a.bytes) }
            return p.bytes
        }
        func property(_ name: String, _ type: Data, flags: Int = 550, getterFlags: Int = 38) -> Data {
            var p = Proto(); p.int(11, flags); p.int(2, index(name)); p.data(3, type); p.int(7, getterFlags); return p.bytes
        }
        /// Encode the existing producer's const field, not a second table of
        /// numeric limits. These are the Kotlin built-ins property/constant
        /// schema flags (public final const, getter, compile-time value).
        func companionConstant(_ property: JVMProperty) throws -> Data {
            guard let field = property.field, let constant = field.constantValue else {
                throw JVMEmissionError.limit("Missing JVM primitive companion constant: " + property.name)
            }
            var value = Proto()
            let name: String
            switch (field.type.descriptor, constant) {
            case ("B", let .int(n)): name = "Byte"; value.int(1, 0); value.sint(2, Int64(n))
            case ("C", let .int(n)): name = "Char"; value.int(1, 1); value.sint(2, Int64(n))
            case ("S", let .int(n)): name = "Short"; value.int(1, 2); value.sint(2, Int64(n))
            case ("I", let .int(n)): name = "Int"; value.int(1, 3); value.sint(2, Int64(n))
            case ("J", let .long(n)): name = "Long"; value.int(1, 4); value.sint(2, n)
            case ("F", let .float(n)): name = "Float"; value.int(1, 5); value.fixed32(3, n.bitPattern)
            case ("D", let .double(n)): name = "Double"; value.int(1, 6); value.fixed64(4, n.bitPattern)
            case ("Z", let .boolean(n)): name = "Boolean"; value.int(1, 7); value.sint(2, n ? 1 : 0)
            case ("Ljava/lang/String;", let .string(n)): name = "String"; value.int(1, 8); value.int(5, index(n))
            default:
                throw JVMEmissionError.limit("Unsupported JVM primitive companion constant: " + property.name)
            }
            var p = Proto()
            p.int(11, 141830)
            p.int(2, index(property.name))
            p.data(3, type("kotlin/" + name))
            // BuiltInsProtoBuf.compileTimeValue.
            p.data(151, value.bytes)
            return p.bytes
        }

        func declaration(_ name: String, flags: Int = 6, parameters: [(String, Int)] = [], parameterBounds: [Int: Data] = [:], supertypes: [Data] = [], functions: [Data] = [], properties: [Data] = [], constructor: [(String, Data)]? = nil, secondaryConstructors: [[(String, Data)]] = [], nestedClasses: [String] = [], companion: String? = nil) {
            var p = Proto(); p.int(1, flags); p.int(3, qualified(name))
            if let companion { p.int(4, index(companion)) }
            for (i, pair) in parameters.enumerated() {
                var t = Proto(); t.int(1, i); t.int(2, index(pair.0)); t.int(4, pair.1); t.data(5, parameterBounds[i] ?? type("kotlin/Any", nullable: true)); p.data(5, t.bytes)
            }
            for type in supertypes { p.data(6, type) }
            for nestedClass in nestedClasses { p.int(7, index(nestedClass)) }
            let constructors = (constructor.map { [(6, $0)] } ?? []) + secondaryConstructors.map { (22, $0) }
            for (flags, constructor) in constructors {
                var c = Proto(); c.int(1, flags)
                for (name, type) in constructor {
                    var parameter = Proto()
                    parameter.int(2, index(name))
                    parameter.data(3, type)
                    c.data(2, parameter.bytes)
                }
                p.data(8, c.bytes)
            }
            for function in functions { p.data(9, function) }
            for property in properties { p.data(10, property) }
            classes.append(p.bytes)
        }
        func emit() -> Data {
            let packageIndex = qualified(package, kind: 1)
            var table = Proto(); for s in strings { table.string(1, s) }
            var qualifiedNames = Proto()
            for name in names {
                var n = Proto(); n.int(2, name.short); n.int(3, name.kind)
                if name.parent >= 0 { n.int(1, name.parent) }; qualifiedNames.data(1, n.bytes)
            }
            var p = Proto(); p.int(151, packageIndex)
            var fragment = Proto(); fragment.data(1, table.bytes); fragment.data(2, qualifiedNames.bytes); fragment.data(3, p.bytes)
            for declaration in classes { fragment.data(4, declaration) }
            var header = JVMBytes(); for v: UInt32 in [3, 1, 0, 7] { header.u4(v) }
            header.data.append(fragment.bytes); return header.data
        }
    }

    static func resources(for program: JVMProgram) throws -> [(String, Data)] {
        let root = Fragment("kotlin")
        // The producer compiles these objects from PrimitiveCompanionObjects.kt.
        // Expose their existing, evaluated public const fields through the
        // Kotlin built-in companion class identities used by an external compiler.
        func companion(_ name: String) throws -> String? {
            guard let source = program.classes.first(where: {
                $0.name == "kotlin/jvm/internal/" + name + "CompanionObject"
            }) else { return nil }
            let constants = source.properties.filter {
                $0.modifiers.contains(.public) && $0.modifiers.contains(.const)
            }
            root.declaration("kotlin/" + name + ".Companion", flags: 390,
                             supertypes: [root.type("kotlin/Any")],
                             properties: try constants.map(root.companionConstant))
            return "Companion"
        }
        let any = root.type("kotlin/Any"), int = root.type("kotlin/Int"), boolean = root.type("kotlin/Boolean")
        root.declaration("kotlin/Any", flags: 22, functions: [root.function("equals", boolean, [("other", root.type("kotlin/Any", nullable: true))], flags: 278), root.function("hashCode", int, flags: 22), root.function("toString", root.type("kotlin/String"), flags: 22)], constructor: [])
        root.declaration("kotlin/Nothing", supertypes: [any])
        root.declaration("kotlin/Annotation", flags: 102, supertypes: [any])
        // JVM Cloneable is a marker mapped to java.lang.Cloneable, with the
        // protected open Object.clone member exposed by Kotlin built-ins.
        root.declaration("kotlin/Cloneable", flags: 102, supertypes: [any],
                         functions: [root.function("clone", any, flags: 20)])
        let throwableMessage = root.type("kotlin/String", nullable: true)
        let throwableCause = root.type("kotlin/Throwable", nullable: true)
        root.declaration("kotlin/Throwable", flags: 22, supertypes: [any],
                         properties: [root.property("message", throwableMessage, flags: 534, getterFlags: 22),
                                      root.property("cause", throwableCause, flags: 534, getterFlags: 22)],
                         constructor: [("message", throwableMessage), ("cause", throwableCause)],
                         secondaryConstructors: [[("message", throwableMessage)], [("cause", throwableCause)], []])
        root.declaration("kotlin/Unit", flags: 326, supertypes: [any])
        root.declaration("kotlin/Comparable", flags: 102, parameters: [("T", 0)], supertypes: [any], functions: [root.function("compareTo", int, [("other", root.parameterType(0))], flags: 294)])
        let enumParameter = root.parameterType(0)
        let enumCompanion = try companion("Enum")
        root.declaration("kotlin/Enum", flags: 38, parameters: [("E", 2)],
                         parameterBounds: [0: root.type("kotlin/Enum", [enumParameter])],
                         supertypes: [root.type("kotlin/Comparable", [enumParameter])],
                         functions: [
                            root.function("compareTo", int, [("other", enumParameter)], flags: 262),
                            root.function("equals", boolean, [("other", root.type("kotlin/Any", nullable: true))], flags: 262),
                            root.function("hashCode", int, flags: 6),
                            root.function("clone", any, flags: 4),
                            root.function("toString", root.type("kotlin/String"), flags: 22),
                         ],
                         properties: [root.property("name", root.type("kotlin/String"), flags: 518, getterFlags: 6),
                                      root.property("ordinal", int, flags: 518, getterFlags: 6)],
                         constructor: [("name", root.type("kotlin/String")), ("ordinal", int)],
                         nestedClasses: enumCompanion.map { [$0] } ?? [], companion: enumCompanion)
        let conversions = ["Byte", "Short", "Int", "Long", "Float", "Double"]
        root.declaration("kotlin/Number", flags: 38, supertypes: [any], functions: conversions.map { root.function("to" + $0, root.type("kotlin/" + $0)) }, constructor: [])
        for name in ["Byte", "Short", "Int", "Long", "Float", "Double", "Char", "Boolean"] {
            let own = root.type("kotlin/" + name)
            var functions: [Data] = []
            if name == "Boolean" { functions.append(root.function("not", boolean, flags: 262)) }
            else {
                let numeric = ["Byte", "Short", "Int", "Long", "Float", "Double"]
                if numeric.contains(name) {
                    for other in numeric {
                        let result = [name, other].contains("Double") ? "Double" : [name, other].contains("Float") ? "Float" : [name, other].contains("Long") ? "Long" : "Int"
                        for operation in ["plus", "minus", "times", "div", "rem"] { functions.append(root.function(operation, root.type("kotlin/" + result), [("other", root.type("kotlin/" + other))], flags: 262)) }
                        functions.append(root.function("compareTo", int, [("other", root.type("kotlin/" + other))], flags: 262))
                    }
                    for operation in ["unaryPlus", "unaryMinus"] { functions.append(root.function(operation, ["Byte", "Short"].contains(name) ? int : own, flags: 262)) }
                } else if name == "Char" {
                    functions.append(root.function("compareTo", int, [("other", own)], flags: 262))
                    functions.append(root.function("plus", own, [("other", int)], flags: 262))
                    functions.append(root.function("minus", int, [("other", own)], flags: 262))
                    functions.append(root.function("minus", own, [("other", int)], flags: 262))
                }
                for operation in ["inc", "dec"] { functions.append(root.function(operation, own, flags: 262)) }
            }
            // Integral range operators are primitive members, not the generic
            // Comparable extension. Preserve their Kotlin built-ins signatures
            // so external consumers infer the actual iterable range type.
            let integralRangeOperands = ["Byte", "Short", "Int", "Long"]
            if integralRangeOperands.contains(name) || name == "Char" {
                let operands = name == "Char" ? ["Char"] : integralRangeOperands
                for other in operands {
                    let range = name == "Char" ? "CharRange" : [name, other].contains("Long") ? "LongRange" : "IntRange"
                    let rangeType = root.type("kotlin/ranges/" + range)
                    let parameters = [("other", root.type("kotlin/" + other))]
                    functions.append(root.function("rangeTo", rangeType, parameters, flags: 262))
                    // Open-ended ranges currently have a physical until(Int, Int)
                    // runtime target only. Do not advertise the other intrinsic
                    // overloads until their JVM ABI implementations are present.
                    if name == "Int", other == "Int" {
                        functions.append(root.function("rangeUntil", rangeType, parameters, flags: 262))
                    }
                }
            }
            if ["Int", "Long", "Boolean"].contains(name) {
                for operation in ["and", "or", "xor"] {
                    functions.append(root.function(operation, own, [("other", own)], flags: 518))
                }
            }
            // These open-ended primitive signatures have physical RangesKt.until
            // overloads. Int/Int is emitted separately by closed-range metadata.
            let halfOpenIntegralOperands = ["Byte", "Short", "Int", "Long"]
            if halfOpenIntegralOperands.contains(name) || name == "Char" {
                let operands = name == "Char" ? ["Char"] : halfOpenIntegralOperands
                for other in operands where name != "Int" || other != "Int" {
                    let range = name == "Char" ? "CharRange" : [name, other].contains("Long") ? "LongRange" : "IntRange"
                    functions.append(root.function("rangeUntil", root.type("kotlin/ranges/" + range), [("other", root.type("kotlin/" + other))], flags: 262))
                }
            }
            if ["Int", "Long"].contains(name) {
                for operation in ["shl", "shr", "ushr"] {
                    functions.append(root.function(operation, own, [("bitCount", int)], flags: 518))
                }
                functions.append(root.function("inv", own, flags: 6))
            }
            if conversions.contains(name) { functions += conversions.map { root.function("to" + $0, root.type("kotlin/" + $0), flags: 6) } }
            // Int.toChar and Char.toChar are non-deprecated primitive members.
            // Other numeric toChar overloads are error-deprecated in Kotlin 2.3+.
            if name == "Int" || name == "Char" {
                functions.append(root.function("toChar", root.type("kotlin/Char"), flags: 6))
            }
            let parents = conversions.contains(name) ? [root.type("kotlin/Number"), root.type("kotlin/Comparable", [own])] : [any, root.type("kotlin/Comparable", [own])]
            let companionName = try companion(name)
            root.declaration("kotlin/" + name, supertypes: parents, functions: functions,
                             nestedClasses: companionName.map { [$0] } ?? [], companion: companionName)
            var arrayFunctions = [
                root.function("get", own, [("index", int)], flags: 262),
                root.function("set", root.type("kotlin/Unit"), [("index", int), ("value", own)], flags: 262),
            ]
            arrayFunctions.append(root.function("iterator", root.type("kotlin/collections/" + name + "Iterator"), flags: 262))
            root.declaration("kotlin/" + name + "Array", supertypes: [any], functions: arrayFunctions,
                             properties: [root.property("size", int)], constructor: [("size", int)],
                             secondaryConstructors: [[("size", int), ("init", root.type("kotlin/Function1", [int, own]))]])
        }
        root.declaration("kotlin/CharSequence", flags: 102, supertypes: [any], functions: [root.function("get", root.type("kotlin/Char"), [("index", int)], flags: 294), root.function("subSequence", root.type("kotlin/CharSequence"), [("startIndex", int), ("endIndex", int)], flags: 38)], properties: [root.property("length", int)])
        let stringCompanion = try companion("String")
        root.declaration("kotlin/String", supertypes: [root.type("kotlin/CharSequence"), root.type("kotlin/Comparable", [root.type("kotlin/String")])], functions: [root.function("plus", root.type("kotlin/String"), [("other", root.type("kotlin/Any", nullable: true))], flags: 262), root.function("subSequence", root.type("kotlin/CharSequence"), [("startIndex", int), ("endIndex", int)], flags: 6)],
                         constructor: [], nestedClasses: stringCompanion.map { [$0] } ?? [], companion: stringCompanion)
        root.declaration("kotlin/Array", parameters: [("T", 2)], supertypes: [any], functions: [root.function("get", root.parameterType(0), [("index", int)], flags: 294), root.function("set", root.type("kotlin/Unit"), [("index", int), ("value", root.parameterType(0))], flags: 294), root.function("iterator", root.type("kotlin/collections/Iterator", [root.parameterType(0)]), flags: 262)], properties: [root.property("size", int)],
                         constructor: [("size", int), ("init", root.type("kotlin/Function1", [int, root.parameterType(0)]))])

        let c = Fragment("kotlin/collections")
        let e = c.parameterType(0), k = c.parameterType(0), v = c.parameterType(1)
        let b = c.type("kotlin/Boolean"), i = c.type("kotlin/Int"), unit = c.type("kotlin/Unit")
        let t = { (name: String, arguments: [Data]) in c.type("kotlin/collections/" + name, arguments) }
        c.declaration("kotlin/collections/Iterator", flags: 102, parameters: [("T", 1)], supertypes: [c.type("kotlin/Any")], functions: [c.function("hasNext", b, flags: 294), c.function("next", e, flags: 294)])
        c.declaration("kotlin/collections/ListIterator", flags: 102, parameters: [("T", 1)],
                      supertypes: [t("Iterator", [e])], functions: [
                          c.function("hasPrevious", b),
                          c.function("previous", e),
                          c.function("nextIndex", i),
                          c.function("previousIndex", i),
                      ])
        c.declaration("kotlin/collections/Iterable", flags: 102, parameters: [("T", 1)], supertypes: [c.type("kotlin/Any")], functions: [c.function("iterator", t("Iterator", [e]), flags: 294)])
        c.declaration("kotlin/collections/Collection", flags: 102, parameters: [("E", 1)], supertypes: [t("Iterable", [e])], functions: [c.function("isEmpty", b), c.function("contains", b, [("element", e)], flags: 294), c.function("containsAll", b, [("elements", t("Collection", [e]))])], properties: [c.property("size", i)])
        c.declaration("kotlin/collections/List", flags: 102, parameters: [("E", 1)], supertypes: [t("Collection", [e])], functions: [c.function("get", e, [("index", i)], flags: 294), c.function("indexOf", i, [("element", e)]), c.function("lastIndexOf", i, [("element", e)]), c.function("subList", t("List", [e]), [("fromIndex", i), ("toIndex", i)]), c.function("listIterator", t("ListIterator", [e])), c.function("listIterator", t("ListIterator", [e]), [("index", i)])])
        c.declaration("kotlin/collections/Set", flags: 102, parameters: [("E", 1)], supertypes: [t("Collection", [e])])
        c.declaration("kotlin/collections/Map", flags: 102, parameters: [("K", 2), ("V", 1)], supertypes: [c.type("kotlin/Any")], functions: [c.function("get", c.parameterType(1, nullable: true), [("key", k)], flags: 294), c.function("containsKey", b, [("key", k)]), c.function("containsValue", b, [("value", v)]), c.function("isEmpty", b)], properties: [c.property("size", i), c.property("keys", t("Set", [k])), c.property("values", t("Collection", [v])), c.property("entries", t("Set", [t("Map.Entry", [k, v])]))], nestedClasses: ["Entry"])
        c.declaration("kotlin/collections/Map.Entry", flags: 102, parameters: [("K", 1), ("V", 1)], supertypes: [c.type("kotlin/Any")], properties: [c.property("key", k), c.property("value", v)])
        c.declaration("kotlin/collections/MutableIterator", flags: 102, parameters: [("T", 1)],
                      supertypes: [t("Iterator", [e])],
                      functions: [c.function("remove", unit)])
        c.declaration("kotlin/collections/MutableIterable", flags: 102, parameters: [("T", 1)],
                      supertypes: [t("Iterable", [e])],
                      functions: [c.function("iterator", t("MutableIterator", [e]), flags: 294)])
        c.declaration("kotlin/collections/MutableCollection", flags: 102, parameters: [("E", 2)],
                      supertypes: [t("Collection", [e]), t("MutableIterable", [e])], functions: [
                          c.function("iterator", t("MutableIterator", [e]), flags: 294),
                          c.function("add", b, [("element", e)]),
                          c.function("remove", b, [("element", e)]),
                          c.function("addAll", b, [("elements", t("Collection", [e]))]),
                          c.function("removeAll", b, [("elements", t("Collection", [e]))]),
                          c.function("retainAll", b, [("elements", t("Collection", [e]))]),
                          c.function("clear", unit)
                      ])
        c.declaration("kotlin/collections/MutableListIterator", flags: 102, parameters: [("T", 2)],
                      supertypes: [t("ListIterator", [e]), t("MutableIterator", [e])],
                      functions: [c.function("add", unit, [("element", e)]), c.function("set", unit, [("element", e)])])
        c.declaration("kotlin/collections/MutableList", flags: 102, parameters: [("E", 2)], supertypes: [t("List", [e]), t("MutableCollection", [e])], functions: [c.function("set", e, [("index", i), ("element", e)], flags: 294), c.function("removeAt", e, [("index", i)]), c.function("subList", t("MutableList", [e]), [("fromIndex", i), ("toIndex", i)]), c.function("add", unit, [("index", i), ("element", e)]), c.function("addAll", b, [("index", i), ("elements", t("Collection", [e]))]), c.function("listIterator", t("MutableListIterator", [e])), c.function("listIterator", t("MutableListIterator", [e]), [("index", i)])])
        c.declaration("kotlin/collections/MutableSet", flags: 102, parameters: [("E", 2)], supertypes: [t("Set", [e]), t("MutableCollection", [e])])
        c.declaration("kotlin/collections/MutableMap", flags: 102, parameters: [("K", 2), ("V", 2)], supertypes: [t("Map", [k, v])], functions: [c.function("put", c.parameterType(1, nullable: true), [("key", k), ("value", v)]), c.function("putAll", unit, [("from", c.type("kotlin/collections/Map", [k, v], outArguments: [0]))]), c.function("remove", c.parameterType(1, nullable: true), [("key", k)]), c.function("clear", unit)], properties: [c.property("keys", t("MutableSet", [k])), c.property("values", t("MutableCollection", [v])), c.property("entries", t("MutableSet", [t("MutableMap.MutableEntry", [k, v])]))], nestedClasses: ["MutableEntry"])
        c.declaration("kotlin/collections/MutableMap.MutableEntry", flags: 102, parameters: [("K", 2), ("V", 2)], supertypes: [t("Map.Entry", [k, v])], functions: [c.function("setValue", v, [("newValue", v)])])
        return [("kotlin/kotlin.kotlin_builtins", root.emit()), ("kotlin/collections/collections.kotlin_builtins", c.emit())]
    }
}
