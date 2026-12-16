#ifdef _WIN32
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <d2d1.h>
#include <dwrite.h>
#include <dwmapi.h>
#include <shellscalingapi.h>
#include <shlobj.h>
#include <objbase.h>
#include <bcrypt.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

#include "CMopsyWin.h"

namespace {

template <class T> void release(T *&p) {
    if (p) { p->Release(); p = nullptr; }
}

struct Format {
    float size;
    int semibold, align;
    IDWriteTextFormat *format;
    IDWriteInlineObject *ellipsis;
};

const int maxFormats = 32;

D2D1_COLOR_F color(uint32_t argb) {
    return D2D1::ColorF(((argb >> 16) & 0xFF) / 255.0f, ((argb >> 8) & 0xFF) / 255.0f, (argb & 0xFF) / 255.0f, ((argb >> 24) & 0xFF) / 255.0f);
}

D2D1_RECT_F rect(float x, float y, float w, float h) { return D2D1::RectF(x, y, x + w, y + h); }

}  // namespace

struct MopsyCanvas {
    HWND hwnd;
    int software;
    ID2D1Factory *d2d;
    IDWriteFactory *dwrite;
    ID2D1HwndRenderTarget *target;
    ID2D1SolidColorBrush *brush;
    Format formats[maxFormats];
    int formatCount;
    wchar_t family[64];
    wchar_t locale[32];
};

static void releaseTarget(MopsyCanvas *c) {
    release(c->brush);
    release(c->target);
}

static IDWriteTextFormat *format(MopsyCanvas *c, float size, int semibold, int align) {
    for (int i = 0; i < c->formatCount; i++) {
        Format &f = c->formats[i];
        if (f.size == size && f.semibold == semibold && f.align == align) return f.format;
    }
    if (c->formatCount == maxFormats) return c->formats[0].format;
    IDWriteTextFormat *f = nullptr;
    if (FAILED(c->dwrite->CreateTextFormat(c->family, nullptr, semibold ? DWRITE_FONT_WEIGHT_SEMI_BOLD : DWRITE_FONT_WEIGHT_NORMAL,
                                           DWRITE_FONT_STYLE_NORMAL, DWRITE_FONT_STRETCH_NORMAL, size, c->locale, &f)))
        return nullptr;
    f->SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP);
    f->SetParagraphAlignment(DWRITE_PARAGRAPH_ALIGNMENT_CENTER);
    f->SetTextAlignment(align == 1 ? DWRITE_TEXT_ALIGNMENT_CENTER : align == 2 ? DWRITE_TEXT_ALIGNMENT_TRAILING : DWRITE_TEXT_ALIGNMENT_LEADING);
    IDWriteInlineObject *ellipsis = nullptr;
    if (SUCCEEDED(c->dwrite->CreateEllipsisTrimmingSign(f, &ellipsis))) {
        DWRITE_TRIMMING trimming = {DWRITE_TRIMMING_GRANULARITY_CHARACTER, 0, 0};
        f->SetTrimming(&trimming, ellipsis);
    }
    c->formats[c->formatCount++] = Format{size, semibold, align, f, ellipsis};
    return f;
}

extern "C" {

MopsyCanvas *mopsy_canvas_create(void *hwnd, const uint16_t *locale, int software) {
    MopsyCanvas *c = static_cast<MopsyCanvas *>(calloc(1, sizeof(MopsyCanvas)));
    if (!c) return nullptr;
    c->hwnd = static_cast<HWND>(hwnd);
    c->software = software;
    D2D1_FACTORY_OPTIONS options = {};
    if (FAILED(D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, __uuidof(ID2D1Factory), &options, reinterpret_cast<void **>(&c->d2d))) ||
        FAILED(DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, __uuidof(IDWriteFactory), reinterpret_cast<IUnknown **>(&c->dwrite)))) {
        mopsy_canvas_destroy(c);
        return nullptr;
    }
    wcsncpy_s(c->locale, 32, reinterpret_cast<const wchar_t *>(locale), _TRUNCATE);
    // Windows 11's UI font, where it is installed; Segoe UI on Windows 10.
    wcscpy_s(c->family, 64, L"Segoe UI");
    IDWriteFontCollection *fonts = nullptr;
    if (SUCCEEDED(c->dwrite->GetSystemFontCollection(&fonts, FALSE))) {
        UINT32 index = 0;
        BOOL exists = FALSE;
        if (SUCCEEDED(fonts->FindFamilyName(L"Segoe UI Variable Text", &index, &exists)) && exists) wcscpy_s(c->family, 64, L"Segoe UI Variable Text");
        fonts->Release();
    }
    return c;
}

