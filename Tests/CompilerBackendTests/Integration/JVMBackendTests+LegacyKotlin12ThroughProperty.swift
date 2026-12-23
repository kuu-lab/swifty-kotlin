#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func legacyJvmReferenceSubclassesCanUseTheirBoundReceiver() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.jvm.internal.FunctionReference;
            import kotlin.jvm.internal.MutablePropertyReference0;
            import kotlin.jvm.internal.Reflection;
            import kotlin.reflect.KDeclarationContainer;

            public class Driver {
                static final class Function extends FunctionReference {
                    Function(String value) { super(0, value); }
                    public KDeclarationContainer getOwner() {
                        return Reflection.getOrCreateKotlinClass(String.class);
                    }
                    public String getName() { return "length"; }
                    public String getSignature() { return "length()I"; }
                    Object invoke() { return ((String) receiver).length(); }
                }

                static final class Property extends MutablePropertyReference0 {
                    Property(StringBuilder value) { super(value); }
                    public Object get() { return receiver.toString(); }
                    public void set(Object value) {
                        StringBuilder builder = (StringBuilder) receiver;
                        builder.setLength(0);
                        builder.append(value);
                    }
                }

                public static void main(String[] args) {
                    Function function = new Function("kaigi");
                    if (function.getArity() != 0 || Reflection.function(function) != function) {
                        throw new AssertionError();
                    }
                    System.out.println(function.invoke());
                    Property reference = new Property(new StringBuilder());
                    Reflection.mutableProperty0(reference).set("ready");
                    System.out.println(Reflection.property0(reference).get());
                }
            }
            """.write(to: root.appendingPathComponent("Driver.java"), atomically: true, encoding: .utf8)
            let compile = try jvmTool("javac", ["-cp", stdlib.path, "Driver.java"], root: root)
            try #require(compile.exitCode == 0, "\(compile.stderr)")
            let result = try java(["-Xverify:all", "-cp", root.path + ":" + stdlib.path, "Driver"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "5\nready\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func legacyPropertyReferenceConstructorsAcceptKotlinClassContainers() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.jvm.internal.MutablePropertyReference1Impl;
            import kotlin.jvm.internal.PropertyReference1;
            import kotlin.jvm.internal.PropertyReference1Impl;
            import kotlin.jvm.internal.Reflection;
            import kotlin.reflect.KDeclarationContainer;

            public final class Driver {
                public String getName() { return "test"; }
                public void setName(String name) {}
                static final class OverridingReference extends PropertyReference1Impl {
                    OverridingReference() {
                        super(Driver.class, "name", "getName()Ljava/lang/String;", 0);
                    }
                    @Override public Object get(Object receiver) {
                        return "override:" + ((Driver) receiver).getName();
                    }
                }
                public static void main(String[] args) {
                    KDeclarationContainer owner = Reflection.getOrCreateKotlinClass(Driver.class);
                    PropertyReference1 reference = new PropertyReference1Impl(owner, "name", "getName()Ljava/lang/String;");
                    var read = Reflection.property1(reference);
                    var write = new MutablePropertyReference1Impl(owner, "name", "getName()Ljava/lang/String;");
                    System.out.println(read.getName() + "/" + write.getName());
                    var overridden = new OverridingReference();
                    var receiver = new Driver();
                    System.out.println(overridden.get(receiver) + "/" + overridden.invoke(receiver));
                }
            }
            """.write(to: root.appendingPathComponent("Driver.java"), atomically: true, encoding: .utf8)
            let compile = try jvmTool("javac", ["-cp", stdlib.path, "Driver.java"], root: root)
            try #require(compile.exitCode == 0, "\(compile.stderr)")
            let run = try java(["-Xverify:all", "-cp", root.path + ":" + stdlib.path, "Driver"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "name/name\noverride:test/override:test\n")
        }
    }
}
#endif
