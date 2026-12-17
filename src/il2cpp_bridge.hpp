// mysupermarket_ios/src/il2cpp_bridge.hpp
#pragma once

#include <cstdint>
#include <string>

namespace mysupermarket {

struct BridgeStatus {
    bool framework_loaded = false;
    bool il2cpp_ready = false;
    bool user_data_found = false;
    bool market_data_found = false;
    bool gm_config_found = false;
    int32_t current_money = 0;
    int32_t current_diamond = 0;
    int32_t current_level = 0;
    int32_t current_exp = 0;
    std::string last_message;
};

class Il2CppBridge {
public:
    static Il2CppBridge& shared();

    bool initialize();
    BridgeStatus status();

    bool add_money(int32_t amount);
    bool add_diamond(int32_t amount);
    bool level_up();
    bool add_exp(int32_t amount);
    bool set_block_ads(bool enabled, bool quiet = false);
    bool set_gm_open(bool enabled);
    bool open_native_gm();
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
    struct Il2CppString;
    struct Il2CppArray;
    struct FieldInfo;
    struct Il2CppException;
    struct MethodInfo;

    Il2CppClass* find_class(const char* image_substr, const char* ns, const char* name) const;
    const MethodInfo* find_method_any_arity(Il2CppClass* klass, const char* name, int preferred_params = -1) const;
    Il2CppObject* get_singleton_instance(Il2CppClass* klass) const;
    Il2CppObject* get_market_data() const;
    Il2CppObject* invoke(const MethodInfo* method, void* obj, void** params) const;
    void ensure_thread_attached() const;
    int32_t read_money_internal() const;
    int32_t read_diamond_internal() const;
    int32_t read_level_internal() const;
    int32_t read_exp_internal() const;
    void heal_negative_exp_if_needed() const;
    void save_market_data() const;
    void notify_ui_refresh() const;

    using DomainGetFn = Il2CppDomain* (*)();
    using GetAssembliesFn = const Il2CppAssembly** (*)(const Il2CppDomain*, size_t*);
    using AssemblyGetImageFn = const Il2CppImage* (*)(const Il2CppAssembly*);
    using ImageGetNameFn = const char* (*)(const Il2CppImage*);
    using ClassFromNameFn = Il2CppClass* (*)(const Il2CppImage*, const char*, const char*);
    using ClassGetParentFn = Il2CppClass* (*)(Il2CppClass*);
    using ClassGetTypeFn = const Il2CppType* (*)(Il2CppClass*);
    using TypeGetObjectFn = Il2CppObject* (*)(const Il2CppType*);
    using ClassGetMethodsFn = const MethodInfo* (*)(Il2CppClass*, void**);
    using MethodGetNameFn = const char* (*)(const MethodInfo*);
    using MethodGetParamCountFn = uint32_t (*)(const MethodInfo*);
    using ClassGetMethodFn = const MethodInfo* (*)(Il2CppClass*, const char*, int);
    using ClassGetFieldFn = FieldInfo* (*)(Il2CppClass*, const char*);
    using FieldGetValueFn = void (*)(Il2CppObject*, FieldInfo*, void*);
    using FieldSetValueFn = void (*)(Il2CppObject*, FieldInfo*, void*);
    using RuntimeInvokeFn = Il2CppObject* (*)(const MethodInfo*, void*, void**, Il2CppException**);
    using ObjectUnboxFn = void* (*)(Il2CppObject*);
    using StringNewFn = Il2CppString* (*)(const char*);
    using ArrayLengthFn = uint32_t (*)(Il2CppArray*);
    using ThreadAttachFn = void* (*)(Il2CppDomain*);

    DomainGetFn fn_domain_get_ = nullptr;
    GetAssembliesFn fn_get_assemblies_ = nullptr;
    AssemblyGetImageFn fn_assembly_get_image_ = nullptr;
    ImageGetNameFn fn_image_get_name_ = nullptr;
    ClassFromNameFn fn_class_from_name_ = nullptr;
    ClassGetParentFn fn_class_get_parent_ = nullptr;
    ClassGetTypeFn fn_class_get_type_ = nullptr;
    TypeGetObjectFn fn_type_get_object_ = nullptr;
    ClassGetMethodsFn fn_class_get_methods_ = nullptr;
    MethodGetNameFn fn_method_get_name_ = nullptr;
    MethodGetParamCountFn fn_method_get_param_count_ = nullptr;
    ClassGetMethodFn fn_class_get_method_ = nullptr;
    ClassGetFieldFn fn_class_get_field_ = nullptr;
    FieldGetValueFn fn_field_get_value_ = nullptr;
    FieldSetValueFn fn_field_set_value_ = nullptr;
    RuntimeInvokeFn fn_runtime_invoke_ = nullptr;
    ObjectUnboxFn fn_object_unbox_ = nullptr;
    StringNewFn fn_string_new_ = nullptr;
    ArrayLengthFn fn_array_length_ = nullptr;
    ThreadAttachFn fn_thread_attach_ = nullptr;

    Il2CppClass* cls_user_data_mgr_ = nullptr;
    Il2CppClass* cls_user_data_ = nullptr;
    Il2CppClass* cls_market_mgr_ = nullptr;
    Il2CppClass* cls_market_data_ = nullptr;
    Il2CppClass* cls_level_mgr_ = nullptr;
    Il2CppClass* cls_ad_mgr_ = nullptr;
    Il2CppClass* cls_gm_config_ = nullptr;
    Il2CppClass* cls_main_form_ = nullptr;
    Il2CppClass* cls_unity_obj_ = nullptr;
    Il2CppClass* cls_time_ = nullptr;

    bool framework_loaded_ = false;
    bool il2cpp_ready_ = false;
    std::string last_message_ = "Waiting for UnityFramework";
};

} // namespace mysupermarket