void mopsy_canvas_destroy(MopsyCanvas *c) {
    if (!c) return;
    releaseTarget(c);
    for (int i = 0; i < c->formatCount; i++) {
        release(c->formats[i].ellipsis);
        release(c->formats[i].format);
    }
    release(c->dwrite);
    release(c->d2d);
    free(c);
}

int mopsy_canvas_begin(MopsyCanvas *c, uint32_t width, uint32_t height, float dpi, uint32_t argb) {
    if (!c->target) {
        D2D1_RENDER_TARGET_PROPERTIES props = D2D1::RenderTargetProperties(c->software ? D2D1_RENDER_TARGET_TYPE_SOFTWARE : D2D1_RENDER_TARGET_TYPE_DEFAULT);
        D2D1_HWND_RENDER_TARGET_PROPERTIES hwndProps = D2D1::HwndRenderTargetProperties(c->hwnd, D2D1::SizeU(width, height), D2D1_PRESENT_OPTIONS_IMMEDIATELY);
        if (FAILED(c->d2d->CreateHwndRenderTarget(props, hwndProps, &c->target))) return 0;
        if (FAILED(c->target->CreateSolidColorBrush(D2D1::ColorF(0, 0, 0, 1), &c->brush))) {
            releaseTarget(c);
            return 0;
        }
    } else {
        D2D1_SIZE_U size = c->target->GetPixelSize();
        if (size.width != width || size.height != height) c->target->Resize(D2D1::SizeU(width, height));
    }
    c->target->SetDpi(dpi, dpi);
    c->target->BeginDraw();
    c->target->Clear(color(argb));
    return 1;
}

int mopsy_canvas_end(MopsyCanvas *c) {
    if (!c->target) return 0;
    HRESULT hr = c->target->EndDraw();
    if (hr == D2DERR_RECREATE_TARGET) {
        releaseTarget(c);
        return 0;
    }
    return SUCCEEDED(hr) ? 1 : 0;
}

void mopsy_canvas_fill(MopsyCanvas *c, float x, float y, float w, float h, float radius, uint32_t argb) {
    if (!c->target) return;
    c->brush->SetColor(color(argb));
    if (radius > 0) c->target->FillRoundedRectangle(D2D1::RoundedRect(rect(x, y, w, h), radius, radius), c->brush);
    else c->target->FillRectangle(rect(x, y, w, h), c->brush);
}

void mopsy_canvas_stroke(MopsyCanvas *c, float x, float y, float w, float h, float radius, float width, uint32_t argb) {
    if (!c->target) return;
    c->brush->SetColor(color(argb));
    c->target->DrawRoundedRectangle(D2D1::RoundedRect(rect(x, y, w, h), radius, radius), c->brush, width);
}

void mopsy_canvas_clip(MopsyCanvas *c, float x, float y, float w, float h) {
    if (c->target) c->target->PushAxisAlignedClip(rect(x, y, w, h), D2D1_ANTIALIAS_MODE_ALIASED);
}

void mopsy_canvas_unclip(MopsyCanvas *c) {
    if (c->target) c->target->PopAxisAlignedClip();
}

void mopsy_canvas_text(MopsyCanvas *c, const uint16_t *text, uint32_t length, float x, float y, float w, float h,
                       float size, int semibold, int align, uint32_t argb) {
    if (!c->target || w <= 0) return;
    IDWriteTextFormat *f = format(c, size, semibold, align);
    if (!f) return;
    c->brush->SetColor(color(argb));
    c->target->DrawText(reinterpret_cast<const WCHAR *>(text), length, f, rect(x, y, w, h), c->brush, D2D1_DRAW_TEXT_OPTIONS_CLIP);
}

