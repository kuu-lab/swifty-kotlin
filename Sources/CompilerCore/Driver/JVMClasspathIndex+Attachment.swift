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
