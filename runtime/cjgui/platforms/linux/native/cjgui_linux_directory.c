#define _POSIX_C_SOURCE 200809L
#include "cjgui_linux_directory.h"
#include <dbus/dbus.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define PORTAL "org.freedesktop.portal.Desktop"
#define PORTAL_PATH "/org/freedesktop/portal/desktop"
#define CHOOSER "org.freedesktop.portal.FileChooser"
#define REQUEST "org.freedesktop.portal.Request"
#define METHOD_TIMEOUT_MS 10000

typedef struct DirectoryRequest {
    DBusConnection *bus;
    CjguiLinuxDirectoryWait wait;
    void *context;
    char owner[256];
    char path[512];
    char observed_owner[256];
    int owner_observed;
    DBusMessage *response;
    int owner_lost;
    int interrupted;
} DirectoryRequest;

static int64_t milliseconds(void) {
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t) != 0) return 0;
    return (int64_t)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

static DBusHandlerResult filter(DBusConnection *bus, DBusMessage *message, void *data) {
    (void)bus;
    DirectoryRequest *req = data;
    if (dbus_message_is_signal(message, DBUS_INTERFACE_DBUS, "NameOwnerChanged")) {
        const char *name = NULL, *old_owner = NULL, *new_owner = NULL;
        const char *sender = dbus_message_get_sender(message);
        if (sender && strcmp(sender, DBUS_SERVICE_DBUS) == 0 &&
            dbus_message_get_args(message, NULL, DBUS_TYPE_STRING, &name,
                DBUS_TYPE_STRING, &old_owner, DBUS_TYPE_STRING, &new_owner, DBUS_TYPE_INVALID) &&
            strcmp(name, PORTAL) == 0) {
            if (strlen(new_owner) >= sizeof(req->observed_owner)) req->owner_lost = 1;
            else { strcpy(req->observed_owner, new_owner); req->owner_observed = 1; }
            if (req->owner[0] && strcmp(new_owner, req->owner) != 0) req->owner_lost = 1;
        }
    } else if (req->owner[0] && req->path[0] &&
               dbus_message_is_signal(message, REQUEST, "Response") &&
               dbus_message_has_path(message, req->path)) {
        const char *sender = dbus_message_get_sender(message);
        if (sender && strcmp(sender, req->owner) == 0 && req->response == NULL)
            req->response = dbus_message_ref(message);
    }
    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
}

// Drive the private connection without a synchronous flush or method wait.
// All input, output and parent-window interruption share the owner's poll.
static int drive(DirectoryRequest *req, int timeout) {
    int fd = -1;
    if (!dbus_connection_get_is_connected(req->bus) ||
        !dbus_connection_get_unix_fd(req->bus, &fd)) return 0;
    if (req->wait(req->context, fd, dbus_connection_has_messages_to_send(req->bus), timeout) < 0) {
        req->interrupted = 1; return 0;
    }
    if (!dbus_connection_read_write(req->bus, 0)) return 0;
    while (dbus_connection_dispatch(req->bus) == DBUS_DISPATCH_DATA_REMAINS) { }
    return dbus_connection_get_is_connected(req->bus) && !req->owner_lost;
}

static DBusMessage *call(DirectoryRequest *req, DBusMessage *message) {
    if (!message) return NULL;
    DBusPendingCall *pending = NULL;
    dbus_bool_t queued = dbus_connection_send_with_reply(req->bus, message, &pending, METHOD_TIMEOUT_MS);
    dbus_message_unref(message);
    if (!queued || !pending) return NULL;
    int64_t deadline = milliseconds() + METHOD_TIMEOUT_MS;
    while (!dbus_pending_call_get_completed(pending)) {
        int64_t remain = deadline - milliseconds();
        if (remain <= 0 || !drive(req, (int)remain)) {
            dbus_pending_call_cancel(pending); dbus_pending_call_unref(pending); return NULL;
        }
    }
    DBusMessage *reply = dbus_pending_call_steal_reply(pending);
    dbus_pending_call_unref(pending);
    if (!reply || dbus_message_get_type(reply) != DBUS_MESSAGE_TYPE_METHOD_RETURN) {
        if (reply) dbus_message_unref(reply);
        return NULL;
    }
    return reply;
}