float mopsy_canvas_measure(MopsyCanvas *c, const uint16_t *text, uint32_t length, float size, int semibold) {
    IDWriteTextFormat *f = format(c, size, semibold, 0);
    if (!f) return length * size * 0.6f;
    IDWriteTextLayout *layout = nullptr;
    if (FAILED(c->dwrite->CreateTextLayout(reinterpret_cast<const WCHAR *>(text), length, f, 100000.0f, 1000.0f, &layout))) return length * size * 0.6f;
    DWRITE_TEXT_METRICS m = {};
    layout->GetMetrics(&m);
    layout->Release();
    return m.widthIncludingTrailingWhitespace;
}

int mopsy_set_dpi_awareness(void) { return SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2) ? 1 : 0; }

uint32_t mopsy_dpi_for_window(void *hwnd) {
    UINT dpi = GetDpiForWindow(static_cast<HWND>(hwnd));
    return dpi ? dpi : 96;
}

uint32_t mopsy_dpi_for_point(int32_t x, int32_t y) {
    POINT p = {x, y};
    UINT dx = 96, dy = 96;
    if (FAILED(GetDpiForMonitor(MonitorFromPoint(p, MONITOR_DEFAULTTONEAREST), MDT_EFFECTIVE_DPI, &dx, &dy))) return 96;
    return dx;
}

void mopsy_style_popup(void *hwnd, int dark) {
    HWND h = static_cast<HWND>(hwnd);
    BOOL useDark = dark ? TRUE : FALSE;
    DwmSetWindowAttribute(h, 20 /* DWMWA_USE_IMMERSIVE_DARK_MODE */, &useDark, sizeof useDark);
    int corner = 2;  // DWMWCP_ROUND; Windows 10 refuses the attribute and keeps square corners.
    DwmSetWindowAttribute(h, 33 /* DWMWA_WINDOW_CORNER_PREFERENCE */, &corner, sizeof corner);
}

uint32_t mopsy_accent_color(void) {
    DWORD v = 0, size = sizeof v;
    // 0xAABBGGRR, the colour Settings › Personalisation › Colours shows.
    if (RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\DWM", L"AccentColor", RRF_RT_REG_DWORD, nullptr, &v, &size) == ERROR_SUCCESS)
        return ((v & 0xFF) << 16) | (v & 0xFF00) | ((v >> 16) & 0xFF);
    DWORD argb = 0;
    BOOL opaque = FALSE;
    if (SUCCEEDED(DwmGetColorizationColor(&argb, &opaque))) return argb & 0xFFFFFF;
    return 0x0067C0;
}

int mopsy_light_theme(int system) {
    // Missing values mean Windows 10's defaults: a dark taskbar, light apps.
    DWORD v = system ? 0 : 1, size = sizeof v;
    RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
                 system ? L"SystemUsesLightTheme" : L"AppsUseLightTheme", RRF_RT_REG_DWORD, nullptr, &v, &size);
    return v != 0;
}

int mopsy_high_contrast(void) {
    HIGHCONTRASTW hc = {};
    hc.cbSize = sizeof hc;
    return SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof hc, &hc, 0) && (hc.dwFlags & HCF_HIGHCONTRASTON) ? 1 : 0;
}

void *mopsy_make_icon(const uint8_t *bgra, int size) {
    BITMAPV5HEADER bi = {};
    bi.bV5Size = sizeof bi;
    bi.bV5Width = size;
    bi.bV5Height = -size;  // top row first
    bi.bV5Planes = 1;
    bi.bV5BitCount = 32;
    bi.bV5Compression = BI_BITFIELDS;
    bi.bV5RedMask = 0x00FF0000;
    bi.bV5GreenMask = 0x0000FF00;
    bi.bV5BlueMask = 0x000000FF;
    bi.bV5AlphaMask = 0xFF000000;
    void *bits = nullptr;
    HDC dc = GetDC(nullptr);
    HBITMAP colorBitmap = CreateDIBSection(dc, reinterpret_cast<BITMAPINFO *>(&bi), DIB_RGB_COLORS, &bits, nullptr, 0);
    ReleaseDC(nullptr, dc);
    if (!colorBitmap) return nullptr;
    memcpy(bits, bgra, static_cast<size_t>(size) * size * 4);
    // The mask is unused with an alpha channel, but must exist; rows are padded to 16 bits.
    void *zeros = calloc(static_cast<size_t>((size + 15) / 16 * 2) * size, 1);
    HBITMAP mask = CreateBitmap(size, size, 1, 1, zeros);
    free(zeros);
    ICONINFO ii = {};
    ii.fIcon = TRUE;
    ii.hbmMask = mask;
    ii.hbmColor = colorBitmap;
    HICON icon = CreateIconIndirect(&ii);
    DeleteObject(colorBitmap);
    DeleteObject(mask);
    return icon;
}

