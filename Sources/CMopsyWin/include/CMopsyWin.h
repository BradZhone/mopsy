// What MopsyWin needs from Windows that Swift can't reach directly: Direct2D and DirectWrite (COM interfaces with
// no C declarations), plus a few Windows 10 calls and macros the WinSDK module doesn't import.
#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Direct2D and DirectWrite for one window. Everything is in DIPs; the render target is made at the first frame
/// and released with the canvas, so a hidden flyout holds none of it.
typedef struct MopsyCanvas MopsyCanvas;

/// `locale`: a NUL-terminated UTF-16 name such as "zh-cn", for font fallback. `software`: the CPU rasterizer
/// instead of the GPU. Null if Direct2D or DirectWrite is unavailable.
MopsyCanvas *mopsy_canvas_create(void *hwnd, const uint16_t *locale, int software);
void mopsy_canvas_destroy(MopsyCanvas *c);
/// Starts a frame of `width`×`height` pixels at `dpi`, cleared to `argb`. 0 if no render target could be made.
int mopsy_canvas_begin(MopsyCanvas *c, uint32_t width, uint32_t height, float dpi, uint32_t argb);
/// 0 when the device was lost; the next frame makes a new target.
int mopsy_canvas_end(MopsyCanvas *c);
void mopsy_canvas_fill(MopsyCanvas *c, float x, float y, float w, float h, float radius, uint32_t argb);
void mopsy_canvas_stroke(MopsyCanvas *c, float x, float y, float w, float h, float radius, float width, uint32_t argb);
void mopsy_canvas_clip(MopsyCanvas *c, float x, float y, float w, float h);
void mopsy_canvas_unclip(MopsyCanvas *c);
/// One line, vertically centred in the rectangle, ellipsised when it doesn't fit. `align`: 0 leading, 1 centre, 2 trailing.
void mopsy_canvas_text(MopsyCanvas *c, const uint16_t *text, uint32_t length, float x, float y, float w, float h,
                       float size, int semibold, int align, uint32_t argb);
/// The width of one line of text, in DIPs.
float mopsy_canvas_measure(MopsyCanvas *c, const uint16_t *text, uint32_t length, float size, int semibold);

/// Per-monitor DPI awareness v2, for the whole process. 0 if it was already set or isn't supported.
int mopsy_set_dpi_awareness(void);
uint32_t mopsy_dpi_for_window(void *hwnd);
/// The effective DPI of the monitor nearest a screen point.
uint32_t mopsy_dpi_for_point(int32_t x, int32_t y);
/// A dark or light frame, and on Windows 11 rounded corners.
void mopsy_style_popup(void *hwnd, int dark);
/// The user's accent colour, 0xRRGGBB.
uint32_t mopsy_accent_color(void);
/// `system`: the taskbar's setting (SystemUsesLightTheme); otherwise apps' (AppsUseLightTheme).
int mopsy_light_theme(int system);
int mopsy_high_contrast(void);
/// An HICON from `size`×`size` BGRA pixels, top row first, straight alpha. Destroy it with DestroyIcon.
void *mopsy_make_icon(const uint8_t *bgra, int size);

/// The per-user autostart entry `name` under HKCU\Software\Microsoft\Windows\CurrentVersion\Run: set to
/// `command`, deleted, or read into `buffer` (`chars` UTF-16 units). Each returns 1 on success.
int mopsy_run_entry_set(const uint16_t *name, const uint16_t *command);
int mopsy_run_entry_delete(const uint16_t *name);
int mopsy_run_entry_get(const uint16_t *name, uint16_t *buffer, uint32_t chars);

/// The user's own PATH (HKCU\Environment\Path, unexpanded): read into `buffer` (empty if there is none), or
/// replaced, which also tells running programs the environment changed. Each returns 1 on success.
int mopsy_user_path_get(uint16_t *buffer, uint32_t chars);
int mopsy_user_path_set(const uint16_t *value);

/// Writes a .lnk at `link` that starts `target` with `arguments`, minimized. 1 on success.
int mopsy_shortcut_create(const uint16_t *link, const uint16_t *target, const uint16_t *arguments, const uint16_t *description);

/// Windows CNG (bcrypt) for the assistant's key file: the same bytes CryptoKit and swift-crypto give elsewhere.
/// Each returns 1 on success, 0 on failure. A pointer may be null when its length is 0.
///
/// `count` bytes from the system's preferred random generator.
int mopsy_random(uint8_t *buffer, uint32_t count);
/// HKDF-SHA256 (RFC 5869), extract then expand: `out_len` bytes (at most 8160) into `out`.
int mopsy_hkdf_sha256(const uint8_t *ikm, uint32_t ikm_len, const uint8_t *salt, uint32_t salt_len,
                      const uint8_t *info, uint32_t info_len, uint8_t *out, uint32_t out_len);
/// AES-256-GCM with a 32-byte `key` and a 12-byte `nonce`, `aad` authenticated too: `length` bytes of `plain` into
/// `cipher` (the same length) and the 16-byte tag into `tag`.
int mopsy_aes_gcm_seal(const uint8_t *key, const uint8_t *nonce, const uint8_t *aad, uint32_t aad_len,
                       const uint8_t *plain, uint32_t length, uint8_t *cipher, uint8_t *tag);
/// The reverse. 0, with `plain` zeroed, when the tag doesn't match (wrong key, or changed bytes or aad).
int mopsy_aes_gcm_open(const uint8_t *key, const uint8_t *nonce, const uint8_t *aad, uint32_t aad_len,
                       const uint8_t *cipher, uint32_t length, const uint8_t *tag, uint8_t *plain);

#ifdef __cplusplus
}
#endif
