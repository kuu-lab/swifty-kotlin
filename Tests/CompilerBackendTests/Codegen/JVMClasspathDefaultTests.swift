@testable import CompilerCore
import Testing

@Suite
struct JVMClasspathDefaultTests {
    private func method(
        count: Int = 1, isStatic: Bool = false, receiver: Bool = false,
        suspend: Bool = false, context: Bool = false, hasDefault: Bool = true
    ) -> JVMForeignMethod {
        let leading = (receiver ? 1 : 0) + (context ? 1 : 0)
        let types = Array(repeating: JVMValueType.string, count: leading) + Array(repeating: .long, count: count)
        var method = JVMForeignMethod(
            owner: "Part", name: "関数", descriptor: "(" + types.map(\.descriptor).joined() + ")I",
            parameters: types, result: .int, isStatic: isStatic, isInterface: false, isAbstract: false
        )
        let value = JVMKotlinFunction.Parameter(name: nil, sourceType: "Long", isVararg: false, hasDefaultValue: hasDefault)
        method.kotlinFunction = JVMKotlinFunction(
            name: "source", jvmName: "関数", descriptor: nil, result: "Int",
            parameters: Array(repeating: value, count: count), typeParameters: [],
            contextParameters: context ? [value] : [], receiver: receiver ? "String" : nil, isSuspend: suspend
        )
        return method
    }

    private func candidate(
        _ descriptor: String, name: String = "関数$default", isStatic: Bool = true, owner: String = "Facade"
    ) -> JVMForeignMethod {
        JVMForeignMethod(
            owner: owner, name: name, descriptor: descriptor, parameters: [], result: .int,
            isStatic: isStatic, isInterface: false, isAbstract: false
        )
    }

    @Test
    func selectsFirstStaticHelperWithDispatchAndExactReturn() {
        let descriptor = "(L箱;JILjava/lang/Object;)I"
        let candidates = [
            candidate(descriptor, isStatic: false), candidate(descriptor, name: "source$default"),
            candidate("(JILjava/lang/Object;)I"), candidate("(L箱;JILjava/lang/Object;)J"),
            candidate(descriptor, owner: "first"), candidate(descriptor, owner: "second"),
        ]
        #expect(LeanJVMClasspathDefault.select(for: method(), owner: "箱", candidates: candidates)?.owner == "first")
    }

    @Test
    func extensionReceiverAndWideSlotsDoNotIncreaseMaskCount() {
        let prefix = "(Ljava/lang/String;" + String(repeating: "J", count: 32)
        let single = candidate(prefix + "ILjava/lang/Object;)I")
        let double = candidate(prefix + "JIILjava/lang/Object;)I")
        let exact = method(count: 32, isStatic: true, receiver: true)
        let over = method(count: 33, isStatic: true, receiver: true)
        let candidates = [candidate(prefix + "IILjava/lang/Object;)I"), single, double]
        #expect(LeanJVMClasspathDefault.select(for: exact, owner: "Part", candidates: candidates)?.descriptor == single.descriptor)
        #expect(LeanJVMClasspathDefault.select(for: over, owner: "Part", candidates: candidates)?.descriptor == double.descriptor)
    }

    @Test
    func excludesUnsupportedMetadataAndWrongPhysicalArity() {
        var missing = method()
        missing.kotlinFunction = nil
        var mismatch = method()
        mismatch.kotlinFunction = method(count: 2).kotlinFunction
        let candidates = [
            candidate("(L箱;JILjava/lang/Object;)I"),
            candidate("(L箱;Ljava/lang/String;JILjava/lang/Object;)I"),
        ]
        for item in [missing, mismatch, method(suspend: true), method(context: true), method(hasDefault: false)] {
            #expect(LeanJVMClasspathDefault.select(for: item, owner: "箱", candidates: candidates) == nil)
        }
        #expect(LeanJVMClasspathDefault.select(for: method(), owner: "箱", candidates: [candidate("()V")]) == nil)
    }
}
