@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct PropertyStoreBoxingKIRTests {
    private static let source = """
    value class Id(val raw: Long)
    class Box<T>(var v: T)
    class Holder { var any: Any = 0 }
    class Plain {
        var flag: Boolean = false
        var letter: Char = 'a'
        var ratio: Double = 0.0
        var text: String = ""
        var id: Id = Id(0L)
    }

    fun genericBoolean(b: Box<Boolean>) { b.v = false }
    fun genericChar(b: Box<Char>) { b.v = 'q' }
    fun genericDouble(b: Box<Double>) { b.v = 2.5 }
    fun anyBoolean(h: Holder) { h.any = false }
    fun anyChar(h: Holder) { h.any = 'q' }
    fun anyDouble(h: Holder) { h.any = 2.5 }

    fun plainBoolean(p: Plain) { p.flag = true }
    fun plainChar(p: Plain) { p.letter = 'q' }
    fun plainDouble(p: Plain) { p.ratio = 2.5 }
    fun plainString(p: Plain) { p.text = "s" }
    fun plainValueClass(p: Plain, id: Id) { p.id = id }
    fun alreadyBoxed(h: Holder, x: Any) { h.any = x }
    """

    private func callees(in function: String) throws -> [String] {
        let context = makeContextFromSource(Self.source)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let body = try findKIRFunctionBody(named: function, in: module, interner: context.interner)
        return extractCallees(from: body, interner: context.interner)
    }

    @Test(arguments: [
        ("genericBoolean", "kk_box_bool"),
        ("genericChar", "kk_box_char"),
        ("genericDouble", "kk_box_double"),
        ("anyBoolean", "kk_box_bool"),
        ("anyChar", "kk_box_char"),
        ("anyDouble", "kk_box_double"),
    ])
    func testPrimitiveIsBoxedBeforeReferenceSlotStore(function: String, box: String) throws {
        let names = try callees(in: function)
        let store = try #require(names.lastIndex(of: "kk_array_set"), "\(names)")
        #expect(names[..<store].contains { $0.hasPrefix(box) }, "\(names)")
    }

    @Test(arguments: [
        "plainBoolean",
        "plainChar",
        "plainDouble",
        "plainString",
        "plainValueClass",
        "alreadyBoxed",
    ])
    func testStoreThatNeedsNoBoxDoesNotBox(function: String) throws {
        let names = try callees(in: function)
        #expect(names.contains("kk_array_set"), "\(names)")
        #expect(!names.contains { $0.hasPrefix("kk_box") }, "\(names)")
    }
}