// Register asynchronously too: dbus_bus_get_private() performs a blocking
// Hello round trip that would otherwise hide a parent close from the owner.
static int register_bus(DirectoryRequest *req) {
    DBusMessage *msg = dbus_message_new_method_call(DBUS_SERVICE_DBUS, DBUS_PATH_DBUS,
        DBUS_INTERFACE_DBUS, "Hello");
    DBusMessage *reply = call(req, msg);
    if (!reply) return 0;
    const char *unique = NULL;
    int valid = dbus_message_get_args(reply, NULL, DBUS_TYPE_STRING, &unique, DBUS_TYPE_INVALID) &&
                unique && unique[0] == ':' && dbus_bus_set_unique_name(req->bus, unique);
    dbus_message_unref(reply);
    return valid;
}

static int match_rule(DirectoryRequest *req, const char *rule) {
    DBusMessage *msg = dbus_message_new_method_call(DBUS_SERVICE_DBUS, DBUS_PATH_DBUS,
        DBUS_INTERFACE_DBUS, "AddMatch");
    if (!msg) return 0;
    if (!dbus_message_append_args(msg, DBUS_TYPE_STRING, &rule, DBUS_TYPE_INVALID)) {
        dbus_message_unref(msg); return 0;
    }
    DBusMessage *reply = call(req, msg);
    if (!reply) return 0;
    dbus_message_unref(reply); return 1;
}

static int activate_and_lock_owner(DirectoryRequest *req) {
    DBusMessage *msg = dbus_message_new_method_call(DBUS_SERVICE_DBUS, DBUS_PATH_DBUS,
        DBUS_INTERFACE_DBUS, "StartServiceByName");
    const char *name = PORTAL; dbus_uint32_t flags = 0;
    if (!msg || !dbus_message_append_args(msg, DBUS_TYPE_STRING, &name,
            DBUS_TYPE_UINT32, &flags, DBUS_TYPE_INVALID)) {
        if (msg) dbus_message_unref(msg);
        return 0;
    }
    DBusMessage *reply = call(req, msg);
    if (!reply) return 0;
    dbus_message_unref(reply);
    msg = dbus_message_new_method_call(DBUS_SERVICE_DBUS, DBUS_PATH_DBUS,
        DBUS_INTERFACE_DBUS, "GetNameOwner");
    if (!msg || !dbus_message_append_args(msg, DBUS_TYPE_STRING, &name, DBUS_TYPE_INVALID)) {
        if (msg) dbus_message_unref(msg);
        return 0;
    }
    reply = call(req, msg);
    if (!reply) return 0;
    const char *owner = NULL;
    int valid = dbus_message_get_args(reply, NULL, DBUS_TYPE_STRING, &owner, DBUS_TYPE_INVALID) &&
                owner && owner[0] == ':' && strlen(owner) < sizeof(req->owner);
    if (valid) {
        strcpy(req->owner, owner);
        if (req->owner_observed && strcmp(req->observed_owner, req->owner) != 0) valid = 0;
    }
    dbus_message_unref(reply);
    return valid;
}