static const wchar_t *runKey = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";

int mopsy_run_entry_set(const uint16_t *name, const uint16_t *command) {
    const wchar_t *value = reinterpret_cast<const wchar_t *>(command);
    DWORD bytes = static_cast<DWORD>((wcslen(value) + 1) * sizeof(wchar_t));
    return RegSetKeyValueW(HKEY_CURRENT_USER, runKey, reinterpret_cast<const wchar_t *>(name), REG_SZ, value, bytes) == ERROR_SUCCESS ? 1 : 0;
}

int mopsy_run_entry_delete(const uint16_t *name) {
    return RegDeleteKeyValueW(HKEY_CURRENT_USER, runKey, reinterpret_cast<const wchar_t *>(name)) == ERROR_SUCCESS ? 1 : 0;
}

int mopsy_run_entry_get(const uint16_t *name, uint16_t *buffer, uint32_t chars) {
    DWORD bytes = chars * sizeof(wchar_t);
    return RegGetValueW(HKEY_CURRENT_USER, runKey, reinterpret_cast<const wchar_t *>(name), RRF_RT_REG_SZ, nullptr, buffer, &bytes) == ERROR_SUCCESS ? 1 : 0;
}

static const wchar_t *environmentKey = L"Environment";

int mopsy_user_path_get(uint16_t *buffer, uint32_t chars) {
    DWORD bytes = chars * sizeof(wchar_t);
    // RRF_NOEXPAND: keep %USERPROFILE% and friends as they are, so writing it back changes nothing else.
    LSTATUS s = RegGetValueW(HKEY_CURRENT_USER, environmentKey, L"Path", RRF_RT_REG_SZ | RRF_RT_REG_EXPAND_SZ | RRF_NOEXPAND,
                             nullptr, buffer, &bytes);
    if (s == ERROR_FILE_NOT_FOUND) { if (chars) buffer[0] = 0; return 1; }
    return s == ERROR_SUCCESS ? 1 : 0;
}

int mopsy_user_path_set(const uint16_t *value) {
    const wchar_t *v = reinterpret_cast<const wchar_t *>(value);
    DWORD bytes = static_cast<DWORD>((wcslen(v) + 1) * sizeof(wchar_t));
    if (RegSetKeyValueW(HKEY_CURRENT_USER, environmentKey, L"Path", REG_EXPAND_SZ, v, bytes) != ERROR_SUCCESS) return 0;
    // New terminals and Explorer pick the change up without signing out.
    DWORD_PTR result;
    SendMessageTimeoutW(HWND_BROADCAST, WM_SETTINGCHANGE, 0, reinterpret_cast<LPARAM>(L"Environment"), SMTO_ABORTIFHUNG, 2000, &result);
    return 1;
}

int mopsy_shortcut_create(const uint16_t *link, const uint16_t *target, const uint16_t *arguments, const uint16_t *description) {
    HRESULT init = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    IShellLinkW *shell = nullptr;
    IPersistFile *file = nullptr;
    int ok = 0;
    if (SUCCEEDED(CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER, IID_IShellLinkW, reinterpret_cast<void **>(&shell)))) {
        shell->SetPath(reinterpret_cast<const wchar_t *>(target));
        shell->SetArguments(reinterpret_cast<const wchar_t *>(arguments));
        shell->SetDescription(reinterpret_cast<const wchar_t *>(description));
        // mopsy.exe is a console program: start it minimized so the console it gets doesn't flash up.
        shell->SetShowCmd(SW_SHOWMINNOACTIVE);
        if (SUCCEEDED(shell->QueryInterface(IID_IPersistFile, reinterpret_cast<void **>(&file)))) {
            ok = SUCCEEDED(file->Save(reinterpret_cast<const wchar_t *>(link), TRUE)) ? 1 : 0;
        }
    }
    release(file);
    release(shell);
    if (SUCCEEDED(init)) CoUninitialize();
    return ok;
}

}  // extern "C"

