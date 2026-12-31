#include <jni.h>
#include <android/hardware_buffer.h>
#include <android/hardware_buffer_jni.h>
#include <android/native_window_jni.h>
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <GLES2/gl2ext.h>  // GL_OES_EGL_image function-pointer declarations

#include "cpu_reference_renderer.h"
#include "gles_renderer.h"
#include "gpu_resource_manager.h"

#include <atomic>
#include <cstdint>
#include <memory>
#include <limits>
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
  flutter_frame::GlesRenderer gles;
  flutter_frame::GpuResourceManager gpu_resources;
  struct TextureResource { GLuint texture = 0; int width = 0; int height = 0; };
  std::unordered_map<std::uint64_t, TextureResource> textures;
  std::string last_error;
};

std::mutex g_registry_mutex;
std::unordered_map<jlong, std::shared_ptr<EngineState>> g_engines;
std::atomic<jlong> g_next_handle{1};
std::atomic<std::uint64_t> g_next_resource{1};

std::shared_ptr<EngineState> find_engine(jlong handle) {
  if (handle <= 0) return nullptr;
  std::lock_guard<std::mutex> lock(g_registry_mutex);
  const auto found = g_engines.find(handle);
  return found == g_engines.end() ? nullptr : found->second;
}

std::string json_escape(const std::string& value) {
  std::string escaped;
  escaped.reserve(value.size());
  for (const char character : value) {
    if (character == '"' || character == '\\') {
      escaped.push_back('\\');
      escaped.push_back(character);
    } else if (character == '\n' || character == '\r') {
      escaped.push_back(' ');
    } else {
      escaped.push_back(character);
    }
  }
  return escaped;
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
  std::shared_ptr<EngineState> engine;
  {
    std::lock_guard<std::mutex> lock(g_registry_mutex);
    const auto found = g_engines.find(handle);
    if (found == g_engines.end()) return JNI_FALSE;
    engine = std::move(found->second);
    g_engines.erase(found);
  }
  std::lock_guard<std::mutex> lock(engine->mutex);
  if (engine->gles.IsReady()) engine->gles.WaitForGpu();
  engine->gpu_resources.Clear();
  engine->textures.clear();
  engine->gles.Detach();
  ++engine->generation;
  return JNI_TRUE;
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
    std::lock_guard<std::mutex> lock(engine->mutex);
    ++engine->frames_rendered;
    engine->last_checksum = frame.checksum;
    engine->last_width = frame.width;
    engine->last_height = frame.height;
    return static_cast<jlong>(frame.checksum);
  } catch (...) {
    return 0;
  }
}

jboolean attach_surface(JNIEnv* env, jobject, jlong handle, jobject surface) {
  const auto engine = find_engine(handle);
  if (engine == nullptr || surface == nullptr) return JNI_FALSE;
  ANativeWindow* window = ANativeWindow_fromSurface(env, surface);
  if (window == nullptr) return JNI_FALSE;

  std::lock_guard<std::mutex> lock(engine->mutex);
  if (engine->gles.IsReady()) engine->gles.WaitForGpu();
  engine->gpu_resources.Clear();
  engine->textures.clear();
  if (!engine->gles.Attach(window)) {
    engine->last_error = "OpenGL ES 3 surface initialization failed.";
    ++engine->generation;
    return JNI_FALSE;
  }
  engine->last_error.clear();
  ++engine->generation;
  engine->last_width = engine->gles.width();
  engine->last_height = engine->gles.height();
  return JNI_TRUE;
}

jboolean detach_surface(JNIEnv*, jobject, jlong handle) {
  const auto engine = find_engine(handle);
  if (engine == nullptr) return JNI_FALSE;
  std::lock_guard<std::mutex> lock(engine->mutex);
  if (engine->gles.IsReady()) engine->gles.WaitForGpu();
  engine->gpu_resources.Clear();
  engine->textures.clear();
  engine->gles.Detach();
  ++engine->generation;
  return JNI_TRUE;
}

