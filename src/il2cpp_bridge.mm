// mysupermarket_ios/src/il2cpp_bridge.mm
#include "il2cpp_bridge.hpp"

#include <algorithm>
#include <cstdint>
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
    if (il2cpp_ready_ && cls_user_data_mgr_ && cls_market_mgr_ && cls_level_mgr_ && cls_ad_mgr_) {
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
    fn_class_get_type_ = load_sym<ClassGetTypeFn>(handle, "il2cpp_class_get_type");
    fn_type_get_object_ = load_sym<TypeGetObjectFn>(handle, "il2cpp_type_get_object");
    fn_class_get_methods_ = load_sym<ClassGetMethodsFn>(handle, "il2cpp_class_get_methods");
    fn_method_get_name_ = load_sym<MethodGetNameFn>(handle, "il2cpp_method_get_name");
    fn_method_get_param_count_ = load_sym<MethodGetParamCountFn>(handle, "il2cpp_method_get_param_count");
    fn_class_get_method_ = load_sym<ClassGetMethodFn>(handle, "il2cpp_class_get_method_from_name");
    fn_class_get_field_ = load_sym<ClassGetFieldFn>(handle, "il2cpp_class_get_field_from_name");
    fn_field_get_value_ = load_sym<FieldGetValueFn>(handle, "il2cpp_field_get_value");
    fn_field_set_value_ = load_sym<FieldSetValueFn>(handle, "il2cpp_field_set_value");
    fn_runtime_invoke_ = load_sym<RuntimeInvokeFn>(handle, "il2cpp_runtime_invoke");
    fn_object_unbox_ = load_sym<ObjectUnboxFn>(handle, "il2cpp_object_unbox");
    fn_string_new_ = load_sym<StringNewFn>(handle, "il2cpp_string_new");
    fn_array_length_ = load_sym<ArrayLengthFn>(handle, "il2cpp_array_length");
    fn_thread_attach_ = load_sym<ThreadAttachFn>(handle, "il2cpp_thread_attach");

    il2cpp_ready_ = fn_domain_get_ && fn_get_assemblies_ && fn_assembly_get_image_ &&
                    fn_image_get_name_ && fn_class_from_name_ && fn_class_get_method_ &&
                    fn_runtime_invoke_ && fn_thread_attach_ && fn_string_new_;
    if (!il2cpp_ready_) {
        last_message_ = "IL2CPP symbols unavailable";
        return false;
    }

    ensure_thread_attached();
    cls_user_data_mgr_ = find_class("Assembly-CSharp", "MySupermarket.Scripts.GameData", "UserDataManager");
    cls_user_data_ = find_class("Assembly-CSharp", "MySupermarket.Scripts.GameData", "UserData");
    cls_market_mgr_ = find_class("Assembly-CSharp", "MySupermarket.Scripts.GameData", "SuperMarketDataManager");
    cls_market_data_ = find_class("Assembly-CSharp", "MySupermarket.Scripts.GameData", "SuperMarketData");
    cls_level_mgr_ = find_class("Assembly-CSharp", "MySupermarket.Scripts.GameLogic", "LevelManager");
    cls_ad_mgr_ = find_class("Assembly-CSharp", "MySupermarket.Scripts.GameLogic", "GameAdManager");
    cls_gm_config_ = find_class("Assembly-CSharp", "MySupermarket.Scripts.Common", "GMConfigManager");
    cls_main_form_ = find_class("Assembly-CSharp", "MySupermarket.Scripts.UI.Main", "MainForm");
    cls_unity_obj_ = find_class("UnityEngine.CoreModule", "UnityEngine", "Object");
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

BridgeStatus Il2CppBridge::status() {
    initialize();
    heal_negative_exp_if_needed();
    return BridgeStatus{
        framework_loaded_,
        il2cpp_ready_,
        cls_user_data_mgr_ != nullptr,
        cls_market_mgr_ != nullptr,
        cls_gm_config_ != nullptr,
        read_money_internal(),
        read_diamond_internal(),
        read_level_internal(),
        read_exp_internal(),
        last_message_
    };
}

Il2CppBridge::Il2CppClass* Il2CppBridge::find_class(const char* image_substr,
                                                    const char* ns,
                                                    const char* name) const {
    if (!il2cpp_ready_) return nullptr;
    Il2CppDomain* domain = fn_domain_get_();
    if (!domain) return nullptr;
    size_t count = 0;
    const Il2CppAssembly** assemblies = fn_get_assemblies_(domain, &count);
    if (!assemblies) return nullptr;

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
    if (!il2cpp_ready_ || !klass) return nullptr;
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
                    if (preferred_params < 0 || !fn_method_get_param_count_ ||
                        static_cast<int>(fn_method_get_param_count_(m)) == preferred_params) {
                        return m;
                    }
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

Il2CppBridge::Il2CppObject* Il2CppBridge::get_market_data() const {
    if (!il2cpp_ready_ || !cls_market_mgr_) return nullptr;
    Il2CppObject* mgr = get_singleton_instance(cls_market_mgr_);
    if (!mgr) return nullptr;
    const MethodInfo* get_data = find_method_any_arity(cls_market_mgr_, "get_SuperMarketData", 0);
    return get_data ? invoke(get_data, mgr, nullptr) : nullptr;
}

Il2CppBridge::Il2CppObject* Il2CppBridge::invoke(const MethodInfo* method, void* obj, void** params) const {
    if (!il2cpp_ready_ || !method) return nullptr;
    Il2CppException* exc = nullptr;
    Il2CppObject* ret = fn_runtime_invoke_(method, obj, params, &exc);
    return exc ? nullptr : ret;
}

int32_t Il2CppBridge::read_money_internal() const {
    if (!il2cpp_ready_ || !cls_market_mgr_) return 0;
    ensure_thread_attached();
    Il2CppObject* mgr = get_singleton_instance(cls_market_mgr_);
    if (!mgr) return 0;

    const MethodInfo* get_money = find_method_any_arity(cls_market_mgr_, "GetMoneyInt", 0);
    if (get_money && fn_object_unbox_) {
        Il2CppObject* boxed = invoke(get_money, mgr, nullptr);
        if (boxed) {
            void* raw = fn_object_unbox_(boxed);
            if (raw) return *reinterpret_cast<const int32_t*>(raw);
        }
    }
    return 0;
}

int32_t Il2CppBridge::read_level_internal() const {
    if (!il2cpp_ready_ || !cls_market_mgr_) return 0;
    ensure_thread_attached();
    Il2CppObject* mgr = get_singleton_instance(cls_market_mgr_);
    if (!mgr) return 0;

    const MethodInfo* get_lvl = find_method_any_arity(cls_market_mgr_, "GetLevel", 0);
    if (get_lvl && fn_object_unbox_) {
        Il2CppObject* boxed = invoke(get_lvl, mgr, nullptr);
        if (boxed) {
            void* raw = fn_object_unbox_(boxed);
            if (raw) return *reinterpret_cast<const int32_t*>(raw);
        }
    }
    return 0;
}

int32_t Il2CppBridge::read_exp_internal() const {
    Il2CppObject* data = get_market_data();
    if (!data || !cls_market_data_ || !fn_class_get_field_ || !fn_field_get_value_) {
        return 0;
    }
    FieldInfo* f_exp = fn_class_get_field_(cls_market_data_, "exp");
    if (!f_exp) return 0;
    int32_t exp = 0;
    fn_field_get_value_(data, f_exp, &exp);
    return exp;
}

void Il2CppBridge::heal_negative_exp_if_needed() const {
    Il2CppObject* data = get_market_data();
    if (!data || !cls_market_data_ || !fn_class_get_field_ || !fn_field_get_value_ || !fn_field_set_value_) {
        return;
    }
    FieldInfo* f_exp = fn_class_get_field_(cls_market_data_, "exp");
    if (!f_exp) return;
    int32_t exp = 0;
    fn_field_get_value_(data, f_exp, &exp);
    if (exp < 0) {
        int32_t zero = 0;
        fn_field_set_value_(data, f_exp, &zero);
        save_market_data();
        notify_ui_refresh();
    }
}

void Il2CppBridge::save_market_data() const {
    if (!cls_market_mgr_) return;
    Il2CppObject* mgr = get_singleton_instance(cls_market_mgr_);
    const MethodInfo* save_m = find_method_any_arity(cls_market_mgr_, "Save", 1);
    if (mgr && save_m) {
        uint8_t force = 1;
        void* sp[1] = {&force};
        invoke(save_m, mgr, sp);
    }
}

int32_t Il2CppBridge::read_diamond_internal() const {
    if (!il2cpp_ready_ || !cls_user_data_mgr_ || !cls_user_data_ ||
        !fn_class_get_field_ || !fn_field_get_value_) {
        return 0;
    }
    ensure_thread_attached();
    Il2CppObject* mgr = get_singleton_instance(cls_user_data_mgr_);
    if (!mgr) return 0;

    FieldInfo* f_ud = fn_class_get_field_(cls_user_data_mgr_, "userData");
    if (!f_ud) return 0;
    Il2CppObject* ud = nullptr;
    fn_field_get_value_(mgr, f_ud, &ud);
    if (!ud) return 0;

    FieldInfo* f_dia = fn_class_get_field_(cls_user_data_, "Diamond");
    if (!f_dia) return 0;
    int32_t dia = 0;
    fn_field_get_value_(ud, f_dia, &dia);
    return dia;
}

void Il2CppBridge::notify_ui_refresh() const {
    if (!cls_main_form_ || !cls_unity_obj_ || !fn_class_get_type_ ||
        !fn_type_get_object_ || !fn_array_length_) {
        return;
    }
    const MethodInfo* find_objs = find_method_any_arity(cls_unity_obj_, "FindObjectsOfType", 1);
    if (!find_objs) return;

    const Il2CppType* t = fn_class_get_type_(cls_main_form_);
    Il2CppObject* type_obj = t ? fn_type_get_object_(t) : nullptr;
    if (!type_obj) return;

    void* fparams[1] = {type_obj};
    Il2CppObject* arr_obj = invoke(find_objs, nullptr, fparams);
    if (!arr_obj) return;

    Il2CppArray* arr = reinterpret_cast<Il2CppArray*>(arr_obj);
    uint32_t len = fn_array_length_(arr);
    Il2CppObject** items = reinterpret_cast<Il2CppObject**>(reinterpret_cast<uint8_t*>(arr) + 0x20);

    const MethodInfo* m_money = find_method_any_arity(cls_main_form_, "OnUserMoneyChanged", 1);
    const MethodInfo* m_dia = find_method_any_arity(cls_main_form_, "OnUserDiamondChanged", 1);
    const MethodInfo* m_exp = find_method_any_arity(cls_main_form_, "OnExpChanged", 1);
    const MethodInfo* m_lvl = find_method_any_arity(cls_main_form_, "RefreshLevel", 1);
    void* null_arg[1] = {nullptr};

    for (uint32_t i = 0; i < len && i < 8; ++i) {
        if (!items[i]) continue;
        if (m_money) invoke(m_money, items[i], null_arg);
        if (m_dia) invoke(m_dia, items[i], null_arg);
        if (m_exp) invoke(m_exp, items[i], null_arg);
        if (m_lvl) invoke(m_lvl, items[i], null_arg);
    }
}

bool Il2CppBridge::add_money(int32_t amount) {
    if (!initialize() || !cls_market_mgr_ || !cls_market_data_) {
        last_message_ = "SuperMarketDataManager missing";
        return false;
    }
    ensure_thread_attached();

    Il2CppObject* market_data = get_market_data();
    if (!market_data || !fn_class_get_field_ || !fn_field_get_value_ || !fn_field_set_value_) {
        last_message_ = "SuperMarketData is null";
        return false;
    }

    FieldInfo* f_money = fn_class_get_field_(cls_market_data_, "money");
    if (!f_money) {
        last_message_ = "SuperMarketData.money field missing";
        return false;
    }

    int32_t cur = 0;
    fn_field_get_value_(market_data, f_money, &cur);
    const int64_t next64 = std::min<int64_t>(2000000000LL, std::max<int64_t>(0LL, static_cast<int64_t>(cur) + amount));
    int32_t next = static_cast<int32_t>(next64);
    fn_field_set_value_(market_data, f_money, &next);

    save_market_data();
    notify_ui_refresh();
    last_message_ = "Cash set OK";
    return true;
}

bool Il2CppBridge::add_diamond(int32_t amount) {
    if (!initialize() || !cls_user_data_mgr_) {
        last_message_ = "UserDataManager missing";
        return false;
    }
    ensure_thread_attached();
    Il2CppObject* inst = get_singleton_instance(cls_user_data_mgr_);
    if (!inst) {
        last_message_ = "UserDataManager.Instance is null";
        return false;
    }

    const int32_t cur = read_diamond_internal();
    const int64_t next64 = std::min<int64_t>(2000000000LL, std::max<int64_t>(0LL, static_cast<int64_t>(cur) + amount));
    int32_t next = static_cast<int32_t>(next64);

    const MethodInfo* set_dia = find_method_any_arity(cls_user_data_mgr_, "SetDiamond", 1);
    if (set_dia) {
        void* p[1] = {&next};
        invoke(set_dia, inst, p);
        last_message_ = "Diamond set OK";
        return true;
    }

    const MethodInfo* add_dia = find_method_any_arity(cls_user_data_mgr_, "AddDiamond", 4);
    if (add_dia) {
        int32_t amt = amount;
        Il2CppString* src = fn_string_new_("gm");
        uint8_t refresh = 1;
        uint8_t allow_minus = 0;
        void* params[4] = {&amt, src, &refresh, &allow_minus};
        invoke(add_dia, inst, params);
        last_message_ = "Diamond added OK";
        return true;
    }

    last_message_ = "SetDiamond/AddDiamond missing";
    return false;
}

bool Il2CppBridge::add_exp(int32_t amount) {
    if (!initialize() || !cls_market_mgr_ || !cls_market_data_) {
        last_message_ = "SuperMarketDataManager missing";
        return false;
    }
    ensure_thread_attached();
    heal_negative_exp_if_needed();

    Il2CppObject* mgr = get_singleton_instance(cls_market_mgr_);
    Il2CppObject* data = get_market_data();
    if (!mgr || !data) {
        last_message_ = "SuperMarketData is null";
        return false;
    }

    if (cls_level_mgr_ && fn_class_get_field_ && fn_field_set_value_) {
        Il2CppObject* lvl_mgr = get_singleton_instance(cls_level_mgr_);
        FieldInfo* f_blk = fn_class_get_field_(cls_level_mgr_, "_block");
        if (lvl_mgr && f_blk) {
            uint8_t unblk = 0;
            fn_field_set_value_(lvl_mgr, f_blk, &unblk);
        }
    }

    const int32_t before_exp = read_exp_internal();
    const int32_t before_lvl = read_level_internal();

    const MethodInfo* m_exp = find_method_any_arity(cls_market_mgr_, "AddExp", 3);
    if (m_exp) {
        int32_t add = amount;
        uint8_t need_ani = 0;
        uint8_t need_eff = 0;
        void* params[3] = {&add, &need_ani, &need_eff};
        invoke(m_exp, mgr, params);
    }

    // Fallback direct field write if AddExp did not advance exp or level
    if (read_exp_internal() == before_exp && read_level_internal() == before_lvl &&
        fn_class_get_field_ && fn_field_set_value_) {
        FieldInfo* f_exp = fn_class_get_field_(cls_market_data_, "exp");
        if (f_exp) {
            int32_t next_exp = std::max<int32_t>(0, before_exp) + amount;
            fn_field_set_value_(data, f_exp, &next_exp);
        }
    }

    save_market_data();
    notify_ui_refresh();
    last_message_ = "EXP updated OK";
    return true;
}

bool Il2CppBridge::level_up() {
    if (!initialize() || !cls_market_mgr_ || !cls_market_data_) {
        last_message_ = "SuperMarketDataManager missing";
        return false;
    }
    ensure_thread_attached();
    heal_negative_exp_if_needed();

    Il2CppObject* mgr = get_singleton_instance(cls_market_mgr_);
    Il2CppObject* data = get_market_data();
    if (!mgr || !data || !fn_class_get_field_ || !fn_field_get_value_ || !fn_field_set_value_) {
        last_message_ = "SuperMarketData is null";
        return false;
    }

    if (cls_level_mgr_) {
        Il2CppObject* lvl_mgr = get_singleton_instance(cls_level_mgr_);
        FieldInfo* f_blk = fn_class_get_field_(cls_level_mgr_, "_block");
        if (lvl_mgr && f_blk) {
            uint8_t unblk = 0;
            fn_field_set_value_(lvl_mgr, f_blk, &unblk);
        }
    }

    int32_t cur_lvl = 1;
    int32_t hospital_id = 1;
    FieldInfo* f_lvl = fn_class_get_field_(cls_market_data_, "level");
    FieldInfo* f_id = fn_class_get_field_(cls_market_data_, "id");
    FieldInfo* f_exp = fn_class_get_field_(cls_market_data_, "exp");
    if (f_lvl) fn_field_get_value_(data, f_lvl, &cur_lvl);
    if (f_id) fn_field_get_value_(data, f_id, &hospital_id);

    int32_t max_exp = 500;
    if (cls_level_mgr_ && fn_object_unbox_) {
        Il2CppObject* lvl_mgr = get_singleton_instance(cls_level_mgr_);
        const MethodInfo* m_max = find_method_any_arity(cls_level_mgr_, "GetMaxExp", 2);
        if (lvl_mgr && m_max) {
            void* mp[2] = {&hospital_id, &cur_lvl};
            Il2CppObject* boxed = invoke(m_max, lvl_mgr, mp);
            if (boxed) {
                void* raw = fn_object_unbox_(boxed);
                if (raw && *reinterpret_cast<const int32_t*>(raw) > 0) {
                    max_exp = *reinterpret_cast<const int32_t*>(raw);
                }
            }
        }
    }

    // Try feeding exact max_exp so game runs native unlock + reward flow
    add_exp(max_exp);

    int32_t after_lvl = read_level_internal();
    if (after_lvl <= cur_lvl && cls_level_mgr_) {
        Il2CppObject* lvl_mgr = get_singleton_instance(cls_level_mgr_);
        const MethodInfo* m_up = find_method_any_arity(cls_level_mgr_, "LevelUp", 0);
        if (lvl_mgr && m_up) {
            invoke(m_up, lvl_mgr, nullptr);
            after_lvl = read_level_internal();
        }
    }

    if (after_lvl <= cur_lvl && f_lvl) {
        int32_t next_lvl = cur_lvl + 1;
        int32_t zero_exp = 0;
        fn_field_set_value_(data, f_lvl, &next_lvl);
        if (f_exp) fn_field_set_value_(data, f_exp, &zero_exp);
        if (cls_level_mgr_) {
            Il2CppObject* lvl_mgr = get_singleton_instance(cls_level_mgr_);
            const MethodInfo* m_ui = find_method_any_arity(cls_level_mgr_, "OpenLevelUpUI", 0);
            if (lvl_mgr && m_ui) invoke(m_ui, lvl_mgr, nullptr);
        }
    }

    save_market_data();
    notify_ui_refresh();
    last_message_ = "Level Up OK";
    return true;
}

bool Il2CppBridge::set_block_ads(bool enabled, bool quiet) {
    if (!initialize() || !cls_ad_mgr_) {
        if (!quiet) last_message_ = "GameAdManager missing";
        return false;
    }
    ensure_thread_attached();
    Il2CppObject* ad_mgr = get_singleton_instance(cls_ad_mgr_);
    if (!ad_mgr) {
        if (!quiet) last_message_ = "GameAdManager.Instance is null";
        return false;
    }

    if (enabled) {
        const MethodInfo* stop_loop = find_method_any_arity(cls_ad_mgr_, "StopInterstitialInLoop", 0);
        const MethodInfo* hide_banner = find_method_any_arity(cls_ad_mgr_, "HideBanner", 0);
        const MethodInfo* check_can = find_method_any_arity(cls_ad_mgr_, "CheckCanShowAD", 2);
        const MethodInfo* set_wait = find_method_any_arity(cls_ad_mgr_, "set_WaitShowInterstitial", 1);

        if (stop_loop) invoke(stop_loop, ad_mgr, nullptr);
        if (hide_banner) invoke(hide_banner, ad_mgr, nullptr);
        if (check_can) {
            uint8_t f = 0;
            void* p[2] = {&f, &f};
            invoke(check_can, ad_mgr, p);
        }
        if (set_wait) {
            uint8_t f = 0;
            void* p[1] = {&f};
            invoke(set_wait, ad_mgr, p);
        }
    }

    if (fn_class_get_field_ && fn_field_set_value_) {
        auto set_bool = [&](const char* name, bool v) {
            FieldInfo* f = fn_class_get_field_(cls_ad_mgr_, name);
            if (f) {
                uint8_t val = v ? 1 : 0;
                fn_field_set_value_(ad_mgr, f, &val);
            }
        };
        auto set_float = [&](const char* name, float v) {
            FieldInfo* f = fn_class_get_field_(cls_ad_mgr_, name);
            if (f) {
                fn_field_set_value_(ad_mgr, f, &v);
            }
        };

        set_bool("_blockInterstitial", enabled);
        set_bool("_canShowAd", !enabled);
        set_bool("_canShowBanner", !enabled);
        set_bool("_showInterstitialInLoop", !enabled);
        if (enabled) {
            set_float("_interstitialRemainTime", 999999.0f);
            set_float("_interstitialInterval", 999999.0f);
        }
    }

    if (!quiet) {
        last_message_ = enabled ? "Forced Ads Blocked" : "Ads Restored";
    }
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

    if (cls_main_form_ && cls_unity_obj_ && fn_class_get_type_ && fn_type_get_object_ && fn_array_length_) {
        const MethodInfo* find_objs = find_method_any_arity(cls_unity_obj_, "FindObjectsOfType", 1);
        const Il2CppType* t = fn_class_get_type_(cls_main_form_);
        Il2CppObject* type_obj = t ? fn_type_get_object_(t) : nullptr;
        if (find_objs && type_obj) {
            void* fp[1] = {type_obj};
            Il2CppObject* arr_obj = invoke(find_objs, nullptr, fp);
            if (arr_obj) {
                Il2CppArray* arr = reinterpret_cast<Il2CppArray*>(arr_obj);
                uint32_t len = fn_array_length_(arr);
                Il2CppObject** items = reinterpret_cast<Il2CppObject**>(reinterpret_cast<uint8_t*>(arr) + 0x20);
                const MethodInfo* m_ref = find_method_any_arity(cls_main_form_, "RefreshGMState", 1);
                void* np[1] = {nullptr};
                for (uint32_t i = 0; i < len && i < 8; ++i) {
                    if (items[i] && m_ref) invoke(m_ref, items[i], np);
                }
            }
        }
    }

    last_message_ = enabled ? "Built-in GM ON" : "Built-in GM OFF";
    return true;
}

bool Il2CppBridge::open_native_gm() {
    if (!initialize() || !cls_main_form_ || !cls_unity_obj_ ||
        !fn_class_get_type_ || !fn_type_get_object_ || !fn_array_length_) {
        last_message_ = "MainForm missing";
        return false;
    }
    set_gm_open(true);

    const MethodInfo* find_objs = find_method_any_arity(cls_unity_obj_, "FindObjectsOfType", 1);
    const Il2CppType* t = fn_class_get_type_(cls_main_form_);
    Il2CppObject* type_obj = t ? fn_type_get_object_(t) : nullptr;
    if (!find_objs || !type_obj) return false;

    void* fp[1] = {type_obj};
    Il2CppObject* arr_obj = invoke(find_objs, nullptr, fp);
    if (!arr_obj) return false;

    Il2CppArray* arr = reinterpret_cast<Il2CppArray*>(arr_obj);
    uint32_t len = fn_array_length_(arr);
    Il2CppObject** items = reinterpret_cast<Il2CppObject**>(reinterpret_cast<uint8_t*>(arr) + 0x20);
    const MethodInfo* m_open = find_method_any_arity(cls_main_form_, "OpenGM", 0);

    for (uint32_t i = 0; i < len && i < 8; ++i) {
        if (items[i] && m_open) {
            invoke(m_open, items[i], nullptr);
            last_message_ = "Opened Native GMForm";
            return true;
        }
    }
    last_message_ = "MainForm instance not active";
    return false;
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
