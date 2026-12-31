#ifndef FLUTTER_FRAME_GPU_RESOURCE_MANAGER_H_
#define FLUTTER_FRAME_GPU_RESOURCE_MANAGER_H_

#include <cstddef>
#include <cstdint>
#include <functional>
#include <utility>
#include <unordered_map>

namespace flutter_frame {

// Render-thread-owned resource accounting. Destruction callbacks must execute
// on the same owner thread as the graphics context that created the resource.
class GpuResourceManager {
 public:
  struct Snapshot {
    std::size_t budget_bytes = 0;
    std::size_t resident_bytes = 0;
    std::size_t pinned_bytes = 0;
    std::size_t resource_count = 0;
    std::uint64_t cache_hits = 0;
    std::uint64_t cache_misses = 0;
    std::uint64_t evictions = 0;
    std::uint64_t allocation_failures = 0;
  };

  explicit GpuResourceManager(std::size_t budget_bytes = 0)
      : budget_bytes_(budget_bytes) {}
  GpuResourceManager(const GpuResourceManager&) = delete;
  GpuResourceManager& operator=(const GpuResourceManager&) = delete;
  ~GpuResourceManager() { Clear(); }

  bool Insert(std::uint64_t id, std::size_t bytes,
              std::function<void()> destroy) {
    if (id == 0 || bytes == 0 || !destroy || entries_.count(id) != 0 ||
        bytes > budget_bytes_) {
      ++allocation_failures_;
      return false;
    }
    TrimToFit(bytes);
    if (bytes > budget_bytes_ || resident_bytes_ > budget_bytes_ - bytes) {
      ++allocation_failures_;
      return false;
    }
    Entry entry;
    entry.bytes = bytes;
    entry.last_use = ++clock_;
    entry.destroy = std::move(destroy);
    entries_.emplace(id, std::move(entry));
    resident_bytes_ += bytes;
    ++cache_misses_;
    return true;
  }

  bool Pin(std::uint64_t id) {
    auto found = entries_.find(id);
    if (found == entries_.end() || found->second.pending_release) return false;
    ++found->second.pin_count;
    found->second.last_use = ++clock_;
    return true;
  }

  bool Unpin(std::uint64_t id) {
    auto found = entries_.find(id);
    if (found == entries_.end() || found->second.pin_count == 0) return false;
    --found->second.pin_count;
    if (found->second.pin_count == 0 && found->second.pending_release) {
      Destroy(found);
    } else {
      found->second.last_use = ++clock_;
    }
    return true;
  }

  bool Touch(std::uint64_t id) {
    auto found = entries_.find(id);
    if (found == entries_.end() || found->second.pending_release) {
      ++cache_misses_;
      return false;
    }
    found->second.last_use = ++clock_;
    ++cache_hits_;
    return true;
  }

  bool Release(std::uint64_t id) {
    auto found = entries_.find(id);
    if (found == entries_.end()) return false;
    if (found->second.pin_count != 0) {
      found->second.pending_release = true;
      return true;
    }
    Destroy(found);
    return true;
  }

  void SetBudget(std::size_t budget_bytes) {
    budget_bytes_ = budget_bytes;
    TrimToFit(0);
  }

  // Memory pressure drops every unpinned cache entry, not merely entries over
  // budget. Pinned resources remain alive until their completion fence resolves.
  void Trim() {
    for (auto iterator = entries_.begin(); iterator != entries_.end();) {
      auto current = iterator++;
      if (current->second.pin_count == 0) {
        Destroy(current);
        ++evictions_;
      }
    }
  }

  // The render owner calls Clear only after GPU work has been drained.
  void Clear() {
    for (auto iterator = entries_.begin(); iterator != entries_.end();) {
      auto current = iterator++;
      Destroy(current);
    }
  }

  bool Contains(std::uint64_t id) const { return entries_.count(id) != 0; }

  Snapshot GetSnapshot() const {
    Snapshot snapshot;
    snapshot.budget_bytes = budget_bytes_;
    snapshot.resident_bytes = resident_bytes_;
    snapshot.resource_count = entries_.size();
    snapshot.cache_hits = cache_hits_;
    snapshot.cache_misses = cache_misses_;
    snapshot.evictions = evictions_;
    snapshot.allocation_failures = allocation_failures_;
    for (const auto& item : entries_) {
      if (item.second.pin_count != 0) snapshot.pinned_bytes += item.second.bytes;
    }
    return snapshot;
  }

 private:
  struct Entry {
    std::size_t bytes = 0;
    std::uint64_t last_use = 0;
    std::size_t pin_count = 0;
    bool pending_release = false;
    std::function<void()> destroy;
  };

  using Iterator = std::unordered_map<std::uint64_t, Entry>::iterator;

  void Destroy(Iterator iterator) {
    resident_bytes_ -= iterator->second.bytes;
    auto destroy = std::move(iterator->second.destroy);
    entries_.erase(iterator);
    if (destroy) destroy();
  }

  void TrimToFit(std::size_t incoming_bytes) {
    while (resident_bytes_ > budget_bytes_ ||
           incoming_bytes > budget_bytes_ -
               (resident_bytes_ > budget_bytes_ ? budget_bytes_ : resident_bytes_)) {
      auto oldest = entries_.end();
      for (auto iterator = entries_.begin(); iterator != entries_.end(); ++iterator) {
        if (iterator->second.pin_count != 0 ||
            iterator->second.pending_release) {
          continue;
        }
        if (oldest == entries_.end() ||
            iterator->second.last_use < oldest->second.last_use) {
          oldest = iterator;
        }
      }
      if (oldest == entries_.end()) break;
      Destroy(oldest);
      ++evictions_;
    }
  }

  std::size_t budget_bytes_ = 0;
  std::size_t resident_bytes_ = 0;
  std::uint64_t clock_ = 0;
  std::uint64_t cache_hits_ = 0;
  std::uint64_t cache_misses_ = 0;
  std::uint64_t evictions_ = 0;
  std::uint64_t allocation_failures_ = 0;
  std::unordered_map<std::uint64_t, Entry> entries_;
};

}  // namespace flutter_frame

#endif  // FLUTTER_FRAME_GPU_RESOURCE_MANAGER_H_
