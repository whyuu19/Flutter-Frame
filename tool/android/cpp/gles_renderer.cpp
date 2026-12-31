#include "gles_renderer.h"
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <GLES2/gl2ext.h>
#include <android/native_window.h>
#include <array>

namespace flutter_frame {
namespace {
GLuint CompileShader(GLenum type, const char* source) {
  const GLuint shader = glCreateShader(type);
  if (shader == 0) return 0;
  glShaderSource(shader, 1, &source, nullptr);
  glCompileShader(shader);
  GLint compiled = GL_FALSE;
  glGetShaderiv(shader, GL_COMPILE_STATUS, &compiled);
  if (compiled != GL_TRUE) {
    glDeleteShader(shader);
    return 0;
  }
  return shader;
}
}  // namespace

GlesRenderer::~GlesRenderer() { Detach(); }

bool GlesRenderer::Attach(ANativeWindow* window) {
  Detach();
  if (window == nullptr) return false;
  window_ = window;
  display_ = eglGetDisplay(EGL_DEFAULT_DISPLAY);
  if (display_ == EGL_NO_DISPLAY) { Detach(); return false; }
  EGLint major = 0, minor = 0;
  if (eglInitialize(display_, &major, &minor) != EGL_TRUE ||
      eglBindAPI(EGL_OPENGL_ES_API) != EGL_TRUE) {
    Detach(); return false;
  }
  const EGLint config_attributes[] = {
      EGL_SURFACE_TYPE, EGL_WINDOW_BIT, EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT_KHR,
      EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8, EGL_NONE};
  EGLConfig config = nullptr;
  EGLint config_count = 0;
  if (eglChooseConfig(display_, config_attributes, &config, 1, &config_count) != EGL_TRUE ||
      config_count < 1) { Detach(); return false; }
  const EGLint context_attributes[] = {EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE};
  context_ = eglCreateContext(display_, config, EGL_NO_CONTEXT, context_attributes);
  if (context_ == EGL_NO_CONTEXT) { Detach(); return false; }
  surface_ = eglCreateWindowSurface(display_, config, window_, nullptr);
  if (surface_ == EGL_NO_SURFACE || !MakeCurrent()) { Detach(); return false; }
  width_ = ANativeWindow_getWidth(window_);
  height_ = ANativeWindow_getHeight(window_);
  const auto* value = reinterpret_cast<const char*>(glGetString(GL_VENDOR));
  vendor_ = value == nullptr ? "" : value;
  value = reinterpret_cast<const char*>(glGetString(GL_RENDERER));
  renderer_ = value == nullptr ? "" : value;
  value = reinterpret_cast<const char*>(glGetString(GL_VERSION));
  version_ = value == nullptr ? "" : value;
  if (width_ <= 0 || height_ <= 0 || !InitializeTexturePipeline()) {
    Detach(); return false;
  }
  return true;
}

bool GlesRenderer::MakeCurrent() {
  return IsReady() && eglMakeCurrent(display_, surface_, surface_, context_) == EGL_TRUE;
}

bool GlesRenderer::InitializeTexturePipeline() {
  static constexpr char kVertex[] =
      "#version 300 es\n"
      "layout(location=0) in vec2 aPosition; layout(location=1) in vec2 aTexCoord;\n"
      "out vec2 vTexCoord; void main(){gl_Position=vec4(aPosition,0.0,1.0);vTexCoord=aTexCoord;}\n";
  static constexpr char kFragment[] =
      "#version 300 es\nprecision highp float; in vec2 vTexCoord; uniform sampler2D uTexture;\n"
      "out vec4 outColor; void main(){outColor=texture(uTexture,vTexCoord);}\n";
  const GLuint vertex = CompileShader(GL_VERTEX_SHADER, kVertex);
  const GLuint fragment = CompileShader(GL_FRAGMENT_SHADER, kFragment);
  if (vertex == 0 || fragment == 0) {
    if (vertex) glDeleteShader(vertex);
    if (fragment) glDeleteShader(fragment);
    return false;
  }
  texture_program_ = glCreateProgram();
  glAttachShader(texture_program_, vertex);
  glAttachShader(texture_program_, fragment);
  glLinkProgram(texture_program_);
  glDeleteShader(vertex);
  glDeleteShader(fragment);
  GLint linked = GL_FALSE;
  glGetProgramiv(texture_program_, GL_LINK_STATUS, &linked);
  if (linked != GL_TRUE) { DestroyTexturePipeline(); return false; }
  texture_sampler_location_ = glGetUniformLocation(texture_program_, "uTexture");
  if (texture_sampler_location_ < 0) { DestroyTexturePipeline(); return false; }
  glGenVertexArrays(1, &texture_vao_);
  glGenBuffers(1, &texture_vbo_);
  if (!texture_vao_ || !texture_vbo_) { DestroyTexturePipeline(); return false; }
  glBindVertexArray(texture_vao_);
  glBindBuffer(GL_ARRAY_BUFFER, texture_vbo_);
  glBufferData(GL_ARRAY_BUFFER, sizeof(float) * 16, nullptr, GL_DYNAMIC_DRAW);
  glEnableVertexAttribArray(0);
  glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, sizeof(float) * 4, reinterpret_cast<void*>(0));
  glEnableVertexAttribArray(1);
  glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, sizeof(float) * 4,
                        reinterpret_cast<void*>(sizeof(float) * 2));
  glBindBuffer(GL_ARRAY_BUFFER, 0);
  glBindVertexArray(0);
  return glGetError() == GL_NO_ERROR;
}

