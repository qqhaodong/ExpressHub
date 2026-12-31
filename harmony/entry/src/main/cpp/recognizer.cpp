// Only accepts an already-decoded RGBA screenshot and the bundled language model.
// No filesystem paths or network clients are exposed to the OCR worker.
#include <napi/native_api.h>
#include <tesseract/baseapi.h>
#include <cstdint>
#include <memory>
#include <string>
#include <vector>

namespace {
struct Request {
    napi_deferred deferred{};
    napi_async_work job{};
    std::vector<unsigned char> pixels;
    std::vector<char> model;
    int32_t width{}, height{};
    bool ok{false};
    std::string text;
};

void Recognize(napi_env, void* context) {
    auto& r = *static_cast<Request*>(context);
    try {
        tesseract::TessBaseAPI engine;
        if (engine.Init(r.model.data(), static_cast<int>(r.model.size()), "chi_sim",
                        tesseract::OEM_LSTM_ONLY, nullptr, 0, nullptr, nullptr, false, nullptr) != 0) {
            return;
        }
        engine.SetVariable("debug_file", "/dev/null");
        engine.SetPageSegMode(tesseract::PSM_SINGLE_BLOCK);
        // Convert to one byte per pixel in-place to bound peak memory.
        // Dark mode screenshots are inverted by the LSTM decoder when needed.
        const size_t count = static_cast<size_t>(r.width) * r.height;
        for (size_t i = 0; i < count; ++i) {
            const auto* p = r.pixels.data() + i * 4;
            r.pixels[i] = static_cast<unsigned char>((77u * p[0] + 150u * p[1] + 29u * p[2]) >> 8);
        }
        engine.SetImage(r.pixels.data(), r.width, r.height, 1, r.width);
        engine.SetSourceResolution(240);
        std::unique_ptr<char[]> text(engine.GetUTF8Text());
        if (text) {
            r.text.assign(text.get());
            r.ok = true;
        }
    } catch (...) {
        // Never include a user's screenshot or text in the diagnostic.
        r.ok = false;
    }
}

void Complete(napi_env env, napi_status status, void* context) {
    std::unique_ptr<Request> r(static_cast<Request*>(context));
    napi_value value{};
    if (status == napi_ok && r->ok &&
        napi_create_string_utf8(env, r->text.data(), r->text.size(), &value) == napi_ok) {
        napi_resolve_deferred(env, r->deferred, value);
    } else {
        napi_value err{};
        napi_create_string_utf8(env, "Offline OCR unavailable", NAPI_AUTO_LENGTH, &value);
        napi_create_error(env, nullptr, value, &err);
        napi_reject_deferred(env, r->deferred, err);
    }
    napi_delete_async_work(env, r->job);
}

napi_value ReadChinese(napi_env env, napi_callback_info info) {
    size_t count = 4;
    napi_value argv[4]{};
    int32_t width{}, height{};
    void *pixels{}, *model{};
    size_t size{}, modelSize{};
    if (napi_get_cb_info(env, info, &count, argv, nullptr, nullptr) != napi_ok || count != 4 ||
        napi_get_value_int32(env, argv[1], &width) != napi_ok ||
        napi_get_value_int32(env, argv[2], &height) != napi_ok ||
        width < 1 || height < 1 || width > 4096 || height > 4096 ||
        napi_get_arraybuffer_info(env, argv[0], &pixels, &size) != napi_ok ||
        napi_get_arraybuffer_info(env, argv[3], &model, &modelSize) != napi_ok ||
        !pixels || size != static_cast<size_t>(width) * height * 4 || !model ||
        modelSize == 0 || modelSize > 8 * 1024 * 1024) {
        napi_throw_type_error(env, nullptr, "Expected RGBA image and a bundled language model");
        return nullptr;
    }
    try {
        auto r = std::make_unique<Request>();
        r->width = width;
        r->height = height;
        const auto* bytes = static_cast<const unsigned char*>(pixels);
        const auto* data = static_cast<const char*>(model);
        r->pixels.assign(bytes, bytes + size);
        r->model.assign(data, data + modelSize);
        napi_value task{}, promise{};
        if (napi_create_string_utf8(env, "ChineseOCR", NAPI_AUTO_LENGTH, &task) != napi_ok ||
            napi_create_promise(env, &r->deferred, &promise) != napi_ok ||
            napi_create_async_work(env, nullptr, task, Recognize, Complete, r.get(), &r->job) != napi_ok ||
            napi_queue_async_work(env, r->job) != napi_ok) {
            if (r->job) napi_delete_async_work(env, r->job);
            napi_throw_error(env, nullptr, "Unable to schedule OCR");
            return nullptr;
        }
        r.release();  // Complete owns all worker memory.
        return promise;
    } catch (...) {
        napi_throw_error(env, nullptr, "Unable to prepare OCR");
        return nullptr;
    }
}

napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor methods[] = {
        {"readChinese", nullptr, ReadChinese, nullptr, nullptr, nullptr, napi_default, nullptr}
    };
    if (napi_define_properties(env, exports, 1, methods) != napi_ok) return nullptr;
    return exports;
}
napi_module module = {1, 0, nullptr, Init, "expressocr", nullptr, {nullptr}};
}

extern "C" __attribute__((constructor)) void RegisterExpressOCRModule() {
    napi_module_register(&module);
}
