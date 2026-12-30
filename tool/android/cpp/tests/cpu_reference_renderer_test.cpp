#include "../cpu_reference_renderer.h"

#include <cstdint>
#include <exception>
#include <iostream>
#include <stdexcept>

namespace {

void expect(bool condition, const char* message) {
  if (!condition) throw std::runtime_error(message);
}

void test_repeatability() {
  const auto first = flutter_frame::render_reference_frame(
      96, 64, 12U, 0xff101820U);
  const auto second = flutter_frame::render_reference_frame(
      96, 64, 12U, 0xff101820U);
  expect(first.checksum == second.checksum,
         "Identical frame inputs must produce an identical checksum.");
  expect(first.rgba == second.rgba,
         "Identical frame inputs must produce identical RGBA pixels.");
  expect(first.rgba.size() == 96U * 64U * 4U,
         "RGBA output must have four bytes per pixel.");
}

void test_frame_identity_changes_output() {
  const auto first = flutter_frame::render_reference_frame(
      96, 64, 12U, 0xff101820U);
  const auto next = flutter_frame::render_reference_frame(
      96, 64, 13U, 0xff101820U);
  expect(first.checksum != next.checksum,
         "Changing the frame identity must change the marker output.");
}

void test_invalid_dimensions_are_rejected() {
  bool rejected = false;
  try {
    (void)flutter_frame::render_reference_frame(0, 64, 0U, 0xff000000U);
  } catch (const std::invalid_argument&) {
    rejected = true;
  }
  expect(rejected, "Zero-width frames must be rejected.");
}

}  // namespace

int main() {
  try {
    test_repeatability();
    test_frame_identity_changes_output();
    test_invalid_dimensions_are_rejected();
    std::cout << "CPU reference renderer tests passed (3/3).\n";
    return 0;
  } catch (const std::exception& error) {
    std::cerr << "CPU reference renderer test failed: " << error.what() << '\n';
    return 1;
  }
}
