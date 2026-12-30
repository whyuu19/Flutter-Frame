#include "cpu_reference_renderer.h"

#include <algorithm>
#include <cstddef>
#include <limits>
#include <stdexcept>

namespace flutter_frame {
namespace {

constexpr int kMaxDimension = 2048;
constexpr std::size_t kMaxPixels = 4U * 1024U * 1024U;
constexpr std::uint64_t kFnvOffsetBasis = 14695981039346656037ULL;
constexpr std::uint64_t kFnvPrime = 1099511628211ULL;

struct Rgba {
  std::uint8_t red;
  std::uint8_t green;
  std::uint8_t blue;
  std::uint8_t alpha;
};

Rgba from_argb(std::uint32_t color) {
  return Rgba{static_cast<std::uint8_t>((color >> 16U) & 0xffU),
              static_cast<std::uint8_t>((color >> 8U) & 0xffU),
              static_cast<std::uint8_t>(color & 0xffU),
              static_cast<std::uint8_t>((color >> 24U) & 0xffU)};
}

void fill_rect(std::vector<std::uint8_t>& pixels,
               int width,
               int height,
               int left,
               int top,
               int rect_width,
               int rect_height,
               Rgba color) {
  const int right = std::min(width, left + rect_width);
  const int bottom = std::min(height, top + rect_height);
  for (int y = std::max(0, top); y < bottom; ++y) {
    for (int x = std::max(0, left); x < right; ++x) {
      const auto offset =
          (static_cast<std::size_t>(y) * static_cast<std::size_t>(width) +
           static_cast<std::size_t>(x)) *
          4U;
      pixels[offset] = color.red;
      pixels[offset + 1U] = color.green;
      pixels[offset + 2U] = color.blue;
      pixels[offset + 3U] = color.alpha;
    }
  }
}

std::uint64_t checksum(const std::vector<std::uint8_t>& pixels) {
  std::uint64_t value = kFnvOffsetBasis;
  for (const auto byte : pixels) {
    value ^= byte;
    value *= kFnvPrime;
  }
  return value;
}

}  // namespace

RenderedFrame render_reference_frame(int width,
                                     int height,
                                     std::uint64_t frame_index,
                                     std::uint32_t background_argb) {
  if (width < 1 || height < 1 || width > kMaxDimension ||
      height > kMaxDimension) {
    throw std::invalid_argument("Reference frame dimensions are unsupported.");
  }

  const auto pixel_count = static_cast<std::size_t>(width) *
                           static_cast<std::size_t>(height);
  if (pixel_count > kMaxPixels ||
      pixel_count > std::numeric_limits<std::size_t>::max() / 4U) {
    throw std::invalid_argument("Reference frame exceeds the pixel budget.");
  }

  const Rgba background = from_argb(background_argb);
  RenderedFrame frame;
  frame.width = width;
  frame.height = height;
  frame.rgba.resize(pixel_count * 4U);

  for (std::size_t offset = 0; offset < frame.rgba.size(); offset += 4U) {
    frame.rgba[offset] = background.red;
    frame.rgba[offset + 1U] = background.green;
    frame.rgba[offset + 2U] = background.blue;
    frame.rgba[offset + 3U] = background.alpha;
  }

  // A thin neutral frame and one frame-indexed marker make scene changes
  // visible while keeping this tiny renderer deterministic and dependency-free.
  const Rgba edge{224U, 228U, 232U, 255U};
  fill_rect(frame.rgba, width, height, 0, 0, width, 1, edge);
  fill_rect(frame.rgba, width, height, 0, height - 1, width, 1, edge);
  fill_rect(frame.rgba, width, height, 0, 0, 1, height, edge);
  fill_rect(frame.rgba, width, height, width - 1, 0, 1, height, edge);

  const int marker_width = std::max(1, width / 8);
  const int marker_height = std::max(1, height / 8);
  const int travel = std::max(1, width - marker_width - 2);
  const int marker_left = 1 + static_cast<int>(frame_index %
                                               static_cast<std::uint64_t>(travel + 1));
  const int marker_top = std::max(1, (height - marker_height) / 2);
  fill_rect(frame.rgba, width, height, marker_left, marker_top, marker_width,
            marker_height, Rgba{75U, 171U, 245U, 255U});

  frame.checksum = checksum(frame.rgba);
  return frame;
}

}  // namespace flutter_frame
