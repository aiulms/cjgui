// Windows 上的 Pharos 应用原生支持：与 macOS `pharos_agent_channel.c` /
// `pharos_capture.c` 对应的平台实现，只覆盖正常产品链必需的能力。
//
// 设计原则（见 docs/plans/2026-10-05-windows-pharos-editor-package.md）：
// 必要能力真实实现；暂不支持的能力返回具名失败码（负数），禁止返回成功
// 的空壳；macOS 专属诊断辅助不在此实现，调用方按原有 status 日志继续。
//
// 真实实现：单调时钟、进程身份/RSS、公开 Agent 通道（loopback TCP，
// rendezvous 文件沿用 socketPath）、kill(9)、输入焦点判定、标题栏深色。
// 具名拒绝（返回负数）：截图、PDF、SVG、macOS 输入法/无障碍/键盘监控、
// 应用内合成输入（Windows 验收走驱动侧 SendInput，不走应用内合成）。
//
// W4.1 加固：Agent 通道按行消费（分包/粘包/有界行长/空闲回收）、端点目录
// 当前用户私有且非 reparse、会合文件 CREATE_NEW + 句柄 DACL、按对象 ID 清理，
// 发布 manifest 由调用方在 listen 成功后通过 pharos_agent_publish_private_file
// 一次写入。
#define _WIN32_WINNT 0x0A00
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <winsock2.h>
#include <ws2tcpip.h>
#include <psapi.h>
#include <aclapi.h>
#include <dwmapi.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "pharos_windows_abi.h"

#define PHAROS_AGENT_MAX_REQUEST 65536
#define PHAROS_AGENT_MAX_REPLY 262144
// 具名拒绝码：调用方日志直接打印该值，与 macOS 的负数 errno 风格一致。
#define PHAROS_WIN_UNSUPPORTED -9
// A partial request that never completes must not pin the only client slot
// forever; the frame loop then retires the connection and accepts the next one.
#define PHAROS_AGENT_IDLE_TIMEOUT_MS 15000ull

static SOCKET gListenSocket = INVALID_SOCKET;
static SOCKET gClientSocket = INVALID_SOCKET;
static char gRendezvousPath[MAX_PATH];
static uint64_t gRendezvousVolume = 0;
static uint64_t gRendezvousFileId = 0;
static int gRendezvousOwned = 0;
static char gRequest[PHAROS_AGENT_MAX_REQUEST];
static size_t gRequestLength = 0;
static char gRequestLine[PHAROS_AGENT_MAX_REQUEST];
static char gReply[PHAROS_AGENT_MAX_REPLY];
static size_t gReplyLength = 0;
static size_t gReplySent = 0;
static unsigned long long gClientDeadline = 0;
static int gWsaReady = 0;
static const char kUnsupported[] = "unsupported";

// 前向声明：listen/stop 内部复用下方的会合文件守卫。
int pharos_agent_private_file(const char *path);
int pharos_agent_unlink_private_file(const char *path);

static int ensure_wsa(void) {
    if (gWsaReady) return 0;
    WSADATA data;
    if (WSAStartup(MAKEWORD(2, 2), &data) != 0) return -1;
    gWsaReady = 1;
    return 0;
}

static WCHAR *agent_path_utf8(const char *path) {
    if (!path) return NULL;
    int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, NULL, 0);
    if (!count) return NULL;
    WCHAR *wide = (WCHAR *)malloc((size_t)count * sizeof(WCHAR));
    if (!wide) return NULL;
    if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, wide, count)) {
        free(wide);
        return NULL;
    }
    return wide;
}

/* True only for a genuinely elevated token that carries the built-in
   Administrators group enabled (not deny-only). This gates the NARROW owner
   fallback: an elevated process may be unable to assign the account SID back as
   owner, in which case Windows keeps the Administrators owner it created. */
static int agent_elevated_administrators(void) {
    HANDLE token = NULL;
    if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return 0;
    int elevated = 0;
    TOKEN_ELEVATION elevation;
    DWORD returned = 0;
    if (GetTokenInformation(token, TokenElevation, &elevation, sizeof(elevation), &returned)) {
        elevated = elevation.TokenIsElevated != 0;
    }
    int administrator = 0;
    if (elevated) {
        BYTE adminSid[SECURITY_MAX_SID_SIZE];
        DWORD adminSize = sizeof(adminSid);
        if (CreateWellKnownSid(WinBuiltinAdministratorsSid, NULL, adminSid, &adminSize)) {
            BOOL member = FALSE;
            /* CheckTokenMembership ignores deny-only groups, so a deny-only
               Administrators SID does not qualify. */
            if (CheckTokenMembership(NULL, adminSid, &member)) administrator = member != FALSE;
        }
    }
    CloseHandle(token);
    return elevated && administrator;
}

