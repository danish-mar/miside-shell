/*
 * miside_app_bridge.c - Offscreen Xvfb + MIT-SHM + XDamage + XTest bridge for MiSide Land
 *
 * Usage:
 *   miside_app_bridge <display_num> <width> <height> <shm_path> <port> -- <cmd> [args...]
 *
 * Shared memory binary layout (<shm_path>, 16-byte header + RGBA8888 pixels):
 *   [0..4)   uint32 magic   (0x4D495344 'MISD')
 *   [4..8)   uint32 seq     (incremented after every completed frame write)
 *   [8..12)  uint32 width
 *   [12..16) uint32 height
 *   [16..)   uint8  rgba[width * height * 4]
 *
 * TCP control commands on 127.0.0.1:<port> (newline-terminated):
 *   M <x> <y>             -> pointer motion
 *   B <btn> <0|1>         -> mouse button (1=L, 2=M, 3=R, 4=WheelUp, 5=WheelDown)
 *   K <keysym_hex> <0|1>  -> keyboard press/release by X11 KeySym
 *   F                     -> focus active top-level window
 *   Q                     -> shutdown cleanly
 */

#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ipc.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/shm.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/extensions/XShm.h>
#include <X11/extensions/XTest.h>
#include <X11/extensions/Xdamage.h>
#include <X11/extensions/Xfixes.h>
#include <X11/keysym.h>

#define MAGIC_MISD 0x4D495344u
#define MAGIC_MISA 0x4D495341u
#define AUDIO_RING_FRAMES 48000u

typedef struct {
    uint32_t magic;
    uint32_t seq;
    uint32_t width;
    uint32_t height;
} ShmHeader;

typedef struct {
    uint32_t magic;
    uint32_t write_pos;
    uint32_t rate;
    uint32_t ring_frames;
} AudioShmHeader;

static volatile sig_atomic_t g_running = 1;
static pid_t g_xvfb_pid = -1;
static pid_t g_app_pid = -1;
static pid_t g_parec_pid = -1;
static char g_shm_path[512] = {0};
static char g_aud_shm_path[512] = {0};

static void on_signal(int sig) {
    (void)sig;
    g_running = 0;
}

static void cleanup_all(void) {
    if (g_parec_pid > 0) {
        kill(g_parec_pid, SIGTERM);
        usleep(40000);
        kill(g_parec_pid, SIGKILL);
        waitpid(g_parec_pid, NULL, WNOHANG);
        g_parec_pid = -1;
    }
    if (g_app_pid > 0) {
        kill(-g_app_pid, SIGTERM);
        usleep(120000);
        kill(-g_app_pid, SIGKILL);
        waitpid(g_app_pid, NULL, WNOHANG);
        g_app_pid = -1;
    }
    if (g_xvfb_pid > 0) {
        kill(g_xvfb_pid, SIGTERM);
        usleep(80000);
        kill(g_xvfb_pid, SIGKILL);
        waitpid(g_xvfb_pid, NULL, WNOHANG);
        g_xvfb_pid = -1;
    }
    if (g_shm_path[0]) {
        unlink(g_shm_path);
    }
    if (g_aud_shm_path[0]) {
        unlink(g_aud_shm_path);
    }
}

static uint64_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)ts.tv_nsec / 1000000ULL;
}

static int x_err_handler(Display *d, XErrorEvent *e) {
    (void)d;
    (void)e;
    return 0;
}

static void set_nonblock(int fd) {
    int flags = fcntl(fd, F_GETFL, 0);
    if (flags >= 0) fcntl(fd, F_SETFL, flags | O_NONBLOCK);
}

static Window configure_top_windows(Display *dpy, Window root, int W, int H) {
    Window r_ret, p_ret, *children = NULL;
    unsigned int n = 0;
    Window best = None;
    if (!XQueryTree(dpy, root, &r_ret, &p_ret, &children, &n))
        return None;
    for (unsigned int i = 0; i < n; i++) {
        XWindowAttributes attr;
        if (XGetWindowAttributes(dpy, children[i], &attr)) {
            if (attr.map_state == IsViewable && !attr.override_redirect && attr.class == InputOutput) {
                if (attr.x != 0 || attr.y != 0 || attr.width != W || attr.height != H || attr.border_width != 0) {
                    XSetWindowBorderWidth(dpy, children[i], 0);
                    XMoveResizeWindow(dpy, children[i], 0, 0, (unsigned)W, (unsigned)H);
                }
                best = children[i];
            }
        }
    }
    if (children) XFree(children);
    return best;
}

