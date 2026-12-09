// Shared ABI contract for the Pharos Windows storage bridge.
//
// This header is included by both C units and is the single written statement of
// the widths the Cangjie `foreign func` declarations rely on. The Cangjie side
// never guesses a width: int32_t <-> Int32, int64_t <-> Int64, intptr_t <-> IntNative,
// uint64_t <-> UInt64, uint32_t <-> UInt32 and `long long` counts stay 64-bit on
// Win64 LLP64. `_Static_assert` turns a future ABI drift into a compile error
// instead of a silently truncated HANDLE or offset.
#ifndef PHAROS_WINDOWS_ABI_H
#define PHAROS_WINDOWS_ABI_H

#include <stdint.h>
#include <stddef.h>

_Static_assert(sizeof(int32_t) == 4, "Pharos ABI: int32_t must be 4 bytes");
_Static_assert(sizeof(uint32_t) == 4, "Pharos ABI: uint32_t must be 4 bytes");
_Static_assert(sizeof(int64_t) == 8, "Pharos ABI: int64_t must be 8 bytes");
_Static_assert(sizeof(uint64_t) == 8, "Pharos ABI: uint64_t must be 8 bytes");
_Static_assert(sizeof(intptr_t) == 8, "Pharos ABI: intptr_t (IntNative) must be 8 bytes on Win64");
_Static_assert(sizeof(void *) == 8, "Pharos ABI: pointers must be 8 bytes on Win64");
_Static_assert(sizeof(long long) == 8, "Pharos ABI: long long offsets/counts must be 8 bytes");
_Static_assert(sizeof(size_t) == 8, "Pharos ABI: size_t must be 8 bytes");
// The publish expectation record crossing this FFI consists only of 64-bit
// volume/file-id values and 100-ns FILETIME ticks; a width drift here would
// silently compare truncated timestamps instead of refusing a changed target.
_Static_assert(sizeof(uint64_t) == 8 && sizeof(int64_t) == 8,
    "Pharos ABI: target volume/id and 100ns timestamps must stay 64-bit");

// Capture bridge prototypes. Keeping them here means the definitions in
// cjgui_windows_posix_compat.c and the Cangjie declarations in
// document_core/src/immutable_base.cj cannot drift independently.
intptr_t pharos_capture_source_open(const char *path, int *out_reason, long long *out_length,
    unsigned long long *out_volume, unsigned long long *out_file_id);
long long pharos_capture_source_read(intptr_t handle, void *buffer, long long count, long long offset);
void pharos_capture_handle_close(intptr_t handle);
intptr_t pharos_capture_candidate_create(const char *path, int *out_reason);
long long pharos_capture_candidate_write(intptr_t handle, const void *buffer, long long count);
int pharos_capture_candidate_seal(intptr_t handle, long long expected_length, int *out_reason);
int pharos_capture_candidate_publish(const char *candidate, const char *target, int *out_reason);
int pharos_capture_candidate_discard(const char *candidate);

// Storage / identity helpers consumed by document_core through exact-width
// Cangjie declarations. `pharos_windows_flush_handle` takes intptr_t because the
// Cangjie 1.1.5 FileDescriptor.fileHandle carrier is IntNative; the M1 handle-abi
// probe records GetFileType/length/identity/readback for that carrier.
int32_t pharos_windows_file_identity(const char *path, uint64_t *out_volume, uint64_t *out_file_id);
int32_t pharos_windows_same_file(const char *left, const char *right);
int32_t pharos_windows_flush_handle(intptr_t handle);
int32_t pharos_windows_handle_identity(intptr_t handle, uint64_t *out_volume, uint64_t *out_file_id);
int64_t pharos_windows_handle_length(intptr_t handle);
intptr_t pharos_windows_open_base_read(const char *path, int64_t *out_length,
    uint64_t *out_volume, uint64_t *out_file_id);
int64_t pharos_windows_read_at(intptr_t handle, void *buffer, int64_t count, int64_t offset);
int32_t pharos_windows_publish(const char *candidate, const char *target, int32_t create_only,
    uint32_t *out_win_error);

// Publish with an optional pre-boundary target re-verification (blocker A, W4.4).
// The ordinary-overwrite save records the exact target facts (volume, file id,
// length, last-write/change time, full FNV-1a) while the pre-save external check
// still holds its one read handle. `pharos_windows_publish_checked` opens the
// target AGAIN only immediately before ReplaceFileW, with
// FILE_READ_ATTRIBUTES | FILE_READ_DATA and sharing READ | DELETE (NO WRITE),
// and compares every recorded fact -- optionally re-streaming the FNV hash on
// that same handle. Any mismatch, open conflict, disappearance, directory or
// reparse point returns status 7 (`target_changed_before_publish`) and never
// calls ReplaceFileW. Return codes 0-6 keep the `pharos_windows_publish`
// meaning; only `check_expected != 0 && !create_only` enables the re-check.
int32_t pharos_windows_publish_checked(const char *candidate, const char *target, int32_t create_only,
    int32_t check_expected, uint64_t expected_volume, uint64_t expected_file_id,
    int64_t expected_length, int64_t expected_last_write_100ns, int64_t expected_change_100ns,
    int32_t check_hash, uint64_t expected_hash, uint32_t *out_win_error);

// Single-handle target observation used by the pre-save external exact check.
// Opens with FILE_READ_ATTRIBUTES | FILE_READ_DATA and shares READ (plus DELETE
// when share_delete != 0); rejects directories, reparse points and zero object
// identities. Fills the observed facts and `*out_matches` (expected identity /
// length / timestamps, and the FNV hash when check_hash != 0). Returns 0 when
// the observation itself succeeded; non-zero means the target could not be
// opened/measured and `*out_win_error` carries the Win32 code.
int32_t pharos_windows_probe_target(const char *path, int32_t share_delete, int32_t check_expected,
    uint64_t expected_volume, uint64_t expected_file_id, int64_t expected_length,
    int64_t expected_last_write_100ns, int64_t expected_change_100ns, int32_t check_hash,
    uint64_t expected_hash, int32_t *out_matches, uint64_t *out_volume, uint64_t *out_file_id,
    int64_t *out_length, int64_t *out_last_write_100ns, int64_t *out_change_100ns,
    int32_t *out_hash_checked, uint64_t *out_hash, uint32_t *out_win_error);

int32_t pharos_windows_random_bytes(uint8_t *buffer, uint32_t length);
int32_t pharos_windows_process_id(void);
int32_t pharos_windows_sync_path(const char *path);
int32_t pharos_windows_flush_directory(const char *path);
int32_t pharos_windows_crt_probe(const char *path);

#endif
