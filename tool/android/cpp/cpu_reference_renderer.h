#ifndef FLUTTER_FRAME_CPU_REFERENCE_RENDERER_H_
#define FLUTTER_FRAME_CPU_REFERENCE_RENDERER_H_

#include <cstdint>
#include <vector>

namespace flutter_frame {

struct RenderedFrame {
  int width = 0;
  int height = 0;
  std::vector<std::uint8_t> rgba;
  std::uint64_t checksum = 0;
};

// Deterministic, backend-independent reference compositor used by native tests
// and bring-up diagnostics. The output is RGBA8888 and is not a production
// Preview transport.
RenderedFrame render_reference_frame(int width,
                                     int height,
                                     std::uint64_t frame_index,
                                     std::uint32_t background_argb);

}  // namespace flutter_frame

#endif  // FLUTTER_FRAME_CPU_REFERENCE_RENDERER_H_
