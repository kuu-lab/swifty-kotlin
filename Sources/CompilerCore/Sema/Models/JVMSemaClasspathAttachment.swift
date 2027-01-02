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
