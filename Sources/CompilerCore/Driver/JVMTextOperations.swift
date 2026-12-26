import Foundation

struct JVMTextParameter {
    let name: String
    let type: JVMValueType
    var fallback: String? = nil
    var variadic = false
}

struct JVMTextOperation {
    let name: String
    var receiver = "String"
    var receiverType: JVMValueType = .string
    var parameters: [JVMTextParameter] = []
    var sourceResult = "String"
    var result: JVMValueType = .string
    var owner = "kotlin/text/StringsKt"
    var method: String? = nil
    var instance = false

    static let sequence = JVMValueType.reference("java/lang/CharSequence", nullable: false)
    static let list = JVMValueType.reference("java/util/List", nullable: false)
    static let operations: [JVMTextOperation] = {
        func p(_ name: String, _ type: JVMValueType, _ fallback: String? = nil, variadic: Bool = false) -> JVMTextParameter { JVMTextParameter(name: name, type: type, fallback: fallback, variadic: variadic) }
        var ops: [JVMTextOperation] = []
        func add(_ name: String, _ params: [JVMTextParameter] = [], sourceResult: String = "String", result: JVMValueType = .string, receiver: String = "String", jvmReceiver: JVMValueType = .string, owner: String = "kotlin/text/StringsKt", method: String? = nil, instance: Bool = false) {
            ops.append(JVMTextOperation(name: name, receiver: receiver, receiverType: jvmReceiver, parameters: params, sourceResult: sourceResult, result: result, owner: owner, method: method, instance: instance))
        }
        for receiver in ["String", "CharSequence"] {
            let rt: JVMValueType = receiver == "String" ? .string : sequence
            add("get", [p("index", .int)], sourceResult: "Char", result: .char, receiver: receiver, jvmReceiver: rt, owner: rt.referenceName!, method: "charAt", instance: true)
            add("isEmpty", sourceResult: "Boolean", result: .boolean, receiver: receiver, jvmReceiver: rt)
            add("isNotEmpty", sourceResult: "Boolean", result: .boolean, receiver: receiver, jvmReceiver: rt)
            add("isBlank", sourceResult: "Boolean", result: .boolean, receiver: receiver, jvmReceiver: sequence)
            add("isNotBlank", sourceResult: "Boolean", result: .boolean, receiver: receiver, jvmReceiver: sequence)
            add("subSequence", [p("startIndex", .int), p("endIndex", .int)], sourceResult: "CharSequence", result: sequence, receiver: receiver, jvmReceiver: rt, owner: rt.referenceName!, instance: true)
            for name in ["first", "last"] {
                add(name, sourceResult: "Char", result: .char, receiver: receiver, jvmReceiver: sequence)
                add(name + "OrNull", sourceResult: "Char?", result: .reference("java/lang/Character", nullable: true), receiver: receiver, jvmReceiver: sequence)
            }
        }
        add("intern", owner: "java/lang/String", instance: true)
        add("substring", [p("startIndex", .int), p("endIndex", .int, "length")], owner: "java/lang/String", instance: true)
        let intRange = JVMValueType.reference("kotlin/ranges/IntRange", nullable: false)
        add("substring", [p("range", intRange)])
        add("substring", [p("range", intRange)], receiver: "CharSequence", jvmReceiver: sequence)
        add("subSequence", [p("range", intRange)], sourceResult: "CharSequence", result: sequence, receiver: "CharSequence", jvmReceiver: sequence)
        add("codePointAt", [p("index", .int)], sourceResult: "Int", result: .int, owner: "java/lang/String", instance: true)
        let intStream = JVMValueType.reference("java/util/stream/IntStream", nullable: false)
        for name in ["chars", "codePoints"] {
            add(name, sourceResult: "IntStream", result: intStream, receiver: "CharSequence", jvmReceiver: sequence, owner: "java/lang/CharSequence", instance: true)
        }
        add("slice", [p("indices", .reference("kotlin/ranges/IntRange", nullable: false))])
        add("slice", [p("indices", .reference("java/lang/Iterable", nullable: false))], sourceResult: "CharSequence", result: sequence, receiver: "CharSequence", jvmReceiver: sequence)
        for name in ["take", "takeLast", "drop", "dropLast"] { add(name, [p("n", .int)]) }
        for name in ["trim", "trimStart", "trimEnd"] {
            add(name, result: sequence, jvmReceiver: sequence)
            add(name, [p("chars", .char, variadic: true)])
        }
        add("trimIndent")
        add("replaceIndent", [p("newIndent", .string, "empty")])
        add("lines", sourceResult: "List<String>", result: list, receiver: "CharSequence", jvmReceiver: sequence)
        add("prependIndent", [p("indent", .string, "indent")])
        add("trimMargin", [p("marginPrefix", .string, "margin")])
        add("replaceIndentByMargin", [p("newIndent", .string, "empty"), p("marginPrefix", .string, "margin")])
        for name in ["uppercase", "lowercase", "reversed"] { add(name) }
        add("repeat", [p("n", .int)], jvmReceiver: sequence)
        for name in ["padStart", "padEnd"] { add(name, [p("length", .int), p("padChar", .char, "space")]) }
        for name in ["removePrefix", "removeSuffix"] { add(name, [p(name == "removePrefix" ? "prefix" : "suffix", sequence)]) }
        add("removeSurrounding", [p("delimiter", sequence)])
        add("removeSurrounding", [p("prefix", sequence), p("suffix", sequence)])
        for name in ["startsWith", "endsWith", "contains"] {
            for char in [false, true] {
                let element: JVMValueType = char ? .char : (name == "contains" ? sequence : .string)
                let parameter = name == "startsWith" ? "prefix" : (name == "endsWith" ? "suffix" : (char ? "char" : "other"))
                add(name, [p(parameter, element), p("ignoreCase", .boolean, "false")], sourceResult: "Boolean", result: .boolean, jvmReceiver: char || name == "contains" ? sequence : .string)
                if name == "contains" {
                    add(name, [p(parameter, element), p("ignoreCase", .boolean, "false")], sourceResult: "Boolean", result: .boolean, receiver: "CharSequence", jvmReceiver: sequence)
                }
            }
        }
        add("endsWith", [p("suffix", sequence), p("ignoreCase", .boolean, "false")],
            sourceResult: "Boolean", result: .boolean, receiver: "CharSequence", jvmReceiver: sequence)
        add("startsWith", [p("prefix", .string), p("startIndex", .int), p("ignoreCase", .boolean, "false")], sourceResult: "Boolean", result: .boolean)
        let nullableSequence = JVMValueType.reference("java/lang/CharSequence", nullable: true)
        add("contentEquals", [p("other", nullableSequence)],
            sourceResult: "Boolean", result: .boolean, receiver: "CharSequence?", jvmReceiver: nullableSequence)
        add("contentEquals", [p("other", nullableSequence), p("ignoreCase", .boolean)],
            sourceResult: "Boolean", result: .boolean, receiver: "CharSequence?", jvmReceiver: nullableSequence)
        for name in ["indexOf", "lastIndexOf"] {
            for char in [false, true] {
                add(name, [p(char ? "char" : "string", char ? .char : .string), p("startIndex", .int, name == "indexOf" ? "0" : "lastIndex"), p("ignoreCase", .boolean, "false")], sourceResult: "Int", result: .int, jvmReceiver: sequence)
            }
        }
        let pair = JVMValueType.reference("kotlin/Pair", nullable: true)
        let characters = JVMValueType.reference("[C", nullable: false)
        let strings = JVMValueType.reference("java/util/Collection", nullable: false)
        let stringsOwner = "kotlin/text/StringsKt"
        add("indexOfAny", [p("chars", characters), p("startIndex", .int, "0"), p("ignoreCase", .boolean, "false")], sourceResult: "Int", result: .int, receiver: "CharSequence", jvmReceiver: sequence, owner: stringsOwner)
        add("indexOfAny", [p("strings", strings), p("startIndex", .int, "0"), p("ignoreCase", .boolean, "false")], sourceResult: "Int", result: .int, receiver: "CharSequence", jvmReceiver: sequence, owner: stringsOwner)
        add("lastIndexOfAny", [p("chars", characters), p("startIndex", .int, "lastIndex"), p("ignoreCase", .boolean, "false")], sourceResult: "Int", result: .int, receiver: "CharSequence", jvmReceiver: sequence, owner: stringsOwner)
        add("lastIndexOfAny", [p("strings", strings), p("startIndex", .int, "lastIndex"), p("ignoreCase", .boolean, "false")], sourceResult: "Int", result: .int, receiver: "CharSequence", jvmReceiver: sequence, owner: stringsOwner)
        add("findAnyOf", [p("strings", strings), p("startIndex", .int, "0"), p("ignoreCase", .boolean, "false")], sourceResult: "Pair<Int, String>?", result: pair, receiver: "CharSequence", jvmReceiver: sequence, owner: stringsOwner)
        add("findLastAnyOf", [p("strings", strings), p("startIndex", .int, "lastIndex"), p("ignoreCase", .boolean, "false")], sourceResult: "Pair<Int, String>?", result: pair, receiver: "CharSequence", jvmReceiver: sequence, owner: stringsOwner)
        for name in ["substringBefore", "substringAfter", "substringBeforeLast", "substringAfterLast"] {
            for char in [false, true] { add(name, [p("delimiter", char ? .char : .string), p("missingDelimiterValue", .string, "this")]) }
        }
        for name in ["replaceBefore", "replaceAfter", "replaceBeforeLast", "replaceAfterLast"] {
            for char in [false, true] { add(name, [p("delimiter", char ? .char : .string), p("replacement", .string), p("missingDelimiterValue", .string, "this")]) }
        }
        for name in ["replace", "replaceFirst"] {
            for char in [false, true] { add(name, [p(char ? "oldChar" : "oldValue", char ? .char : .string), p(char ? "newChar" : "newValue", char ? .char : .string), p("ignoreCase", .boolean, "false")]) }
        }
        for char in [false, true] { add("split", [p("delimiters", char ? .char : .string, variadic: true), p("ignoreCase", .boolean, "false"), p("limit", .int, "0")], sourceResult: "List<String>", result: list, jvmReceiver: sequence) }
        add("equals", [p("other", .reference("java/lang/Object", nullable: true))], sourceResult: "Boolean", result: .boolean, owner: "java/lang/String", instance: true)
        add("equals", [p("other", .reference("java/lang/String", nullable: true)), p("ignoreCase", .boolean, "false")], sourceResult: "Boolean", result: .boolean, receiver: "String?", jvmReceiver: .reference("java/lang/String", nullable: true))
        add("compareTo", [p("other", .string), p("ignoreCase", .boolean, "false")], sourceResult: "Int", result: .int)
        add("toCharArray", [p("startIndex", .int, "0"), p("endIndex", .int, "length")], sourceResult: "CharArray", result: .reference("[C", nullable: false))
        add("concatToString", [p("startIndex", .int, "0"), p("endIndex", .int, "length")], receiver: "CharArray", jvmReceiver: .reference("[C", nullable: false))
        for (name, type, wrapper) in [("Byte", JVMValueType.byte, "Byte"), ("Short", .short, "Short"), ("Int", .int, "Integer"), ("Long", .long, "Long")] {
            add("to" + name, [p("radix", .int, "10")], sourceResult: name, result: type, owner: "java/lang/" + wrapper, method: "parse" + name)
            add("to" + name + "OrNull", [p("radix", .int, "10")], sourceResult: name + "?", result: .reference("java/lang/" + wrapper, nullable: true))
        }
        for (name, type) in [("Float", JVMValueType.float), ("Double", .double)] {
            add("to" + name, sourceResult: name, result: type, owner: "java/lang/" + name, method: "parse" + name)
            add("to" + name + "OrNull", sourceResult: name + "?", result: .reference("java/lang/" + name, nullable: true))
        }
        add("toBigDecimal", sourceResult: "BigDecimal", result: .reference("java/math/BigDecimal", nullable: false), owner: "java/math/BigDecimal", method: "<init>")
        add("toBoolean", sourceResult: "Boolean", result: .boolean, receiver: "String?", jvmReceiver: .reference("java/lang/String", nullable: true), owner: "java/lang/Boolean", method: "parseBoolean")
        add("toBooleanStrict", sourceResult: "Boolean", result: .boolean)
        add("toBooleanStrictOrNull", sourceResult: "Boolean?", result: .reference("java/lang/Boolean", nullable: true))
        return ops
    }()
}