jboolean render_gpu_frame(JNIEnv*, jobject, jlong handle, jlong frame_index) {
  const auto engine = find_engine(handle);
  if (engine == nullptr || frame_index < 0) return JNI_FALSE;
  std::lock_guard<std::mutex> lock(engine->mutex);
  if (!engine->gles.RenderTestFrame(static_cast<std::uint64_t>(frame_index))) {
    engine->last_error = "OpenGL ES frame submission or fence completion failed.";
    return JNI_FALSE;
  }
  engine->last_error.clear();
  ++engine->frames_rendered;
  engine->last_width = engine->gles.width();
  engine->last_height = engine->gles.height();
  engine->last_checksum =
      static_cast<std::uint64_t>(frame_index) * 1099511628211ULL +
      static_cast<std::uint64_t>(engine->last_width) *
          static_cast<std::uint64_t>(engine->last_height);
  return JNI_TRUE;
}

jboolean set_gpu_budget(JNIEnv*, jobject, jlong handle, jlong budget_bytes) {
  const auto engine = find_engine(handle);
  if (engine == nullptr || budget_bytes < 0) return JNI_FALSE;
  std::lock_guard<std::mutex> lock(engine->mutex);
  engine->gpu_resources.SetBudget(static_cast<std::size_t>(budget_bytes));
  return JNI_TRUE;
}

jboolean trim_gpu_resources(JNIEnv*, jobject, jlong handle) {
  const auto engine = find_engine(handle);
  if (engine == nullptr) return JNI_FALSE;
  std::lock_guard<std::mutex> lock(engine->mutex);
  if (engine->gles.IsReady()) {
    engine->gles.WaitForGpu();
    engine->gles.MakeCurrent();
  }
  engine->gpu_resources.Trim();
  for (auto iterator = engine->textures.begin(); iterator != engine->textures.end();) {
    if (!engine->gpu_resources.Contains(iterator->first)) iterator = engine->textures.erase(iterator);
    else ++iterator;
  }
  return JNI_TRUE;
}

jlong import_hardware_buffer(JNIEnv* env,
                             jobject,
                             jlong handle,
                             jobject hardware_buffer) {
  const auto engine = find_engine(handle);
  if (engine == nullptr || hardware_buffer == nullptr) return 0;

  std::lock_guard<std::mutex> lock(engine->mutex);
  if (!engine->gles.IsReady() || !engine->gles.MakeCurrent()) return 0;

  AHardwareBuffer* buffer =
      AHardwareBuffer_fromHardwareBuffer(env, hardware_buffer);
  if (buffer == nullptr) return 0;
  // fromHardwareBuffer returns a borrowed pointer. Retain an independent
  // native reference so the Java Image/HardwareBuffer may close after return.
  AHardwareBuffer_acquire(buffer);
  AHardwareBuffer_Desc descriptor{};
  AHardwareBuffer_describe(buffer, &descriptor);
  const std::uint64_t allocated_pixels =
      static_cast<std::uint64_t>(descriptor.stride) *
      static_cast<std::uint64_t>(descriptor.height);
  if (descriptor.width == 0 || descriptor.height == 0 ||
      descriptor.width > 8192U || descriptor.height > 8192U ||
      descriptor.stride < descriptor.width || descriptor.stride > 16384U ||
      allocated_pixels > std::numeric_limits<std::size_t>::max() / 4U ||
      descriptor.layers != 1 ||
      descriptor.format != AHARDWAREBUFFER_FORMAT_R8G8B8A8_UNORM ||
      (descriptor.usage & AHARDWAREBUFFER_USAGE_GPU_SAMPLED_IMAGE) == 0) {
    AHardwareBuffer_release(buffer);
    return 0;
  }

  auto get_client_buffer =
      reinterpret_cast<PFNEGLGETNATIVECLIENTBUFFERANDROIDPROC>(
          eglGetProcAddress("eglGetNativeClientBufferANDROID"));
  auto create_image = reinterpret_cast<PFNEGLCREATEIMAGEKHRPROC>(
      eglGetProcAddress("eglCreateImageKHR"));
  auto destroy_image = reinterpret_cast<PFNEGLDESTROYIMAGEKHRPROC>(
      eglGetProcAddress("eglDestroyImageKHR"));
  auto image_to_texture = reinterpret_cast<PFNGLEGLIMAGETARGETTEXTURE2DOESPROC>(
      eglGetProcAddress("glEGLImageTargetTexture2DOES"));
  if (get_client_buffer == nullptr || create_image == nullptr ||
      destroy_image == nullptr || image_to_texture == nullptr) {
    AHardwareBuffer_release(buffer);
    return 0;
  }

  EGLClientBuffer client_buffer = get_client_buffer(buffer);
  if (client_buffer == nullptr) {
    AHardwareBuffer_release(buffer);
    return 0;
  }
  const EGLint image_attributes[] = {EGL_IMAGE_PRESERVED_KHR, EGL_TRUE, EGL_NONE};
  EGLImageKHR image = create_image(
      engine->gles.display(), EGL_NO_CONTEXT, EGL_NATIVE_BUFFER_ANDROID,
      client_buffer, image_attributes);
  if (image == EGL_NO_IMAGE_KHR) {
    AHardwareBuffer_release(buffer);
    return 0;
  }

  GLuint texture = 0;
  glGenTextures(1, &texture);
  glBindTexture(GL_TEXTURE_2D, texture);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
  image_to_texture(GL_TEXTURE_2D, image);
  const GLenum gl_error = glGetError();
  glBindTexture(GL_TEXTURE_2D, 0);
  if (texture == 0 || gl_error != GL_NO_ERROR || !engine->gles.WaitForGpu()) {
    if (texture != 0) glDeleteTextures(1, &texture);
    destroy_image(engine->gles.display(), image);
    AHardwareBuffer_release(buffer);
    return 0;
  }

  const std::uint64_t resource_id = g_next_resource.fetch_add(1);
  const std::size_t byte_cost =
      static_cast<std::size_t>(allocated_pixels) * 4U;
  const EGLDisplay display = engine->gles.display();
  const bool stored = engine->gpu_resources.Insert(
      resource_id, byte_cost,
      [texture, image, buffer, display, destroy_image]() {
        // A lost EGL context implicitly releases its GL objects. Do not issue
        // GLES calls unless a context is current; always drop native refs.
        if (eglGetCurrentContext() != EGL_NO_CONTEXT) {
          glDeleteTextures(1, &texture);
        }
        if (display != EGL_NO_DISPLAY) destroy_image(display, image);
        AHardwareBuffer_release(buffer);
      });
  if (!stored) {
    glDeleteTextures(1, &texture);
    destroy_image(display, image);
    AHardwareBuffer_release(buffer);
    return 0;
  }
  engine->textures.emplace(resource_id, EngineState::TextureResource{
      texture, static_cast<int>(descriptor.width), static_cast<int>(descriptor.height)});
  return static_cast<jlong>(resource_id);
}