// MARK: CNG for the assistant's key file
// HKDF-SHA256 is written out over BCrypt's HMAC (RFC 5869 is two short loops), so it doesn't depend on
// BCryptKeyDerivation's HKDF, which older Windows 10 builds lack.

namespace {

const uint32_t sha256Size = 32;
const uint32_t gcmNonceSize = 12;
const uint32_t gcmTagSize = 16;

// One HMAC-SHA256 over up to three pieces (a piece of length 0 is skipped) into `out` (32 bytes). `alg` was opened
// with BCRYPT_ALG_HANDLE_HMAC_FLAG.
int hmacSha256(BCRYPT_ALG_HANDLE alg, const uint8_t *key, uint32_t keyLength, const uint8_t *a, uint32_t aLength,
               const uint8_t *b, uint32_t bLength, const uint8_t *c, uint32_t cLength, uint8_t *out) {
    BCRYPT_HASH_HANDLE hash = nullptr;
    if (!BCRYPT_SUCCESS(BCryptCreateHash(alg, &hash, nullptr, 0, const_cast<PUCHAR>(key), keyLength, 0))) return 0;
    const uint8_t *pieces[3] = {a, b, c};
    const uint32_t lengths[3] = {aLength, bLength, cLength};
    int ok = 1;
    for (int i = 0; i < 3 && ok; i++) {
        if (lengths[i] && !BCRYPT_SUCCESS(BCryptHashData(hash, const_cast<PUCHAR>(pieces[i]), lengths[i], 0))) ok = 0;
    }
    if (ok && !BCRYPT_SUCCESS(BCryptFinishHash(hash, out, sha256Size, 0))) ok = 0;
    BCryptDestroyHash(hash);
    return ok;
}

// An AES-256 key in GCM mode. On success the caller destroys `key` and closes `alg`.
int gcmKey(const uint8_t *secret, BCRYPT_ALG_HANDLE *alg, BCRYPT_KEY_HANDLE *key) {
    *alg = nullptr;
    *key = nullptr;
    if (!BCRYPT_SUCCESS(BCryptOpenAlgorithmProvider(alg, BCRYPT_AES_ALGORITHM, nullptr, 0))) return 0;
    if (BCRYPT_SUCCESS(BCryptSetProperty(*alg, BCRYPT_CHAINING_MODE, reinterpret_cast<PUCHAR>(const_cast<wchar_t *>(BCRYPT_CHAIN_MODE_GCM)),
                                         sizeof(BCRYPT_CHAIN_MODE_GCM), 0)) &&
        BCRYPT_SUCCESS(BCryptGenerateSymmetricKey(*alg, key, nullptr, 0, const_cast<PUCHAR>(secret), 32, 0))) {
        return 1;
    }
    BCryptCloseAlgorithmProvider(*alg, 0);
    *alg = nullptr;
    return 0;
}

}  // namespace

