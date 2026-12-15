#pragma once

#include <windows.h>
#include <algorithm>
#include <cstdint>
#include <filesystem>
#include <limits>
#include <vector>

namespace bsl::updates {

// Velopack writes each selected package to <name>.partial, then renames it
// after checksum verification. Observe only those files in this installation.
struct FileReading {
  std::uint64_t size = 0;
  std::uint64_t modified = 0;
  bool exists = false;
};

inline FileReading ReadFileSize(const std::filesystem::path &path) {
  if (path.empty()) return {};
  const HANDLE file = CreateFileW(path.c_str(), FILE_READ_ATTRIBUTES,
      FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
      OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (file == INVALID_HANDLE_VALUE) return {};
  BY_HANDLE_FILE_INFORMATION info{};
  const bool valid = GetFileInformationByHandle(file, &info) &&
      !(info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT));
  CloseHandle(file);
  if (!valid) return {};
  return {(std::uint64_t{info.nFileSizeHigh} << 32) | info.nFileSizeLow,
          (std::uint64_t{info.ftLastWriteTime.dwHighDateTime} << 32) |
              info.ftLastWriteTime.dwLowDateTime, true};
}

struct PackageFile {
  std::filesystem::path partial;
  std::uint64_t expected;
  FileReading before;
  bool observed = false;

  PackageFile(const std::filesystem::path &directory, const char *name,
              std::uint64_t bytes) : expected(bytes) {
    if (!name || std::string(name).find_first_of("\\/:") != std::string::npos) return;
    const auto leaf = std::filesystem::u8path(name);
    if (!leaf.has_extension() || leaf != leaf.filename()) return;
    partial = (directory / leaf).replace_extension(L".partial");
    before = ReadFileSize(partial);
  }

  std::uint64_t bytes() {
    const auto now = ReadFileSize(partial);
    observed |= before.exists != now.exists || before.size != now.size ||
                before.modified != now.modified;
    return observed && now.exists ? std::min(now.size, expected) : 0;
  }
};

// The pinned 1.2 SDK reports delta *indices* at floor(index/count*70),
// followed by 70 before reconstruction and 100 afterwards. Full downloads
// (including a retry after a broken delta) report network percentages.
class DownloadMeter {
 public:
  PackageFile full;
  std::vector<PackageFile> deltas;
  std::size_t confirmed = 0;
  bool full_transfer = false;
  bool preparing = false;
  std::uint64_t received = 0;

  DownloadMeter(PackageFile target, std::vector<PackageFile> patches)
      : full(std::move(target)), deltas(std::move(patches)),
        full_transfer(deltas.empty()) {}

  void Callback(std::size_t value) {
    if (!full_transfer && !preparing && confirmed < deltas.size() &&
        value == confirmed * 70 / deltas.size()) {
      ++confirmed;
    } else if (!full_transfer && value == 70 && confirmed == deltas.size()) {
      preparing = true;
    } else if (!full_transfer && !(preparing && value == 100)) {
      UseFull();
    }
    if (full_transfer && value == 100) {
      received = full.expected;
      preparing = true;
    }
  }

  void Sample() {
    // The full output is also written by the patcher. Its growth during
    // reconstruction is never evidence of another network transfer.
    if (!full_transfer && !preparing && confirmed < deltas.size() &&
        full.bytes() > 0 && !AllPatchesPresent()) UseFull();
    if (full_transfer) {
      received = std::max(received, full.bytes());
      preparing |= full.expected && received == full.expected;
      return;
    }
    std::uint64_t sum = 0;
    for (std::size_t i = 0; i < deltas.size(); ++i) {
      sum += i < confirmed ? deltas[i].expected : deltas[i].bytes();
    }
    received = std::max(received, sum);
  }

 private:
  bool AllPatchesPresent() const {
    for (const auto &patch : deltas) {
      auto verified = patch.partial;
      if (verified.empty()) return false;
      verified.replace_extension(L".nupkg");
      const auto reading = ReadFileSize(verified);
      if (!reading.exists || reading.size != patch.expected) return false;
    }
    return true;
  }
  void UseFull() {
    full_transfer = true;
    preparing = false;
    received = 0;
  }
};
}  // namespace bsl::updates
