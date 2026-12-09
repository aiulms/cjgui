// Windows 上的 POSIX 兼容垫片：为链接期仍引用以下符号的已编译对象提供
// 最小、语义等价的实现。它们只做平台转换（CRT/MoveFileEx），不携带业务。
// - open/renameat -> strict UTF-8 paths through wide Windows/CRT APIs
// - fsync -> FlushFileBuffers on the SAME opened object with write access
// - pread  -> _lseeki64 + _read + 位置恢复（保持 POSIX“读后位置不变”语义；
//              不依赖调用方是否只用绝对偏移，共享句柄上的位置读不会被污染）
// - renameat -> MoveFileExW（调用方使用绝对路径；不先删除目标）
//
// W4.1 追加的存储桥（见 pharos_windows_abi.h）：
// - 独占源捕获、同句柄长度/身份、候选 CREATE_NEW、封存、排他发布
// - 文件身份/同文件判定、借用 HANDLE 刷盘、保活读句柄、64 位绝对偏移读
// - BCryptGenRandom 随机字节、目录 barrier、CRT FD 域独立探针
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <bcrypt.h>
#include <io.h>
#include <process.h>
#include <stdio.h>
#include <errno.h>
#include <sys/types.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <stdlib.h>
#include <stdarg.h>
#include <wchar.h>
#include "pharos_windows_abi.h"

static void windows_file_errno(DWORD error) {
    switch (error) {
        case ERROR_FILE_NOT_FOUND: case ERROR_PATH_NOT_FOUND: errno = ENOENT; break;
        case ERROR_INVALID_HANDLE: errno = EBADF; break;
        case ERROR_NOT_ENOUGH_MEMORY: case ERROR_OUTOFMEMORY: errno = ENOMEM; break;
        case ERROR_NO_UNICODE_TRANSLATION: errno = EILSEQ; break;
        case ERROR_INVALID_PARAMETER: case ERROR_INVALID_NAME: errno = EINVAL; break;
        default: errno = EACCES; break;
    }
    SetLastError(error);
}

static WCHAR *windows_file_path_utf8(const char *path) {
    if (!path) { errno = EINVAL; return NULL; }
    int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, NULL, 0);
    if (!count) { windows_file_errno(GetLastError()); return NULL; }
    WCHAR *wide = (WCHAR *)malloc((size_t)count * sizeof(WCHAR));
    if (!wide) { errno = ENOMEM; return NULL; }
    if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, wide, count)) {
        DWORD error = GetLastError(); free(wide); windows_file_errno(error); return NULL;
    }
    return wide;
}

/* This existing foreign symbol is consumed by document_core's narrow file
   adapter. Its paths are UTF-8 and its descriptors carry raw bytes. CRT open's
   active ANSI code page and text-mode CRLF conversion are not that contract. */
