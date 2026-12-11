"""Resolve source feature namespaces to their consolidated Lean runtime module."""


RUNTIME_MODULE_BY_FEATURE = {
    "ErasedBridgeCastDecision": "TypeSAMSubtypeRuntime",
    "ErasedBridgeCastPlan": "TypeSAMSubtypeRuntime",
    "ErasedBridgeChecks": "TypeSAMSubtypeRuntime",
    "FunctionSubtype": "TypeSAMSubtypeRuntime",
    "FunctionTypeCallableReceiver": "TypeSAMSubtypeRuntime",
    "ImplicitReceiverNullabilityCompatibility": "TypeAliasNullReifiedRuntime",
    "MangledTypeParameterIDs": "TypeSAMSubtypeRuntime",
    "NullAssertPlan": "TypeAliasNullReifiedRuntime",
    "ReifiedCallTokenPlan": "TypeAliasNullReifiedRuntime",
    "ReifiedEnumValuesLowering": "TypeAliasNullReifiedRuntime",
    "ReifiedPatchPlan": "TypeAliasNullReifiedRuntime",
}


def runtime_import_module(function):
    feature = function.split(".")[-2]
    module = RUNTIME_MODULE_BY_FEATURE.get(feature, feature)
    return f"ParserProofs.Runtime.{module}"