static int chooser_version(DirectoryRequest *req) {
    DBusMessage *msg = dbus_message_new_method_call(req->owner, PORTAL_PATH,
        DBUS_INTERFACE_PROPERTIES, "Get");
    const char *interface = CHOOSER, *property = "version";
    if (!msg || !dbus_message_append_args(msg, DBUS_TYPE_STRING, &interface,
            DBUS_TYPE_STRING, &property, DBUS_TYPE_INVALID)) {
        if (msg) dbus_message_unref(msg);
        return 0;
    }
    DBusMessage *reply = call(req, msg);
    if (!reply) return 0;
    DBusMessageIter it, variant;
    dbus_uint32_t version = 0;
    int valid = dbus_message_has_signature(reply, "v") && dbus_message_iter_init(reply, &it) &&
                dbus_message_iter_get_arg_type(&it) == DBUS_TYPE_VARIANT;
    if (valid) {
        dbus_message_iter_recurse(&it, &variant);
        valid = dbus_message_iter_get_arg_type(&variant) == DBUS_TYPE_UINT32;
        if (valid) dbus_message_iter_get_basic(&variant, &version);
    }
    dbus_message_unref(reply);
    return valid && version >= 3u;
}

static int append_option(DBusMessageIter *array, const char *key, int type, const void *value) {
    DBusMessageIter entry, variant;
    const char *signature = type == DBUS_TYPE_STRING ? "s" : "b";
    return dbus_message_iter_open_container(array, DBUS_TYPE_DICT_ENTRY, NULL, &entry) &&
        dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &key) &&
        dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, signature, &variant) &&
        dbus_message_iter_append_basic(&variant, type, value) &&
        dbus_message_iter_close_container(&entry, &variant) &&
        dbus_message_iter_close_container(array, &entry);
}

static int token_and_path(DirectoryRequest *req, char *token, size_t token_cap) {
    unsigned char random[16];
    int fd = open("/dev/urandom", O_RDONLY | O_CLOEXEC);
    if (fd < 0) return 0;
    size_t off = 0;
    while (off < sizeof(random)) {
        ssize_t n = read(fd, random + off, sizeof(random) - off);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) { close(fd); return 0; }
        off += (size_t)n;
    }
    close(fd);
    if (token_cap < 39) return 0;
    memcpy(token, "cjgui_", 6);
    for (size_t i = 0; i < sizeof(random); ++i)
        snprintf(token + 6 + i * 2, token_cap - 6 - i * 2, "%02x", random[i]);
    const char *unique = dbus_bus_get_unique_name(req->bus);
    if (!unique || unique[0] != ':' || strlen(unique) >= 200) return 0;
    char sender[200];
    size_t i = 0;
    for (const char *p = unique + 1; *p; ++p) sender[i++] = *p == '.' ? '_' : *p;
    sender[i] = '\0';
    int n = snprintf(req->path, sizeof(req->path), PORTAL_PATH "/request/%s/%s", sender, token);
    return n > 0 && (size_t)n < sizeof(req->path) && dbus_validate_path(req->path, NULL);
}

static int start_request(DirectoryRequest *req, unsigned long xid, const char *token) {
    DBusMessage *msg = dbus_message_new_method_call(req->owner, PORTAL_PATH, CHOOSER, "OpenFile");
    if (!msg) return 0;
    char parent[40]; snprintf(parent, sizeof(parent), "x11:%lx", xid);
    const char *parent_ptr = parent, *title = "选择目录";
    dbus_bool_t yes = TRUE, no = FALSE;
    DBusMessageIter root, options;
    dbus_message_iter_init_append(msg, &root);
    int ok = dbus_message_iter_append_basic(&root, DBUS_TYPE_STRING, &parent_ptr) &&
        dbus_message_iter_append_basic(&root, DBUS_TYPE_STRING, &title) &&
        dbus_message_iter_open_container(&root, DBUS_TYPE_ARRAY, "{sv}", &options) &&
        append_option(&options, "handle_token", DBUS_TYPE_STRING, &token) &&
        append_option(&options, "directory", DBUS_TYPE_BOOLEAN, &yes) &&
        append_option(&options, "modal", DBUS_TYPE_BOOLEAN, &yes) &&
        append_option(&options, "multiple", DBUS_TYPE_BOOLEAN, &no) &&
        dbus_message_iter_close_container(&root, &options);
    if (!ok) { dbus_message_unref(msg); return 0; }
    DBusMessage *reply = call(req, msg);
    if (!reply) return 0;
    const char *handle = NULL;
    ok = dbus_message_get_args(reply, NULL, DBUS_TYPE_OBJECT_PATH, &handle, DBUS_TYPE_INVALID) &&
         handle && strcmp(handle, req->path) == 0;
    dbus_message_unref(reply); return ok;
}

