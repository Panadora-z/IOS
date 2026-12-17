// mysupermarket_ios/src/il2cpp_bridge.mm
#include "il2cpp_bridge.hpp"

#include <cstring>
#include <dlfcn.h>
#include <mach-o/dyld.h>

namespace mysupermarket {

namespace {

template <typename Fn>
Fn load_sym(void* handle, const char* name) {
    void* p = dlsym(handle, name);
    if (!p) {
        p = dlsym(RTLD_DEFAULT, name);
    }
    return reinterpret_cast<Fn>(p);
}

std::string find_unity_framework_path() {
    const uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; ++i) {
        const char* name = _dyld_get_image_name(i);
        if (name && std::strstr(name, "UnityFramework") != nullptr) {
            return std::string(name);
        }
    }
    return "";
}

} // namespace

Il2CppBridge& Il2CppBridge::shared() {
    static Il2CppBridge instance;
    return instance;
}

bool Il2CppBridge::initialize() {
    if (il2cpp_ready_) {
        return true;
    }

    const std::string uf_path = find_unity_framework_path();
    void* handle = uf_path.empty() ? RTLD_DEFAULT : dlopen(uf_path.c_str(), RTLD_NOLOAD);
    if (!handle) {
        handle = RTLD_DEFAULT;
    }
    framework_loaded_ = !uf_path.empty();

    fn_domain_get_ = load_sym<DomainGetFn>(handle, "il2cpp_domain_get");
    fn_get_assemblies_ = load_sym<GetAssembliesFn>(handle, "il2cpp_domain_get_assemblies");
    fn_assembly_get_image_ = load_sym<AssemblyGetImageFn>(handle, "il2cpp_assembly_get_image");
    fn_image_get_name_ = load_sym<ImageGetNameFn>(handle, "il2cpp_image_get_name");
    fn_class_from_name_ = load_sym<ClassFromNameFn>(handle, "il2cpp_class_from_name");
    fn_class_get_parent_ = load_sym<ClassGetParentFn>(handle, "il2cpp_class_get_parent");
    fn_class_get_methods_ = load_sym<ClassGetMethodsFn>(handle, "il2cpp_class_get_methods");
    fn_method_get_name_ = load_sym<MethodGetNameFn>(handle, "il2cpp_method_get_name");
    fn_method_get_param_count_ = load_sym<MethodGetParamCountFn>(handle, "il2cpp_method_get_param_count");
    fn_method_get_param_ = load_sym<MethodGetParamFn>(handle, "il2cpp_method_get_param");
    fn_type_get_type_ = load_sym<TypeGetTypeFn>(handle, "il2cpp_type_get_type");
    fn_class_get_method_ = load_sym<ClassGetMethodFn>(handle, "il2cpp_class_get_method_from_name");
    fn_runtime_invoke_ = load_sym<RuntimeInvokeFn>(handle, "il2cpp_runtime_invoke");
    fn_thread_attach_ = load_sym<ThreadAttachFn>(handle, "il2cpp_thread_attach");

    il2cpp_ready_ = fn_domain_get_ && fn_get_assemblies_ && fn_assembly_get_image_ &&
                    fn_image_get_name_ && fn_class_from_name_ && fn_class_get_method_ &&
                    fn_runtime_invoke_ && fn_thread_attach_;
    if (!il2cpp_ready_) {
        last_message_ = "IL2CPP symbols unavailable";
        return false;
    }

    ensure_thread_attached();
    cls_user_data_ = find_class("Assembly-CSharp", "MySupermarket.Scripts.GameData", "UserDataManager");
    cls_gm_config_ = find_class("Assembly-CSharp", "MySupermarket.Scripts.Common", "GMConfigManager");
    cls_time_ = find_class("UnityEngine.CoreModule", "UnityEngine", "Time");
    last_message_ = "Bridge ready";
    return true;
}

void Il2CppBridge::ensure_thread_attached() const {
    if (fn_domain_get_ && fn_thread_attach_) {
        Il2CppDomain* d = fn_domain_get_();
        if (d) {
            fn_thread_attach_(d);
        }
    }
}

