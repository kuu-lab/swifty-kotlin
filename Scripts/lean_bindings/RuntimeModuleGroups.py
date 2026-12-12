"""Map original runtime namespaces to their consolidated Lean modules."""


RUNTIME_MODULES = {
    **dict.fromkeys(
        (
            "CompactIndexScalarDecode",
            "CompactIndexScalarEncode",
            "CompactMetadataIndex",
            "ExternalCalleeEntryKey",
            "ExternalCalleeNames",
            "ExternalCalleeNamesFFI",
            "ExternalPhysicalSignature",
            "KClassAncestorRegistration",
            "KClassSupertypes",
            "KotlinMetadata",
            "KotlinMetadataD1Decode",
            "LibraryManifestSchemaFFI",
            "ReflectionMetadataSerialization",
            "SignatureClassRefs",
        ),
        "ParserProofs.Runtime.ReflectionMetadataRuntime",
    ),
    **dict.fromkeys(
        (
            "BoxingDecision",
            "BundledPredeclare",
            "BundledStdlibPackageSelection",
            "PhysicalFieldIndex",
            "PhysicalRepr",
            "PoolPlacement",
            "RuntimeArrayComponentFFI",
            "RuntimeObjectDiscoveryFFI",
            "RuntimePackageRootSelection",
            "RuntimeReflectionRecord",
            "RuntimeVariant",
            "StdlibArtifactCompatibilityFFI",
            "StdlibArtifactResolutionFFI",
            "StdlibDelegateFactory",
            "StdlibPackageInclusion",
            "StdlibTemplate",
            "ValueClassCarrier",
            "ValueClassReadPlan",
        ),
        "ParserProofs.Runtime.StdlibRuntimeSupportRuntime",
    ),
    **dict.fromkeys(
        (
            "CollectionFallbackElementFFI",
            "ConstantIntegerArithmetic",
            "FloatingPointRangeContains",
            "IntegerNarrowing",
            "IntroducedAtPlans",
            "IntroducedAtVersion",
            "IterableElementPlan",
            "JavaPlatformNullArgument",
            "JavaPlatformNullReturn",
            "JavaProperties",
            "JsExportDeclarationPlan",
            "JsExportFunctionChecks",
            "XMLEntity",
        ),
        "ParserProofs.Runtime.PlatformInteropRuntime",
    ),
}


def runtime_module_for_function(function):
    """Return the module containing a function without changing its namespace."""
    feature = function.split(".")[-2]
    return RUNTIME_MODULES.get(feature, function.rsplit(".", 1)[0])
