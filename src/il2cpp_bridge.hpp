// mysupermarket_ios/src/il2cpp_bridge.hpp
#pragma once

#include <cstdint>
#include <string>

namespace mysupermarket {

struct BridgeStatus {
    bool framework_loaded = false;
    bool il2cpp_ready = false;
    bool user_data_found = false;
    bool gm_config_found = false;
    bool time_found = false;
    std::string last_message;
};

class Il2CppBridge {
public:
    static Il2CppBridge& shared();

    bool initialize();
    BridgeStatus status() const;

    bool add_money(double amount);
    bool add_diamond(int32_t amount);
    bool set_gm_open(bool enabled);
    bool set_auto_stock(bool enabled);
    bool set_use_vehicle(bool enabled);
    bool set_time_scale(float scale);

private:
    struct Il2CppDomain;
    struct Il2CppAssembly;
    struct Il2CppImage;
    struct Il2CppClass;
    struct Il2CppType;
    struct Il2CppObject;
    struct Il2CppException;
    struct MethodInfo;

    Il2CppClass* find_class(const char* image_substr, const char* ns, const char* name) const;
    const MethodInfo* find_method_any_arity(Il2CppClass* klass, const char* name, int preferred_params = -1) const;
    Il2CppObject* get_singleton_instance(Il2CppClass* klass) const;
    Il2CppObject* invoke(const MethodInfo* method, void* obj, void** params) const;
    void ensure_thread_attached() const;

    using DomainGetFn = Il2CppDomain* (*)();
    using GetAssembliesFn = const Il2CppAssembly** (*)(const Il2CppDomain*, size_t*);
    using AssemblyGetImageFn = const Il2CppImage* (*)(const Il2CppAssembly*);
    using ImageGetNameFn = const char* (*)(const Il2CppImage*);
    using ClassFromNameFn = Il2CppClass* (*)(const Il2CppImage*, const char*, const char*);
    using ClassGetParentFn = Il2CppClass* (*)(Il2CppClass*);
    using ClassGetMethodsFn = const MethodInfo* (*)(Il2CppClass*, void**);
    using MethodGetNameFn = const char* (*)(const MethodInfo*);
    using MethodGetParamCountFn = uint32_t (*)(const MethodInfo*);
    using MethodGetParamFn = const Il2CppType* (*)(const MethodInfo*, uint32_t);
    using TypeGetTypeFn = int (*)(const Il2CppType*);
    using ClassGetMethodFn = const MethodInfo* (*)(Il2CppClass*, const char*, int);
    using RuntimeInvokeFn = Il2CppObject* (*)(const MethodInfo*, void*, void**, Il2CppException**);
    using ThreadAttachFn = void* (*)(Il2CppDomain*);

    DomainGetFn fn_domain_get_ = nullptr;
    GetAssembliesFn fn_get_assemblies_ = nullptr;
    AssemblyGetImageFn fn_assembly_get_image_ = nullptr;
    ImageGetNameFn fn_image_get_name_ = nullptr;
    ClassFromNameFn fn_class_from_name_ = nullptr;
    ClassGetParentFn fn_class_get_parent_ = nullptr;
    ClassGetMethodsFn fn_class_get_methods_ = nullptr;
    MethodGetNameFn fn_method_get_name_ = nullptr;
    MethodGetParamCountFn fn_method_get_param_count_ = nullptr;
    MethodGetParamFn fn_method_get_param_ = nullptr;
    TypeGetTypeFn fn_type_get_type_ = nullptr;
    ClassGetMethodFn fn_class_get_method_ = nullptr;
    RuntimeInvokeFn fn_runtime_invoke_ = nullptr;
    ThreadAttachFn fn_thread_attach_ = nullptr;

    Il2CppClass* cls_user_data_ = nullptr;
    Il2CppClass* cls_gm_config_ = nullptr;
    Il2CppClass* cls_time_ = nullptr;

    bool framework_loaded_ = false;
    bool il2cpp_ready_ = false;
    std::string last_message_ = "Waiting for UnityFramework";
};

} // namespace mysupermarket