void GlesRenderer::DestroyTexturePipeline() {
  if (eglGetCurrentContext() != EGL_NO_CONTEXT) {
    if (texture_vbo_) glDeleteBuffers(1, &texture_vbo_);
    if (texture_vao_) glDeleteVertexArrays(1, &texture_vao_);
    if (texture_program_) glDeleteProgram(texture_program_);
  }
  texture_vbo_ = texture_vao_ = texture_program_ = 0;
  texture_sampler_location_ = -1;
}

bool GlesRenderer::WaitForGpu() {
  if (!MakeCurrent()) return false;
  auto create_sync = reinterpret_cast<PFNEGLCREATESYNCKHRPROC>(eglGetProcAddress("eglCreateSyncKHR"));
  auto client_wait = reinterpret_cast<PFNEGLCLIENTWAITSYNCKHRPROC>(eglGetProcAddress("eglClientWaitSyncKHR"));
  auto destroy_sync = reinterpret_cast<PFNEGLDESTROYSYNCKHRPROC>(eglGetProcAddress("eglDestroySyncKHR"));
  if (create_sync && client_wait && destroy_sync) {
    const EGLint attributes[] = {EGL_NONE};
    EGLSyncKHR fence = create_sync(display_, EGL_SYNC_FENCE_KHR, attributes);
    if (fence == EGL_NO_SYNC_KHR) return false;
    glFlush();
    const EGLint result = client_wait(display_, fence, EGL_SYNC_FLUSH_COMMANDS_BIT_KHR, 1'000'000'000ULL);
    const bool completed = result == EGL_CONDITION_SATISFIED_KHR;
    destroy_sync(display_, fence);
    return completed;
  }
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

bool GlesRenderer::RenderTexture(unsigned int texture, int texture_width, int texture_height) {
  if (!MakeCurrent() || !texture || texture_width <= 0 || texture_height <= 0 ||
      !texture_program_ || !texture_vao_ || !texture_vbo_) return false;
  const float input_aspect = static_cast<float>(texture_width) / texture_height;
  const float output_aspect = static_cast<float>(width_) / height_;
  float sx = 1.0F, sy = 1.0F;
  if (input_aspect > output_aspect) sy = output_aspect / input_aspect;
  else sx = input_aspect / output_aspect;
  const std::array<float, 16> vertices = {
      -sx,-sy,0,0, sx,-sy,1,0, -sx,sy,0,1, sx,sy,1,1};
  glViewport(0, 0, width_, height_);
  glClearColor(0, 0, 0, 1);
  glClear(GL_COLOR_BUFFER_BIT);
  glUseProgram(texture_program_);
  glBindVertexArray(texture_vao_);
  glBindBuffer(GL_ARRAY_BUFFER, texture_vbo_);
  glBufferSubData(GL_ARRAY_BUFFER, 0, sizeof(vertices), vertices.data());
  glActiveTexture(GL_TEXTURE0);
  glBindTexture(GL_TEXTURE_2D, texture);
  glUniform1i(texture_sampler_location_, 0);
  glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
  glBindTexture(GL_TEXTURE_2D, 0);
  glBindBuffer(GL_ARRAY_BUFFER, 0);
  glBindVertexArray(0);
  glUseProgram(0);
  if (glGetError() != GL_NO_ERROR || !WaitForGpu()) return false;
  return eglSwapBuffers(display_, surface_) == EGL_TRUE;
}

void GlesRenderer::Detach() {
  if (display_ != EGL_NO_DISPLAY) {
    if (context_ != EGL_NO_CONTEXT && surface_ != EGL_NO_SURFACE &&
        eglMakeCurrent(display_, surface_, surface_, context_) == EGL_TRUE) DestroyTexturePipeline();
    eglMakeCurrent(display_, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    if (surface_ != EGL_NO_SURFACE) eglDestroySurface(display_, surface_);
    if (context_ != EGL_NO_CONTEXT) eglDestroyContext(display_, context_);
    eglTerminate(display_);
  }
  display_ = EGL_NO_DISPLAY; context_ = EGL_NO_CONTEXT; surface_ = EGL_NO_SURFACE;
  width_ = height_ = 0;
  vendor_.clear(); renderer_.clear(); version_.clear();
  texture_program_ = texture_vao_ = texture_vbo_ = 0;
  texture_sampler_location_ = -1;
  if (window_) ANativeWindow_release(window_);
  window_ = nullptr;
}
}  // namespace flutter_frame