static PSID agent_token_user_sid(HANDLE *outToken) {
    HANDLE token = NULL;
    *outToken = NULL;
    if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return NULL;
    DWORD sidLen = 0;
    GetTokenInformation(token, TokenUser, NULL, 0, &sidLen);
    if (GetLastError() != ERROR_INSUFFICIENT_BUFFER || sidLen == 0) {
        CloseHandle(token);
        return NULL;
    }
    TOKEN_USER *user = (TOKEN_USER *)malloc(sidLen);
    PSID sid = NULL;
    if (user && GetTokenInformation(token, TokenUser, user, sidLen, &sidLen)) {
        DWORD copy = GetLengthSid(user->User.Sid);
        sid = malloc(copy);
        if (sid) memcpy(sid, user->User.Sid, copy);
    }
    free(user);
    if (!sid) {
        CloseHandle(token);
        return NULL;
    }
    *outToken = token;
    return sid;
}

static int agent_sid_is_administrators(PSID sid) {
    if (!sid) return 0;
    BYTE adminSid[SECURITY_MAX_SID_SIZE];
    DWORD adminSize = sizeof(adminSid);
    if (!CreateWellKnownSid(WinBuiltinAdministratorsSid, NULL, adminSid, &adminSize)) return 0;
    return EqualSid(sid, (PSID)adminSid) ? 1 : 0;
}

static int agent_dacl_handle(HANDLE handle) {
    HANDLE token = NULL;
    PSID userSid = agent_token_user_sid(&token);
    if (!userSid) return -1;
    int result = -1;
    EXPLICIT_ACCESSW access;
    memset(&access, 0, sizeof(access));
    access.grfAccessPermissions = GENERIC_READ | GENERIC_WRITE | DELETE;
    access.grfAccessMode = SET_ACCESS;
    access.grfInheritance = NO_INHERITANCE;
    access.Trustee.TrusteeForm = TRUSTEE_IS_SID;
    access.Trustee.TrusteeType = TRUSTEE_IS_USER;
    access.Trustee.ptstrName = (LPWSTR)userSid;
    PACL acl = NULL;
    if (SetEntriesInAclW(1, &access, NULL, &acl) == ERROR_SUCCESS && acl) {
        DWORD daclInfo = DACL_SECURITY_INFORMATION | PROTECTED_DACL_SECURITY_INFORMATION;
        /* Primary contract: the owner is explicitly the current token user and
           the DACL is protected + single-SID. WRITE_OWNER is required on the
           handle for this. */
        DWORD status = SetSecurityInfo(handle, SE_FILE_OBJECT,
            daclInfo | OWNER_SECURITY_INFORMATION, userSid, NULL, acl, NULL);
        if (status != ERROR_SUCCESS && agent_elevated_administrators()) {
            /* Narrow elevated fallback: the object was created by an elevated
               process, so Windows made BUILTIN\\Administrators its owner and the
               account SID cannot always be assigned back. Keep that owner only
               if it is really the Administrators SID; never accept any other
               account/group. */
            PSID currentOwner = NULL;
            PSECURITY_DESCRIPTOR descriptor = NULL;
            if (GetSecurityInfo(handle, SE_FILE_OBJECT, OWNER_SECURITY_INFORMATION,
                    &currentOwner, NULL, NULL, NULL, &descriptor) == ERROR_SUCCESS) {
                if (agent_sid_is_administrators(currentOwner)) {
                    if (SetSecurityInfo(handle, SE_FILE_OBJECT, daclInfo,
                            NULL, NULL, acl, NULL) == ERROR_SUCCESS) {
                        status = ERROR_SUCCESS;
                    }
                }
                LocalFree(descriptor);
            }
        }
        if (status == ERROR_SUCCESS) result = 0;
        LocalFree(acl);
    }
    free(userSid);
    if (token) CloseHandle(token);
    return result;
}

