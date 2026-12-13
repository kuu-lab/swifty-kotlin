"""Map retained runtime namespaces to their consolidated Lean modules."""


CONSOLIDATED_RUNTIME_MODULES = {
    **{
        f"ParserProofs.Runtime.{module}": "ParserProofs.Runtime.SemaLookupImportRuntime"
        for module in (
            "AdaptedReferenceRouting",
            "AdaptedReferenceTarget",
            "ClassifierLookupFFI",
            "ExplicitImportTier",
            "ImportedMethodResolutionFFI",
            "ImportedNominalLayoutValidation",
            "ImportedObjectDispatchReceiversFFI",
            "SymbolRecognition",
            "TextReferenceSelection",
        )
    },
    **{
        f"ParserProofs.Runtime.{module}": "ParserProofs.Runtime.SemaReceiverExtensionRuntime"
        for module in (
            "ArrayMemberFallback",
            "ComponentOperatorExtensionFFI",
            "DefinitelyNullReceiverCandidateSelection",
            "DefinitelyNullReceiverNullnessGate",
            "DefinitelyNullReceiverPreLookup",
            "DefinitelyNullReceiverResolverOutcome",
            "ExtensionCallArgumentApplicability",
            "ExtensionCallTypeArguments",
            "ExtensionShadowFilterScan",
            "ImplicitMemberProbe",
            "ImplicitPropertyReceiverFFI",
            "IndexedOperatorExtensionFFI",
            "LocalOperatorExtensionFFI",
            "RangeSourceMemberResolution",
            "SourceBackedFlatMapOverloadFFI",
        )
    },
    **{
        f"ParserProofs.Runtime.{module}": "ParserProofs.Runtime.SemaOverrideDispatchRuntime"
        for module in (
            "ArgumentMappingFFI",
            "DiamondOverrideFFI",
            "FunctionCallableArgumentShapeFFI",
            "MethodIdentity",
            "NominalInvokeApplicabilityFFI",
            "PrimitiveFloorDivOverride",
            "VirtualCallPlan",
        )
    },
}


def runtime_module_for_function(function):
    """Return the Lean file module that contains a described runtime function."""
    namespace = function.rsplit(".", 1)[0]
    return CONSOLIDATED_RUNTIME_MODULES.get(namespace, namespace)
