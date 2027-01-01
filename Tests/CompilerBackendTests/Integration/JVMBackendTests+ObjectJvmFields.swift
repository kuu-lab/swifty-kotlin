#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func objectJvmFieldUsesStaticFieldsAndPreservesInstanceFields() throws {
        let source = """
        object Obj {
            @JvmField val value: Int = 42
            @JvmField var mutable: Int = 7
        }
        class Holder {
            @JvmField val exposed: Int = 11
            @JvmField var mutableInstance: Int = 4
            val ordinary: Int = 5
            val custom: Int get() = ordinary + 1
            var compoundValue: Int = 12
        }
        class CompanionHolder {
            companion object {
                @JvmField val exposed: Int = 13
                @JvmField var mutable: Int = 15
            }
        }
        class CollisionHolder {
            var x: Int = 1
            companion object {
                @JvmField var x: Int = 2
            }
        }
        class GenericCompanionHolder {
            companion object {
                @JvmField val values: List<String> = listOf("x")
            }
        }
        class PublicCollisionHolder {
            @JvmField var x: List<String> = listOf("a")
            companion object {
                @JvmField var x: Set<Int> = setOf(2)
            }
        }
        class PrivateConstantCollisionHolder {
            @JvmField var x: String = "a"
            companion object {
                private const val x: Int = 2
                fun read() = x
            }
        }
        fun propertyCompoundProbe(holder: Holder): Int {
            holder.compoundValue += 3
            holder.compoundValue -= 1
            holder.compoundValue *= 2
            holder.compoundValue /= 3
            holder.compoundValue %= 5
            return holder.compoundValue + Obj.mutable + holder.exposed
        }
        var receiverCalls = 0
        fun track(holder: Holder): Holder { receiverCalls += 1; return holder }
        fun directFieldProbe(holder: Holder): String {
            Obj.mutable += 2
            track(holder).mutableInstance += 3
            CompanionHolder.mutable += 2
            return "${Obj.mutable}:${holder.mutableInstance}:$receiverCalls:${holder.ordinary}:${holder.custom}:${CompanionHolder.mutable}"
        }
        fun main() {}
        """
        let javaSource = #"""
        import java.lang.reflect.Field;
        import java.lang.reflect.Modifier;

        public class Probe {
            public static void main(String[] args) throws Exception {
                Class<?> objectType = Class.forName("Obj");
                Field value = objectType.getDeclaredField("value");
                int valueModifiers = value.getModifiers();
                System.out.println("valueModifiers=" + Modifier.isPublic(valueModifiers) + ":" + Modifier.isStatic(valueModifiers) + ":" + Modifier.isFinal(valueModifiers));
                System.out.println("value=" + value.getInt(null));

                Field mutable = objectType.getDeclaredField("mutable");
                int mutableModifiers = mutable.getModifiers();
                System.out.println("mutableModifiers=" + Modifier.isPublic(mutableModifiers) + ":" + Modifier.isStatic(mutableModifiers) + ":" + Modifier.isFinal(mutableModifiers));
                System.out.println("mutableBefore=" + mutable.getInt(null));
                mutable.setInt(null, 9);
                System.out.println("mutableAfter=" + mutable.getInt(null));

                Class<?> holderType = Class.forName("Holder");
                Object holder = holderType.getDeclaredConstructor().newInstance();
                Field exposed = holderType.getDeclaredField("exposed");
                int exposedModifiers = exposed.getModifiers();
                System.out.println("exposedModifiers=" + Modifier.isPublic(exposedModifiers) + ":" + Modifier.isStatic(exposedModifiers) + ":" + Modifier.isFinal(exposedModifiers));
                System.out.println("exposed=" + exposed.getInt(holder));

                Field ordinary = holderType.getDeclaredField("ordinary");
                int ordinaryModifiers = ordinary.getModifiers();
                ordinary.setAccessible(true);
                System.out.println("ordinaryModifiers=" + Modifier.isStatic(ordinaryModifiers) + ":" + Modifier.isFinal(ordinaryModifiers));
                System.out.println("ordinary=" + ordinary.getInt(holder));

                Class<?> companionHolderType = Class.forName("CompanionHolder");
                Field companionExposed = companionHolderType.getDeclaredField("exposed");
                int companionExposedModifiers = companionExposed.getModifiers();
                System.out.println("companionExposedModifiers=" + Modifier.isPublic(companionExposedModifiers) + ":" + Modifier.isStatic(companionExposedModifiers) + ":" + Modifier.isFinal(companionExposedModifiers));
                System.out.println("companionExposed=" + companionExposed.getInt(null));

                Field companionMutable = companionHolderType.getDeclaredField("mutable");
                int companionMutableModifiers = companionMutable.getModifiers();
                System.out.println("companionMutableModifiers=" + Modifier.isPublic(companionMutableModifiers) + ":" + Modifier.isStatic(companionMutableModifiers) + ":" + Modifier.isFinal(companionMutableModifiers));
                System.out.println("companionMutableBefore=" + companionMutable.getInt(null));
                companionMutable.setInt(null, 17);
                System.out.println("companionMutableAfter=" + companionMutable.getInt(null));
                System.out.println("direct=" + Class.forName("HelloKt").getMethod("directFieldProbe", holderType).invoke(null, holder));

                Class<?> collisionType = Class.forName("CollisionHolder");
                Object collision = collisionType.getDeclaredConstructor().newInstance();
                Field collisionBacking = collisionType.getDeclaredField("x$1");
                collisionBacking.setAccessible(true);
                Field collisionExposed = collisionType.getDeclaredField("x");
                System.out.println("collisionBacking=" + collisionBacking.getInt(collision));
                System.out.println("collisionExposedStatic=" + Modifier.isStatic(collisionExposed.getModifiers()));
                System.out.println("collisionExposed=" + collisionExposed.getInt(null));

                Field values = Class.forName("GenericCompanionHolder").getDeclaredField("values");
                System.out.println("valuesGeneric=" + values.getGenericType().getTypeName());

                Class<?> publicCollisionType = Class.forName("PublicCollisionHolder");
                Object publicCollision = publicCollisionType.getDeclaredConstructor().newInstance();
                Field publicStatic = null;
                Field publicInstance = null;
                for (Field field : publicCollisionType.getDeclaredFields()) {
                    if (!field.getName().equals("x")) continue;
                    if (Modifier.isStatic(field.getModifiers())) publicStatic = field;
                    else publicInstance = field;
                }
                System.out.println("publicStaticType=" + publicStatic.getType().getName());
                System.out.println("publicStaticGeneric=" + publicStatic.getGenericType().getTypeName());
                System.out.println("publicStatic=" + publicStatic.get(null));
                System.out.println("publicInstanceType=" + publicInstance.getType().getName());
                System.out.println("publicInstanceGeneric=" + publicInstance.getGenericType().getTypeName());
                System.out.println("publicInstance=" + publicInstance.get(publicCollision));

                Class<?> privateConstantType = Class.forName("PrivateConstantCollisionHolder");
                Field privateConstant = privateConstantType.getDeclaredField("x$1");
                privateConstant.setAccessible(true);
                int privateConstantModifiers = privateConstant.getModifiers();
                System.out.println("privateConstantModifiers=" + Modifier.isPrivate(privateConstantModifiers) + ":" + Modifier.isStatic(privateConstantModifiers) + ":" + Modifier.isFinal(privateConstantModifiers));
                System.out.println("privateConstant=" + privateConstant.getInt(null));
            }
        }
        """#

        try withWorkspace { root in
            let compiled = try compile(source, root: root, mode: .jvmJar)
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
            let artifact = root.appendingPathComponent("hello.jar").path
            let runtime = try m11Runtime()
            let bytecode = try javap(["-c", "-classpath", artifact, "HelloKt"])
            try #require(bytecode.exitCode == 0, "\(bytecode.stderr)")
            for instruction in ["iadd", "isub", "imul", "idiv", "irem"] {
                #expect(bytecode.stdout.contains(" " + instruction), "\(bytecode.stdout)")
            }
            #expect(bytecode.stdout.contains("Field Obj.mutable:I"))
            #expect(bytecode.stdout.contains("Field Holder.exposed:I"))
            let instructions = bytecode.stdout.split(separator: "\n")
            #expect(instructions.contains { $0.contains("putfield") && $0.contains("Field Holder.mutableInstance:I") })
            #expect(instructions.contains { $0.contains("putstatic") && $0.contains("Field Obj.mutable:I") })
            #expect(instructions.contains { $0.contains("putstatic") && $0.contains("Field CompanionHolder.mutable:I") })
            #expect(bytecode.stdout.contains("Method Holder.getOrdinary:()I"))
            #expect(bytecode.stdout.contains("Method Holder.getCustom:()I"))

            _ = try jvmTool("kotlinc", ["-nowarn", "-include-runtime", "hello.kt", "-d", "reference.jar"], root: root)
            try javaSource.write(to: root.appendingPathComponent("Probe.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["Probe.java"], root: root)

            let referenceClasspath = root.path + ":" + root.appendingPathComponent("reference.jar").path + ":" + runtime
            try """
            fun main() {
                val holder = Holder()
                holder.mutableInstance += 3
                Obj.mutable += 2
                CompanionHolder.mutable += 2
                check(holder.mutableInstance == 7 && Obj.mutable == 9 && CompanionHolder.mutable == 17)
                check(holder.exposed == 11 && Obj.value == 42 && CompanionHolder.exposed == 13)
                check(holder.ordinary == 5 && holder.custom == 6)
                println("OK")
            }
            """.write(to: root.appendingPathComponent("FieldConsumer.kt"), atomically: true, encoding: .utf8)
            let consumer = root.appendingPathComponent("consumer.jar").path
            let build = try jvmTool("kotlinc", ["FieldConsumer.kt", "-cp", artifact + ":" + runtime, "-d", consumer], root: root)
            try #require(build.exitCode == 0, "\(build.stderr)")
            for provider in [referenceClasspath, artifact + ":" + runtime] {
                let result = try java(["-cp", consumer + ":" + provider, "FieldConsumerKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == "OK\n")
            }
            let reference = try java(["-cp", referenceClasspath, "Probe"])
            let candidate = try java(["-cp", root.path + ":" + artifact + ":" + runtime, "Probe"])
            #expect(candidate.stdout == reference.stdout)
            #expect(candidate.stdout == """
            valueModifiers=true:true:true
            value=42
            mutableModifiers=true:true:false
            mutableBefore=7
            mutableAfter=9
            exposedModifiers=true:false:true
            exposed=11
            ordinaryModifiers=false:true
            ordinary=5
            companionExposedModifiers=true:true:true
            companionExposed=13
            companionMutableModifiers=true:true:false
            companionMutableBefore=15
            companionMutableAfter=17
            direct=11:7:1:5:6:19
            collisionBacking=1
            collisionExposedStatic=true
            collisionExposed=2
            valuesGeneric=java.util.List<java.lang.String>
            publicStaticType=java.util.Set
            publicStaticGeneric=java.util.Set<java.lang.Integer>
            publicStatic=[2]
            publicInstanceType=java.util.List
            publicInstanceGeneric=java.util.List<java.lang.String>
            publicInstance=[a]
            privateConstantModifiers=true:true:true
            privateConstant=2
            """ + "\n")
            #expect(reference.stderr.isEmpty)
            #expect(candidate.stderr.isEmpty)
        }
    }

    @Test
    func rejectsEnumEntryCollisionWithRenamedBackingField() throws {
        let source = """
        enum class Holder {
            `x$1`;
            val x: Holder? = null
            companion object {
                @JvmField val x: Holder? = null
            }
        }
        fun main() {}
        """
        try withWorkspace { root in
            try assertJVMDiagnosticsInWorkspace(source, root: root, messageContains: "platform declaration clash", severity: .error, expectedExitCode: 1)

            do {
                _ = try jvmTool("kotlinc", ["-nowarn", "hello.kt", "-d", "reference.jar"], root: root)
                Issue.record("kotlinc accepted an enum entry collision with a renamed backing field")
            } catch CommandRunnerError.nonZeroExit(let error) {
                #expect(error.exitCode != 0)
                #expect(error.stderr.contains("platform declaration clash"), "\(error.stderr)")
            }
        }
    }

    @Test
    func privateCompanionConstantCollisionKeepsReflectionFieldSignature() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            class Holder {
                @JvmField var x: String = "a"
                companion object {
                    private const val x: Int = 2
                    fun readReflected(): Any? {
                        val property = Holder.Companion::class.members.first { it.name == "x" } as kotlin.reflect.KProperty1<Holder.Companion, Any?>
                        return property.get(this)
                    }
                }
            }
            fun main() {
                println(Holder.readReflected())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("hello.kt", source)], classpath: [library.path], mainClass: "HelloKt", expected: "2\n", expectEmptyStderr: true)
        }
    }

    @Test
    func rejectsExposedJvmFieldPlatformClash() throws {
        let source = """
        class Holder {
            @JvmField var x: Int = 1
            companion object {
                @JvmField var x: Int = 2
            }
        }
        fun main() {}
        """
        try withWorkspace { root in
            try assertJVMDiagnosticsInWorkspace(source, root: root, messageContains: "platform declaration clash", severity: .error, expectedExitCode: 1)

            do {
                _ = try jvmTool("kotlinc", ["-nowarn", "hello.kt", "-d", "reference.jar"], root: root)
                Issue.record("kotlinc accepted an exposed field platform clash")
            } catch CommandRunnerError.nonZeroExit(let error) {
                #expect(error.exitCode != 0)
                #expect(error.stderr.contains("platform declaration clash"), "\(error.stderr)")
            }
        }
    }

    @Test
    func interfaceCompanionJvmFieldsAreInitializedOnTheOwnerInterface() throws {
        let source = """
        interface ITest {
            companion object {
                @JvmField val first: Int = 10
                @JvmField val x: Int = foo() + first
                @JvmField val y: Int = x + 1
                @JvmField val items: List<String> = listOf("a")
                @JvmField val maybeItems: List<String>? = listOf("b")
                init { foo() }
                private fun foo(): Int = 3
            }
        }
        fun main() {}
        """
        let javaSource = #"""
        import java.lang.reflect.Field;
        import java.lang.reflect.Modifier;

        public class Probe {
            private static String modifiers(Field field) {
                int modifiers = field.getModifiers();
                return Modifier.isPublic(modifiers) + ":" + Modifier.isStatic(modifiers) + ":" + Modifier.isFinal(modifiers);
            }

            public static void main(String[] args) throws Exception {
                Class<?> owner = Class.forName("ITest");
                Field first = owner.getDeclaredField("first");
                Field x = owner.getDeclaredField("x");
                Field y = owner.getDeclaredField("y");
                Field items = owner.getDeclaredField("items");
                Field maybeItems = owner.getDeclaredField("maybeItems");
                System.out.println("first=" + modifiers(first) + ":" + first.getInt(null));
                System.out.println("x=" + modifiers(x) + ":" + x.getInt(null));
                System.out.println("y=" + modifiers(y) + ":" + y.getInt(null));
                System.out.println("items=" + items.getGenericType().getTypeName() + ":" + ((java.util.List<?>) items.get(null)).size());
                System.out.println("maybeItems=" + maybeItems.getGenericType().getTypeName() + ":" + ((java.util.List<?>) maybeItems.get(null)).size());

                Class<?> companion = Class.forName("ITest$Companion");
                boolean companionHasExposedField = false;
                for (String name : new String[] {"first", "x", "y", "items", "maybeItems"}) {
                    try {
                        companion.getDeclaredField(name);
                        companionHasExposedField = true;
                    } catch (NoSuchFieldException expected) {
                    }
                }
                boolean companionHasAccessors = false;
                for (String name : new String[] {"getFirst", "getX", "getY", "getItems", "getMaybeItems"}) {
                    try {
                        companion.getDeclaredMethod(name);
                        companionHasAccessors = true;
                    } catch (NoSuchMethodException expected) {
                    }
                }
                System.out.println("companionHasExposedField=" + companionHasExposedField);
                System.out.println("companionHasAccessors=" + companionHasAccessors);
            }
        }
        """#

        try withWorkspace { root in
            let compiled = try compile(source, root: root, mode: .jvmJar)
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
            let artifact = root.appendingPathComponent("hello.jar").path
            let interfaceArtifact = root.appendingPathComponent("interface.jar")
            try FileManager.default.copyItem(atPath: artifact, toPath: interfaceArtifact.path)
            let runtime = try m11Runtime()

            _ = try jvmTool("kotlinc", ["-nowarn", "-include-runtime", "hello.kt", "-d", "reference.jar"], root: root)
            try javaSource.write(to: root.appendingPathComponent("Probe.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["Probe.java"], root: root)

            let referenceClasspath = root.path + ":" + root.appendingPathComponent("reference.jar").path + ":" + runtime
            let reference = try java(["-cp", referenceClasspath, "Probe"])
            let candidate = try java(["-cp", root.path + ":" + artifact + ":" + runtime, "Probe"])
            #expect(candidate.stdout == reference.stdout)
            #expect(candidate.stdout == """
            first=true:true:true:10
            x=true:true:true:13
            y=true:true:true:14
            items=java.util.List<java.lang.String>:1
            maybeItems=java.util.List<java.lang.String>:1
            companionHasExposedField=false
            companionHasAccessors=false
            """ + "\n")

            let consumer = try compile("""
            fun main() {
                println(ITest.x)
                println(ITest.Companion.x)
                val items: List<String> = ITest.items
                println(items.size)
                println(ITest.Companion.items.first())
                val maybeItems: List<String>? = ITest.maybeItems
                println(maybeItems?.size)
            }
            """, root: root, mode: .jvmJar, classpath: [interfaceArtifact.path])
            #expect(consumer.0 == 0, "\(consumer.1.map(\.message))")
            let consumerExecution = try java(["-cp", artifact + ":" + interfaceArtifact.path + ":" + runtime, "HelloKt"])
            #expect(consumerExecution.stdout == "13\n13\n1\na\n1\n")
            #expect(consumerExecution.stderr.isEmpty)

            try assertJVMDiagnosticsInWorkspace(
                """
            fun main() {
                val items: List<String> = ITest.maybeItems
                println(items.size)
            }
            """,
                root: root,
                messageContains: "type mismatch",
                severity: .error,
                expectedExitCode: 1,
                classpath: [interfaceArtifact.path]
            )

            #expect(reference.stderr.isEmpty)
            #expect(candidate.stderr.isEmpty)
        }
    }

    @Test
    func interfaceCompanionJvmFieldInitializerSupportsInterfaceSuperCalls() throws {
        let source = """
        interface Base {
            fun seed(): Int = 4
            var slot: Int
                get() = 0
                set(value) {}
        }
        interface ITest {
            companion object : Base {
                @JvmField val x: Int = run {
                    super<Base>.slot = 4
                    super<Base>.seed()
                }
            }
        }
        fun main() { println(ITest.x) }
        """

        try withWorkspace { root in
            let compiled = try compile(source, root: root, mode: .jvmJar)
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
            let artifact = root.appendingPathComponent("hello.jar").path
            let runtime = try m11Runtime()
            _ = try jvmTool("kotlinc", ["-nowarn", "-include-runtime", "hello.kt", "-d", "reference.jar"], root: root)

            let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path, "HelloKt"])
            let candidate = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
            #expect(candidate.stdout == reference.stdout)
            #expect(candidate.stdout == "4\n")
            #expect(reference.stderr.isEmpty)
            #expect(candidate.stderr.isEmpty)
        }
    }


    @Test
    func authoredTopLevelJvmFieldRemainsImportableFromTheGeneratedFacade() throws {
        try withWorkspace { root in
            let library = """
            package fields
            @JvmField val exposed: Int = 7
            val ordinary: Int = 2
            """
            let result = try compile(library, root: root, mode: .jvmJar, inputName: "Fields.kt")
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let consumer = """
            import fields.exposed
            import fields.ordinary
            fun main() { println(exposed + ordinary) }
            """
            try assertJVMOutputInWorkspace(
                consumer, root: root, expected: "9\n",
                classpath: [root.appendingPathComponent("hello.jar").path],
                runtimeClasspath: m11Runtime().components(separatedBy: ":")
            )
        }
    }

    @Test
    func importedAccessorlessJvmFieldsBindToPhysicalFields() throws {
        let library = """
        class C {
            @JvmField val x: String? = null
            val y: Int
                get() = 1
        }
        open class ProtectedBase {
            protected val protectedValue: String? = null
            val y: Int
                get() = 1
        }
        open class ProtectedFieldBase {
            @JvmField protected val exposedValue: String? = null
            val y: Int
                get() = 1
        }
        object Factory {
            fun makeC(): C = C()
        }
        object O {
            const val answer: Int = 3
        }
        """
        let consumer = """
        fun main() {
            println(Factory.makeC().x?.length ?: 4)
            println(O.answer)
        }
        """

        try withWorkspace { root in
            try library.write(to: root.appendingPathComponent("lib.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-nowarn", "lib.kt", "-d", "lib.jar"], root: root)
            let libraryArtifact = root.appendingPathComponent("lib.jar").path
            let archive = try ZipArchive(data: Data(contentsOf: root.appendingPathComponent("lib.jar")))
            let publicEntry = try #require(archive.entries.first { $0.name == "C.class" })
            var publicReader = JVMClassReader(bytes: Array(try archive.contents(of: publicEntry)))
            #expect(try publicReader.read().kotlinMemberProperties["x"]?.getter.isAccessorlessField == true)
            let protectedEntry = try #require(archive.entries.first { $0.name == "ProtectedBase.class" })
            var protectedReader = JVMClassReader(bytes: Array(try archive.contents(of: protectedEntry)))
            let protectedProperty = try #require(protectedReader.read().kotlinMemberProperties["protectedValue"])
            #expect(protectedProperty.getter.isProtected)
            let protectedFieldEntry = try #require(archive.entries.first { $0.name == "ProtectedFieldBase.class" })
            var protectedFieldReader = JVMClassReader(bytes: Array(try archive.contents(of: protectedFieldEntry)))
            #expect(try protectedFieldReader.read().kotlinMemberProperties["exposedValue"]?.getter.isAccessorlessField == true)
            let runtime = try m11Runtime()
            try assertJVMOutputInWorkspace(consumer, root: root, expected: "4\n3\n", classpath: [libraryArtifact], runtimeClasspath: runtime.components(separatedBy: ":"), useJarLauncher: false)
        }
    }

    @Test
    func importedMutableJvmFieldsWriteToTheirPhysicalOwners() throws {
        let library = """
        package fields
        class Holder {
            @JvmField var actual: Int = 3
            @JvmField val fixed: Int = 4
        }
        object Factory { fun make(): Holder = Holder() }
        object Obj {
            @JvmField var mutable: Int = 7
            @JvmField val value: Int = 42
        }
        class Outer {
            companion object {
                @JvmField var exposed: Int = 8
                @JvmField val fixed: Int = 11
            }
        }
        """
        let consumer = """
        import fields.Factory
        import fields.Obj
        import fields.Outer
        fun main() {
            val h = Factory.make()
            h.actual += 11
            Obj.mutable += 12
            Outer.exposed += 13
            println(h.actual)
            println(h.fixed)
            println(Obj.mutable)
            println(Obj.value)
            println(Outer.exposed)
            println(Outer.fixed)
        }
        """
        let invalid = """
        import fields.Factory
        import fields.Obj
        import fields.Outer
        fun invalid() {
            Factory.make().fixed = 42
            Obj.value = 42
            Outer.fixed = 42
        }
        """

        try withWorkspace { root in
            try library.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let build = try jvmTool("kotlinc", ["Provider.kt", "-d", "fields.jar"], root: root)
            try #require(build.exitCode == 0, "\(build.stderr)")
            let artifact = root.appendingPathComponent("fields.jar").path
            let runtime = try m11Runtime().components(separatedBy: ":")
            try assertJVMOutputInWorkspace(
                consumer, root: root, expected: "14\n4\n19\n42\n21\n11\n",
                classpath: [artifact], runtimeClasspath: runtime
            )
            let bytecode = try javap(["-c", "-classpath", root.appendingPathComponent("classes").path, "HelloKt"])
            try #require(bytecode.exitCode == 0, "\(bytecode.stderr)")
            let instructions = bytecode.stdout.split(separator: "\n")
            #expect(instructions.contains { $0.contains("putfield") && $0.contains("Field fields/Holder.actual:I") })
            #expect(instructions.contains { $0.contains("putstatic") && $0.contains("Field fields/Obj.mutable:I") })
            #expect(instructions.contains { $0.contains("putstatic") && $0.contains("Field fields/Outer.exposed:I") })
            let rejected = try compile(invalid, root: root, inputName: "Reject.kt", classpath: [artifact])
            #expect(rejected.0 != 0)
            #expect(rejected.1.filter { $0.code == "KSWIFTK-SEMA-0014" }.count == 3)
        }
    }

    @Test
    func interfaceCompanionMovedMetadataIsScopedToInterfaceCompanions() throws {
        let source = """
        interface InterfaceHolder {
            companion object {
                @JvmField val x: Int = 3
            }
        }
        class ClassHolder {
            companion object {
                @JvmField val x: Int = 4
            }
        }
        fun main() {}
        """
        try withWorkspace { root in
            let compiled = try compile(source, root: root, mode: .jvmJar)
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
            let archive = try ZipArchive(data: Data(contentsOf: root.appendingPathComponent("hello.jar")))
            func moved(_ entryName: String) throws -> Bool {
                let entry = try #require(archive.entries.first { $0.name == entryName })
                var reader = JVMClassReader(bytes: Array(try archive.contents(of: entry)))
                return try reader.read().kotlinMovedInterfaceCompanionProperties.contains("x")
            }
            #expect(try moved("InterfaceHolder$Companion.class"))
            #expect(try !moved("ClassHolder$Companion.class"))
        }
    }

    @Test
    func rejectsInvalidInterfaceCompanionJvmFieldShapes() throws {
        for (_, members) in [
            ("var", "@JvmField var x: Int = 3"),
            ("private", "@JvmField private val x: Int = 3"),
            ("const", "@JvmField const val x: Int = 3"),
            ("custom accessor", "@JvmField val x: Int = 3\n            get() = field"),
            ("mixed ordinary property", "@JvmField val x: Int = 3\n            val ordinary: Int = 4"),
        ] {
            try assertJVMDiagnostics(
                """
            interface ITest {
                companion object {
                    \(members)
                }
            }
            fun main() {}
            """,
                messageContains: "interface companions",
                severity: .error,
                expectedExitCode: 1
            )
        }
    }

    @Test
    func rejectsJvmFieldOnPropertyWithoutBackingField() throws {
        let source = """
        object Obj {
            @JvmField val computed: Int get() = 42
        }
        fun main() {}
        """
        try withWorkspace { root in
            try assertJVMDiagnosticsInWorkspace(source, root: root, messageContains: "backing field", severity: .error, expectedExitCode: 1, outputShouldBeAbsent: true)

            do {
                _ = try jvmTool("kotlinc", ["-nowarn", "hello.kt", "-d", "reference.jar"], root: root)
                Issue.record("kotlinc accepted @JvmField on a property without a backing field")
            } catch CommandRunnerError.nonZeroExit(let error) {
                #expect(error.exitCode != 0)
            }
        }
    }
}
#endif