static void copy_ximage_bgra_to_rgba(const XImage *img, uint8_t *dst, int W, int H) {
    const uint8_t *src_base = (const uint8_t *)img->data;
    int stride = img->bytes_per_line;
    for (int y = 0; y < H; y++) {
        const uint32_t *src = (const uint32_t *)(src_base + y * stride);
        uint8_t *out = dst + (size_t)y * (size_t)W * 4;
        for (int x = 0; x < W; x++) {
            uint32_t px = src[x];
            out[x * 4 + 0] = (uint8_t)((px >> 16) & 0xFF);
            out[x * 4 + 1] = (uint8_t)((px >> 8) & 0xFF);
            out[x * 4 + 2] = (uint8_t)(px & 0xFF);
            out[x * 4 + 3] = 255;
        }
    }
}

static void handle_cmd_line(Display *dpy, Window root, Window active_win, int W, int H, const char *line) {
    char cmd = 0;
    if (sscanf(line, " %c", &cmd) != 1) return;
    if (cmd == 'Q') {
        g_running = 0;
    } else if (cmd == 'M') {
        int x = 0, y = 0;
        if (sscanf(line, " M %d %d", &x, &y) == 2) {
            if (x < 0) x = 0;
            if (x >= W) x = W - 1;
            if (y < 0) y = 0;
            if (y >= H) y = H - 1;
            XTestFakeMotionEvent(dpy, -1, x, y, CurrentTime);
            XFlush(dpy);
        }
    } else if (cmd == 'B') {
        int btn = 1, down = 0;
        if (sscanf(line, " B %d %d", &btn, &down) == 2) {
            if (active_win != None && down) {
                XSetInputFocus(dpy, active_win, RevertToParent, CurrentTime);
            }
            XTestFakeButtonEvent(dpy, (unsigned int)btn, down ? True : False, CurrentTime);
            XFlush(dpy);
        }
    } else if (cmd == 'K') {
        unsigned long ks = 0;
        int down = 0;
        if (sscanf(line, " K %lx %d", &ks, &down) == 2 && ks != 0) {
            if (active_win != None && down) {
                XSetInputFocus(dpy, active_win, RevertToParent, CurrentTime);
            }
            KeyCode kc = XKeysymToKeycode(dpy, (KeySym)ks);
            if (kc != 0) {
                XTestFakeKeyEvent(dpy, kc, down ? True : False, CurrentTime);
                XFlush(dpy);
            }
        }
    } else if (cmd == 'F') {
        if (active_win != None) {
            XSetInputFocus(dpy, active_win, RevertToParent, CurrentTime);
            XRaiseWindow(dpy, active_win);
            XFlush(dpy);
        } else {
            (void)root;
        }
    }
}

