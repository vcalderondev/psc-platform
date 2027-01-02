/*
 * Deep libretro validation harness for AArch64 cores.
 *
 * Runs a content fixture from a clean power-on state, saves the core state,
 * replays 40 frames, restores the state, and replays the same 40 frames.  The
 * reported video digest covers the framebuffer bytes after each frame; audio
 * callback counts are reported separately.  Hardware-rendered cores use a
 * surfaceless Mesa EGL/GLES 3 context when HARNESS_GL is set.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdbool.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>

#define FNV1A_OFFSET_BASIS UINT64_C(14695981039346656037)
#define FNV1A_PRIME UINT64_C(1099511628211)

typedef bool (*environment_fn)(unsigned, void *);
typedef void (*video_fn)(const void *, unsigned, unsigned, size_t);
typedef void (*audio_fn)(int16_t, int16_t);
typedef size_t (*audio_batch_fn)(const int16_t *, size_t);
typedef void (*simple_fn)(void);
typedef int16_t (*input_fn)(unsigned, unsigned, unsigned, unsigned);
typedef bool (*load_game_fn)(const void *);
typedef size_t (*size_fn)(void);
typedef bool (*buffer_fn)(void *, size_t);
typedef void (*set_environment_fn)(environment_fn);
typedef void (*set_video_fn)(video_fn);
typedef void (*set_audio_fn)(audio_fn);
typedef void (*set_audio_batch_fn)(audio_batch_fn);
typedef void (*set_input_fn)(input_fn);
typedef void (*set_simple_fn)(simple_fn);

typedef void (*retro_proc_address_t)(void);
typedef void (*context_reset_fn)(void);
typedef uintptr_t (*get_framebuffer_fn)(void);
typedef retro_proc_address_t (*get_proc_address_fn)(const char *);

/* Prefix-compatible with the libretro.h hardware-render callback. */
struct hardware_render {
    int context_type;
    context_reset_fn context_reset;
    get_framebuffer_fn get_current_framebuffer;
    get_proc_address_fn get_proc_address;
    bool depth, stencil, bottom_left_origin;
    unsigned version_major, version_minor;
    bool cache_context;
    context_reset_fn context_destroy;
    bool debug_context;
};

struct log_callback { void (*log)(int level, const char *format, ...); };
struct game_geometry {
    unsigned base_width, base_height, max_width, max_height;
    float aspect_ratio;
};

struct game_info {
    const char *path;
    const void *data;
    size_t size;
    const char *meta;
};

struct system_info {
    const char *library_name;
    const char *library_version;
    const char *valid_extensions;
    bool need_fullpath;
    bool block_extract;
};

struct variable {
    const char *key;
    const char *value;
};

static const char *pairs[64];
static unsigned pair_count;
static const void *last_frame;
static unsigned last_width, last_height, pixel_format;
static bool invalid_frame_layout;
static size_t last_pitch, audio_samples;
static bool require_audio_replay;
static uint64_t audio_digest;
static size_t audio_nonzero;
static unsigned video_frames;
static bool use_gl, hw_requested, context_reset_done;
static struct hardware_render hw;
static EGLDisplay gl_display = EGL_NO_DISPLAY;
static EGLSurface gl_surface = EGL_NO_SURFACE;
static EGLContext gl_context = EGL_NO_CONTEXT;
static unsigned gl_width = 640, gl_height = 480;
static struct game_geometry geometry = {640, 480, 640, 480, 4.0f / 3.0f};

static void core_log(int level, const char *format, ...)
{
    va_list args;
    if (!getenv("HARNESS_TRACE") && level > 2) return;
    va_start(args, format);
    fprintf(stderr, "[core:%d] ", level);
    vfprintf(stderr, format, args);
    fputc('\n', stderr);
    va_end(args);
}

static uintptr_t current_framebuffer(void) { return 0; }

static retro_proc_address_t gl_symbol(const char *name)
{
    retro_proc_address_t address = (retro_proc_address_t)eglGetProcAddress(name);
    if (getenv("HARNESS_TRACE")) fprintf(stderr, "GL symbol %s = %p\n", name, (void *)address);
    return address;
}

