#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func byteBufferGetUuidNoArgumentExtensionMatchesOfficialRuntime() throws {
        let source = """
        import java.nio.BufferOverflowException
        import java.nio.BufferUnderflowException
        import java.nio.ByteBuffer
        import java.nio.ByteOrder
        import kotlin.uuid.Uuid
        import kotlin.uuid.getUuid
        import kotlin.uuid.putUuid

        fun target(buffer: ByteBuffer): ByteBuffer {
            println("target")
            return buffer
        }
        fun offset(): Int {
            println("offset")
            return 1
        }
        fun value(): Uuid {
            println("value")
            return Uuid.parse("01234567-89AB-CDEF-FEDC-BA9876543210")
        }

        fun main() {
            val buffer = ByteBuffer.allocate(20).order(ByteOrder.LITTLE_ENDIAN)
            println(target(buffer).putUuid(offset(), value()) === buffer)
            println(buffer.position())
            println(buffer.get(1).toInt())
            println(buffer.get(16).toInt())
            println(target(buffer).getUuid(offset()))
            println(buffer.position())
            println(target(buffer).putUuid(value()) === buffer)
            println(buffer.position())
            buffer.position(0)
            println(target(buffer).getUuid())
            println(buffer.position())
            try { buffer.getUuid() } catch (e: BufferUnderflowException) { println("underflow") }
            try { buffer.putUuid(Uuid.NIL) } catch (e: BufferOverflowException) { println("overflow") }
            try { buffer.getUuid(-1) } catch (e: IndexOutOfBoundsException) { println(e.message) }
            try { buffer.putUuid(5, Uuid.NIL) } catch (e: IndexOutOfBoundsException) { println(e.message) }
            println(buffer.position())
            println(buffer.getUuid(0))
        }
        """
        let expected = """
        target
        offset
        value
        true
        0
        1
        16
        target
        offset
        01234567-89ab-cdef-fedc-ba9876543210
        0
        target
        value
        true
        16
        target
        01234567-89ab-cdef-fedc-ba9876543210
        16
        underflow
        overflow
        Negative index: -1
        Not enough capacity to write a uuid at index: 5, with limit: 20\u{20}
        16
        01234567-89ab-cdef-fedc-ba9876543210
        """ + "\n"
        for mode in [EmitMode.jvmClass, .jvmJar] {
            try runRuntimeParity(source, expected: expected, mode: mode)
        }
    }

    @Test
    func uuidBufferJavaFacadeMatchesOfficialBoundsAndReadOnlyFailures() throws {
        let own = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            let source = """
            import java.nio.ByteBuffer;
            import kotlin.uuid.Uuid;
            import kotlin.uuid.UuidKt;

            public class Probe {
                public static void main(String[] args) {
                    Uuid value = Uuid.Companion.fromLongs(-1L, 5L);
                    ByteBuffer b = ByteBuffer.allocateDirect(20);
                    b.limit(17);
                    System.out.println(UuidKt.putUuid(b, 1, value) == b);
                    System.out.println(UuidKt.getUuid(b, 1).equals(value));
                    System.out.println(b.position());
                    try { UuidKt.putUuid(b, 2, Uuid.Companion.getNIL()); }
                    catch (IndexOutOfBoundsException e) { System.out.println(e.getMessage()); }
                    try { UuidKt.getUuid(b, 2); }
                    catch (IndexOutOfBoundsException e) { System.out.println(e.getMessage()); }
                    System.out.println(UuidKt.getUuid(b, 1).equals(value));
                    try { UuidKt.putUuid(b.asReadOnlyBuffer(), value); }
                    catch (java.nio.ReadOnlyBufferException e) { System.out.println("read-only"); }
                    System.out.println(UuidKt.putUuid(b, value) == b);
                    b.position(0);
                    System.out.println(UuidKt.getUuid(b).equals(value));
                    System.out.println(b.position());
                }
            }
            """
            try source.write(to: root.appendingPathComponent("Probe.java"), atomically: true, encoding: .utf8)
            let javac = try jvmTool("javac", ["-cp", own.path, "Probe.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let reference = try java(["-cp", root.path + ":" + official, "Probe"])
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let result = try java(["-cp", root.path + ":" + own.path, "Probe"])
            try #require(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == reference.stdout)
        }
    }
}

extension JVMBackendTests {
    @Test
    func nonReifiedCallableReferenceAdapters() throws {
        try repositoryStdlibRuntimeRegression(name: "nonReifiedCallableReferenceAdapters")
    }
}
#endif