static int hex(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static int decode_uri(const char *uri, char *out, uint32_t capacity) {
    if (!uri || strncmp(uri, "file://", 7) != 0) return 0;
    const char *p = uri + 7;
    if (*p != '/') {
        if (strncmp(p, "localhost/", 10) != 0) return 0;
        p += 9;
    }
    size_t used = 0;
    while (*p) {
        unsigned char c = (unsigned char)*p++;
        if (c == '?' || c == '#') return 0;
        if (c == '%') {
            if (!p[0] || !p[1]) return 0;
            int hi = hex(p[0]), lo = hex(p[1]);
            if (hi < 0 || lo < 0) return 0;
            c = (unsigned char)((hi << 4) | lo); p += 2;
        }
        if (!c || used + 1u >= capacity) return 0;
        out[used++] = (char)c;
    }
    if (!used || out[0] != '/') return 0;
    out[used] = '\0';
    struct stat st;
    return dbus_validate_utf8(out, NULL) && stat(out, &st) == 0 && S_ISDIR(st.st_mode);
}

static CjguiLinuxDirectoryResult parse_response(DBusMessage *msg, char *path, uint32_t capacity) {
    if (!dbus_message_has_signature(msg, "ua{sv}")) return CJGUI_LINUX_DIRECTORY_FAILED;
    DBusMessageIter root, entries;
    if (!dbus_message_iter_init(msg, &root)) return CJGUI_LINUX_DIRECTORY_FAILED;
    dbus_uint32_t code = 0;
    dbus_message_iter_get_basic(&root, &code);
    if (code == 1) return CJGUI_LINUX_DIRECTORY_CANCELLED;
    if (code != 0 || !dbus_message_iter_next(&root)) return CJGUI_LINUX_DIRECTORY_FAILED;
    dbus_message_iter_recurse(&root, &entries);
    int found = 0, valid = 0;
    while (dbus_message_iter_get_arg_type(&entries) == DBUS_TYPE_DICT_ENTRY) {
        DBusMessageIter entry, variant, values;
        const char *key = NULL;
        dbus_message_iter_recurse(&entries, &entry);
        dbus_message_iter_get_basic(&entry, &key);
        if (!dbus_message_iter_next(&entry)) return CJGUI_LINUX_DIRECTORY_FAILED;
        if (key && strcmp(key, "uris") == 0) {
            if (found++) return CJGUI_LINUX_DIRECTORY_FAILED;
            dbus_message_iter_recurse(&entry, &variant);
            if (dbus_message_iter_get_arg_type(&variant) != DBUS_TYPE_ARRAY ||
                dbus_message_iter_get_element_type(&variant) != DBUS_TYPE_STRING) return CJGUI_LINUX_DIRECTORY_FAILED;
            dbus_message_iter_recurse(&variant, &values);
            if (dbus_message_iter_get_arg_type(&values) != DBUS_TYPE_STRING) return CJGUI_LINUX_DIRECTORY_FAILED;
            const char *uri = NULL;
            dbus_message_iter_get_basic(&values, &uri);
            valid = decode_uri(uri, path, capacity);
            if (dbus_message_iter_next(&values)) return CJGUI_LINUX_DIRECTORY_FAILED;
        }
        dbus_message_iter_next(&entries);
    }
    return found && valid ? CJGUI_LINUX_DIRECTORY_SELECTED : CJGUI_LINUX_DIRECTORY_FAILED;
}

// Close is no-reply by protocol. Give its small message a bounded opportunity
// to leave, even when the parent callback has already reported closure.
static void close_request(DirectoryRequest *req) {
    if (!req->path[0] || !req->owner[0] || !dbus_connection_get_is_connected(req->bus)) return;
    DBusMessage *msg = dbus_message_new_method_call(req->owner, req->path, REQUEST, "Close");
    if (!msg) return;
    dbus_message_set_no_reply(msg, TRUE);
    (void)dbus_connection_send(req->bus, msg, NULL);
    dbus_message_unref(msg);
    int fd = -1; int64_t deadline = milliseconds() + 250;
    while (dbus_connection_has_messages_to_send(req->bus) && milliseconds() < deadline &&
           dbus_connection_get_unix_fd(req->bus, &fd)) {
        struct pollfd p = { fd, POLLOUT, 0 };
        int timeout = (int)(deadline - milliseconds());
        if (timeout <= 0 || poll(&p, 1, timeout) <= 0) break;
        if (!dbus_connection_read_write(req->bus, 0)) break;
    }
}

CjguiLinuxDirectoryResult cjgui_linux_directory_choose(unsigned long parent_xid,
    char *out_path, uint32_t capacity, CjguiLinuxDirectoryWait wait, void *context) {
    if (out_path && capacity) out_path[0] = '\0';
    if (!out_path || capacity < 2u || !wait || !parent_xid) return CJGUI_LINUX_DIRECTORY_FAILED;
    const char *address = getenv("DBUS_SESSION_BUS_ADDRESS");
    if (!address || !address[0]) return CJGUI_LINUX_DIRECTORY_FAILED;
    DBusError error; dbus_error_init(&error);
    DBusConnection *bus = dbus_connection_open_private(address, &error);
    if (!bus) { dbus_error_free(&error); return CJGUI_LINUX_DIRECTORY_FAILED; }
    dbus_connection_set_exit_on_disconnect(bus, FALSE);
    DirectoryRequest req = {0}; req.bus = bus; req.wait = wait; req.context = context;
    CjguiLinuxDirectoryResult result = CJGUI_LINUX_DIRECTORY_FAILED;
    int request_sent = 0, filter_installed = 0;
    char token[48], rule[1024];
    // Linux path resolution is limited to PATH_MAX bytes, independent of a
    // caller's possibly much larger output capacity.
    uint32_t candidate_capacity = capacity < 4096u ? capacity : 4096u;
    char *candidate = calloc(candidate_capacity, 1);
    if (!candidate) goto done;
    filter_installed = dbus_connection_add_filter(bus, filter, &req, NULL);
    if (!filter_installed || !register_bus(&req) || !match_rule(&req, "type='signal',sender='org.freedesktop.DBus',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0='" PORTAL "'") ||
        !activate_and_lock_owner(&req) || !chooser_version(&req) || !token_and_path(&req, token, sizeof(token))) goto done;
    int n = snprintf(rule, sizeof(rule), "type='signal',sender='%s',interface='%s',member='Response',path='%s'",
                     req.owner, REQUEST, req.path);
    if (n <= 0 || (size_t)n >= sizeof(rule) || !match_rule(&req, rule)) goto done;
    request_sent = 1;
    if (!start_request(&req, parent_xid, token)) goto done;
    while (!req.response && drive(&req, -1)) { }
    if (!req.response || req.owner_lost || req.interrupted) goto done;
    result = parse_response(req.response, candidate, candidate_capacity);
    if (result == CJGUI_LINUX_DIRECTORY_SELECTED) {
        // Drain any already-arrived owner change and parent close before publish.
        if (!drive(&req, 0) || req.owner_lost || req.interrupted) result = CJGUI_LINUX_DIRECTORY_FAILED;
        else memcpy(out_path, candidate, strlen(candidate) + 1);
    }
done:
    if (request_sent && result == CJGUI_LINUX_DIRECTORY_FAILED) close_request(&req);
    if (req.response) dbus_message_unref(req.response);
    if (filter_installed) dbus_connection_remove_filter(bus, filter, &req);
    dbus_connection_close(bus); dbus_connection_unref(bus);
    dbus_error_free(&error); free(candidate);
    return result;
}