int main(int argc, char **argv) {
    int disp_num = 0, W = 960, H = 720, port = 0;
    int sep = -1;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--") == 0) {
            sep = i;
            break;
        }
    }
    if (sep < 6 || sep + 1 >= argc) {
        fprintf(stderr, "Usage: %s <disp_num> <width> <height> <shm_path> <port> -- <cmd> [args...]\n", argv[0]);
        return 1;
    }
    disp_num = atoi(argv[1]);
    W = atoi(argv[2]);
    H = atoi(argv[3]);
    snprintf(g_shm_path, sizeof(g_shm_path), "%s", argv[4]);
    port = atoi(argv[5]);
    if (W < 64 || H < 64 || port <= 0) return 1;

    prctl(PR_SET_PDEATHSIG, SIGTERM);
    signal(SIGINT, on_signal);
    signal(SIGTERM, on_signal);
    signal(SIGPIPE, SIG_IGN);
    atexit(cleanup_all);

    char disp_str[32];
    snprintf(disp_str, sizeof(disp_str), ":%d", disp_num);
    char geom_str[64];
    snprintf(geom_str, sizeof(geom_str), "%dx%dx24", W, H);

    /* 1. Start Xvfb */
    g_xvfb_pid = fork();
    if (g_xvfb_pid == 0) {
        prctl(PR_SET_PDEATHSIG, SIGTERM);
        int devnull = open("/dev/null", O_RDWR);
        if (devnull >= 0) {
            dup2(devnull, STDOUT_FILENO);
            dup2(devnull, STDERR_FILENO);
            close(devnull);
        }
        execlp("Xvfb", "Xvfb", disp_str, "-screen", "0", geom_str, "-nolisten", "tcp", "-ac", "-noreset", NULL);
        _exit(127);
    }

    char sock_file[128];
    snprintf(sock_file, sizeof(sock_file), "/tmp/.X11-unix/X%d", disp_num);
    Display *dpy = NULL;
    for (int tries = 0; tries < 60 && g_running; tries++) {
        if (access(sock_file, F_OK) == 0) {
            dpy = XOpenDisplay(disp_str);
            if (dpy) break;
        }
        usleep(50000);
    }
    if (!dpy) {
        fprintf(stderr, "Failed to open Xvfb display %s\n", disp_str);
        return 2;
    }
    XSetErrorHandler(x_err_handler);

    /* 2. Open SHM file for Godot frame sharing */
    size_t shm_bytes = sizeof(ShmHeader) + (size_t)W * (size_t)H * 4;
    int shm_fd = open(g_shm_path, O_CREAT | O_RDWR | O_TRUNC, 0600);
    if (shm_fd < 0 || ftruncate(shm_fd, (off_t)shm_bytes) != 0) {
        perror("open/ftruncate shm_path");
        return 3;
    }
    uint8_t *shm_mem = mmap(NULL, shm_bytes, PROT_READ | PROT_WRITE, MAP_SHARED, shm_fd, 0);
    close(shm_fd);
    if (shm_mem == MAP_FAILED) {
        perror("mmap shm_path");
        return 3;
    }
    ShmHeader *hdr = (ShmHeader *)shm_mem;
    uint8_t *rgba_dst = shm_mem + sizeof(ShmHeader);
    memset(shm_mem, 0, shm_bytes);
    hdr->magic = MAGIC_MISD;
    hdr->width = (uint32_t)W;
    hdr->height = (uint32_t)H;
    hdr->seq = 0;

    /* 3. Setup MIT-SHM XImage for fast local pixel reads */
    Window root = DefaultRootWindow(dpy);
    int screen = DefaultScreen(dpy);
    XShmSegmentInfo shminfo;
    memset(&shminfo, 0, sizeof(shminfo));
    XImage *ximg = XShmCreateImage(
        dpy, DefaultVisual(dpy, screen), 24, ZPixmap, NULL, &shminfo, (unsigned)W, (unsigned)H
    );
    if (!ximg) {
        fprintf(stderr, "XShmCreateImage failed\n");
        return 4;
    }
    shminfo.shmid = shmget(IPC_PRIVATE, (size_t)ximg->bytes_per_line * (size_t)ximg->height, IPC_CREAT | 0700);
    shminfo.shmaddr = ximg->data = (char *)shmat(shminfo.shmid, 0, 0);
    shminfo.readOnly = False;
    XShmAttach(dpy, &shminfo);
    shmctl(shminfo.shmid, IPC_RMID, NULL);

    /* XDamage + Substructure notifications */
    int dmg_ev = 0, dmg_err = 0;
    int has_dmg = XDamageQueryExtension(dpy, &dmg_ev, &dmg_err);
    Damage dmg = 0;
    if (has_dmg) {
        dmg = XDamageCreate(dpy, root, XDamageReportNonEmpty);
    }
    XSelectInput(dpy, root, SubstructureNotifyMask | StructureNotifyMask);
    XSync(dpy, False);

    /* 4. TCP control listener on 127.0.0.1:<port> */
    int listen_fd = socket(AF_INET, SOCK_STREAM, 0);
    int yes = 1;
    setsockopt(listen_fd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    addr.sin_port = htons((uint16_t)port);
    if (bind(listen_fd, (struct sockaddr *)&addr, sizeof(addr)) != 0 || listen(listen_fd, 4) != 0) {
        perror("bind/listen");
        return 5;
    }
    set_nonblock(listen_fd);

    /* 5. Fork target application into Xvfb (isolated from Wayland host!) */
    g_app_pid = fork();
    if (g_app_pid == 0) {
        setpgid(0, 0);
        prctl(PR_SET_PDEATHSIG, SIGTERM);
        unsetenv("WAYLAND_DISPLAY");
        unsetenv("WAYLAND_SOCKET");
        unsetenv("XDG_ACTIVATION_TOKEN");
        unsetenv("DESKTOP_STARTUP_ID");
        setenv("DISPLAY", disp_str, 1);
        setenv("XDG_SESSION_TYPE", "x11", 1);
        setenv("GDK_BACKEND", "x11", 1);
        setenv("QT_QPA_PLATFORM", "xcb", 1);
        setenv("WINIT_UNIX_BACKEND", "x11", 1);
        setenv("SDL_VIDEODRIVER", "x11", 1);
        setenv("OZONE_PLATFORM", "x11", 1);
        setenv("ELECTRON_OZONE_PLATFORM_HINT", "x11", 1);
        setenv("MOZ_ENABLE_WAYLAND", "0", 1);
        setenv("MOZ_X11_EGL", "0", 1);
        setenv("MOZ_ACCELERATED", "0", 1);
        setenv("NIXOS_OZONE_WL", "0", 1);
        setenv("LIBGL_ALWAYS_SOFTWARE", "1", 1);
        int devnull = open("/dev/null", O_RDWR);
        if (devnull >= 0) {
            dup2(devnull, STDIN_FILENO);
            close(devnull);
        }
        execvp(argv[sep + 1], &argv[sep + 1]);
        _exit(127);
    }

    /* 5.5. Optional isolated PipeWire/PulseAudio monitor capture into ring SHM */
    const char *env_aud_shm = getenv("MISIDE_AUDIO_SHM");
    const char *env_pulse_sink = getenv("PULSE_SINK");
    size_t aud_bytes = sizeof(AudioShmHeader) + (size_t)AUDIO_RING_FRAMES * 8u;
    uint8_t *aud_mem = NULL;
    AudioShmHeader *aud_hdr = NULL;
    uint8_t *aud_ring = NULL;
    int aud_pipe_rd = -1;
    uint8_t aud_partial[8];
    size_t aud_partial_len = 0;
    if (env_aud_shm && env_aud_shm[0] && env_pulse_sink && env_pulse_sink[0]) {
        snprintf(g_aud_shm_path, sizeof(g_aud_shm_path), "%s", env_aud_shm);
        int afd = open(g_aud_shm_path, O_CREAT | O_RDWR | O_TRUNC, 0600);
        if (afd >= 0 && ftruncate(afd, (off_t)aud_bytes) == 0) {
            uint8_t *am = mmap(NULL, aud_bytes, PROT_READ | PROT_WRITE, MAP_SHARED, afd, 0);
            if (am != MAP_FAILED) {
                aud_mem = am;
                memset(aud_mem, 0, aud_bytes);
                aud_hdr = (AudioShmHeader *)aud_mem;
                aud_ring = aud_mem + sizeof(AudioShmHeader);
                aud_hdr->magic = MAGIC_MISA;
                aud_hdr->write_pos = 0;
                aud_hdr->rate = 48000u;
                aud_hdr->ring_frames = AUDIO_RING_FRAMES;
                int pfd[2];
                if (pipe(pfd) == 0) {
                    char mon_src[256];
                    snprintf(mon_src, sizeof(mon_src), "%s.monitor", env_pulse_sink);
                    g_parec_pid = fork();
                    if (g_parec_pid == 0) {
                        prctl(PR_SET_PDEATHSIG, SIGTERM);
                        dup2(pfd[1], STDOUT_FILENO);
                        close(pfd[0]);
                        close(pfd[1]);
                        int dn = open("/dev/null", O_RDWR);
                        if (dn >= 0) { dup2(dn, STDERR_FILENO); close(dn); }
                        execlp("parec", "parec", "-d", mon_src, "--raw", "--rate=48000", "--channels=2", "--format=float32le", "--latency-msec=25", NULL);
                        _exit(127);
                    }
                    close(pfd[1]);
                    if (g_parec_pid > 0) {
                        set_nonblock(pfd[0]);
                        aud_pipe_rd = pfd[0];
                    } else {
                        close(pfd[0]);
                    }
                }
            }
            close(afd);
        } else if (afd >= 0) {
            close(afd);
        }
    }

    int client_fd = -1;
    char cmd_buf[4096];
    size_t cmd_len = 0;
    Window active_win = None;
    int dirty = 1;
    uint64_t last_cap = 0;
    uint64_t last_fallback = 0;

    while (g_running) {
        /* Check child app exit (graceful only after waitpid returns g_app_pid) */
        if (g_app_pid > 0) {
            int st = 0;
            pid_t wp = waitpid(g_app_pid, &st, WNOHANG);
            if (wp == g_app_pid) {
                if (configure_top_windows(dpy, root, W, H) == None) {
                    break;
                }
                g_app_pid = -1;
            }
        }

        /* Drain non-blocking spatial audio stream into ring buffer */
        if (aud_pipe_rd >= 0 && aud_hdr) {
            uint8_t abuf[4096];
            for (int iter = 0; iter < 8; iter++) {
                ssize_t nr = read(aud_pipe_rd, abuf, sizeof(abuf));
                if (nr <= 0) break;
                size_t off = 0;
                if (aud_partial_len > 0) {
                    size_t need = 8 - aud_partial_len;
                    size_t take = (size_t)nr < need ? (size_t)nr : need;
                    memcpy(aud_partial + aud_partial_len, abuf, take);
                    aud_partial_len += take;
                    off += take;
                    if (aud_partial_len == 8) {
                        uint32_t slot = aud_hdr->write_pos % AUDIO_RING_FRAMES;
                        memcpy(aud_ring + (size_t)slot * 8u, aud_partial, 8);
                        __sync_synchronize();
                        aud_hdr->write_pos += 1;
                        aud_partial_len = 0;
                    }
                }
                size_t rem_bytes = (size_t)nr - off;
                size_t frames = rem_bytes / 8u;
                size_t tail = rem_bytes % 8u;
                if (frames > 0) {
                    uint32_t pos = aud_hdr->write_pos % AUDIO_RING_FRAMES;
                    uint32_t first = AUDIO_RING_FRAMES - pos;
                    if ((uint32_t)frames <= first) {
                        memcpy(aud_ring + (size_t)pos * 8u, abuf + off, frames * 8u);
                    } else {
                        memcpy(aud_ring + (size_t)pos * 8u, abuf + off, (size_t)first * 8u);
                        memcpy(aud_ring, abuf + off + (size_t)first * 8u, (frames - (size_t)first) * 8u);
                    }
                    __sync_synchronize();
                    aud_hdr->write_pos += (uint32_t)frames;
                }
                if (tail > 0) {
                    memcpy(aud_partial, abuf + off + frames * 8u, tail);
                    aud_partial_len = tail;
                }
            }
        }

        /* Accept TCP control client */
        if (client_fd < 0) {
            int cfd = accept(listen_fd, NULL, NULL);
            if (cfd >= 0) {
                set_nonblock(cfd);
                client_fd = cfd;
                cmd_len = 0;
            }
        }
        if (client_fd >= 0) {
            ssize_t r = recv(client_fd, cmd_buf + cmd_len, sizeof(cmd_buf) - 1 - cmd_len, 0);
            if (r > 0) {
                cmd_len += (size_t)r;
                cmd_buf[cmd_len] = '\0';
                char *start = cmd_buf;
                char *nl;
                while ((nl = strchr(start, '\n')) != NULL) {
                    *nl = '\0';
                    handle_cmd_line(dpy, root, active_win, W, H, start);
                    start = nl + 1;
                }
                size_t rem = cmd_len - (size_t)(start - cmd_buf);
                if (rem > 0 && start != cmd_buf) memmove(cmd_buf, start, rem);
                cmd_len = rem;
            } else if (r == 0 || (r < 0 && errno != EAGAIN && errno != EWOULDBLOCK)) {
                close(client_fd);
                client_fd = -1;
            }
        }

        /* Process pending X11 / XDamage events */
        while (XPending(dpy) > 0) {
            XEvent ev;
            XNextEvent(dpy, &ev);
            if (ev.type == MapNotify || ev.type == ConfigureNotify || ev.type == CreateNotify) {
                Window w = configure_top_windows(dpy, root, W, H);
                if (w != None && w != active_win) {
                    active_win = w;
                    XSetInputFocus(dpy, active_win, RevertToParent, CurrentTime);
                }
                dirty = 1;
            } else if (has_dmg && ev.type == dmg_ev + XDamageNotify) {
                XDamageSubtract(dpy, dmg, None, None);
                dirty = 1;
            }
        }

        uint64_t t = now_ms();
        if (t - last_fallback > 180) {
            Window w = configure_top_windows(dpy, root, W, H);
            if (w != None) active_win = w;
            dirty = 1;
            last_fallback = t;
        }

        if (dirty && (t - last_cap >= 33)) {
            if (XShmGetImage(dpy, root, ximg, 0, 0, AllPlanes)) {
                copy_ximage_bgra_to_rgba(ximg, rgba_dst, W, H);
                __sync_synchronize();
                hdr->seq += 1;
            }
            dirty = 0;
            last_cap = t;
        }

        usleep(8000);
    }

    if (aud_pipe_rd >= 0) close(aud_pipe_rd);
    if (aud_mem) munmap(aud_mem, aud_bytes);
    if (client_fd >= 0) close(client_fd);
    close(listen_fd);
    if (dmg) XDamageDestroy(dpy, dmg);
    XShmDetach(dpy, &shminfo);
    XDestroyImage(ximg);
    shmdt(shminfo.shmaddr);
    munmap(shm_mem, shm_bytes);
    XCloseDisplay(dpy);
    cleanup_all();
    return 0;
}