BridgeStatus Il2CppBridge::status() const {
    return BridgeStatus{
        framework_loaded_,
        il2cpp_ready_,
        cls_user_data_ != nullptr,
        cls_gm_config_ != nullptr,
        cls_time_ != nullptr,
        last_message_
    };
}

Il2CppBridge::Il2CppClass* Il2CppBridge::find_class(const char* image_substr,
                                                    const char* ns,
                                                    const char* name) const {
    if (!il2cpp_ready_) {
        return nullptr;
    }
    Il2CppDomain* domain = fn_domain_get_();
    if (!domain) {
        return nullptr;
    }
    size_t count = 0;
    const Il2CppAssembly** assemblies = fn_get_assemblies_(domain, &count);
    if (!assemblies) {
        return nullptr;
    }
    for (size_t i = 0; i < count; ++i) {
        const Il2CppImage* img = fn_assembly_get_image_(assemblies[i]);
        if (!img) continue;
        const char* img_name = fn_image_get_name_(img);
        if (!img_name || std::strstr(img_name, image_substr) == nullptr) continue;
        Il2CppClass* klass = fn_class_from_name_(img, ns, name);
        if (klass) return klass;
    }
    return nullptr;
}

const Il2CppBridge::MethodInfo* Il2CppBridge::find_method_any_arity(Il2CppClass* klass,
                                                                    const char* name,
                                                                    int preferred_params) const {
    if (!il2cpp_ready_ || !klass) {
        return nullptr;
    }
    if (preferred_params >= 0) {
        const MethodInfo* direct = fn_class_get_method_(klass, name, preferred_params);
        if (direct) return direct;
    }

    Il2CppClass* cursor = klass;
    while (cursor) {
        if (fn_class_get_methods_ && fn_method_get_name_) {
            void* iter = nullptr;
            while (const MethodInfo* m = fn_class_get_methods_(cursor, &iter)) {
                const char* mname = fn_method_get_name_(m);
                if (mname && std::strcmp(mname, name) == 0) {
                    return m;
                }
            }
        } else {
            for (int arity = 0; arity <= 4; ++arity) {
                const MethodInfo* m = fn_class_get_method_(cursor, name, arity);
                if (m) return m;
            }
        }
        cursor = fn_class_get_parent_ ? fn_class_get_parent_(cursor) : nullptr;
    }
    return nullptr;
}

Il2CppBridge::Il2CppObject* Il2CppBridge::get_singleton_instance(Il2CppClass* klass) const {
    if (!klass) return nullptr;
    const MethodInfo* getter = find_method_any_arity(klass, "get_Instance", 0);
    if (!getter) {
        getter = find_method_any_arity(klass, "get_instance", 0);
    }
    return getter ? invoke(getter, nullptr, nullptr) : nullptr;
}

Il2CppBridge::Il2CppObject* Il2CppBridge::invoke(const MethodInfo* method, void* obj, void** params) const {
    if (!il2cpp_ready_ || !method) return nullptr;
    Il2CppException* exc = nullptr;
    Il2CppObject* ret = fn_runtime_invoke_(method, obj, params, &exc);
    return exc ? nullptr : ret;
}