int open(const char *path, int flags, ...) {
    int mode = 0;
    if (flags & _O_CREAT) {
        va_list args; va_start(args, flags); mode = va_arg(args, int); va_end(args);
    }
    WCHAR *wide = windows_file_path_utf8(path);
    if (!wide) return -1;
    DWORD attributes = GetFileAttributesW(wide);
    if (attributes != INVALID_FILE_ATTRIBUTES && (attributes & FILE_ATTRIBUTE_DIRECTORY)) {
        if ((flags & (_O_WRONLY | _O_RDWR | _O_CREAT | _O_TRUNC)) != 0) {
            free(wide); errno = EISDIR; return -1;
        }
        /* The current directory-FD consumer is a durability barrier. Unlike a
           regular CRT file, a directory cannot be upgraded with ReOpenFile on
           this backend. Obtain its flush right at creation; keep the CRT FD
           read-only, and never accept a denied barrier as a successful read. */
        HANDLE handle = CreateFileW(wide, GENERIC_READ | GENERIC_WRITE,
            FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL,
            OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
        DWORD error = GetLastError(); free(wide);
        if (handle == INVALID_HANDLE_VALUE) { windows_file_errno(error); return -1; }
        int fd = _open_osfhandle((intptr_t)handle, _O_RDONLY | _O_BINARY);
        if (fd < 0) CloseHandle(handle);
        return fd;
    }
    int fd = _wopen(wide, (flags & ~_O_TEXT) | _O_BINARY, mode);
    free(wide);
    return fd;
}

/* POSIX mode bits do not exist on NTFS; the protection for these private
   candidates is the private directory's DACL. The shim proves the descriptor is
   a live disk file and reports success, so callers do not mistake a missing
   capability for a permissions failure. */
int fchmod(int fd, int mode) {
    (void)mode;
    if (fd < 0) { errno = EBADF; return -1; }
    intptr_t raw = _get_osfhandle(fd);
    if (raw == -1) { errno = EBADF; return -1; }
    if (GetFileType((HANDLE)raw) != FILE_TYPE_DISK) { errno = EINVAL; return -1; }
    return 0;
}

int fsync(int fd) {
    if (fd < 0) { errno = EBADF; return -1; }
    intptr_t raw = _get_osfhandle(fd);
    if (raw == -1) { errno = EBADF; return -1; }
    HANDLE original = (HANDLE)raw;
    if (FlushFileBuffers(original)) return 0;
    DWORD firstError = GetLastError();
    if (firstError != ERROR_ACCESS_DENIED) { windows_file_errno(firstError); return -1; }
    BY_HANDLE_FILE_INFORMATION info;
    if (!GetFileInformationByHandle(original, &info)) {
        windows_file_errno(GetLastError()); return -1;
    }
    DWORD flags = (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)
        ? FILE_FLAG_BACKUP_SEMANTICS : 0;
    /* ReOpenFile preserves object identity even if its pathname is replaced.
       Do not re-resolve a later path or treat access/sync refusal as success. */
    HANDLE writer = ReOpenFile(original, GENERIC_WRITE,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, flags);
    if (writer == INVALID_HANDLE_VALUE) { windows_file_errno(GetLastError()); return -1; }
    BOOL ok = FlushFileBuffers(writer);
    DWORD error = GetLastError(); CloseHandle(writer);
    if (!ok) { windows_file_errno(error); return -1; }
    return 0;
}

long long pread(int fd, void *buffer, size_t count, long long offset) {
    if (!buffer || count == 0) return 0;
    if (offset < 0) { errno = EINVAL; return -1; }
    long long saved = _lseeki64(fd, 0, SEEK_CUR);
    if (_lseeki64(fd, offset, SEEK_SET) < 0) {
        if (saved >= 0) (void)_lseeki64(fd, saved, SEEK_SET);
        return -1;
    }
    unsigned int chunk = count > 0x40000000ull ? 0x40000000u : (unsigned int)count;
    int got = _read(fd, buffer, chunk);
    if (saved >= 0) (void)_lseeki64(fd, saved, SEEK_SET);
    return got;
}

int renameat(int oldDirFd, const char *oldPath, int newDirFd, const char *newPath) {
    (void)oldDirFd;
    (void)newDirFd;
    if (!oldPath || !newPath) { errno = EINVAL; return -1; }
    WCHAR *from = windows_file_path_utf8(oldPath);
    if (!from) return -1;
    WCHAR *to = windows_file_path_utf8(newPath);
    if (!to) { free(from); return -1; }
    BOOL ok = MoveFileExW(from, to, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
    DWORD error = GetLastError(); free(from); free(to);
    if (ok) return 0;
    windows_file_errno(error); return -1;
}

/* ---------- 稳定源捕获窄桥（Windows 专有，不携带业务） ----------
   document_core 需要一个"复制期间源保持静止"的可证明依据。普通只读句柄不够：
   dwShareMode 只约束之后的打开者，既不拒绝此刻已持有写句柄的人，也不排除已存在的
   写映射视图，所以同长度并发改写可以完全不被发现。这里改为独占取得源对象
   （不共享读/写/删除）：取得成功即证明复制期间不存在也不可能出现其它持有者；
   取不到就具名拒绝，绝不静默降级成共享只读打开，也不改用字节锁冒充强快照。
   长度与身份一律从同一个句柄读取，不允许"查路径后再换源"。
   候选一律 CREATE_NEW 独占创建：已存在即具名失败，绝不 remove 别人留下的路径；
   只有确认是自己创建的候选才允许清理。发布放在校验/封存之后，失败与取消都保旧。 */
#define PHAROS_CAPTURE_OK             0
#define PHAROS_CAPTURE_BAD_PATH       1
#define PHAROS_CAPTURE_MISSING        2
#define PHAROS_CAPTURE_NOT_FILE       3
#define PHAROS_CAPTURE_BUSY           4
#define PHAROS_CAPTURE_EXISTS         5
#define PHAROS_CAPTURE_IO             6
#define PHAROS_CAPTURE_SHORT          7
#define PHAROS_CAPTURE_CANCELLED      8

static void windows_capture_reason(DWORD error, int *out_reason) {
    int reason = PHAROS_CAPTURE_IO;
    if (error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND) {
        reason = PHAROS_CAPTURE_MISSING;
    } else if (error == ERROR_SHARING_VIOLATION || error == ERROR_LOCK_VIOLATION
        || error == ERROR_USER_MAPPED_FILE) {
        reason = PHAROS_CAPTURE_BUSY;
    } else if (error == ERROR_FILE_EXISTS || error == ERROR_ALREADY_EXISTS) {
        reason = PHAROS_CAPTURE_EXISTS;
    } else if (error == ERROR_DIRECTORY) {
        reason = PHAROS_CAPTURE_NOT_FILE;
    }
    windows_file_errno(error);
    if (out_reason) *out_reason = reason;
}

/* 独占取得源对象，并从同一句柄回填长度与 (卷号, FileId) 身份。
   FILE_FLAG_OPEN_REPARSE_POINT 让符号链接/联接点本身被打开而不是被跟随；
   随后按 REPARSE_POINT 属性拒绝，避免把 reparse 目标当成普通源。 */
intptr_t pharos_capture_source_open(const char *path, int *out_reason, long long *out_length,
    unsigned long long *out_volume, unsigned long long *out_file_id) {
    if (out_reason) *out_reason = PHAROS_CAPTURE_OK;
    if (out_length) *out_length = -1;
    if (out_volume) *out_volume = 0u;
    if (out_file_id) *out_file_id = 0u;
    WCHAR *wide = windows_file_path_utf8(path);
    if (!wide) {
        if (out_reason) *out_reason = PHAROS_CAPTURE_BAD_PATH;
        return (intptr_t)INVALID_HANDLE_VALUE;
    }
    HANDLE handle = CreateFileW(wide, GENERIC_READ, 0u, NULL, OPEN_EXISTING,
        FILE_ATTRIBUTE_NORMAL | FILE_FLAG_SEQUENTIAL_SCAN | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    DWORD error = GetLastError();
    free(wide);
    if (handle == INVALID_HANDLE_VALUE) {
        windows_capture_reason(error, out_reason);
        return (intptr_t)INVALID_HANDLE_VALUE;
    }
    if (GetFileType(handle) != FILE_TYPE_DISK) {
        CloseHandle(handle);
        errno = EINVAL;
        if (out_reason) *out_reason = PHAROS_CAPTURE_NOT_FILE;
        return (intptr_t)INVALID_HANDLE_VALUE;
    }
    BY_HANDLE_FILE_INFORMATION info;
    if (!GetFileInformationByHandle(handle, &info)) {
        error = GetLastError();
        CloseHandle(handle);
        windows_capture_reason(error, out_reason);
        return (intptr_t)INVALID_HANDLE_VALUE;
    }
    if ((info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) != 0u) {
        CloseHandle(handle);
        errno = EISDIR;
        if (out_reason) *out_reason = PHAROS_CAPTURE_NOT_FILE;
        return (intptr_t)INVALID_HANDLE_VALUE;
    }
    LARGE_INTEGER size;
    size.QuadPart = 0;
    if (!GetFileSizeEx(handle, &size)) {
        error = GetLastError();
        CloseHandle(handle);
        windows_capture_reason(error, out_reason);
        return (intptr_t)INVALID_HANDLE_VALUE;
    }
    if (size.QuadPart < 0) {
        CloseHandle(handle);
        errno = EIO;
        if (out_reason) *out_reason = PHAROS_CAPTURE_IO;
        return (intptr_t)INVALID_HANDLE_VALUE;
    }
    if (out_length) *out_length = (long long)size.QuadPart;
    if (out_volume) *out_volume = (unsigned long long)info.dwVolumeSerialNumber;
    if (out_file_id) {
        unsigned long long id = ((unsigned long long)info.nFileIndexHigh << 32)
            | (unsigned long long)info.nFileIndexLow;
        *out_file_id = id;
        if (id == 0ull) {
            /* Without an object identity the copy cannot prove it read the same
               object it measured, so the bridge refuses instead of publishing. */
            CloseHandle(handle);
            errno = EIO;
            if (out_reason) *out_reason = PHAROS_CAPTURE_IO;
            return (intptr_t)INVALID_HANDLE_VALUE;
        }
    }
    return (intptr_t)handle;
}

/* 同一句柄上的绝对偏移有界读取：不改动句柄位置语义，单次不超过 1 MiB。 */
long long pharos_capture_source_read(intptr_t handle, void *buffer, long long count,
    long long offset) {
    if (handle == (intptr_t)INVALID_HANDLE_VALUE || handle == 0 || !buffer) {
        errno = EINVAL; return -1;
    }
    if (count <= 0) return 0;
    if (offset < 0 || offset > (long long)0x7FFFFFFFFFFFFFFFll - count) {
        errno = EINVAL; return -1;
    }
    if (count > 1024 * 1024) count = 1024 * 1024;
    OVERLAPPED overlapped;
    memset(&overlapped, 0, sizeof(overlapped));
    overlapped.Offset = (DWORD)((unsigned long long)offset & 0xFFFFFFFFull);
    overlapped.OffsetHigh = (DWORD)(((unsigned long long)offset >> 32) & 0xFFFFFFFFull);
    DWORD read_bytes = 0u;
    if (!ReadFile((HANDLE)handle, buffer, (DWORD)count, &read_bytes, &overlapped)) {
        windows_capture_reason(GetLastError(), NULL);
        return -1;
    }
    return (long long)read_bytes;
}

void pharos_capture_handle_close(intptr_t handle) {
    if (handle != (intptr_t)INVALID_HANDLE_VALUE && handle != 0) {
        CloseHandle((HANDLE)handle);
    }
}

/* 私有候选独占创建（CREATE_NEW + 不共享）。已存在即具名失败，不删除、不覆盖。 */
intptr_t pharos_capture_candidate_create(const char *path, int *out_reason) {
    if (out_reason) *out_reason = PHAROS_CAPTURE_OK;
    WCHAR *wide = windows_file_path_utf8(path);
    if (!wide) {
        if (out_reason) *out_reason = PHAROS_CAPTURE_BAD_PATH;
        return (intptr_t)INVALID_HANDLE_VALUE;
    }
    HANDLE handle = CreateFileW(wide, GENERIC_WRITE, 0u, NULL, CREATE_NEW,
        FILE_ATTRIBUTE_NORMAL, NULL);
    DWORD error = GetLastError();
    free(wide);
    if (handle == INVALID_HANDLE_VALUE) windows_capture_reason(error, out_reason);
    return (intptr_t)handle;
}

long long pharos_capture_candidate_write(intptr_t handle, const void *buffer, long long count) {
    if (handle == (intptr_t)INVALID_HANDLE_VALUE || handle == 0 || !buffer) {
        errno = EINVAL; return -1;
    }
    if (count <= 0) return 0;
    if (count > 1024 * 1024) count = 1024 * 1024;
    DWORD written = 0u;
    if (!WriteFile((HANDLE)handle, buffer, (DWORD)count, &written, NULL)) {
        windows_capture_reason(GetLastError(), NULL);
        return -1;
    }
    if ((long long)written != count) { errno = ENOSPC; return -2; }
    return (long long)written;
}

/* 封存：刷盘 + 从候选自身句柄核验长度。长度不符不算成功，短写/刷盘失败具名返回。 */
int pharos_capture_candidate_seal(intptr_t handle, long long expected_length, int *out_reason) {
    if (out_reason) *out_reason = PHAROS_CAPTURE_OK;
    if (handle == (intptr_t)INVALID_HANDLE_VALUE || handle == 0) {
        if (out_reason) *out_reason = PHAROS_CAPTURE_IO;
        return -1;
    }
    if (!FlushFileBuffers((HANDLE)handle)) {
        windows_capture_reason(GetLastError(), out_reason);
        return -1;
    }
    LARGE_INTEGER size;
    size.QuadPart = 0;
    if (!GetFileSizeEx((HANDLE)handle, &size)) {
        windows_capture_reason(GetLastError(), out_reason);
        return -1;
    }
    if ((long long)size.QuadPart != expected_length) {
        errno = EIO;
        if (out_reason) *out_reason = PHAROS_CAPTURE_SHORT;
        return -1;
    }
    return 0;
}

/* 私有底本发布：只允许"名字不存在时创建"，绝不允许替换。W4.1 之前的版本
   带 MOVEFILE_REPLACE_EXISTING，与调用方的 exists 预检组成 TOCTOU；这里改成
   排他 MoveFileEx，已存在即返回 EXISTS(5)，由调用方换 identity 重试。 */
int pharos_capture_candidate_publish(const char *candidate, const char *target, int *out_reason) {
    if (out_reason) *out_reason = PHAROS_CAPTURE_OK;
    if (!candidate || !target) {
        if (out_reason) *out_reason = PHAROS_CAPTURE_BAD_PATH;
        return -1;
    }
    WCHAR *from = windows_file_path_utf8(candidate);
    if (!from) { if (out_reason) *out_reason = PHAROS_CAPTURE_BAD_PATH; return -1; }
    WCHAR *to = windows_file_path_utf8(target);
    if (!to) {
        free(from);
        if (out_reason) *out_reason = PHAROS_CAPTURE_BAD_PATH;
        return -1;
    }
    BOOL ok = MoveFileExW(from, to, MOVEFILE_WRITE_THROUGH);
    DWORD error = GetLastError();
    free(from); free(to);
    if (!ok) { windows_capture_reason(error, out_reason); return -1; }
    return 0;
}

/* 只清理自己确实创建的候选；句柄已经关闭后才允许调用。 */
int pharos_capture_candidate_discard(const char *candidate) {
    WCHAR *wide = windows_file_path_utf8(candidate);
    if (!wide) return -1;
    BOOL ok = DeleteFileW(wide);
    DWORD error = GetLastError();
    free(wide);
    if (!ok && error != ERROR_FILE_NOT_FOUND) { windows_capture_reason(error, NULL); return -1; }
    return 0;
}

/* ---------------- W4.1 storage bridges ---------------- */

static int windows_drive_absolute(const WCHAR *path) {
    if (!path) return 0;
    if (path[0] == 0 || path[1] != L':') return 0;
    if (!((path[0] >= L'A' && path[0] <= L'Z') || (path[0] >= L'a' && path[0] <= L'z'))) return 0;
    return path[2] == L'\\' || path[2] == L'/';
}

/* UTF-8 -> absolute wide path. Returns NULL for relative, device, or invalid input. */
static WCHAR *windows_absolute_path_utf8(const char *path) {
    WCHAR *wide = windows_file_path_utf8(path);
    if (!wide) return NULL;
    if (!windows_drive_absolute(wide)) { free(wide); errno = EINVAL; return NULL; }
    DWORD needed = GetFullPathNameW(wide, 0, NULL, NULL);
    if (needed == 0) { DWORD error = GetLastError(); free(wide); windows_file_errno(error); return NULL; }
    WCHAR *full = (WCHAR *)malloc((size_t)needed * sizeof(WCHAR));
    if (!full) { free(wide); errno = ENOMEM; return NULL; }
    DWORD got = GetFullPathNameW(wide, needed, full, NULL);
    free(wide);
    if (got == 0 || got >= needed) {
        DWORD error = GetLastError();
        free(full);
        windows_file_errno(error);
        return NULL;
    }
    return full;
}

/* Parent directory of a normalized absolute path, retaining the trailing slash
   so a root ("D:\") is a valid parent too. Caller owns `full`. */
static void windows_parent_in_place(WCHAR *full) {
    size_t len = wcslen(full);
    while (len > 3 && (full[len - 1] == L'\\' || full[len - 1] == L'/')) { full[--len] = 0; }
    while (len > 3 && full[len - 1] != L'\\' && full[len - 1] != L'/') { len--; }
    if (len == 3 && (full[2] == L'\\' || full[2] == L'/')) {
        full[0] = (WCHAR)(full[0] >= L'a' && full[0] <= L'z' ? full[0] - 32 : full[0]);
        full[1] = L':'; full[2] = L'\\'; full[3] = 0;
        return;
    }
    full[len] = 0;
}

static int windows_same_parent_absolute(const WCHAR *a, const WCHAR *b) {
    WCHAR *left = _wcsdup(a);
    WCHAR *right = _wcsdup(b);
    if (!left || !right) { free(left); free(right); return 0; }
    windows_parent_in_place(left);
    windows_parent_in_place(right);
    int same = CompareStringOrdinal(left, -1, right, -1, TRUE) == CSTR_EQUAL;
    free(left); free(right);
    return same;
}

static int windows_volume_is_ntfs(const WCHAR *absolutePath, DWORD *out_serial) {
    WCHAR root[4];
    root[0] = (WCHAR)(absolutePath[0] >= L'a' && absolutePath[0] <= L'z' ? absolutePath[0] - 32 : absolutePath[0]);
    root[1] = L':'; root[2] = L'\\'; root[3] = 0;
    WCHAR fsname[64];
    DWORD serial = 0;
    if (!GetVolumeInformationW(root, NULL, 0, &serial, NULL, NULL, fsname, 64)) return 0;
    if (CompareStringOrdinal(fsname, -1, L"NTFS", -1, TRUE) != CSTR_EQUAL) return 0;
    if (out_serial) *out_serial = serial;
    return 1;
}

/* Metadata handle: read attributes only, share everything, do not follow a
   reparse point. Regular disk files only; zero file id is refused. */
static HANDLE windows_open_metadata(const char *path, DWORD *out_error) {
    if (out_error) *out_error = 0;
    WCHAR *wide = windows_file_path_utf8(path);
    if (!wide) { if (out_error) *out_error = ERROR_INVALID_NAME; return INVALID_HANDLE_VALUE; }
    HANDLE handle = CreateFileW(wide, FILE_READ_ATTRIBUTES,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING,
        FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_BACKUP_SEMANTICS, NULL);
    DWORD error = GetLastError();
    free(wide);
    if (handle == INVALID_HANDLE_VALUE) { if (out_error) *out_error = error; return INVALID_HANDLE_VALUE; }
    if (GetFileType(handle) != FILE_TYPE_DISK) {
        if (out_error) *out_error = ERROR_INVALID_PARAMETER;
        CloseHandle(handle); return INVALID_HANDLE_VALUE;
    }
    BY_HANDLE_FILE_INFORMATION info;
    if (!GetFileInformationByHandle(handle, &info)) {
        error = GetLastError();
        if (out_error) *out_error = error;
        CloseHandle(handle); return INVALID_HANDLE_VALUE;
    }
    unsigned long long id = ((unsigned long long)info.nFileIndexHigh << 32)
        | (unsigned long long)info.nFileIndexLow;
    if ((info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) != 0u || id == 0ull) {
        if (out_error) *out_error = ERROR_INVALID_PARAMETER;
        CloseHandle(handle); return INVALID_HANDLE_VALUE;
    }
    return handle;
}

/* 0 filled; non-zero unknown/refused (呼名拒绝，不给"猜"的机会)。 */
int32_t pharos_windows_file_identity(const char *path, uint64_t *out_volume, uint64_t *out_file_id) {
    if (out_volume) *out_volume = 0u;
    if (out_file_id) *out_file_id = 0u;
    DWORD error = 0;
    HANDLE handle = windows_open_metadata(path, &error);
    if (handle == INVALID_HANDLE_VALUE) { windows_file_errno(error ? error : EINVAL); return 1; }
    BY_HANDLE_FILE_INFORMATION info;
    if (!GetFileInformationByHandle(handle, &info)) {
        error = GetLastError(); CloseHandle(handle); windows_file_errno(error); return 1;
    }
    if (out_volume) *out_volume = (uint64_t)info.dwVolumeSerialNumber;
    if (out_file_id) {
        *out_file_id = ((uint64_t)info.nFileIndexHigh << 32) | (uint64_t)info.nFileIndexLow;
    }
    CloseHandle(handle);
    return 0;
}

/* 1 same object, 0 different, -1 unknown. Both metadata handles are held at the
   same time so neither path can be swapped between the two lookups. */
int32_t pharos_windows_same_file(const char *left, const char *right) {
    DWORD error = 0;
    HANDLE a = windows_open_metadata(left, &error);
    if (a == INVALID_HANDLE_VALUE) return -1;
    HANDLE b = windows_open_metadata(right, &error);
    if (b == INVALID_HANDLE_VALUE) { CloseHandle(a); return -1; }
    BY_HANDLE_FILE_INFORMATION ia, ib;
    int result = -1;
    if (GetFileInformationByHandle(a, &ia) && GetFileInformationByHandle(b, &ib)) {
        unsigned long long ida = ((unsigned long long)ia.nFileIndexHigh << 32) | ia.nFileIndexLow;
        unsigned long long idb = ((unsigned long long)ib.nFileIndexHigh << 32) | ib.nFileIndexLow;
        if (ida != 0ull && idb != 0ull) {
            result = (ia.dwVolumeSerialNumber == ib.dwVolumeSerialNumber && ida == idb) ? 1 : 0;
        }
    }
    CloseHandle(a); CloseHandle(b);
    return result;
}

/* Borrowed handle flush. Returns 0 or the real Win32 error code. The caller must
   not close the handle; ownership stays with the Cangjie File. */
int32_t pharos_windows_flush_handle(intptr_t handle) {
    if (handle == 0 || handle == (intptr_t)INVALID_HANDLE_VALUE) return (int32_t)ERROR_INVALID_HANDLE;
    if (!FlushFileBuffers((HANDLE)handle)) return (int32_t)GetLastError();
    return 0;
}

int32_t pharos_windows_handle_identity(intptr_t handle, uint64_t *out_volume, uint64_t *out_file_id) {
    if (out_volume) *out_volume = 0u;
    if (out_file_id) *out_file_id = 0u;
    if (handle == 0 || handle == (intptr_t)INVALID_HANDLE_VALUE) return 1;
    BY_HANDLE_FILE_INFORMATION info;
    if (!GetFileInformationByHandle((HANDLE)handle, &info)) return 1;
    if (GetFileType((HANDLE)handle) != FILE_TYPE_DISK) return 1;
    unsigned long long id = ((unsigned long long)info.nFileIndexHigh << 32)
        | (unsigned long long)info.nFileIndexLow;
    if ((info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) != 0u || id == 0ull) return 1;
    if (out_volume) *out_volume = (uint64_t)info.dwVolumeSerialNumber;
    if (out_file_id) *out_file_id = (uint64_t)id;
    return 0;
}

int64_t pharos_windows_handle_length(intptr_t handle) {
    if (handle == 0 || handle == (intptr_t)INVALID_HANDLE_VALUE) return -1;
    LARGE_INTEGER size;
    size.QuadPart = 0;
    if (!GetFileSizeEx((HANDLE)handle, &size)) return -1;
    if (size.QuadPart < 0) return -1;
    return (int64_t)size.QuadPart;
}

/* 保活读句柄：FILE_SHARE_READ（拒绝之后的写/删除打开），不跟随 reparse。
   长度与对象身份从同一句柄取得；发送方必须在返回前核对二者。 */
intptr_t pharos_windows_open_base_read(const char *path, int64_t *out_length,
    uint64_t *out_volume, uint64_t *out_file_id) {
    if (out_length) *out_length = -1;
    if (out_volume) *out_volume = 0u;
    if (out_file_id) *out_file_id = 0u;
    WCHAR *wide = windows_file_path_utf8(path);
    if (!wide) return (intptr_t)INVALID_HANDLE_VALUE;
    HANDLE handle = CreateFileW(wide, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING,
        FILE_ATTRIBUTE_NORMAL | FILE_FLAG_SEQUENTIAL_SCAN | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    DWORD error = GetLastError();
    free(wide);
    if (handle == INVALID_HANDLE_VALUE) { windows_file_errno(error); return (intptr_t)INVALID_HANDLE_VALUE; }
    if (GetFileType(handle) != FILE_TYPE_DISK) {
        CloseHandle(handle); errno = EINVAL; return (intptr_t)INVALID_HANDLE_VALUE;
    }
    BY_HANDLE_FILE_INFORMATION info;
    if (!GetFileInformationByHandle(handle, &info)) {
        error = GetLastError(); CloseHandle(handle); windows_file_errno(error);
        return (intptr_t)INVALID_HANDLE_VALUE;
    }
    unsigned long long id = ((unsigned long long)info.nFileIndexHigh << 32)
        | (unsigned long long)info.nFileIndexLow;
    if ((info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) != 0u || id == 0ull) {
        CloseHandle(handle); errno = EINVAL; return (intptr_t)INVALID_HANDLE_VALUE;
    }
    LARGE_INTEGER size;
    size.QuadPart = 0;
    if (!GetFileSizeEx(handle, &size) || size.QuadPart < 0) {
        CloseHandle(handle); return (intptr_t)INVALID_HANDLE_VALUE;
    }
    if (out_length) *out_length = (int64_t)size.QuadPart;
    if (out_volume) *out_volume = (uint64_t)info.dwVolumeSerialNumber;
    if (out_file_id) *out_file_id = (uint64_t)id;
    return (intptr_t)handle;
}

/* Absolute-position read that is safe for concurrent readers: every call names
   its own offset; no shared CRT seek position or file pointer is consulted. */
int64_t pharos_windows_read_at(intptr_t handle, void *buffer, int64_t count, int64_t offset) {
    if (handle == 0 || handle == (intptr_t)INVALID_HANDLE_VALUE || !buffer) return -1;
    if (count <= 0) return 0;
    if (offset < 0 || offset > (int64_t)0x7FFFFFFFFFFFFFFFll - count) return -1;
    if (count > 1024 * 1024) count = 1024 * 1024;
    OVERLAPPED overlapped;
    memset(&overlapped, 0, sizeof(overlapped));
    overlapped.Offset = (DWORD)((uint64_t)offset & 0xFFFFFFFFull);
    overlapped.OffsetHigh = (DWORD)(((uint64_t)offset >> 32) & 0xFFFFFFFFull);
    DWORD read_bytes = 0u;
    if (!ReadFile((HANDLE)handle, buffer, (DWORD)count, &read_bytes, &overlapped)) {
        windows_file_errno(GetLastError());
        return -1;
    }
    return (int64_t)read_bytes;
}

/* ---------------- exact target facts / checked publication ---------------- */

#define PHAROS_PUBLISH_OK                    0
#define PHAROS_PUBLISH_BAD_ARGUMENT          1
#define PHAROS_PUBLISH_CANDIDATE_MISSING     2
#define PHAROS_PUBLISH_TARGET_INVALID        3
#define PHAROS_PUBLISH_CROSS_PARENT          4
#define PHAROS_PUBLISH_CREATE_ONLY_EXISTS    5
#define PHAROS_PUBLISH_MOVE_FAILED           6
#define PHAROS_PUBLISH_TARGET_CHANGED        7

typedef struct {
    uint64_t volume;
    uint64_t file_id;
    int64_t length;
    int64_t last_write_100ns;
    int64_t change_100ns;
} PharosTargetFacts;

/* FILE_BASIC_INFO carries 100-ns timestamps as LARGE_INTEGER (mingw) rather
   than FILETIME; both are the same signed 64-bit tick count. */
static int64_t windows_filetime_100ns(LARGE_INTEGER value) {
    return (int64_t)value.QuadPart;
}

/* Facts come from the ONE handle we opened; no later path lookup may replace
   the object between the measurement and the comparison. */
static int windows_target_facts(HANDLE handle, PharosTargetFacts *facts, DWORD *out_error) {
    BY_HANDLE_FILE_INFORMATION info;
    if (!GetFileInformationByHandle(handle, &info)) {
        if (out_error) *out_error = GetLastError();
        return -1;
    }
    if ((info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) != 0u) {
        if (out_error) *out_error = (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0u
            ? ERROR_REPARSE_TAG_INVALID : ERROR_DIRECTORY;
        return -1;
    }
    LARGE_INTEGER size;
    size.QuadPart = 0;
    if (!GetFileSizeEx(handle, &size) || size.QuadPart < 0) {
        if (out_error) *out_error = GetLastError();
        return -1;
    }
    FILE_BASIC_INFO basic;
    memset(&basic, 0, sizeof(basic));
    if (!GetFileInformationByHandleEx(handle, FileBasicInfo, &basic, sizeof(basic))) {
        if (out_error) *out_error = GetLastError();
        return -1;
    }
    unsigned long long id = ((unsigned long long)info.nFileIndexHigh << 32)
        | (unsigned long long)info.nFileIndexLow;
    if (id == 0ull) {
        if (out_error) *out_error = ERROR_INVALID_PARAMETER;
        return -1;
    }
    facts->volume = (uint64_t)info.dwVolumeSerialNumber;
    facts->file_id = (uint64_t)id;
    facts->length = (int64_t)size.QuadPart;
    facts->last_write_100ns = windows_filetime_100ns(basic.LastWriteTime);
    facts->change_100ns = windows_filetime_100ns(basic.ChangeTime);
    return 0;
}

static int windows_hash_handle(HANDLE handle, uint64_t *out_hash, DWORD *out_error) {
    const DWORD chunk = 262144u;
    unsigned char *buffer = (unsigned char *)malloc(chunk);
    if (!buffer) {
        if (out_error) *out_error = ERROR_NOT_ENOUGH_MEMORY;
        return -1;
    }
    LARGE_INTEGER start;
    start.QuadPart = 0;
    if (!SetFilePointerEx(handle, start, NULL, FILE_BEGIN)) {
        if (out_error) *out_error = GetLastError();
        free(buffer);
        return -1;
    }
    uint64_t hash = 0xCBF29CE484222325ull; /* FNV-1a 64, identical to fnv1a64 */
    int failed = 0;
    DWORD error = 0;
    for (;;) {
        DWORD got = 0;
        if (!ReadFile(handle, buffer, chunk, &got, NULL)) {
            error = GetLastError();
            failed = 1;
            break;
        }
        if (got == 0) break;
        for (DWORD i = 0; i < got; ++i) {
            hash ^= (uint64_t)buffer[i];
            hash *= 0x100000001B3ull;
        }
    }
    free(buffer);
    if (failed) {
        if (out_error) *out_error = error;
        return -1;
    }
    *out_hash = hash;
    return 0;
}

/* Open the target for an attribute/content comparison. Access includes
   FILE_READ_DATA (the hash is streamed from this same handle); the share mask
   never includes FILE_SHARE_WRITE, so a concurrent writer cannot hold the file
   while the check runs. FILE_FLAG_OPEN_REPARSE_POINT keeps a junction/link from
   redirecting the comparison to another object. */
static HANDLE windows_open_target_probe(const WCHAR *wide, int share_delete, DWORD *out_error) {
    DWORD sharing = FILE_SHARE_READ | (share_delete ? FILE_SHARE_DELETE : 0u);
    HANDLE handle = CreateFileW(wide, FILE_READ_ATTRIBUTES | FILE_READ_DATA, sharing, NULL,
        OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    DWORD error = GetLastError();
    if (handle == INVALID_HANDLE_VALUE) {
        if (out_error) *out_error = error;
        return INVALID_HANDLE_VALUE;
    }
    if (GetFileType(handle) != FILE_TYPE_DISK) {
        CloseHandle(handle);
        if (out_error) *out_error = ERROR_INVALID_PARAMETER;
        return INVALID_HANDLE_VALUE;
    }
    return handle;
}

int32_t pharos_windows_probe_target(const char *path, int32_t share_delete, int32_t check_expected,
    uint64_t expected_volume, uint64_t expected_file_id, int64_t expected_length,
    int64_t expected_last_write_100ns, int64_t expected_change_100ns, int32_t check_hash,
    uint64_t expected_hash, int32_t *out_matches, uint64_t *out_volume, uint64_t *out_file_id,
    int64_t *out_length, int64_t *out_last_write_100ns, int64_t *out_change_100ns,
    int32_t *out_hash_checked, uint64_t *out_hash, uint32_t *out_win_error) {
    if (out_matches) *out_matches = 0;
    if (out_volume) *out_volume = 0u;
    if (out_file_id) *out_file_id = 0u;
    if (out_length) *out_length = -1;
    if (out_last_write_100ns) *out_last_write_100ns = -1;
    if (out_change_100ns) *out_change_100ns = -1;
    if (out_hash_checked) *out_hash_checked = 0;
    if (out_hash) *out_hash = 0u;
    if (out_win_error) *out_win_error = 0u;
    if (!path) {
        if (out_win_error) *out_win_error = ERROR_INVALID_PARAMETER;
        return 1;
    }
    WCHAR *wide = windows_file_path_utf8(path);
    if (!wide) {
        if (out_win_error) *out_win_error = ERROR_INVALID_NAME;
        return 1;
    }
    DWORD error = 0;
    HANDLE handle = windows_open_target_probe(wide, share_delete != 0, &error);
    free(wide);
    if (handle == INVALID_HANDLE_VALUE) {
        if (out_win_error) *out_win_error = (uint32_t)error;
        return 1;
    }
    PharosTargetFacts facts;
    memset(&facts, 0, sizeof(facts));
    if (windows_target_facts(handle, &facts, &error) != 0) {
        CloseHandle(handle);
        if (out_win_error) *out_win_error = (uint32_t)error;
        return 1;
    }
    int matches = 1;
    if (check_expected) {
        if (expected_volume != 0ull && facts.volume != expected_volume) matches = 0;
        if (expected_file_id != 0ull && facts.file_id != expected_file_id) matches = 0;
        if (expected_length >= 0 && facts.length != expected_length) matches = 0;
        if (expected_last_write_100ns >= 0 && facts.last_write_100ns != expected_last_write_100ns) matches = 0;
        if (expected_change_100ns >= 0 && facts.change_100ns != expected_change_100ns) matches = 0;
    } else if (expected_length >= 0 && facts.length != expected_length) {
        matches = 0;
    }
    int hash_checked = 0;
    uint64_t hash = 0u;
    /* A hash is only worth streaming when the cheap facts already agree. */
    if (check_hash && matches) {
        if (windows_hash_handle(handle, &hash, &error) != 0) {
            CloseHandle(handle);
            if (out_win_error) *out_win_error = (uint32_t)error;
            return 1;
        }
        hash_checked = 1;
        if (hash != expected_hash) matches = 0;
    }
    CloseHandle(handle);
    if (out_matches) *out_matches = matches;
    if (out_volume) *out_volume = facts.volume;
    if (out_file_id) *out_file_id = facts.file_id;
    if (out_length) *out_length = facts.length;
    if (out_last_write_100ns) *out_last_write_100ns = facts.last_write_100ns;
    if (out_change_100ns) *out_change_100ns = facts.change_100ns;
    if (out_hash_checked) *out_hash_checked = hash_checked;
    if (out_hash) *out_hash = hash;
    return 0;
}

/* Ordinary save publication contract:
   0 success; 1 bad argument; 2 candidate missing/invalid; 3 target invalid;
   4 not same parent / not local NTFS; 5 create-only target exists; 6 move failed;
   7 target changed before publish (only when check_expected != 0).
   (out_win_error carries GetLastError). No path ever deletes an existing target. */
int32_t pharos_windows_publish_checked(const char *candidate, const char *target, int32_t create_only,
    int32_t check_expected, uint64_t expected_volume, uint64_t expected_file_id,
    int64_t expected_length, int64_t expected_last_write_100ns, int64_t expected_change_100ns,
    int32_t check_hash, uint64_t expected_hash, uint32_t *out_win_error) {
    if (out_win_error) *out_win_error = 0u;
    if (!candidate || !target) return PHAROS_PUBLISH_BAD_ARGUMENT;
    WCHAR *from = windows_absolute_path_utf8(candidate);
    if (!from) return PHAROS_PUBLISH_BAD_ARGUMENT;
    WCHAR *to = windows_absolute_path_utf8(target);
    if (!to) { free(from); return PHAROS_PUBLISH_BAD_ARGUMENT; }
    int result = PHAROS_PUBLISH_OK;
    if (!windows_same_parent_absolute(from, to)) {
        /* Ordinary save candidates are created beside the target; a cross-parent
           move is a different operation and is refused here. */
        result = PHAROS_PUBLISH_CROSS_PARENT;
        goto done;
    }
    DWORD candidate_serial = 0;
    if (!windows_volume_is_ntfs(from, &candidate_serial)) {
        result = PHAROS_PUBLISH_CROSS_PARENT;
        goto done;
    }
    DWORD candidate_error = 0;
    HANDLE candidate_handle = windows_open_metadata(candidate, &candidate_error);
    if (candidate_handle == INVALID_HANDLE_VALUE) {
        result = PHAROS_PUBLISH_CANDIDATE_MISSING;
        goto done;
    }
    CloseHandle(candidate_handle);

    DWORD target_attrs = GetFileAttributesW(to);
    if (target_attrs != INVALID_FILE_ATTRIBUTES) {
        if ((target_attrs & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) != 0u) {
            result = !create_only && check_expected
                ? PHAROS_PUBLISH_TARGET_CHANGED : PHAROS_PUBLISH_TARGET_INVALID;
            if (result == PHAROS_PUBLISH_TARGET_CHANGED) {
                if (out_win_error) *out_win_error = ERROR_RETRY;
                windows_file_errno(ERROR_RETRY);
            }
            goto done;
        }
        if (create_only) { result = PHAROS_PUBLISH_CREATE_ONLY_EXISTS; goto done; }
    }
    if (!create_only && target_attrs != INVALID_FILE_ATTRIBUTES) {
        if (check_expected) {
            /* Re-verify immediately adjacent to the replacement, on one fresh
               handle. Sharing READ | DELETE (never WRITE) rejects a concurrent
               writer; FILE_FLAG_OPEN_REPARSE_POINT plus the attribute check
               rejects a swapped-in link/directory. */
            int32_t matches = 0;
            uint32_t probe_error = 0;
            int32_t probe_status = pharos_windows_probe_target(target, 1, 1, expected_volume,
                expected_file_id, expected_length, expected_last_write_100ns, expected_change_100ns,
                check_hash, expected_hash, &matches, NULL, NULL, NULL, NULL, NULL, NULL, NULL,
                &probe_error);
            if (probe_status != 0 || matches != 1) {
                result = PHAROS_PUBLISH_TARGET_CHANGED;
                if (out_win_error) *out_win_error = probe_error != 0u ? probe_error : ERROR_RETRY;
                windows_file_errno(probe_error != 0u ? probe_error : ERROR_RETRY);
                goto done;
            }
        }
        /* ReplaceFileW is the Windows primitive that replaces a target even
           while a reader holds it with FILE_SHARE_DELETE. MoveFileExW with
           REPLACE_EXISTING returns ERROR_ACCESS_DENIED in that state (measured
           on this NTFS volume), which would fail the independent-reader gate.
           REPLACEFILE_WRITE_THROUGH is deliberately NOT passed: the Win32
           documentation marks it unsupported; durability is carried by the
           candidate FlushFileBuffers and the directory-sync receipt. */
        if (ReplaceFileW(to, from, NULL, 0, NULL, NULL)) {
            result = PHAROS_PUBLISH_OK;
            goto done;
        }
        DWORD replace_error = GetLastError();
        if (replace_error != ERROR_FILE_NOT_FOUND && replace_error != ERROR_PATH_NOT_FOUND) {
            result = PHAROS_PUBLISH_MOVE_FAILED;
            if (out_win_error) *out_win_error = (uint32_t)replace_error;
            windows_file_errno(replace_error);
            goto done;
        }
        if (check_expected) {
            /* The verified target vanished between the re-check and the
               replacement -- the expected object is no longer there, so this is
               exactly the "changed before publish" refusal, not a create. */
            result = PHAROS_PUBLISH_TARGET_CHANGED;
            if (out_win_error) *out_win_error = (uint32_t)replace_error;
            windows_file_errno(replace_error);
            goto done;
        }
        /* Unchecked ordinary save: target disappeared after the attribute
           check; fall through to the create path, which never overwrites. */
    } else if (!create_only && check_expected) {
        /* The pre-save observation recorded an existing target; it is gone now. */
        result = PHAROS_PUBLISH_TARGET_CHANGED;
        if (out_win_error) *out_win_error = (uint32_t)ERROR_FILE_NOT_FOUND;
        windows_file_errno(ERROR_FILE_NOT_FOUND);
        goto done;
    }
    if (MoveFileExW(from, to, MOVEFILE_WRITE_THROUGH)) { result = PHAROS_PUBLISH_OK; goto done; }
    {
        DWORD error = GetLastError();
        if (create_only && (error == ERROR_FILE_EXISTS || error == ERROR_ALREADY_EXISTS)) {
            result = PHAROS_PUBLISH_CREATE_ONLY_EXISTS;
        } else if (create_only && error == ERROR_ACCESS_DENIED &&
                   GetFileAttributesW(to) != INVALID_FILE_ATTRIBUTES) {
            /* A directory or reparse point can appear between the attribute
               check above and the exclusive move. It is still a collision. */
            result = PHAROS_PUBLISH_CREATE_ONLY_EXISTS;
        } else {
            result = PHAROS_PUBLISH_MOVE_FAILED;
            if (out_win_error) *out_win_error = (uint32_t)error;
        }
        windows_file_errno(error);
    }
done:
    free(from); free(to);
    return result;
}

int32_t pharos_windows_publish(const char *candidate, const char *target, int32_t create_only,
    uint32_t *out_win_error) {
    return pharos_windows_publish_checked(candidate, target, create_only, 0, 0ull, 0ull, -1, -1, -1,
        0, 0ull, out_win_error);
}

int32_t pharos_windows_random_bytes(uint8_t *buffer, uint32_t length) {
    if (!buffer || length == 0) return -1;
    NTSTATUS status = BCryptGenRandom(NULL, buffer, length, BCRYPT_USE_SYSTEM_PREFERRED_RNG);
    return status == 0 ? 0 : -1;
}

int32_t pharos_windows_process_id(void) {
    return (int32_t)_getpid();
}

/* Flush a file or directory by path. 0 on success; negative = open failure
   (Win32 error negated); positive = FlushFileBuffers failure (Win32 error). */
int32_t pharos_windows_sync_path(const char *path) {
    WCHAR *wide = windows_file_path_utf8(path);
    if (!wide) return -1;
    DWORD attrs = GetFileAttributesW(wide);
    if (attrs == INVALID_FILE_ATTRIBUTES) { DWORD error = GetLastError(); free(wide); return -(int32_t)error; }
    DWORD flags = (attrs & FILE_ATTRIBUTE_DIRECTORY) ? FILE_FLAG_BACKUP_SEMANTICS : 0;
    HANDLE handle = CreateFileW(wide, GENERIC_READ | GENERIC_WRITE,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, flags, NULL);
    DWORD error = GetLastError();
    free(wide);
    if (handle == INVALID_HANDLE_VALUE) return -(int32_t)error;
    BOOL ok = FlushFileBuffers(handle);
    error = GetLastError();
    CloseHandle(handle);
    return ok ? 0 : (int32_t)error;
}

/* Directory barrier probe. Negative = open failure; positive = flush failure. */
int32_t pharos_windows_flush_directory(const char *path) {
    WCHAR *wide = windows_file_path_utf8(path);
    if (!wide) return -1;
    DWORD attrs = GetFileAttributesW(wide);
    if (attrs == INVALID_FILE_ATTRIBUTES || (attrs & FILE_ATTRIBUTE_DIRECTORY) == 0u) {
        DWORD error = attrs == INVALID_FILE_ATTRIBUTES ? GetLastError() : ERROR_DIRECTORY;
        free(wide);
        return -(int32_t)error;
    }
    HANDLE handle = CreateFileW(wide, GENERIC_READ | GENERIC_WRITE,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING,
        FILE_FLAG_BACKUP_SEMANTICS, NULL);
    DWORD error = GetLastError();
    free(wide);
    if (handle == INVALID_HANDLE_VALUE) return -(int32_t)error;
    BOOL ok = FlushFileBuffers(handle);
    error = GetLastError();
    CloseHandle(handle);
    return ok ? 0 : (int32_t)error;
}

/* Independent CRT-FD domain probe: _wopen -> _write -> fsync -> _lseeki64 ->
   _read -> _close, on a UTF-8 (wide) Chinese-capable path. Stage codes:
   0 ok, 1 path, 2 open, 3 write, 4 fsync, 5 length, 6 readback, 7 close, 8 delete. */
int32_t pharos_windows_crt_probe(const char *path) {
    WCHAR *wide = windows_file_path_utf8(path);
    if (!wide) return 1;
    int fd = _wopen(wide, _O_RDWR | _O_CREAT | _O_EXCL | _O_BINARY, _S_IREAD | _S_IWRITE);
    if (fd < 0) { free(wide); return 2; }
    intptr_t raw = _get_osfhandle(fd);
    if (raw == -1 || GetFileType((HANDLE)raw) != FILE_TYPE_DISK) { _close(fd); DeleteFileW(wide); free(wide); return 2; }
    const char payload[] = "pharos-crt-probe";
    int wrote = _write(fd, payload, (unsigned int)(sizeof(payload) - 1));
    if (wrote != (int)(sizeof(payload) - 1)) { _close(fd); DeleteFileW(wide); free(wide); return 3; }
    if (fsync(fd) != 0) { _close(fd); DeleteFileW(wide); free(wide); return 4; }
    __int64 length = _lseeki64(fd, 0, SEEK_END);
    if (length != (__int64)(sizeof(payload) - 1)) { _close(fd); DeleteFileW(wide); free(wide); return 5; }
    if (_lseeki64(fd, 0, SEEK_SET) != 0) { _close(fd); DeleteFileW(wide); free(wide); return 5; }
    char readback[sizeof(payload)];
    int got = _read(fd, readback, (unsigned int)(sizeof(payload) - 1));
    if (got != (int)(sizeof(payload) - 1) || memcmp(readback, payload, sizeof(payload) - 1) != 0) {
        _close(fd); DeleteFileW(wide); free(wide); return 6;
    }
    if (_close(fd) != 0) { DeleteFileW(wide); free(wide); return 7; }
    if (!DeleteFileW(wide)) { free(wide); return 8; }
    free(wide);
    return 0;
}

/* mach 单调时钟：Windows 没有 mach，用 QPC 实现同一契约。
   timebase 固定 1/1，mach_absolute_time 直接返回纳秒，保持消费方
   ticks*numer/(denom*1000) 的换算精度与溢出检查语义。 */
unsigned long long mach_absolute_time(void) {
    LARGE_INTEGER counter, freq;
    if (!QueryPerformanceFrequency(&freq) || freq.QuadPart <= 0) return 0ull;
    QueryPerformanceCounter(&counter);
    unsigned long long ticks = (unsigned long long)counter.QuadPart;
    unsigned long long hz = (unsigned long long)freq.QuadPart;
    unsigned long long seconds = ticks / hz;
    unsigned long long remainder = ticks % hz;
    return seconds * 1000000000ull + remainder * 1000000000ull / hz;
}

int mach_timebase_info(void *info) {
    struct mach_timebase { unsigned int numer; unsigned int denom; };
    struct mach_timebase *out = (struct mach_timebase *)info;
    if (!out) return -1;
    out->numer = 1u;
    out->denom = 1u;
    return 0;
}
