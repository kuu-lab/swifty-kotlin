import struct CompilerJVMABI.JVMImportedComposeCall
import Foundation

/// The semantic phase consumes only declaration provenance and a binding
/// operation. No classfile reader, class metadata, or backend method records
/// cross this interface; the frontend remains the owner of those facts.
protocol JVMSemaClasspathAttachment: AnyObject {
    var importedSourceFileIDs: Set<FileID> { get }
    var declarationFiles: Set<FileID> { get }
    var classpathStubFiles: Set<FileID> { get }
    var projectsCoroutineContextIsActive: Bool { get }
    func isPackagePrivateImportedClass(file: FileID) -> Bool
    func projectedDirectInterfaceSuspendMemberOwners(owner: String, name: String, arity: Int) -> [String]
    func needsEarlyNominalHeader(file: FileID) -> Bool
    func bind(in ctx: CompilationContext, sema: SemaModule) throws
}

/// The same installed attachment also supplies JVM-specific code generation
/// queries. These are read-only views, not a second classpath index. Classfile
/// building/injection operations remain on the concrete frontend implementation.
protocol JVMClasspathAttachment: JVMSemaClasspathAttachment {
    var classes: [String: JVMClassInfo] { get }
    var methods: [SymbolID: JVMForeignMethod] { get }
    var extensionSymbols: Set<SymbolID> { get }
    var importedDefaultMethods: [SymbolID: JVMForeignMethod] { get }
    var importedValueParameterConstructors: [SymbolID: (bridge: JVMForeignMethod, defaults: JVMForeignMethod?)] { get }
    var importedConstructorDefaults: [SymbolID: JVMForeignMethod] { get }
    var importedComposableParameters: [SymbolID: Set<Int>] { get }
    var importedTopLevelGetters: [SymbolID: JVMForeignMethod] { get }
    var importedComposeCalls: [SymbolID: JVMImportedComposeCall] { get }
    var importedComposableSymbols: Set<SymbolID> { get }
    var composeContentSymbols: Set<SymbolID> { get }
    var fallbackClassFiles: [(String, Data)] { get }
    var metroAnnotatedClasses: [JVMClassInfo] { get }
    var hasComposeRuntime: Bool { get }
    var compositionLocalGetter: JVMForeignMethod? { get }
    var oneTimeWorkRequestConstructor: JVMForeignMethod? { get }
    var glanceActivityAction: (ordinary: JVMForeignMethod, defaults: JVMForeignMethod)? { get }
    var contextServiceMethod: JVMForeignMethod? { get }
    var hiltViewModelMethods: (owner: JVMForeignMethod, factory: JVMForeignMethod, model: JVMForeignMethod)? { get }

    func sourceClassName(file: FileID) -> String?
    func method(for symbol: SymbolID) -> JVMForeignMethod?
    func physicalSuspendInterfaceDefaultMethod(for symbol: SymbolID, name: String, descriptor: String) -> JVMForeignMethod?
    func isExtension(_ symbol: SymbolID) -> Bool
    func hasClassFile(_ name: String) -> Bool
    func hierarchyClassInfo(_ name: String) -> JVMClassInfo?
    func isJavaConcurrentMapClass(_ name: String) -> Bool
    func isJavaCollectionOrMapClass(_ name: String) -> Bool
    func inheritsJavaType(_ name: String, _ target: String) -> Bool
    func importedValueCarrier(for type: JVMValueType) -> JVMValueType?
    func kotlinMetadata(_ info: JVMClassInfo) -> JVMKotlinClassMetadata?
    func kotlinFunction(_ method: JVMForeignMethod) -> JVMKotlinFunctionInfo?
    func annotationElements(of info: JVMClassInfo) -> [(name: String, type: JVMValueType, defaultValue: JVMAnnotationValue?, isVararg: Bool)]
    func pluginFile(for key: JVMPluginFileStateKey) -> FileID?
    func metroClassInfo(_ name: String) -> JVMClassInfo?
    func metroFactoryInstance(_ factory: String) -> JVMField?
    func metroGraphInvoker(_ graph: String) -> (JVMField, JVMForeignMethod)?
}

extension JVMClasspathIndex: JVMClasspathAttachment {
    var importedSourceFileIDs: Set<FileID> { Set(sourceClasses.keys) }

    func sourceClassName(file: FileID) -> String? {
        sourceClasses[file]?.name
    }

    func isPackagePrivateImportedClass(file: FileID) -> Bool {
        sourceClasses[file].map { $0.flags & 1 == 0 } ?? false
    }

    func needsEarlyNominalHeader(file: FileID) -> Bool {
        sourceClasses[file]?.name.hasPrefix("kotlinx/coroutines/") == true
            || (declarationFiles.contains(file)
                && ["java/io/InputStream", "java/io/OutputStream", "java/io/Reader", "java/io/Writer", "java/io/ByteArrayOutputStream", "java/io/BufferedInputStream"].contains(sourceClasses[file]?.name ?? ""))
    }
}
