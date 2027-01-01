import kotlin.metadata.*;
import kotlin.metadata.jvm.*;
import org.jetbrains.org.objectweb.asm.ClassReader;
import org.jetbrains.org.objectweb.asm.tree.ClassNode;

import java.io.*;
import java.util.*;
import java.util.jar.JarFile;
import java.util.stream.Collectors;

final class Producer {
    private static String[] strings(Map<String, Object> fields, String name) {
        return ((List<?>) fields.getOrDefault(name, List.of())).toArray(String[]::new);
    }

    private static KotlinClassMetadata metadata(ClassNode node) {
        if (node.visibleAnnotations == null) return null;
        for (var a : node.visibleAnnotations) {
            if (!"Lkotlin/Metadata;".equals(a.desc)) continue;
            var fields = new HashMap<String, Object>();
            for (int i = 0; i < a.values.size(); i += 2) {
                fields.put((String) a.values.get(i), a.values.get(i + 1));
            }
            var version = ((List<?>) fields.get("mv")).stream().mapToInt(n -> (int) n).toArray();
            return KotlinClassMetadata.readStrict(new KotlinClassHeader(
                (Integer) fields.get("k"), version, strings(fields, "d1"), strings(fields, "d2"),
                (String) fields.get("xs"), (String) fields.get("pn"), (Integer) fields.get("xi")));
        }
        return null;
    }

    private static String type(KmType t) {
        if (t == null) return "";
        String base = switch (t.getClassifier()) {
            case KmClassifier.Class c -> c.getName();
            case KmClassifier.TypeAlias a -> a.getName();
            case KmClassifier.TypeParameter p -> "#" + p.getId();
            default -> throw new IllegalArgumentException("Unknown type " + t);
        };
        if (!t.getArguments().isEmpty()) {
            base += t.getArguments().stream().map(arg -> arg.getType() == null ? "*" : type(arg.getType()))
                .collect(Collectors.joining(",", "<", ">"));
        }
        return base + (Attributes.isNullable(t) ? "?" : "");
    }

    private static String parameter(KmValueParameter p) {
        if (p.getVarargElementType() == null) return type(p.getType());
        return "vararg " + type(p.getVarargElementType());
    }

    private static void emit(ClassNode owner, String facade, String container, String kind, String name,
                             String receiver, String args, String result, boolean inline,
                             Visibility visibility, JvmMethodSignature sig) {
        if (sig == null) return;
        var method = owner.methods.stream().filter(m ->
            sig.getName().equals(m.name) && sig.getDescriptor().equals(m.desc)).findFirst();
        var access = method.map(m -> Integer.toHexString(m.access)).orElse("");
        var generic = method.map(m -> m.signature).orElse("");
        boolean inlineOnly = method.map(m -> m.invisibleAnnotations != null && m.invisibleAnnotations.stream()
            .anyMatch(a -> a.desc.equals("Lkotlin/internal/InlineOnly;"))).orElse(false);
        String pkg = owner.name.substring(0, owner.name.lastIndexOf('/')).replace('/', '.');
        System.out.println(String.join("\t", pkg, container, kind, name, receiver, args, result,
            owner.name, facade, sig.getName(), sig.getDescriptor(), generic, visibility.toString(),
            access, Boolean.toString(inline), Boolean.toString(inlineOnly)));
    }

    private static void visit(ClassNode owner) {
        var metadata = metadata(owner);
        String facade = owner.name;
        String container = "";
        KmDeclarationContainer data;
        if (metadata instanceof KotlinClassMetadata.FileFacade file) {
            data = file.getKmPackage();
        } else if (metadata instanceof KotlinClassMetadata.MultiFileClassPart part) {
            data = part.getKmPackage();
            facade = part.getFacadeClassName();
        } else if (metadata instanceof KotlinClassMetadata.Class cls) {
            var klass = cls.getKmClass();
            container = klass.getName().substring(klass.getName().lastIndexOf('/') + 1);
            for (var ctor : klass.getConstructors()) {
                emit(owner, facade, container, "constructor", "<init>", "",
                    ctor.getValueParameters().stream().map(Producer::parameter).collect(Collectors.joining(";")),
                    "", false, Attributes.getVisibility(ctor), JvmExtensionsKt.getSignature(ctor));
            }
            data = klass;
        } else return;
        for (var f : data.getFunctions()) {
            emit(owner, facade, container, "fun", f.getName(), type(f.getReceiverParameterType()),
                f.getValueParameters().stream().map(Producer::parameter).collect(Collectors.joining(";")),
                type(f.getReturnType()), Attributes.isInline(f), Attributes.getVisibility(f),
                JvmExtensionsKt.getSignature(f));
        }
        for (var p : data.getProperties()) {
            emit(owner, facade, container, Attributes.isVar(p) ? "var" : "val", p.getName(),
                type(p.getReceiverParameterType()), "", type(p.getReturnType()),
                Attributes.isInline(p.getGetter()), Attributes.getVisibility(p),
                JvmExtensionsKt.getGetterSignature(p));
        }
    }

    public static void main(String[] args) throws IOException {
        try (var jar = new JarFile(args[0])) {
            for (var file : Collections.list(jar.entries())) {
                if (!file.getName().startsWith("kotlin/") || !file.getName().endsWith(".class")) continue;
                var node = new ClassNode();
                try (var input = jar.getInputStream(file)) {
                    new ClassReader(input.readAllBytes()).accept(node,
                        ClassReader.SKIP_CODE | ClassReader.SKIP_FRAMES | ClassReader.SKIP_DEBUG);
                }
                visit(node);
            }
        }
    }
}
