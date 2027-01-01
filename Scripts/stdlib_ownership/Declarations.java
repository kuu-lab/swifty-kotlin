import com.intellij.openapi.util.Disposer;
import com.intellij.psi.PsiComment;
import com.intellij.psi.PsiElement;
import com.intellij.psi.PsiErrorElement;
import com.intellij.psi.PsiWhiteSpace;
import com.intellij.psi.util.PsiTreeUtil;
import org.jetbrains.kotlin.cli.jvm.compiler.EnvironmentConfigFiles;
import org.jetbrains.kotlin.cli.jvm.compiler.KotlinCoreEnvironment;
import org.jetbrains.kotlin.config.CompilerConfiguration;
import org.jetbrains.kotlin.lexer.KtTokens;
import org.jetbrains.kotlin.psi.*;

import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.stream.Collectors;

class Declarations {
    private final String file;
    private final String source;
    private final String pkg;

    private static void tokens(PsiElement node, StringJoiner result) {
        if (node instanceof PsiWhiteSpace || node instanceof PsiComment) return;
        if (node.getFirstChild() == null) {
            result.add(node.getText());
        } else {
            for (var part = node.getFirstChild(); part != null; part = part.getNextSibling()) {
                tokens(part, result);
            }
        }
    }

    private static String spelling(PsiElement node) {
        if (node == null) return "";
        var text = new StringJoiner(" ");
        tokens(node, text);
        return text.toString();
    }

    private static String field(String value) {
        return value.replace("\\", "\\\\").replace("\t", "\\t").replace("\r", "\\r").replace("\n", "\\n");
    }

    private void emit(KtDeclaration declaration, String... fields) {
        int offset = declaration.getTextRange().getStartOffset();
        long line = 1 + source.substring(0, offset).chars().filter(c -> c == '\n').count();
        System.out.println(file + "\t" + line + "\t" + pkg + "\t" +
            Arrays.stream(fields).map(Declarations::field).collect(Collectors.joining("\t")));
    }

    private static String type(KtTypeReference ref, List<String> params) {
        return ref == null ? "" : type(ref.getTypeElement(), params);
    }

    private static String type(KtTypeElement t, List<String> params) {
        if (t instanceof KtNullableType nullable) return type(nullable.getInnerType(), params) + "?";
        if (t instanceof KtUserType nominal) {
            String name = nominal.getReferencedName();
            int idx = params.indexOf(name);
            if (idx >= 0) return "#" + idx;
            if (nominal.getTypeArguments().isEmpty()) return name;
            return name + nominal.getTypeArguments().stream()
                .map(arg -> arg.getTypeReference() == null ? "*" : type(arg.getTypeReference(), params))
                .collect(Collectors.joining(",", "<", ">"));
        }
        if (t instanceof KtFunctionType function) {
            var items = new ArrayList<String>();
            if (function.getReceiverTypeReference() != null) {
                items.add(type(function.getReceiverTypeReference(), params));
            }
            for (var param : function.getParameters()) items.add(type(param.getTypeReference(), params));
            String name = "Function" + items.size();
            items.add(type(function.getReturnTypeReference(), params));
            return name + "<" + String.join(",", items) + ">";
        }
        throw new IllegalArgumentException("Unsupported type " + t);
    }