static int init_gl(void)
{
    PFNEGLGETPLATFORMDISPLAYEXTPROC platform_display;
    const EGLint config_attribs[] = {
        EGL_SURFACE_TYPE, EGL_PBUFFER_BIT,
        EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT,
        EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8,
        EGL_ALPHA_SIZE, 8, EGL_DEPTH_SIZE, 24, EGL_STENCIL_SIZE, 8,
        EGL_NONE
    };
    const EGLint surface_attribs[] = {
        EGL_WIDTH, (EGLint)gl_width, EGL_HEIGHT, (EGLint)gl_height, EGL_NONE
    };
    const EGLint context_attribs[] = {
        EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_MINOR_VERSION, 0, EGL_NONE
    };
    EGLConfig config;
    EGLint count = 0;

    platform_display = (PFNEGLGETPLATFORMDISPLAYEXTPROC)eglGetProcAddress("eglGetPlatformDisplayEXT");
    if (!platform_display) return -1;
    gl_display = platform_display(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL);
    if (gl_display == EGL_NO_DISPLAY || !eglInitialize(gl_display, NULL, NULL)) return -2;
    if (!eglBindAPI(EGL_OPENGL_ES_API) || !eglChooseConfig(gl_display, config_attribs, &config, 1, &count) || count < 1)
        return -3;
    gl_surface = eglCreatePbufferSurface(gl_display, config, surface_attribs);
    if (gl_surface == EGL_NO_SURFACE) return -4;
    gl_context = eglCreateContext(gl_display, config, EGL_NO_CONTEXT, context_attribs);
    if (gl_context == EGL_NO_CONTEXT || !eglMakeCurrent(gl_display, gl_surface, gl_surface, gl_context)) return -5;
    fprintf(stderr, "EGL renderer=%s version=%s\n", glGetString(GL_RENDERER), glGetString(GL_VERSION));
    return 0;
}

static void reset_context_if_ready(void)
{
    if (hw_requested && !context_reset_done && hw.context_reset) {
        context_reset_done = true;
        hw.context_reset();
    }
}

static bool environment(unsigned command, void *data)
{
    struct variable *var;

    if (getenv("HARNESS_TRACE")) fprintf(stderr, "environment command %u\n", command);

    switch (command) {
    case 3: /* GET_CAN_DUPE */
        if (data) *(bool *)data = true;
        return true;
    case 9: /* GET_SYSTEM_DIRECTORY */
        *(const char **)data = "/tmp/system";
        return true;
    case 10: /* SET_PIXEL_FORMAT */
        pixel_format = *(unsigned *)data;
        return true;
    case 14: /* SET_HW_RENDER */
        if (!use_gl || !data) return false;
        /* Write only the legacy frontend fields. Cores built with older
         * libretro.h headers may pass a shorter stack object than the current
         * 64-byte struct, so copying the whole struct would corrupt the stack. */
        hw = (struct hardware_render){0};
        hw.context_type = ((struct hardware_render *)data)->context_type;
        hw.context_reset = ((struct hardware_render *)data)->context_reset;
        if (getenv("HARNESS_TRACE")) fprintf(stderr, "SET_HW_RENDER type=%d reset=%p data=%p\n", hw.context_type, (void *)hw.context_reset, data);
        if (hw.context_type != 2 && hw.context_type != 4 && hw.context_type != 5) return false;
        ((struct hardware_render *)data)->get_current_framebuffer = current_framebuffer;
        ((struct hardware_render *)data)->get_proc_address = gl_symbol;
        if (getenv("HARNESS_TRACE")) fprintf(stderr, "SET_HW_RENDER callbacks set\n");
        hw_requested = true;
        context_reset_done = false;
        return true;
    case 15: /* GET_VARIABLE */
        var = data;
        if (getenv("HARNESS_TRACE") && var) fprintf(stderr, "  key=%s\n", var->key ? var->key : "(null)");
        for (unsigned i = 0; var && var->key && i < pair_count; i++) {
            const char *eq = strchr(pairs[i], '=');
            size_t key_len = eq ? (size_t)(eq - pairs[i]) : strlen(pairs[i]);
            if (strlen(var->key) == key_len && !strncmp(var->key, pairs[i], key_len)) {
                var->value = eq ? eq + 1 : "";
                return true;
            }
        }
        return false;
    case 16: /* SET_VARIABLES */
    case 18: /* SET_SUPPORT_NO_GAME */
        return true;
    case 17: /* GET_VARIABLE_UPDATE */
        if (data) *(bool *)data = false;
        return true;
    case 27: /* GET_LOG_INTERFACE */
        if (data) ((struct log_callback *)data)->log = core_log;
        return true;
    case 37: /* SET_GEOMETRY */
        if (data) geometry = *(struct game_geometry *)data;
        return true;
    case 30: /* GET_LIBRETRO_PATH */
        *(const char **)data = "/tmp/assets";
        return true;
    case 31: /* GET_SAVE_DIRECTORY */
        *(const char **)data = "/tmp/save";
        return true;
    default:
        return false;
    }
}

