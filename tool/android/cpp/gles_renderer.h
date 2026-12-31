#ifndef FLUTTER_FRAME_GLES_RENDERER_H_
#define FLUTTER_FRAME_GLES_RENDERER_H_

#include <android/native_window.h>
#include <EGL/egl.h>
#include <cstdint>
#include <string>

namespace flutter_frame {
class GlesRenderer {
 public:
  GlesRenderer() = default;
  GlesRenderer(const GlesRenderer&) = delete;
  GlesRenderer& operator=(const GlesRenderer&) = delete;
  ~GlesRenderer();
  bool Attach(ANativeWindow* window);
  void Detach();
  bool MakeCurrent();
  bool RenderTestFrame(std::uint64_t frame_index);
  bool RenderTexture(unsigned int texture, int texture_width, int texture_height);
  bool WaitForGpu();
  bool IsReady() const { return display_ != EGL_NO_DISPLAY &&
                                context_ != EGL_NO_CONTEXT &&
                                surface_ != EGL_NO_SURFACE; }
  EGLDisplay display() const { return display_; }
  int width() const { return width_; }
  int height() const { return height_; }
  const std::string& vendor() const { return vendor_; }
  const std::string& renderer() const { return renderer_; }
  const std::string& version() const { return version_; }
 private:
  bool InitializeTexturePipeline();
  void DestroyTexturePipeline();
  EGLDisplay display_ = EGL_NO_DISPLAY;
  EGLContext context_ = EGL_NO_CONTEXT;
  EGLSurface surface_ = EGL_NO_SURFACE;
  ANativeWindow* window_ = nullptr;
  int width_ = 0;
  int height_ = 0;
  unsigned int texture_program_ = 0;
  unsigned int texture_vao_ = 0;
  unsigned int texture_vbo_ = 0;
  int texture_sampler_location_ = -1;
  std::string vendor_;
  std::string renderer_;
  std::string version_;
};
}  // namespace flutter_frame
#endif  // FLUTTER_FRAME_GLES_RENDERER_H_
