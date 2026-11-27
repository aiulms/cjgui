// Controlled, independent X11 source for the Linux transfer regression.
// Hold SelectionNotify until the driver writes one byte to stdin.
#define _POSIX_C_SOURCE 200809L
#include <X11/Xlib.h>

#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static int x_error;
static int on_x_error(Display *display, XErrorEvent *event) {
    (void)display;
    x_error = event->error_code;
    return 0;
}

static int64_t milliseconds(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (int64_t)now.tv_sec * 1000 + now.tv_nsec / 1000000;
}

static void send_message(Display *display, Window window, Atom message,
                         long a, long b, long c, long d, long e) {
    XEvent event = {0};
    event.xclient.type = ClientMessage;
    event.xclient.window = window;
    event.xclient.message_type = message;
    event.xclient.format = 32;
    event.xclient.data.l[0] = a;
    event.xclient.data.l[1] = b;
    event.xclient.data.l[2] = c;
    event.xclient.data.l[3] = d;
    event.xclient.data.l[4] = e;
    XSendEvent(display, window, False, NoEventMask, &event);
    XFlush(display);
}

static void reply(Display *display, XSelectionRequestEvent *request, Atom format, const char *payload) {
    XEvent response = {0};
    response.xselection.type = SelectionNotify;
    response.xselection.requestor = request->requestor;
    response.xselection.selection = request->selection;
    response.xselection.target = request->target;
    response.xselection.time = request->time;
    response.xselection.property = None;
    if (request->target == format && request->property != None) {
        response.xselection.property = request->property;
        XChangeProperty(display, request->requestor, request->property, format, 8, PropModeReplace,
                        (const unsigned char *)payload, (int)strlen(payload));
    }
    XSendEvent(display, request->requestor, False, NoEventMask, &response);
    XSync(display, False);
    printf("REPLY requestor=0x%lx property=%lu time=%lu bytes=%zu xerror=%d ms=%lld\n",
           request->requestor, response.xselection.property, request->time, strlen(payload),
           x_error, (long long)milliseconds());
}

int main(int argc, char **argv) {
    if (argc != 3 && argc != 6 && argc != 7) return 64;
    setvbuf(stdout, NULL, _IOLBF, 0);
    Display *display = XOpenDisplay(NULL);
    if (display == NULL) return 2;
    XSetErrorHandler(on_x_error);
    Window dest = (Window)strtoul(argv[1], NULL, 0);
    if (argc == 3 && strcmp(argv[2], "close") == 0) {
        Atom protocols = XInternAtom(display, "WM_PROTOCOLS", False);
        send_message(display, dest, protocols, XInternAtom(display, "WM_DELETE_WINDOW", False),
                     CurrentTime, 0, 0, 0);
        XSync(display, False);
        XCloseDisplay(display);
        return x_error ? 1 : 0;
    }
    if (argc < 6) return 64;
    Window source = XCreateSimpleWindow(display, DefaultRootWindow(display), 0, 0, 1, 1, 0, 0, 0);
    Atom selection = XInternAtom(display, "XdndSelection", False);
    Atom enter = XInternAtom(display, "XdndEnter", False);
    Atom position = XInternAtom(display, "XdndPosition", False);
    Atom drop = XInternAtom(display, "XdndDrop", False);
    Atom status = XInternAtom(display, "XdndStatus", False);
    Atom finished = XInternAtom(display, "XdndFinished", False);
    Atom copy = XInternAtom(display, "XdndActionCopy", False);
    Atom format = XInternAtom(display, argv[4], False);
    XSetSelectionOwner(display, selection, source, CurrentTime);
    if (XGetSelectionOwner(display, selection) != source) return 3;

    const int version = argc == 7 ? atoi(argv[6]) : 5;
    const uint32_t coordinates = ((uint32_t)atoi(argv[2]) << 16) | (atoi(argv[3]) & 0xffff);
    send_message(display, dest, enter, source, (long)version << 24, format, None, None);
    send_message(display, dest, position, source, 0, coordinates, CurrentTime, copy);

    int status_count = 0;
    int terminal_count = 0;
    int reply_sent = 0;
    int have_request = 0;
    XSelectionRequestEvent request = {0};
    int64_t deadline = milliseconds() + 12000;
    // A timeout may finish before the harness releases the old reply.
    struct pollfd fds[2] = {
        {ConnectionNumber(display), POLLIN, 0},
        {STDIN_FILENO, POLLIN, 0}
    };
    while (milliseconds() < deadline) {
        while (XPending(display) > 0) {
            XEvent event;
            XNextEvent(display, &event);
            if (event.type == ClientMessage && event.xclient.message_type == status) {
                const int accepted = (event.xclient.data.l[1] & 1) != 0;
                status_count++;
                printf("STATUS sequence=%d accept=%d ms=%lld\n", status_count, accepted,
                       (long long)milliseconds());
                if (status_count == 1) {
                    send_message(display, dest, drop, source, 0, CurrentTime, 0, 0);
                    printf("DROP source=0x%lx ms=%lld\n", source, (long long)milliseconds());
                }
            } else if (event.type == SelectionRequest) {
                request = event.xselectionrequest;
                have_request = 1;
                printf("REQUEST source=0x%lx requestor=0x%lx target=%lu property=%lu time=%lu ms=%lld\n",
                       source, request.requestor, request.target, request.property, request.time,
                       (long long)milliseconds());
            } else if (event.type == ClientMessage && event.xclient.message_type == finished) {
                terminal_count++;
                printf("FINISHED sequence=%d success=%ld receiver=0x%lx action=%lu ms=%lld\n",
                       terminal_count, event.xclient.data.l[1] & 1, event.xclient.data.l[0],
                       (unsigned long)event.xclient.data.l[2], (long long)milliseconds());
            }
        }
        if (poll(fds, 2, 20) < 0) break;
        if ((fds[1].revents & (POLLIN | POLLHUP)) != 0) {
            char command;
            if (read(STDIN_FILENO, &command, 1u) != 1) break;
            if (command == 'q') break;
            if (command == 'l') send_message(display, dest, XInternAtom(display, "XdndLeave", False),
                                             source, 0, 0, 0, 0);
            if (command == 'd') send_message(display, dest, drop, source, 0, CurrentTime, 0, 0);
            if (command == 'r' && have_request && !reply_sent) {
                reply(display, &request, format, argv[5]);
                reply_sent = 1;
            }
        }
    }
    printf("RESULT terminals=%d replied=%d\n", terminal_count, reply_sent);
    XCloseDisplay(display);
    return 0;
}
