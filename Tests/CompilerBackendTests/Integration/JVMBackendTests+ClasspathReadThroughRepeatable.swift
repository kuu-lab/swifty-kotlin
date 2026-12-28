#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedReadOnlyMapKeepsCovariantViewsAndPersistentMethods() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            interface Keys<E> : Set<E>
            private class KeySet<E>(source: Set<E>) : Keys<E>, Set<E> by source
            interface PersistentMap<K, V> : Map<K, V> {
                override val keys: Keys<K>
                fun clear(): PersistentMap<K, V>
            }
            private class Persistent<K, V>(private val source: Map<K, V>) : PersistentMap<K, V>, Map<K, V> by source {
                override val keys: Keys<K> get() = KeySet(source.keys)
                override fun clear(): PersistentMap<K, V> = Persistent(emptyMap())
            }
            fun entries(): PersistentMap<String, Int> = Persistent(mapOf("DroidKaigi" to 1))
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.entries
            fun main() {
                val entries = entries()
                val keys: Set<String> = entries.keys
                println(keys.first())
                val cleared = entries.clear() as Map<*, *>
                println(cleared.size)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "DroidKaigi\n0\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func classpathRepeatableAnnotationUsesTheOriginalContainer() throws {
        try withWorkspace { root in
            let dependency = """
            package api;
            import java.lang.annotation.Repeatable;
            import java.lang.annotation.Retention;
            import java.lang.annotation.RetentionPolicy;
            @Retention(RetentionPolicy.RUNTIME)
            @Repeatable(Note.Notes.class)
            public @interface Note {
                String value();
                @Retention(RetentionPolicy.RUNTIME)
                public @interface Notes { Note[] value(); }
            }
            """
            try dependency.write(to: root.appendingPathComponent("Note.java"), atomically: true, encoding: .utf8)
            let secondDependency = """
            package api;
            import java.lang.annotation.Repeatable;
            import java.lang.annotation.Retention;
            import java.lang.annotation.RetentionPolicy;
            @Retention(RetentionPolicy.RUNTIME)
            @Repeatable(Mark.Marks.class)
            public @interface Mark {
                String value();
                @Retention(RetentionPolicy.RUNTIME)
                public @interface Marks { Mark[] value(); }
            }
            """
            try secondDependency.write(to: root.appendingPathComponent("Mark.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes")
            try FileManager.default.createDirectory(at: classes, withIntermediateDirectories: true)
            let compiled = try jvmTool("javac", ["-d", classes.path, "Note.java", "Mark.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let source = """
            import api.Note
            import api.Mark
            @Note("first")
            @Mark("mark-one")
            @Note("second")
            @Mark("mark-two")
            class Subject
            """
            let classpath = [classes.path]
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Subject.kt", source)], name: "app.jar", classpath: classpath)
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let annotationDump = try javap(["-v", "-classpath", app.path + ":" + classes.path, "Subject"])
            try #require(annotationDump.exitCode == 0, "\(annotationDump.stderr)")
            let visible = try #require(annotationDump.stdout.range(of: "RuntimeVisibleAnnotations:"))
            let annotations = annotationDump.stdout[visible.upperBound...]
            let notes = try #require(annotations.range(of: "api.Note$Notes("))
            let marks = try #require(annotations.range(of: "api.Mark$Marks("))
            try #require(notes.upperBound < marks.lowerBound)
            let noteValues = annotations[notes.upperBound..<marks.lowerBound]
            let first = try #require(noteValues.range(of: "first"))
            let second = try #require(noteValues.range(of: "second"))
            #expect(first.lowerBound < second.lowerBound)
            let markValues = annotations[marks.upperBound...]
            let markOne = try #require(markValues.range(of: "mark-one"))
            let markTwo = try #require(markValues.range(of: "mark-two"))
            #expect(markOne.lowerBound < markTwo.lowerBound)
            let caller = """
            import api.Note;
            class Runner {
                public static void main(String[] args) {
                    for (Note note : Subject.class.getAnnotationsByType(Note.class)) {
                        System.out.println(note.value());
                    }
                }
            }
            """
            try caller.write(to: root.appendingPathComponent("Runner.java"), atomically: true, encoding: .utf8)
            let runClasspath = ([app.path] + classpath).joined(separator: ":")
            let runner = try jvmTool("javac", ["-cp", runClasspath, "-d", classes.path, "Runner.java"], root: root)
            try #require(runner.exitCode == 0, "\(runner.stderr)")
            let run = try java(["-Xverify:all", "-cp", runClasspath, "Runner"])
            #expect(run.stdout == "first\nsecond\n")
        }
    }
}
#endif