    private void visit(KtDeclaration declaration, String owner, String parentVisibility) {
        var modifiers = spelling(declaration.getModifierList());
        String visibility = parentVisibility;
        if (declaration.hasModifier(KtTokens.PRIVATE_KEYWORD)) visibility = "private";
        else if (parentVisibility.equals("public")) {
            if (declaration.hasModifier(KtTokens.INTERNAL_KEYWORD)) visibility = "internal";
            else if (declaration.hasModifier(KtTokens.PROTECTED_KEYWORD)) visibility = "protected";
        }
        String name = declaration instanceof KtNamedDeclaration named ? named.getName() : null;
        String parameters = "", receiver = "", result = "", body = "", kind;
        String receiverKey = "", argumentKey = "";
        String types = "", constraints = "";
        if (declaration instanceof KtTypeParameterListOwner generic) {
            types = spelling(generic.getTypeParameterList());
            constraints = spelling(generic.getTypeConstraintList());
        }
        if (declaration instanceof KtClassOrObject nominal) {
            kind = nominal instanceof KtEnumEntry ? "entry"
                : nominal instanceof KtObjectDeclaration ? "object"
                : nominal instanceof KtClass c && c.isInterface() ? "interface" : "class";
            if (name == null) name = "Companion";
            emit(declaration, owner, name, kind, visibility, modifiers, types, constraints, "", "",
                 spelling(nominal.getSuperTypeList()), "", "", "");
            var nested = owner.isEmpty() ? name : owner + "." + name;
            var primary = nominal.getPrimaryConstructor();
            if (primary != null) {
                visit(primary, nested, visibility);
                for (var p : primary.getValueParameters()) {
                    if (p.hasValOrVar()) visit(p, nested, visibility);
                }
            }
            for (var member : nominal.getDeclarations()) visit(member, nested, visibility);
            return;
        }
        if (declaration instanceof KtCallableDeclaration callable) {
            var params = callable.getTypeParameters().stream().map(KtTypeParameter::getName).toList();
            receiverKey = type(callable.getReceiverTypeReference(), params);
            argumentKey = callable.getValueParameters().stream().map(p ->
                (p.isVarArg() ? "vararg " : "") + type(p.getTypeReference(), params))
                .collect(Collectors.joining(";"));
            receiver = spelling(callable.getReceiverTypeReference());
            result = spelling(callable.getTypeReference());
            parameters = callable.getValueParameters().stream()
                .map(p -> spelling(p).replace("\u001f", "\\u001f"))
                .collect(Collectors.joining("\u001f"));
            if (callable instanceof KtNamedFunction function) {
                kind = "fun";
                body = spelling(function.getBodyExpression());
            } else if (callable instanceof KtProperty property) {
                kind = property.isVar() ? "var" : "val";
                body = (spelling(property.getDelegateExpressionOrInitializer()) + " " +
                    property.getAccessors().stream().map(Declarations::spelling).collect(Collectors.joining(" "))).trim();
            } else if (callable instanceof KtConstructor<?> constructor) {
                kind = "constructor";
                name = "<init>";
                body = spelling(constructor.getBodyExpression());
            } else if (callable instanceof KtParameter property) {
                kind = property.isMutable() ? "var" : "val";
            } else {
                throw new IllegalArgumentException(file + ": " + callable.getClass());
            }
        } else if (declaration instanceof KtTypeAlias alias) {
            kind = "typealias";
            result = spelling(alias.getTypeReference());
        } else if (declaration instanceof KtAnonymousInitializer) {
            return;
        } else {
            throw new IllegalArgumentException(file + ": " + declaration.getClass());
        }
        emit(declaration, owner, Objects.requireNonNull(name), kind, visibility, modifiers, types, constraints,
             receiver, parameters, result, body, receiverKey, argumentKey);
    }

    Declarations(KtPsiFactory factory, String file, String text) {
        this.file = file;
        source = text;
        var tree = factory.createFile("Declarations.kt", text);
        pkg = tree.getPackageFqName().asString();
        if (!file.startsWith("jvm/") && !pkg.equals("kotlin") && !pkg.startsWith("kotlin.")) return;
        var problem = PsiTreeUtil.findChildOfType(tree, PsiErrorElement.class);
        if (problem != null) throw new IllegalArgumentException(file + " offset " +
            problem.getTextOffset() + ": " + problem.getErrorDescription());
        for (var declaration : tree.getDeclarations()) visit(declaration, "", "public");
    }

    public static void main(String[] args) throws IOException {
        var disposable = Disposer.newDisposable();
        try {
            var config = new CompilerConfiguration();
            org.jetbrains.kotlin.cli.FrontendConfigurationKeysKt.setExtensionsStorage(
                config, new org.jetbrains.kotlin.compiler.plugin.CompilerPluginRegistrar.ExtensionStorage());
            var env = KotlinCoreEnvironment.createForProduction(disposable, config,
                EnvironmentConfigFiles.JVM_CONFIG_FILES);
            var factory = new KtPsiFactory(env.getProject(), false);
            var input = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8));
            String row;
            while ((row = input.readLine()) != null) {
                int tab = row.indexOf('\t');
                new Declarations(factory, row.substring(0, tab),
                    new String(Base64.getDecoder().decode(row.substring(tab + 1)), StandardCharsets.UTF_8));
            }
        } finally {
            Disposer.dispose(disposable);
        }
    }
}
