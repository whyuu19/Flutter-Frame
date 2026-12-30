#include "../gpu_resource_manager.h"

#include <exception>
#include <iostream>
#include <stdexcept>
#include <vector>

namespace {
void expect(bool condition, const char* message) {
  if (!condition) throw std::runtime_error(message);
}

void test_lru_eviction_respects_pins() {
  flutter_frame::GpuResourceManager manager(100U);
  std::vector<int> destroyed;
  expect(manager.Insert(1U, 40U, [&] { destroyed.push_back(1); }),
         "First resource should fit.");
  expect(manager.Insert(2U, 40U, [&] { destroyed.push_back(2); }),
         "Second resource should fit.");
  expect(manager.Pin(1U), "First resource should pin.");
  expect(manager.Touch(2U), "Second resource should become most recent.");
  expect(manager.Insert(3U, 40U, [&] { destroyed.push_back(3); }),
         "New resource should fit after evicting the unpinned resource.");
  expect(destroyed.size() == 1U && destroyed[0] == 2,
         "The unpinned least-recent resource must be evicted first.");
  expect(manager.GetSnapshot().pinned_bytes == 40U,
         "Pinned resources must be included in pinned-byte metrics.");
  expect(manager.Unpin(1U), "Pinned resource should unpin.");
}

void test_release_is_deferred_while_pinned() {
  flutter_frame::GpuResourceManager manager(64U);
  int destroyed = 0;
  expect(manager.Insert(7U, 32U, [&] { ++destroyed; }),
         "Resource should register.");
  expect(manager.Pin(7U), "Resource should pin.");
  expect(manager.Release(7U), "Release should be accepted while pinned.");
  expect(destroyed == 0, "Pinned resource must not be destroyed.");
  expect(manager.Unpin(7U), "Final unpin should complete deferred release.");
  expect(destroyed == 1, "Deferred resource should be destroyed exactly once.");
}

void test_budget_pressure_and_failures_are_bounded() {
  flutter_frame::GpuResourceManager manager(48U);
  expect(manager.Insert(1U, 32U, [] {}), "Initial resource should fit.");
  expect(!manager.Insert(2U, 64U, [] {}),
         "A resource larger than the full budget must be rejected.");
  const auto snapshot = manager.GetSnapshot();
  expect(snapshot.resident_bytes == 32U,
         "An oversized request must not evict an existing valid cache entry.");
  expect(snapshot.resident_bytes <= snapshot.budget_bytes,
         "Resident bytes must never exceed the configured budget.");
  expect(snapshot.allocation_failures == 1U,
         "Rejected allocations must be counted.");
}
}  // namespace

int main() {
  try {
    test_lru_eviction_respects_pins();
    test_release_is_deferred_while_pinned();
    test_budget_pressure_and_failures_are_bounded();
    std::cout << "GPU resource manager tests passed (3/3).\n";
    return 0;
  } catch (const std::exception& error) {
    std::cerr << "GPU resource manager test failed: " << error.what() << '\n';
    return 1;
  }
}