extern "C" {

int mopsy_random(uint8_t *buffer, uint32_t count) {
    if (count == 0) return 1;
    return BCRYPT_SUCCESS(BCryptGenRandom(nullptr, buffer, count, BCRYPT_USE_SYSTEM_PREFERRED_RNG)) ? 1 : 0;
}

int mopsy_hkdf_sha256(const uint8_t *ikm, uint32_t ikm_len, const uint8_t *salt, uint32_t salt_len,
                      const uint8_t *info, uint32_t info_len, uint8_t *out, uint32_t out_len) {
    if (out_len == 0 || out_len > 255 * sha256Size) return 0;
    BCRYPT_ALG_HANDLE alg = nullptr;
    if (!BCRYPT_SUCCESS(BCryptOpenAlgorithmProvider(&alg, BCRYPT_SHA256_ALGORITHM, nullptr, BCRYPT_ALG_HANDLE_HMAC_FLAG))) return 0;
    uint8_t zeros[sha256Size] = {0};
    uint8_t prk[sha256Size];
    uint8_t block[sha256Size];
    // Extract: PRK = HMAC(salt, IKM). No salt means HashLen zero bytes (RFC 5869, 2.2).
    int ok = hmacSha256(alg, salt_len ? salt : zeros, salt_len ? salt_len : sha256Size, ikm, ikm_len, nullptr, 0, nullptr, 0, prk);
    // Expand: T(n) = HMAC(PRK, T(n-1) | info | n), with T(0) empty; the output is T(1) | T(2) | … cut to out_len.
    uint32_t done = 0;
    for (uint8_t n = 1; ok && done < out_len; n++) {
        ok = hmacSha256(alg, prk, sha256Size, block, n == 1 ? 0 : sha256Size, info, info_len, &n, 1, block);
        uint32_t take = out_len - done;
        if (take > sha256Size) take = sha256Size;
        if (ok) memcpy(out + done, block, take);
        done += take;
    }
    SecureZeroMemory(prk, sizeof(prk));
    SecureZeroMemory(block, sizeof(block));
    BCryptCloseAlgorithmProvider(alg, 0);
    if (!ok) SecureZeroMemory(out, out_len);
    return ok;
}

int mopsy_aes_gcm_seal(const uint8_t *key, const uint8_t *nonce, const uint8_t *aad, uint32_t aad_len,
                       const uint8_t *plain, uint32_t length, uint8_t *cipher, uint8_t *tag) {
    BCRYPT_ALG_HANDLE alg;
    BCRYPT_KEY_HANDLE handle;
    if (!gcmKey(key, &alg, &handle)) return 0;
    BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO mode;
    BCRYPT_INIT_AUTH_MODE_INFO(mode);
    mode.pbNonce = const_cast<PUCHAR>(nonce);
    mode.cbNonce = gcmNonceSize;
    mode.pbAuthData = aad_len ? const_cast<PUCHAR>(aad) : nullptr;
    mode.cbAuthData = aad_len;
    mode.pbTag = tag;
    mode.cbTag = gcmTagSize;
    ULONG written = 0;
    NTSTATUS status = BCryptEncrypt(handle, const_cast<PUCHAR>(plain), length, &mode, nullptr, 0, cipher, length, &written, 0);
    BCryptDestroyKey(handle);
    BCryptCloseAlgorithmProvider(alg, 0);
    return BCRYPT_SUCCESS(status) && written == length ? 1 : 0;
}

int mopsy_aes_gcm_open(const uint8_t *key, const uint8_t *nonce, const uint8_t *aad, uint32_t aad_len,
                       const uint8_t *cipher, uint32_t length, const uint8_t *tag, uint8_t *plain) {
    BCRYPT_ALG_HANDLE alg;
    BCRYPT_KEY_HANDLE handle;
    if (!gcmKey(key, &alg, &handle)) return 0;
    BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO mode;
    BCRYPT_INIT_AUTH_MODE_INFO(mode);
    mode.pbNonce = const_cast<PUCHAR>(nonce);
    mode.cbNonce = gcmNonceSize;
    mode.pbAuthData = aad_len ? const_cast<PUCHAR>(aad) : nullptr;
    mode.cbAuthData = aad_len;
    mode.pbTag = const_cast<PUCHAR>(tag);
    mode.cbTag = gcmTagSize;
    ULONG written = 0;
    // A tag that doesn't match fails with STATUS_AUTH_TAG_MISMATCH.
    NTSTATUS status = BCryptDecrypt(handle, const_cast<PUCHAR>(cipher), length, &mode, nullptr, 0, plain, length, &written, 0);
    BCryptDestroyKey(handle);
    BCryptCloseAlgorithmProvider(alg, 0);
    int ok = BCRYPT_SUCCESS(status) && written == length ? 1 : 0;
    if (!ok && length) SecureZeroMemory(plain, length);
    return ok;
}

}  // extern "C"
#endif