static void video(const void *data, unsigned width, unsigned height, size_t pitch)
{
    if (data == (const void *)(intptr_t)-1 && (!width || !height)) {
        width = geometry.base_width;
        height = geometry.base_height;
    }
    if (getenv("HARNESS_TRACE")) fprintf(stderr, "VIDEO data=%p %ux%u pitch=%zu\n", data, width, height, pitch);
    if (!data) return;
    video_frames++;
    last_frame = data;
    last_width = width;
    last_height = height;
    last_pitch = pitch;
}

static void audio(int16_t left, int16_t right)
{
    if (require_audio_replay) {
        audio_digest = (audio_digest ^ (uint16_t)left) * FNV1A_PRIME;
        audio_digest = (audio_digest ^ (uint16_t)right) * FNV1A_PRIME;
        if (left || right)
            audio_nonzero++;
    }
    audio_samples++;
}

static size_t audio_batch(const int16_t *data, size_t frames)
{
    if (require_audio_replay) {
        for (size_t index = 0; index < frames; index++)
            audio(data[index * 2], data[index * 2 + 1]);
    } else {
        audio_samples += frames;
    }
    return frames;
}

static void input_poll(void) {}

static int16_t input_state(unsigned port, unsigned device, unsigned index, unsigned id)
{
    (void)port;
    (void)device;
    (void)index;
    (void)id;
    return 0;
}

static double monotonic_seconds(void)
{
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (double)now.tv_sec + (double)now.tv_nsec / 1000000000.0;
}

static uint64_t mix(uint64_t hash, uint64_t value)
{
    hash ^= value;
    return hash * FNV1A_PRIME;
}

static uint64_t frame_digest(void)
{
    uint64_t hash = FNV1A_OFFSET_BASIS;
    size_t bytes;

    if (!last_frame) return mix(hash, 0xffff);
    if (last_frame == (const void *)(intptr_t)-1) {
        unsigned char *rgba = malloc((size_t)gl_width * gl_height * 4);
        if (!rgba) return mix(hash, 0xfffe);
        glBindFramebuffer(GL_FRAMEBUFFER, 0);
        glFinish();
        glReadPixels(0, 0, (GLsizei)gl_width, (GLsizei)gl_height, GL_RGBA, GL_UNSIGNED_BYTE, rgba);
        for (size_t i = 0; i < (size_t)gl_width * gl_height * 4; i++) hash = (hash ^ rgba[i]) * FNV1A_PRIME;
        free(rgba);
        return hash;
    }
    /* libretro.h: 0 = 0RGB1555, 1 = XRGB8888, 2 = RGB565. */
    if (pixel_format > 2) {
        invalid_frame_layout = true;
        return mix(hash, 0xfffd);
    }
    bytes = last_width * ((pixel_format == 2 || pixel_format == 0) ? 2u : 4u);
    if (bytes > last_pitch) {
        invalid_frame_layout = true;
        return mix(hash, 0xfffc);
    }
    for (unsigned y = 0; y < last_height; y++) {
        const unsigned char *row = (const unsigned char *)last_frame + y * last_pitch;
        for (size_t x = 0; x < bytes; x++) hash = (hash ^ row[x]) * FNV1A_PRIME;
    }
    return hash;
}

static void *symbol(void *library, const char *name)
{
    void *found = dlsym(library, name);
    if (!found) fprintf(stderr, "missing %s\n", name);
    return found;
}

#define LOAD(type, name) type name = (type)symbol(library, #name); if (!name) return 4

