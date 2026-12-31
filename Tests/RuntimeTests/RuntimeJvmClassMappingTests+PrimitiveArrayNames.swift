@testable import Runtime
import Testing

extension RuntimeJvmClassMappingTests {
    @Test(arguments: [
        ("BooleanArray", "[Z", "boolean[]"),
        ("ByteArray", "[B", "byte[]"),
        ("CharArray", "[C", "char[]"),
        ("DoubleArray", "[D", "double[]"),
        ("FloatArray", "[F", "float[]"),
        ("IntArray", "[I", "int[]"),
        ("LongArray", "[J", "long[]"),
        ("ShortArray", "[S", "short[]"),
    ])
    func primitiveArrayClassLiteralUsesJavaDescriptor(name: String, descriptor: String, simpleName: String) {
        let qualified = "kotlin.\(name)"
        let token = runtimeNominalTypeToken(runtimeStableNominalTypeID(fqName: qualified))
        let klass = __kk_kclass_create(token, runtimeMakeStringRaw(qualified))
        let javaClass = __kk_kclass_java_class(klass)
        #expect(runtimeTestStringValue(__kk_java_class_get_name(javaClass)) == descriptor)
        #expect(runtimeTestStringValue(__kk_class_simple_name(javaClass)) == simpleName)
        #expect(runtimeTestStringValue(__kk_kclass_qualified_name(klass)) == qualified)
    }

    @Test(arguments: ["UByteArray", "UIntArray", "ULongArray", "UShortArray"])
    func unsignedArrayClassLiteralKeepsWrapperName(name: String) {
        let qualified = "kotlin.\(name)"
        let token = runtimeNominalTypeToken(runtimeStableNominalTypeID(fqName: qualified))
        let klass = __kk_kclass_create(token, runtimeMakeStringRaw(qualified))
        let javaClass = __kk_kclass_java_class(klass)
        #expect(runtimeTestStringValue(__kk_java_class_get_name(javaClass)) == qualified)
    }
}
