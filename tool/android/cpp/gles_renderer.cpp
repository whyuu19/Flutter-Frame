#include "gles_renderer.h"

#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <GLES2/gl2ext.h>

#include <android/native_window.h>

namespace flutter_frame {

GlesRenderer::~GlesRenderer() { Detach(); }

bool GlesRenderer::Attach(ANativeWindow* window) {
  Detach();
  if (window == nullptr) return false;
  window_ = window;

  display_ = eglGetDisplay(EGL_DEFAULT_DISPLAY);
  if (display_ == EGL_NO_DISPLAY) {
    Detach();
    return false;
  }
  EGLint major = 0;
  EGLint minor = 0;
  if (eglInitialize(display_, &major, &minor) != EGL_TRUE ||
      eglBindAPI(EGL_OPENGL_ES_API) != EGL_TRUE) {
    Detach();
    return false;
  }

  const EGLint config_attributes[] = {
      EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
      EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT_KHR,
      EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8,
      EGL_ALPHA_SIZE, 8, EGL_NONE,
  };
  EGLConfig config = nullptr;
  EGLint config_count = 0;
  if (eglChooseConfig(display_, config_attributes, &config, 1,
                      &config_count) != EGL_TRUE || config_count < 1) {
    Detach();
    return false;
  }

  const EGLint context_attributes[] = {
      EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE,
  };
  context_ = eglCreateContext(display_, config, EGL_NO_CONTEXT,
                              context_attributes);
  if (context_ == EGL_NO_CONTEXT) {
    Detach();
    return false;
  }

  surface_ = eglCreateWindowSurface(display_, config, window_, nullptr);
  if (surface_ == EGL_NO_SURFACE || !MakeCurrent()) {
    Detach();
    return false;
  }

  width_ = ANativeWindow_getWidth(window_);
  height_ = ANativeWindow_getHeight(window_);
  const auto* value = reinterpret_cast<const char*>(glGetString(GL_VENDOR));
  vendor_ = value == nullptr ? "" : value;
  value = reinterpret_cast<const char*>(glGetString(GL_RENDERER));
  renderer_ = value == nullptr ? "" : value;
  value = reinterpret_cast<const char*>(glGetString(GL_VERSION));
  version_ = value == nullptr ? "" : value;
  return width_ > 0 && height_ > 0;
}

bool GlesRenderer::MakeCurrent() {
  return IsReady() &&
         eglMakeCurrent(display_, surface_, surface_, context_) == EGL_TRUE;
}

bool GlesRenderer::WaitForGpu() {
  if (!MakeCurrent()) return false;
  auto create_sync = reinterpret_cast<PFNEGLCREATESYNCKHRPROC>(
      eglGetProcAddress("eglCreateSyncKHR"));
  auto client_wait = reinterpret_cast<PFNEGLCLIENTWAITSYNCKHRPROC>(
      eglGetProcAddress("eglClientWaitSyncKHR"));
  auto destroy_sync = reinterpret_cast<PFNEGLDESTROYSYNCKHRPROC>(
      eglGetProcAddress("eglDestroySyncKHR"));
  if (create_sync != nullptr && client_wait != nullptr &&
      destroy_sync != nullptr) {
    const EGLint attributes[] = {EGL_NONE};
    EGLSyncKHR fence =
        create_sync(display_, EGL_SYNC_FENCE_KHR, attributes);
    if (fence == EGL_NO_SYNC_KHR) return false;
    glFlush();
    const EGLint result = client_wait(
        display_, fence, EGL_SYNC_FLUSH_COMMANDS_BIT_KHR, 1'000'000'000ULL);
    const bool completed = result == EGL_CONDITION_SATISFIED_KHR;
    destroy_sync(display_, fence);
    return completed;
  }

  // Some drivers do not expose KHR fence sync. The bounded fallback is a
  // synchronous finish; it is slower but preserves the ownership guarantee.
  glFinish();
  return glGetError() == GL_NO_ERROR;
}

bool GlesRenderer::RenderTestFrame(std::uint64_t frame_index) {
  if (!MakeCurrent() || width_ <= 0 || height_ <= 0) return false;
  const auto red = static_cast<float>((frame_index * 37U + 41U) % 255U) / 255.0F;
  const auto green = static_cast<float>((frame_index * 73U + 89U) % 255U) / 255.0F;
  const auto blue = static_cast<float>((frame_index * 19U + 131U) % 255U) / 255.0F;
  glViewport(0, 0, width_, height_);
  glClearColor(red, green, blue, 1.0F);
  glClear(GL_COLOR_BUFFER_BIT);
  if (glGetError() != GL_NO_ERROR || !WaitForGpu()) return false;
  return eglSwapBuffers(display_, surface_) == EGL_TRUE;
}

void GlesRenderer::Detach() {
  if (display_ != EGL_NO_DISPLAY) {
    eglMakeCurrent(display_, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    if (surface_ != EGL_NO_SURFACE) eglDestroySurface(display_, surface_);
    if (context_ != EGL_NO_CONTEXT) eglDestroyContext(display_, context_);
    eglTerminate(display_);
  }
  display_ = EGL_NO_DISPLAY;
  context_ = EGL_NO_CONTEXT;
  surface_ = EGL_NO_SURFACE;
  width_ = 0;
  height_ = 0;
  vendor_.clear();
  renderer_.clear();
  version_.clear();
  if (window_ != nullptr) ANativeWindow_release(window_);
  window_ = nullptr;
}

}  // namespace flutter_frame