static int agent_reject_reparse_directory(const WCHAR *wide) {
    DWORD attrs = GetFileAttributesW(wide);
    if (attrs == INVALID_FILE_ATTRIBUTES || (attrs & FILE_ATTRIBUTE_DIRECTORY) == 0u ||
        (attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0u) {
        return -1;
    }
    return 0;
}

// Private finite transport observation. Disabled unless explicitly requested;
// records lengths and identities only, never tokens or document/request bodies.
static int gRpcTraceEnabled = -1;
static uint64_t gRpcGeneration, gRpcSequence, gRpcTurn, gRpcLines;
static int64_t gRpcId = -1, gRpcOffset = -1, gRpcCount = -1;
static char gRpcOp[33] = "pending";
int32_t pharos_agent_trace_enabled(void) {
    if (gRpcTraceEnabled < 0) {
        char value[8] = {0};
        gRpcTraceEnabled = GetEnvironmentVariableA("PHAROS_WINDOWS_RPC_TRACE", value, sizeof(value)) == 1 && value[0] == '1';
    }
    return gRpcTraceEnabled;
}
static void rpc_boundary(const char *stage, int result, int error, size_t before) {
    if (!pharos_agent_trace_enabled()) return;
    if (gRpcLines++ >= 150000u) {
        if (gRpcLines == 150001u) { fprintf(stderr, "PHAROS_RPC_BOUNDARY limit=150000 evidence_incomplete=1\n"); fflush(stderr); }
        return;
    }
    fprintf(stderr, "PHAROS_RPC_BOUNDARY seq=%llu ms=%llu conn=%llu turn=%llu stage=%s id=%lld op=%s offset=%lld count=%lld req=%zu total=%zu before=%zu cursor=%zu result=%d error=%d\n",
        (unsigned long long)++gRpcSequence, (unsigned long long)GetTickCount64(),
        (unsigned long long)gRpcGeneration, (unsigned long long)gRpcTurn, stage,
        (long long)gRpcId, gRpcOp, (long long)gRpcOffset, (long long)gRpcCount,
        gRequestLength, gReplyLength, before, gReplySent, result, error);
    fflush(stderr);
}
void pharos_agent_trace_stage(int32_t stage, int64_t id, const char *op, int64_t offset, int64_t count) {
    if (!pharos_agent_trace_enabled()) return;
    if (stage == 0) {
        ++gRpcTurn;
        if (gClientSocket != INVALID_SOCKET) rpc_boundary("owner_turn", 0, 0, gReplySent);
        return;
    }
    if (stage == 1) {
        gRpcId = id; gRpcOffset = offset; gRpcCount = count;
        size_t i = 0;
        for (; op && op[i] && i < 32u; ++i) {
            char c = op[i];
            if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_')) break;
            gRpcOp[i] = c;
        }
        gRpcOp[i] = 0;
        if (!i || (op && op[i])) memcpy(gRpcOp, "other", 6);
    }
    rpc_boundary(stage == 1 ? "dispatch_begin" : "dispatch_end", 0, 0, gReplySent);
}

static void close_client(void) {
    if (gClientSocket != INVALID_SOCKET) {
        closesocket(gClientSocket);
        gClientSocket = INVALID_SOCKET;
    }
    gRequestLength = 0;
    gRequestLine[0] = 0;
    gReplyLength = 0;
    gReplySent = 0;
    gClientDeadline = 0;
}

// 目录必须是当前用户私有、非 reparse 的真实目录。调用方为每个实例创建
// 独有名字；这里用 CREATE_NEW 语义（已存在即拒绝）而不是复用他人路径。
int32_t pharos_agent_private_directory(const char *path) {
    WCHAR *wide = agent_path_utf8(path);
    if (!wide) return -1;
    if (!CreateDirectoryW(wide, NULL)) {
        DWORD error = GetLastError();
        free(wide);
        return error == ERROR_ALREADY_EXISTS ? -5 : -2;
    }
    // Windows 11 build 26300 requires BOTH READ_CONTROL and WRITE_DAC on the
    // handle for SetSecurityInfo(DACL|PROTECTED_DACL); WRITE_DAC alone returns
    // ERROR_ACCESS_DENIED(5). M2 found the original WRITE_DAC-only open left
    // every agent endpoint unpublished.
    HANDLE handle = CreateFileW(wide, FILE_READ_ATTRIBUTES | READ_CONTROL | WRITE_DAC | WRITE_OWNER,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING,
        FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    DWORD error = GetLastError();
    if (handle == INVALID_HANDLE_VALUE) { free(wide); return -2; }
    int result = agent_dacl_handle(handle) == 0 ? 0 : -3;
    CloseHandle(handle);
    free(wide);
    (void)error;
    return result;
}

int32_t pharos_agent_private_file(const char *path) {
    WCHAR *wide = agent_path_utf8(path);
    if (!wide) return -1;
    HANDLE handle = CreateFileW(wide, FILE_READ_ATTRIBUTES | READ_CONTROL | WRITE_DAC | WRITE_OWNER,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING,
        FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    DWORD error = GetLastError();
    if (handle == INVALID_HANDLE_VALUE) { free(wide); return -1; }
    int result = 0;
    if (GetFileType(handle) != FILE_TYPE_DISK) result = -1;
    else {
        BY_HANDLE_FILE_INFORMATION info;
        if (!GetFileInformationByHandle(handle, &info) ||
            (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) != 0u) {
            result = -1;
        } else if (agent_dacl_handle(handle) != 0) {
            result = -1;
        }
    }
    CloseHandle(handle);
    free(wide);
    (void)error;
    return result;
}

// One-shot private publication: CREATE_NEW, handle-based DACL, full body in one
// WriteFile, flush, close. Existing names are never truncated or replaced.
int32_t pharos_agent_publish_private_file(const char *path, const char *body) {
    if (!path || !body) return -1;
    WCHAR *wide = agent_path_utf8(path);
    if (!wide) return -1;
    // SetSecurityInfo needs READ_CONTROL and WRITE_DAC on the handle; GENERIC_WRITE
    // alone lacks WRITE_DAC (M2 Windows 11 finding).
    HANDLE handle = CreateFileW(wide, GENERIC_WRITE | READ_CONTROL | WRITE_DAC | WRITE_OWNER, 0u, NULL,
        CREATE_NEW, FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    DWORD error = GetLastError();
    if (handle == INVALID_HANDLE_VALUE) { free(wide); return error == ERROR_FILE_EXISTS || error == ERROR_ALREADY_EXISTS ? -5 : -2; }
    int result = 0;
    if (agent_dacl_handle(handle) != 0) result = -3;
    size_t length = strlen(body);
    size_t written = 0;
    if (result == 0) {
        while (written < length) {
            DWORD chunk = (DWORD)((length - written) > 0x40000000u ? 0x40000000u : (length - written));
            DWORD put = 0;
            if (!WriteFile(handle, body + written, chunk, &put, NULL) || put == 0) { result = -4; break; }
            written += put;
        }
    }
    if (result == 0 && written != length) result = -4;
    if (result == 0 && !FlushFileBuffers(handle)) result = -4;
    CloseHandle(handle);
    if (result != 0) {
        // We created this name (CREATE_NEW); removing our own incomplete file is safe.
        DeleteFileW(wide);
    }
    free(wide);
    return result;
}

// Start listening. Returns 0 on success, or a negative named code.
// 与 macOS 一致：已在监听返回 0；绝不复用其他实例的会合文件。
int32_t pharos_agent_listen(const char *socketPath) {
    if (gListenSocket != INVALID_SOCKET) return 0;
    if (!socketPath || socketPath[0] == '\0') return -1;
    if (ensure_wsa() != 0) return -3;
    WCHAR *wide = agent_path_utf8(socketPath);
    if (!wide) return -1;
    // Parent must be a real, non-reparse directory. The caller creates it private.
    WCHAR parent[MAX_PATH];
    wcsncpy(parent, wide, MAX_PATH - 1);
    parent[MAX_PATH - 1] = 0;
    WCHAR *slash = wcsrchr(parent, L'\\');
    WCHAR *forward = wcsrchr(parent, L'/');
    if (!slash || (forward && forward > slash)) { slash = forward; }
    if (!slash) { free(wide); return -1; }
    *slash = 0;
    if (agent_reject_reparse_directory(parent) != 0) { free(wide); return -1; }
    // Never replace another instance's rendezvous file.
    DWORD attrs = GetFileAttributesW(wide);
    if (attrs != INVALID_FILE_ATTRIBUTES) { free(wide); return -5; }
    SOCKET fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (fd == INVALID_SOCKET) { free(wide); return -3; }
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    addr.sin_port = 0; // 本地回环 + 系统分配端口，不暴露到外部网络。
    if (bind(fd, (const struct sockaddr *)&addr, sizeof(addr)) != 0) {
        closesocket(fd); free(wide); return -4;
    }
    if (listen(fd, 8) != 0) {
        closesocket(fd); free(wide); return -5;
    }
    socklen_t nameLen = (socklen_t)sizeof(addr);
    if (getsockname(fd, (struct sockaddr *)&addr, &nameLen) != 0) {
        closesocket(fd); free(wide); return -4;
    }
    char rendezvous[64];
    _snprintf(rendezvous, sizeof(rendezvous), "127.0.0.1:%u", (unsigned)ntohs(addr.sin_port));
    HANDLE handle = CreateFileW(wide,
        GENERIC_WRITE | FILE_READ_ATTRIBUTES | READ_CONTROL | WRITE_DAC | WRITE_OWNER,
        0u, NULL, CREATE_NEW, FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    DWORD error = GetLastError();
    if (handle == INVALID_HANDLE_VALUE) {
        closesocket(fd); free(wide);
        return (error == ERROR_FILE_EXISTS || error == ERROR_ALREADY_EXISTS) ? -5 : -6;
    }
    int result = 0;
    if (agent_dacl_handle(handle) != 0) result = -6;
    size_t bodyLen = strlen(rendezvous);
    DWORD wrote = 0;
    if (result == 0 && (!WriteFile(handle, rendezvous, (DWORD)bodyLen, &wrote, NULL) || wrote != bodyLen)) result = -6;
    if (result == 0 && !FlushFileBuffers(handle)) result = -6;
    BY_HANDLE_FILE_INFORMATION info;
    if (result == 0 && GetFileInformationByHandle(handle, &info)) {
        gRendezvousVolume = (uint64_t)info.dwVolumeSerialNumber;
        gRendezvousFileId = ((uint64_t)info.nFileIndexHigh << 32) | (uint64_t)info.nFileIndexLow;
    } else if (result == 0) {
        result = -6;
    }
    CloseHandle(handle);
    if (result != 0) {
        DeleteFileW(wide);
        closesocket(fd); free(wide);
        return result;
    }
    u_long nonBlock = 1;
    if (ioctlsocket(fd, FIONBIO, &nonBlock) != 0) {
        DeleteFileW(wide);
        closesocket(fd); free(wide);
        return -3;
    }
    gListenSocket = fd;
    strncpy(gRendezvousPath, socketPath, sizeof(gRendezvousPath) - 1);
    gRendezvousPath[sizeof(gRendezvousPath) - 1] = '\0';
    gRendezvousOwned = 1;
    free(wide);
    return 0;
}

// Delete a path only when it is still the same file object we recorded.
// Uses a handle-relative disposition so a path swap cannot redirect the delete.
int32_t pharos_agent_unlink_if_identity(const char *path, uint64_t volume, uint64_t fileId) {
    WCHAR *wide = agent_path_utf8(path);
    if (!wide) return -1;
    HANDLE handle = CreateFileW(wide, DELETE | FILE_READ_ATTRIBUTES,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING,
        FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    if (handle == INVALID_HANDLE_VALUE) { free(wide); return -2; }
    BY_HANDLE_FILE_INFORMATION info;
    int result = -2;
    if (GetFileInformationByHandle(handle, &info) &&
        (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) == 0u) {
        unsigned long long id = ((unsigned long long)info.nFileIndexHigh << 32)
            | (unsigned long long)info.nFileIndexLow;
        if ((uint64_t)info.dwVolumeSerialNumber == volume && (uint64_t)id == fileId) {
            FILE_DISPOSITION_INFO disposition;
            disposition.DeleteFile = TRUE;
            result = SetFileInformationByHandle(handle, FileDispositionInfo, &disposition,
                sizeof(disposition)) ? 0 : -3;
        }
    }
    CloseHandle(handle);
    free(wide);
    return result;
}

void pharos_agent_stop(void) {
    close_client();
    if (gListenSocket != INVALID_SOCKET) {
        closesocket(gListenSocket);
        gListenSocket = INVALID_SOCKET;
    }
    // 只删除本实例创建且对象 ID 仍一致的那一份会合文件。
    if (gRendezvousPath[0] != '\0') {
        if (gRendezvousOwned && gRendezvousFileId != 0ull) {
            (void)pharos_agent_unlink_if_identity(gRendezvousPath, gRendezvousVolume, gRendezvousFileId);
        }
        gRendezvousPath[0] = '\0';
        gRendezvousOwned = 0;
        gRendezvousVolume = 0;
        gRendezvousFileId = 0;
    }
}

// 仅删除“普通文件 + 属主是本人”的路径。保留给调用方清理 manifest 等
// 非会合材料；会合文件使用对象 ID 版本。
int pharos_agent_unlink_private_file(const char *path) {
    if (!path) return -1;
    WCHAR *wide = agent_path_utf8(path);
    if (!wide) return -2;
    DWORD attrs = GetFileAttributesW(wide);
    if (attrs == INVALID_FILE_ATTRIBUTES || (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0u ||
        (attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0u) { free(wide); return -2; }
    HANDLE token = NULL;
    if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) { free(wide); return -2; }
    DWORD sidLen = 0;
    GetTokenInformation(token, TokenUser, NULL, 0, &sidLen);
    int result = -2;
    if (GetLastError() == ERROR_INSUFFICIENT_BUFFER && sidLen > 0) {
        TOKEN_USER *user = (TOKEN_USER *)malloc(sidLen);
        if (user && GetTokenInformation(token, TokenUser, user, sidLen, &sidLen)) {
            PSECURITY_DESCRIPTOR descriptor = NULL;
            PSID owner = NULL;
            if (GetNamedSecurityInfoW(wide, SE_FILE_OBJECT, OWNER_SECURITY_INFORMATION,
                    &owner, NULL, NULL, NULL, &descriptor) == ERROR_SUCCESS) {
                if (owner && EqualSid(owner, user->User.Sid)) result = 0;
                LocalFree(descriptor);
            }
        }
        free(user);
    }
    CloseHandle(token);
    if (result != 0) { free(wide); return -2; }
    int deleted = DeleteFileW(wide) ? 0 : -3;
    free(wide);
    return deleted;
}

// Accept one pending connection (non-blocking).
int32_t pharos_agent_accept(void) {
    if (gListenSocket == INVALID_SOCKET) return -1;
    // Preserve this connection until its request/reply and EOF are retired.
    if (gClientSocket != INVALID_SOCKET) return 0;
    SOCKET fd = accept(gListenSocket, NULL, NULL);
    if (fd == INVALID_SOCKET) {
        int err = WSAGetLastError();
        return (err == WSAEWOULDBLOCK) ? 0 : -2;
    }
    u_long nonBlock = 1;
    ioctlsocket(fd, FIONBIO, &nonBlock);
    close_client();
    gClientSocket = fd;
    gRequestLength = 0;
    gClientDeadline = GetTickCount64() + PHAROS_AGENT_IDLE_TIMEOUT_MS;
    ++gRpcGeneration; gRpcId = gRpcOffset = gRpcCount = -1; memcpy(gRpcOp, "pending", 8);
    rpc_boundary("accepted", 1, 0, 0);
    return 1;
}

// Read whatever is available into the request buffer.
// Returns 1 when a complete line is ready, 0 when nothing is ready, -1 when the
// client left or a bounded refusal retired the connection. A line that was
// already buffered by an earlier recv is reported BEFORE new bytes are read, so
// two requests in one send become two replies across turns (no lost line).
int32_t pharos_agent_poll(void) {
    if (gClientSocket == INVALID_SOCKET) return 0;
    if (gClientDeadline != 0ull && GetTickCount64() > gClientDeadline) {
        rpc_boundary("idle_timeout", -1, 0, gReplySent);
        close_client();
        return -1;
    }
    if (memchr(gRequest, '\n', gRequestLength) != NULL) {
        gClientDeadline = GetTickCount64() + PHAROS_AGENT_IDLE_TIMEOUT_MS;
        gRpcId = gRpcOffset = gRpcCount = -1; memcpy(gRpcOp, "pending", 8);
        rpc_boundary("line_buffered", 1, 0, gReplySent);
        return 1;
    }
    char chunk[4096];
    int got = recv(gClientSocket, chunk, (int)sizeof(chunk), 0);
    if (got == 0) {
        rpc_boundary("recv_eof", 0, 0, gReplySent);
        close_client();
        return -1;
    }
    if (got < 0) {
        int err = WSAGetLastError();
        if (err == WSAEWOULDBLOCK) return 0;
        rpc_boundary("recv_error", got, err, gReplySent);
        close_client();
        return -1;
    }
    for (int i = 0; i < got; i++) {
        if (gRequestLength + 1 < PHAROS_AGENT_MAX_REQUEST) {
            gRequest[gRequestLength++] = chunk[i];
        } else {
            // Bounded line: refuse this client instead of silently truncating a
            // request into a shorter, still-plausible JSON document.
            rpc_boundary("line_too_long", -1, 0, gReplySent);
            close_client();
            return -1;
        }
    }
    gRequest[gRequestLength] = '\0';
    gClientDeadline = GetTickCount64() + PHAROS_AGENT_IDLE_TIMEOUT_MS;
    if (memchr(gRequest, '\n', gRequestLength) != NULL) {
        gRpcId = gRpcOffset = gRpcCount = -1; memcpy(gRpcOp, "pending", 8);
        rpc_boundary("line_complete", got, 0, gReplySent); return 1;
    }
    rpc_boundary("recv_partial", got, 0, gReplySent);
    return 0;
}

// The CURRENT line only. The buffer itself is left untouched so clear_request
// can consume exactly the bytes this string represents.
const char *pharos_agent_request(void) {
    size_t length = 0;
    while (length < gRequestLength && gRequest[length] != '\n') length++;
    if (length > 0 && gRequest[length - 1] == '\r') length--;
    if (length >= sizeof(gRequestLine)) length = sizeof(gRequestLine) - 1;
    memcpy(gRequestLine, gRequest, length);
    gRequestLine[length] = '\0';
    return gRequestLine;
}

// Consume exactly one line (through its newline) and shift the remainder left.
// A sticky buffer that held two requests therefore keeps the second one intact.
void pharos_agent_clear_request(void) {
    size_t consumed = 0;
    while (consumed < gRequestLength && gRequest[consumed] != '\n') consumed++;
    if (consumed < gRequestLength) consumed++; // include the newline
    if (consumed >= gRequestLength) {
        gRequestLength = 0;
    } else {
        memmove(gRequest, gRequest + consumed, gRequestLength - consumed);
        gRequestLength -= consumed;
    }
    gRequest[gRequestLength] = '\0';
    gRequestLine[0] = '\0';
}

// Stage a reply. Sent lazily so a caller can stage once and let the frame loop flush it.
int32_t pharos_agent_reply(const char *payload) {
    if (!payload) return -1;
    size_t length = strlen(payload);
    if (length + 2 >= PHAROS_AGENT_MAX_REPLY) return -2;
    memcpy(gReply, payload, length);
    gReply[length] = '\n';
    gReplyLength = length + 1;
    gReplySent = 0;
    rpc_boundary("reply_staged", 0, 0, 0);
    return 0;
}

// Flush the staged reply. Returns 1 when fully sent, 0 when more remains, -1 on a dead client.
int32_t pharos_agent_flush(void) {
    if (gClientSocket == INVALID_SOCKET || gReplyLength == 0) return 1;
    int want = (int)(gReplyLength - gReplySent);
    size_t before = gReplySent;
    rpc_boundary("send_begin", want, 0, before);
    int put = send(gClientSocket, gReply + gReplySent, want, 0);
    if (put < 0) {
        int err = WSAGetLastError();
        rpc_boundary("send_result", put, err, before);
        if (err == WSAEWOULDBLOCK) return 0;
        rpc_boundary("send_close", put, err, before);
        close_client();
        return -1;
    }
    gReplySent += (size_t)put;
    rpc_boundary("send_result", put, 0, before);
    if (gReplySent >= gReplyLength) {
        rpc_boundary("line_sent", 1, 0, before);
        gReplyLength = 0;
        gReplySent = 0;
        return 1;
    }
    return 0;
}

// Use the framework's QPC conversion so input, owner and accepted observations
// share exactly the same unit and origin. This is an existing private bridge.
extern uint64_t cjgui_internal_renderer_owner_clock_ns(void);
int64_t pharos_monotonic_ns(void) {
    uint64_t ns = cjgui_internal_renderer_owner_clock_ns();
    return ns != 0u && ns <= INT64_MAX ? (int64_t)ns : -1;
}

int32_t pharos_process_id(void) {
    return (int32_t)GetCurrentProcessId();
}

// 当前进程工作集字节数，失败返回 -1（调用方按原有日志分支处理）。
int64_t pharos_process_rss_bytes() {
    PROCESS_MEMORY_COUNTERS counters;
    memset(&counters, 0, sizeof(counters));
    counters.cb = sizeof(counters);
    if (!GetProcessMemoryInfo(GetCurrentProcess(), &counters, sizeof(counters))) return -1;
    return (int64_t)counters.WorkingSetSize;
}

// 终止本机指定进程（仅支持 SIGKILL 语义即 sig == 9）：调用方用它回收
// 写有 pid 文件的辅助进程。其他信号返回具名拒绝。
int32_t kill(int32_t pid, int32_t sig) {
    if (pid <= 0) return -1;
    if (sig != 9) return -4;
    HANDLE process = OpenProcess(PROCESS_TERMINATE | PROCESS_QUERY_LIMITED_INFORMATION,
        FALSE, (DWORD)pid);
    if (!process) return -2;
    DWORD exitCode = 0;
    int32_t result = -3;
    if (GetExitCodeProcess(process, &exitCode) && exitCode == STILL_ACTIVE) {
        result = TerminateProcess(process, 1) ? 0 : -3;
    } else {
        result = -3; // 进程已不存在或不可查询，调用方按失败处理。
    }
    CloseHandle(process);
    return result;
}

// 当前前台窗口是否属于本进程（对应 IME 探针的 active 判定）：
// *outActive 置 1/0，返回 0；无前台窗口概念时不谎报。
int32_t pharos_activate_for_input(int32_t *outActive) {
    if (!outActive) return -1;
    HWND foreground = GetForegroundWindow();
    DWORD foregroundPid = 0;
    if (foreground) GetWindowThreadProcessId(foreground, &foregroundPid);
    *outActive = (foreground && foregroundPid == GetCurrentProcessId()) ? 1 : 0;
    return 0;
}

typedef struct {
    DWORD pid;
    int dark;
    int touched;
} PharosDarkModeClosure;

// 标题栏深色（对应 macOS 的 set_dark_appearance）：遍历本进程可见顶层窗口
// 设置沉浸式深色，至少命中一个返回 0，否则返回具名拒绝。
static BOOL CALLBACK apply_dark_mode(HWND window, LPARAM param) {
    PharosDarkModeClosure *closure = (PharosDarkModeClosure *)param;
    DWORD windowPid = 0;
    GetWindowThreadProcessId(window, &windowPid);
    if (windowPid != closure->pid) return TRUE;
    if (!IsWindowVisible(window)) return TRUE;
    BOOL useDark = closure->dark ? TRUE : FALSE;
    if (SUCCEEDED(DwmSetWindowAttribute(window, 20 /*DWMWA_USE_IMMERSIVE_DARK_MODE*/,
            &useDark, sizeof(useDark)))) {
        closure->touched++;
    }
    return TRUE;
}

int32_t pharos_set_dark_appearance(int32_t dark) {
    PharosDarkModeClosure closure;
    closure.pid = GetCurrentProcessId();
    closure.dark = dark ? 1 : 0;
    closure.touched = 0;
    EnumWindows(apply_dark_mode, (LPARAM)&closure);
    return closure.touched > 0 ? 0 : PHAROS_WIN_UNSUPPORTED;
}

// 以下为 macOS 专属诊断/自动化辅助在 Windows 的具名拒绝。
// 它们只在 macOS 探针模式（PHAROS_IME_*/PHAROS_POST_*/realFlowStage 等）
// 被调用，正常写作链不经过；返回负数让调用方日志如实记录未支持，
// 不伪装成已执行。Windows 的真实输入验收走驱动侧 SendInput。

void pharos_activate_window(void) {
    // macOS 的 NSApp activate 在 Windows 由正常启动路径完成，此处无对应操作。
}

void pharos_first_responder(void) {
    // macOS 响应链日志在 Windows 无对应物；等价信息见 runner 日志。
}

void pharos_input_proxy_state(void) {
    // macOS 输入代理状态日志在 Windows 无对应物；等价信息见 runner 日志。
}

void pharos_current_input_source(char *buffer, int32_t length) {
    (void)buffer;
    (void)length;
    // 零调用点的诊断声明，保留符号以通过链接；无对应物。
}

int32_t pharos_accessibility_trusted(void) {
    return 0; // Windows 无 AX 信任模型，此路径按“未授权”如实回答。
}

int32_t pharos_install_key_monitor(void) {
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_select_input_source(const char *sourceId) {
    (void)sourceId;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_post_keycode_cg(int32_t keyCode, int32_t down) {
    (void)keyCode;
    (void)down;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_post_keypress_cg(int32_t keyCode) {
    (void)keyCode;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_post_keypress_cg_shift(int32_t keyCode, int32_t shift) {
    (void)keyCode;
    (void)shift;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_post_click(double x, double y) {
    (void)x;
    (void)y;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_post_drag(double x1, double y1, double x2, double y2) {
    (void)x1;
    (void)y1;
    (void)x2;
    (void)y2;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_post_key(int32_t keyCode) {
    (void)keyCode;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_post_key_window(int32_t keyCode, int32_t flags, char character) {
    (void)keyCode;
    (void)flags;
    (void)character;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_post_scroll(double x, double y, int32_t ticks) {
    (void)x;
    (void)y;
    (void)ticks;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_post_scroll_number(double x, double y, int32_t ticks, int32_t requestedWindow) {
    (void)x;
    (void)y;
    (void)ticks;
    (void)requestedWindow;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_capture_window_png(const char *path) {
    (void)path;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_capture_window_png_number(const char *path, int32_t requestedWindow) {
    (void)path;
    (void)requestedWindow;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_probe_compose_marked(const char *text) {
    (void)text;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_probe_compose_commit(const char *text) {
    (void)text;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_probe_declare_input_caret(double x, double y, double width, double height) {
    (void)x;
    (void)y;
    (void)width;
    (void)height;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_probe_first_rect(int32_t location, int32_t length) {
    (void)location;
    (void)length;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_probe_input_state(void) {
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_export_pdf_start(const char *htmlPath, const char *pdfPath) {
    (void)htmlPath;
    (void)pdfPath;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_export_pdf_poll(void) {
    return PHAROS_WIN_UNSUPPORTED;
}

double pharos_export_pdf_bytes(void) {
    return 0.0;
}

// Three parameters to match the Cangjie declaration in pharos_native_probes.cj
// (inPath, htmlPath, headings). The old two-parameter stub was an ABI arity
// mismatch waiting for the first Windows caller.
int32_t pharos_pdf_finish_with_outline(const char *inPath, const char *htmlPath, const char *headings) {
    (void)inPath;
    (void)htmlPath;
    (void)headings;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_rasterize_svg_start(const char *svgPath, const char *pngPath, int32_t widthPoints) {
    (void)svgPath;
    (void)pngPath;
    (void)widthPoints;
    return PHAROS_WIN_UNSUPPORTED;
}

int32_t pharos_rasterize_svg_done(void) {
    return PHAROS_WIN_UNSUPPORTED;
}

const char *pharos_rasterize_svg_state(void) {
    return kUnsupported;
}

int32_t pharos_rasterize_svg_pixels(int32_t *width, int32_t *height) {
    if (width) *width = 0;
    if (height) *height = 0;
    return PHAROS_WIN_UNSUPPORTED;
}
