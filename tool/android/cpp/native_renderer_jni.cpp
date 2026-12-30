#include <jni.h>

#include "cpu_reference_renderer.h"

#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <sstream>
#include <string>
#include <unordered_map>

namespace {

struct EngineState {
  std::mutex mutex;
  std::uint64_t generation = 1;
  std::uint64_t frames_rendered = 0;
  std::uint64_t last_checksum = 0;
  int last_width = 0;
  int last_height = 0;
};

std::mutex g_registry_mutex;
std::unordered_map<jlong, std::shared_ptr<EngineState>> g_engines;
std::atomic<jlong> g_next_handle{1};

std::shared_ptr<EngineState> find_engine(jlong handle) {
  if (handle <= 0) return nullptr;
  std::lock_guard<std::mutex> lock(g_registry_mutex);
  const auto found = g_engines.find(handle);
  return found == g_engines.end() ? nullptr : found->second;
}

jlong create_engine(JNIEnv*, jobject) {
  const jlong handle = g_next_handle.fetch_add(1);
  if (handle <= 0) return 0;
  auto engine = std::make_shared<EngineState>();
  std::lock_guard<std::mutex> lock(g_registry_mutex);
  g_engines.emplace(handle, std::move(engine));
  return handle;
}

jboolean destroy_engine(JNIEnv*, jobject, jlong handle) {
  if (handle <= 0) return JNI_FALSE;
  std::lock_guard<std::mutex> lock(g_registry_mutex);
  return g_engines.erase(handle) == 1U ? JNI_TRUE : JNI_FALSE;
}

jlong render_reference_frame(JNIEnv*,
                             jobject,
                             jlong handle,
                             jint width,
                             jint height,
                             jlong frame_index,
                             jint background_argb) {
  const auto engine = find_engine(handle);
  if (engine == nullptr || frame_index < 0) return 0;

  try {
    const auto frame = flutter_frame::render_reference_frame(
        width, height, static_cast<std::uint64_t>(frame_index),
        static_cast<std::uint32_t>(background_argb));
    {
      std::lock_guard<std::mutex> lock(engine->mutex);
      ++engine->frames_rendered;
      engine->last_checksum = frame.checksum;
      engine->last_width = frame.width;
      engine->last_height = frame.height;
    }
    return static_cast<jlong>(frame.checksum);
  } catch (...) {
    return 0;
  }
}

jstring get_diagnostics(JNIEnv* env, jobject, jlong handle) {
  const auto engine = find_engine(handle);
  if (engine == nullptr) return nullptr;

  std::ostringstream json;
  {
    std::lock_guard<std::mutex> lock(engine->mutex);
    json << "{\"backend\":\"cpu-reference\","
         << "\"gpuEnabled\":false,"
         << "\"generation\":" << engine->generation << ","
         << "\"framesRendered\":" << engine->frames_rendered << ","
         << "\"lastChecksum\":" << engine->last_checksum << ","
         << "\"lastWidth\":" << engine->last_width << ","
         << "\"lastHeight\":" << engine->last_height << "}";
  }
  const std::string value = json.str();
  return env->NewStringUTF(value.c_str());
}

jstring renderer_version(JNIEnv* env, jobject) {
  constexpr char kVersion[] = "flutter-frame-native/0.1.0-p6.1";
  return env->NewStringUTF(kVersion);
}

JNINativeMethod kMethods[] = {
    {const_cast<char*>("nativeCreateEngine"), const_cast<char*>("()J"),
     reinterpret_cast<void*>(create_engine)},
    {const_cast<char*>("nativeDestroyEngine"), const_cast<char*>("(J)Z"),
     reinterpret_cast<void*>(destroy_engine)},
    {const_cast<char*>("nativeRenderReferenceFrame"),
     const_cast<char*>("(JIIJI)J"),
     reinterpret_cast<void*>(render_reference_frame)},
    {const_cast<char*>("nativeGetDiagnostics"), const_cast<char*>("(J)Ljava/lang/String;"),
     reinterpret_cast<void*>(get_diagnostics)},
    {const_cast<char*>("nativeRendererVersion"), const_cast<char*>("()Ljava/lang/String;"),
     reinterpret_cast<void*>(renderer_version)},
};

}  // namespace

JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM* vm, void*) {
  JNIEnv* env = nullptr;
  if (vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6) != JNI_OK ||
      env == nullptr) {
    return JNI_ERR;
  }

  jclass renderer_class =
      env->FindClass("com/flutterframe/flutter_frame/NativeRendererJni");
  if (renderer_class == nullptr) return JNI_ERR;

  const jint method_count =
      static_cast<jint>(sizeof(kMethods) / sizeof(kMethods[0]));
  if (env->RegisterNatives(renderer_class, kMethods, method_count) != JNI_OK) {
    env->DeleteLocalRef(renderer_class);
    return JNI_ERR;
  }
  env->DeleteLocalRef(renderer_class);
  return JNI_VERSION_1_6;
}