int main(int argc, char **argv)
{
    void *library;
    struct system_info info = {0};
    struct game_info game;
    FILE *file, *out;
    void *rom = NULL, *state = NULL;
    long length;
    size_t state_size;
    int warmup_frames = 30, result = 0;
    uint64_t first = FNV1A_OFFSET_BASIS, second = first;
    size_t first_audio, second_audio, first_nonzero;
    uint64_t first_pcm;
    size_t sample_counts[40];
    bool cadence_matches = true;

    setvbuf(stdout, NULL, _IONBF, 0);
    use_gl = getenv("HARNESS_GL") != NULL;
    require_audio_replay = getenv("HARNESS_REQUIRE_AUDIO") != NULL;

    if (argc < 3) {
        fprintf(stderr, "usage: %s CORE CONTENT [KEY=VALUE ...]\n", argv[0]);
        return 2;
    }
    pair_count = argc > 3 ? (unsigned)(argc - 3) : 0;
    for (unsigned i = 0; i < pair_count && i < 64; i++) pairs[i] = argv[3 + i];

    if (use_gl) {
        int gl_rc = init_gl();
        if (gl_rc) {
            fprintf(stderr, "EGL init failed: %d\n", gl_rc);
            return 12;
        }
    }
    if (getenv("HARNESS_WARMUP_FRAMES"))
        warmup_frames = atoi(getenv("HARNESS_WARMUP_FRAMES"));
    if (warmup_frames < 0) warmup_frames = 0;

    library = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!library) {
        fprintf(stderr, "dlopen: %s\n", dlerror());
        return 3;
    }
    LOAD(set_environment_fn, retro_set_environment);
    LOAD(set_video_fn, retro_set_video_refresh);
    LOAD(set_audio_fn, retro_set_audio_sample);
    LOAD(set_audio_batch_fn, retro_set_audio_sample_batch);
    LOAD(set_simple_fn, retro_set_input_poll);
    LOAD(set_input_fn, retro_set_input_state);
    LOAD(simple_fn, retro_init);
    LOAD(load_game_fn, retro_load_game);
    LOAD(simple_fn, retro_run);
    LOAD(size_fn, retro_serialize_size);
    LOAD(buffer_fn, retro_serialize);
    LOAD(buffer_fn, retro_unserialize);
    LOAD(simple_fn, retro_unload_game);
    LOAD(simple_fn, retro_deinit);
    void (*get_info)(struct system_info *) = symbol(library, "retro_get_system_info");
    if (!get_info) return 4;
    get_info(&info);
    printf("core=%s %s need_fullpath=%d\n", info.library_name ?: "?", info.library_version ?: "?", info.need_fullpath);

    retro_set_environment(environment);
    retro_set_video_refresh(video);
    retro_set_audio_sample(audio);
    retro_set_audio_sample_batch(audio_batch);
    retro_set_input_poll(input_poll);
    retro_set_input_state(input_state);
    if (getenv("HARNESS_TRACE")) fprintf(stderr, "retro_init begin\n");
    retro_init();
    if (getenv("HARNESS_TRACE")) fprintf(stderr, "retro_init end\n");
    if (getenv("HARNESS_TRACE")) fprintf(stderr, "reset after init requested=%d done=%d\n", hw_requested, context_reset_done);
    reset_context_if_ready();

    file = fopen(argv[2], "rb");
    if (!file) {
        perror("content");
        return 5;
    }
    fseek(file, 0, SEEK_END);
    length = ftell(file);
    rewind(file);
    rom = malloc((size_t)length);
    if (!rom || fread(rom, 1, (size_t)length, file) != (size_t)length) return 6;
    fclose(file);
    game = (struct game_info){argv[2], info.need_fullpath ? NULL : rom, (size_t)length, NULL};
    if (!retro_load_game(&game)) {
        fprintf(stderr, "load_game failed\n");
        return 7;
    }
    if (getenv("HARNESS_TRACE")) fprintf(stderr, "retro_load_game end; reset requested=%d done=%d\n", hw_requested, context_reset_done);
    reset_context_if_ready();

    /* PPSSPP finishes kernel and asset boot on a worker thread. Real frontends
     * pace retro_run; wait for audio so state serialization runs on the fully
     * booted core instead of its provisional boot state. */
    if (!strncmp(info.library_name ? info.library_name : "", "PPSSPP", 6)) {
        const double deadline = monotonic_seconds() + 10.0;
        while (!audio_samples && monotonic_seconds() < deadline) {
            retro_run();
            usleep(1000);
        }
        if (getenv("HARNESS_TRACE"))
            fprintf(stderr, "boot output frames=%u audio=%zu remaining=%.3f\n", video_frames, audio_samples, deadline - monotonic_seconds());
    }

    last_frame = NULL;
    for (int i = 0; i < warmup_frames; i++) retro_run();
    state_size = retro_serialize_size();
    printf("serialize_size=%zu\n", state_size);
    if (!state_size || getenv("HARNESS_SKIP_STATE")) {
        audio_samples = 0;
        for (int i = 0; i < 40; i++) {
            retro_run();
            first = mix(first, frame_digest());
        }
        printf("frames=40 video_digest=%016llx replay=%s deterministic=no audio_a=%zu framebuffer=%ux%u fmt=%u\n",
               (unsigned long long)first, state_size ? "skipped" : "unsupported", audio_samples,
               last_width, last_height, pixel_format);
        goto cleanup;
    }
    state = malloc(state_size);
    if (getenv("HARNESS_TRACE")) fprintf(stderr, "serialize buffer=%p size=%zu\n", state, state_size);
    if (!state) return 9;
    bool core_serialized = retro_serialize(state, state_size);
    if (getenv("HARNESS_TRACE")) fprintf(stderr, "retro_serialize returned %d\n", core_serialized ? 1 : 0);
    if (!core_serialized) {
        fprintf(stderr, "retro_serialize returned false for advertised size %zu\n", state_size);
        result = 9;
        goto cleanup;
    }
    if (getenv("HARNESS_TRACE")) fprintf(stderr, "serialize done\n");

    audio_samples = 0;
    audio_nonzero = 0;
    audio_digest = FNV1A_OFFSET_BASIS;
    for (int i = 0; i < 40; i++) {
        size_t before = audio_samples;
        retro_run();
        sample_counts[i] = audio_samples - before;
        first = mix(first, frame_digest());
    }
    if (getenv("HARNESS_TRACE")) fprintf(stderr, "first replay done\n");
    first_audio = audio_samples;
    first_pcm = audio_digest;
    first_nonzero = audio_nonzero;
    if (!retro_unserialize(state, state_size)) {
        fprintf(stderr, "retro_unserialize returned false for size %zu\n", state_size);
        result = 10;
        goto cleanup;
    }
    audio_samples = 0;
    audio_nonzero = 0;
    audio_digest = FNV1A_OFFSET_BASIS;
    for (int i = 0; i < 40; i++) {
        size_t before = audio_samples;
        retro_run();
        if (audio_samples - before != sample_counts[i])
            cadence_matches = false;
        second = mix(second, frame_digest());
    }
    second_audio = audio_samples;

    out = fopen("/tmp/saved.state", "wb");
    if (out) {
        fwrite(state, 1, state_size, out);
        fclose(out);
    }
    printf("frames=40 video_digest=%016llx replay=%016llx deterministic=%s audio_a=%zu audio_b=%zu framebuffer=%ux%u fmt=%u\n",
           (unsigned long long)first, (unsigned long long)second,
           first == second ? "yes" : "NO", first_audio, second_audio,
           last_width, last_height, pixel_format);

    result = first == second ? 0 : 11;
    if (require_audio_replay) {
        bool audio_matches = cadence_matches && first_audio == second_audio && first_pcm == audio_digest;
        printf("audio_pcm=%016llx/%016llx nonzero=%zu/%zu cadence=%s\n",
               (unsigned long long)first_pcm, (unsigned long long)audio_digest,
               first_nonzero, audio_nonzero, cadence_matches ? "yes" : "NO");
        if (!audio_matches || (getenv("HARNESS_REQUIRE_SIGNAL") && !first_nonzero)) result = 14;
    }
    if (invalid_frame_layout) {
        fprintf(stderr, "invalid framebuffer layout: %ux%u pitch=%zu fmt=%u\n",
                last_width, last_height, last_pitch, pixel_format);
        result = 13;
    }

cleanup:
    free(state);
    free(rom);
    retro_unload_game();
    if (hw.context_destroy) hw.context_destroy();
    retro_deinit();
    dlclose(library);
    return result;
}