jboolean render_imported_frame(JNIEnv*, jobject, jlong handle, jlong resource_id) {
  const auto engine = find_engine(handle);
  if (engine == nullptr || resource_id <= 0) return JNI_FALSE;
  std::lock_guard<std::mutex> lock(engine->mutex);
  const auto found = engine->textures.find(static_cast<std::uint64_t>(resource_id));
  if (found == engine->textures.end()) return JNI_FALSE;
  const auto& texture = found->second;
  if (!engine->gles.RenderTexture(texture.texture, texture.width, texture.height)) {
    engine->last_error = "Imported HardwareBuffer texture render or GPU fence failed.";
    return JNI_FALSE;
  }
  engine->last_error.clear();
  ++engine->frames_rendered;
  engine->last_width = engine->gles.width();
  engine->last_height = engine->gles.height();
  engine->last_checksum = static_cast<std::uint64_t>(resource_id);
  return JNI_TRUE;
}

jboolean release_gpu_resource(JNIEnv*, jobject, jlong handle, jlong resource_id) {
  const auto engine = find_engine(handle);
  if (engine == nullptr || resource_id <= 0) return JNI_FALSE;
  std::lock_guard<std::mutex> lock(engine->mutex);
  if (engine->gles.IsReady()) engine->gles.MakeCurrent();
  engine->textures.erase(static_cast<std::uint64_t>(resource_id));
  return engine->gpu_resources.Release(static_cast<std::uint64_t>(resource_id))
      ? JNI_TRUE : JNI_FALSE;
}

jboolean pin_gpu_resource(JNIEnv*, jobject, jlong handle, jlong resource_id) {
  const auto engine = find_engine(handle);
  if (engine == nullptr || resource_id <= 0) return JNI_FALSE;
  std::lock_guard<std::mutex> lock(engine->mutex);
  return engine->gpu_resources.Pin(static_cast<std::uint64_t>(resource_id))
      ? JNI_TRUE
      : JNI_FALSE;
}