bool Il2CppBridge::add_money(double amount) {
    if (!initialize() || !cls_user_data_) {
        last_message_ = "UserDataManager missing";
        return false;
    }
    ensure_thread_attached();
    Il2CppObject* inst = get_singleton_instance(cls_user_data_);
    if (!inst) {
        last_message_ = "UserDataManager.Instance is null";
        return false;
    }

    const MethodInfo* m = find_method_any_arity(cls_user_data_, "AddMoney");
    if (!m) {
        last_message_ = "AddMoney method not found";
        return false;
    }

    int32_t i32_amt = static_cast<int32_t>(amount);
    int64_t i64_amt = static_cast<int64_t>(amount);
    float f32_amt = static_cast<float>(amount);
    double f64_amt = amount;
    void* arg0 = &i32_amt;

    if (fn_method_get_param_ && fn_type_get_type_) {
        const Il2CppType* t0 = fn_method_get_param_(m, 0);
        const int type_enum = t0 ? fn_type_get_type_(t0) : 0x08;
        if (type_enum == 0x0a) arg0 = &i64_amt;      // IL2CPP_TYPE_I8
        else if (type_enum == 0x0c) arg0 = &f32_amt; // IL2CPP_TYPE_R4
        else if (type_enum == 0x0d) arg0 = &f64_amt; // IL2CPP_TYPE_R8
    }

    uint8_t refresh = 1;
    uint8_t allow_minus = 0;
    void* params[4] = {arg0, &refresh, &allow_minus, &refresh};
    invoke(m, inst, params);
    last_message_ = "Money updated";
    return true;
}

bool Il2CppBridge::add_diamond(int32_t amount) {
    if (!initialize() || !cls_user_data_) {
        last_message_ = "UserDataManager missing";
        return false;
    }
    ensure_thread_attached();
    Il2CppObject* inst = get_singleton_instance(cls_user_data_);
    if (!inst) {
        last_message_ = "UserDataManager.Instance is null";
        return false;
    }

    const MethodInfo* m = find_method_any_arity(cls_user_data_, "AddDiamond");
    if (!m) {
        last_message_ = "AddDiamond method not found";
        return false;
    }

    int32_t amt = amount;
    bool refresh = true;
    bool allow_minus = false;
    void* params[3] = {&amt, &refresh, &allow_minus};
    invoke(m, inst, params);
    last_message_ = "Diamond updated";
    return true;
}

bool Il2CppBridge::set_gm_open(bool enabled) {
    if (!initialize() || !cls_gm_config_) {
        last_message_ = "GMConfigManager missing";
        return false;
    }
    ensure_thread_attached();
    Il2CppObject* inst = get_singleton_instance(cls_gm_config_);
    const MethodInfo* m = find_method_any_arity(cls_gm_config_, "set_IsGmOpen", 1);
    if (!inst || !m) {
        last_message_ = "set_IsGmOpen unavailable";
        return false;
    }
    uint8_t val = enabled ? 1 : 0;
    void* params[1] = {&val};
    invoke(m, inst, params);
    last_message_ = enabled ? "Built-in GM enabled" : "Built-in GM disabled";
    return true;
}

bool Il2CppBridge::set_auto_stock(bool enabled) {
    if (!initialize() || !cls_gm_config_) return false;
    ensure_thread_attached();
    Il2CppObject* inst = get_singleton_instance(cls_gm_config_);
    const MethodInfo* m = find_method_any_arity(cls_gm_config_, "set_AutoStock", 1);
    if (!inst || !m) return false;
    uint8_t val = enabled ? 1 : 0;
    void* params[1] = {&val};
    invoke(m, inst, params);
    last_message_ = enabled ? "AutoStock ON" : "AutoStock OFF";
    return true;
}

bool Il2CppBridge::set_use_vehicle(bool enabled) {
    if (!initialize() || !cls_gm_config_) return false;
    ensure_thread_attached();
    Il2CppObject* inst = get_singleton_instance(cls_gm_config_);
    const MethodInfo* m = find_method_any_arity(cls_gm_config_, "set_UseVehicle", 1);
    if (!inst || !m) return false;
    uint8_t val = enabled ? 1 : 0;
    void* params[1] = {&val};
    invoke(m, inst, params);
    last_message_ = enabled ? "UseVehicle ON" : "UseVehicle OFF";
    return true;
}

bool Il2CppBridge::set_time_scale(float scale) {
    if (!initialize() || !cls_time_) return false;
    ensure_thread_attached();
    const MethodInfo* m = find_method_any_arity(cls_time_, "set_timeScale", 1);
    if (!m) return false;
    float s = scale;
    void* params[1] = {&s};
    invoke(m, nullptr, params);
    last_message_ = "TimeScale updated";
    return true;
}

} // namespace mysupermarket
