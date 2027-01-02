import struct CompilerJVMABI.JVMImportedComposeCall
import Foundation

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