jboolean unpin_gpu_resource(JNIEnv*, jobject, jlong handle, jlong resource_id) {
  const auto engine = find_engine(handle);
  if (engine == nullptr || resource_id <= 0) return JNI_FALSE;
  std::lock_guard<std::mutex> lock(engine->mutex);
  if (engine->gles.IsReady()) engine->gles.MakeCurrent();
  return engine->gpu_resources.Unpin(static_cast<std::uint64_t>(resource_id))
      ? JNI_TRUE
      : JNI_FALSE;
}

jstring get_diagnostics(JNIEnv* env, jobject, jlong handle) {
  const auto engine = find_engine(handle);
  if (engine == nullptr) return nullptr;

  std::ostringstream json;
  {
    std::lock_guard<std::mutex> lock(engine->mutex);
    const auto resources = engine->gpu_resources.GetSnapshot();
    const bool gpu_ready = engine->gles.IsReady();
    json << "{\"backend\":\"" << (gpu_ready ? "opengles3" : "cpu-reference")
         << "\",\"gpuEnabled\":" << (gpu_ready ? "true" : "false")
         << ",\"generation\":" << engine->generation
         << ",\"framesRendered\":" << engine->frames_rendered
         << ",\"lastChecksum\":" << engine->last_checksum
         << ",\"lastWidth\":" << engine->last_width
         << ",\"lastHeight\":" << engine->last_height
         << ",\"gpuVendor\":\"" << json_escape(engine->gles.vendor()) << "\""
         << ",\"gpuRenderer\":\"" << json_escape(engine->gles.renderer()) << "\""
         << ",\"gpuVersion\":\"" << json_escape(engine->gles.version()) << "\""
         << ",\"resourceBudgetBytes\":" << resources.budget_bytes
         << ",\"resourceResidentBytes\":" << resources.resident_bytes
         << ",\"resourcePinnedBytes\":" << resources.pinned_bytes
         << ",\"resourceCount\":" << resources.resource_count
         << ",\"cacheHits\":" << resources.cache_hits
         << ",\"cacheMisses\":" << resources.cache_misses
         << ",\"resourceEvictions\":" << resources.evictions
         << ",\"allocationFailures\":" << resources.allocation_failures
         << ",\"lastError\":\"" << json_escape(engine->last_error) << "\"}";
  }
  const std::string value = json.str();
  return env->NewStringUTF(value.c_str());
}

jstring renderer_version(JNIEnv* env, jobject) {
  constexpr char kVersion[] = "flutter-frame-native/0.3.0-p6.7";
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
    {const_cast<char*>("nativeAttachSurface"),
     const_cast<char*>("(JLandroid/view/Surface;)Z"),
     reinterpret_cast<void*>(attach_surface)},
    {const_cast<char*>("nativeDetachSurface"), const_cast<char*>("(J)Z"),
     reinterpret_cast<void*>(detach_surface)},
    {const_cast<char*>("nativeRenderGpuFrame"), const_cast<char*>("(JJ)Z"),
     reinterpret_cast<void*>(render_gpu_frame)},
    {const_cast<char*>("nativeSetGpuBudget"), const_cast<char*>("(JJ)Z"),
     reinterpret_cast<void*>(set_gpu_budget)},
    {const_cast<char*>("nativeTrimGpuResources"), const_cast<char*>("(J)Z"),
     reinterpret_cast<void*>(trim_gpu_resources)},
    {const_cast<char*>("nativeImportHardwareBuffer"),
     const_cast<char*>("(JLandroid/hardware/HardwareBuffer;)J"),
     reinterpret_cast<void*>(import_hardware_buffer)},
    {const_cast<char*>("nativeRenderImportedFrame"),
     const_cast<char*>("(JJ)Z"),
     reinterpret_cast<void*>(render_imported_frame)},
    {const_cast<char*>("nativeReleaseGpuResource"),
     const_cast<char*>("(JJ)Z"),
     reinterpret_cast<void*>(release_gpu_resource)},
    {const_cast<char*>("nativePinGpuResource"), const_cast<char*>("(JJ)Z"),
     reinterpret_cast<void*>(pin_gpu_resource)},
    {const_cast<char*>("nativeUnpinGpuResource"), const_cast<char*>("(JJ)Z"),
     reinterpret_cast<void*>(unpin_gpu_resource)},
    {const_cast<char*>("nativeGetDiagnostics"),
     const_cast<char*>("(J)Ljava/lang/String;"),
     reinterpret_cast<void*>(get_diagnostics)},
    {const_cast<char*>("nativeRendererVersion"),
     const_cast<char*>("()Ljava/lang/String;"),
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
