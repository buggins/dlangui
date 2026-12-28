// Written in the D programming language.

/**

This module contains implementation of Win32 platform support

Provides Win32Window and Win32Platform classes.

Usually you don't need to use this module directly.


Synopsis:

----
import dlangui.platforms.windows.winapp;
----

Copyright: Vadim Lopatin, 2014
License:   Boost License 1.0
Authors:   Vadim Lopatin, coolreader.org@gmail.com
*/
module dlangui.platforms.windows.winapp;

public import dlangui.core.config;

static if (BACKEND_WIN32):

import core.runtime;
import core.sys.windows.windows;
import std.string;
import std.utf;
import std.stdio;
import std.algorithm;
import std.file;
import dlangui.platforms.common.platform;
import dlangui.platforms.windows.win32fonts;
import dlangui.platforms.windows.win32drawbuf;
import dlangui.widgets.styles;
import dlangui.widgets.widget;
import dlangui.graphics.drawbuf;
import dlangui.graphics.images;
import dlangui.graphics.fonts;
import dlangui.core.logger;
import dlangui.core.files;

static if (ENABLE_OPENGL) {
    import dlangui.graphics.glsupport;

    // for glContextIsCurrentFunc: the shared context is current only while a window is painted (#1250)
    private bool wglContextIsCurrent() {
        return sharedGLContext._hGLRC !is null && wglGetCurrentContext() is sharedGLContext._hGLRC;
    }
}

// specify debug=DebugMouseEvents for logging mouse handling
// specify debug=DebugRedraw for logging drawing and layouts handling
// specify debug=DebugKeys for logging of key events

pragma(lib, "gdi32.lib");
pragma(lib, "user32.lib");

immutable WIN_CLASS_NAME = "DLANGUI_APP";

/* This is a pretty dirty hack to get multisampling to work */
private __gshared bool isInitialized = false;

__gshared HINSTANCE _hInstance;
__gshared int _cmdShow;

// TODO: Encapsulate this better
private string GetErrorMessage(DWORD error) @trusted
{
    char[] err = new char[256];
    err[0 .. $] = 0;
    int chars = FormatMessageA(FORMAT_MESSAGE_FROM_SYSTEM, NULL, error,
            MAKELANGID(LANG_ENGLISH, SUBLANG_DEFAULT), err.ptr, 255, NULL);
    return cast(string) err[0 .. chars];
}

static if (ENABLE_OPENGL) {

  // WGL stuff

  // WGL_ARB_pixel_format
  enum WGL_DRAW_TO_WINDOW_ARB  = 0x2001;
  enum WGL_DRAW_TO_BITMAP_ARB  = 0x2002;
  enum WGL_ACCELERATION_ARB    = 0x2003;
  enum WGL_SUPPORT_GDI_ARB     = 0x200F;
  enum WGL_SUPPORT_OPENGL_ARB  = 0x2010;
  enum WGL_DOUBLE_BUFFER_ARB   = 0x2011;
  enum WGL_STEREO_ARB          = 0x2012;
  enum WGL_PIXEL_TYPE_ARB      = 0x2013;
  enum WGL_COLOR_BITS_ARB      = 0x2014;
  enum WGL_DEPTH_BITS_ARB      = 0x2022;
  enum WGL_STENCIL_BITS_ARB    = 0x2023;

  enum WGL_NO_ACCELERATION_ARB      = 0x2025;
  enum WGL_GENERIC_ACCELERATION_ARB = 0x2026;
  enum WGL_FULL_ACCELERATION_ARB    = 0x2027;

  enum WGL_TYPE_RGBA_ARB       = 0x202B;
  enum WGL_TYPE_COLORINDEX_ARB = 0x202C;

  // WGL_ARB_create_context_profile
  enum WGL_CONTEXT_MAJOR_VERSION_ARB = 0x2091;
  enum WGL_CONTEXT_MINOR_VERSION_ARB = 0x2092;
  enum WGL_CONTEXT_FLAGS_ARB         = 0x2094;
  enum WGL_CONTEXT_PROFILE_MASK_ARB  = 0x9126;

  // WGL_CONTEXT_FLAGS bits
  enum WGL_CONTEXT_DEBUG_BIT_ARB = 0x0001;
  enum WGL_CONTEXT_FORWARD_COMPATIBLE_BIT_ARB = 0x0002;

  // WGL_CONTEXT_PROFILE_MASK_ARB bits
  enum WGL_CONTEXT_CORE_PROFILE_BIT_ARB = 0x00000001;
  enum WGL_CONTEXT_COMPATIBILITY_PROFILE_BIT_ARB = 0x00000002;

  enum GL_NUM_EXTENSIONS = 0x821D;

  enum WGL_ALPHA_BITS_ARB = 0x201B;

  enum WGL_SAMPLE_BUFFERS_ARB = 0x2041;
  enum WGL_SAMPLES_ARB = 0x2042;

    bool setupPixelFormat(HDC hDC, int multisamples = 0)
    {
        PIXELFORMATDESCRIPTOR pfd = {
            PIXELFORMATDESCRIPTOR.sizeof,  /* size */
            1,                              /* version */
            PFD_SUPPORT_OPENGL |
                PFD_DRAW_TO_WINDOW |
                PFD_DOUBLEBUFFER,               /* support double-buffering */
            PFD_TYPE_RGBA,                  /* color type */
            24,                             /* prefered color depth */
            0, 0, 0, 0, 0, 0,               /* color bits (ignored) */
            0,                              /* no alpha buffer */
            0,                              /* alpha bits (ignored) */
            0,                              /* no accumulation buffer */
            0, 0, 0, 0,                     /* accum bits (ignored) */
            16,                             /* depth buffer */
            0,                              /* no stencil buffer */
            0,                              /* no auxiliary buffers */
            0,                              /* main layer PFD_MAIN_PLANE */
            0,                              /* reserved */
            0, 0, 0,                        /* no layer, visible, damage masks */
        };
        int pixelFormat;

        pixelFormat = multisamples > 0 ? sharedGLContext.multisampleFormat(hDC, multisamples) : ChoosePixelFormat(hDC, &pfd);
        if (pixelFormat == 0) {
            // no format with that many samples: the caller falls back to a window without multisampling (#1210)
            if (multisamples == 0)
                Log.e("ChoosePixelFormat failed.");
            return false;
        }

        if (SetPixelFormat(hDC, pixelFormat, &pfd) != TRUE) {
            Log.e("SetPixelFormat failed.");
            return false;
        }
        return true;
    }

    HPALETTE setupPalette(HDC hDC)
    {
        import core.stdc.stdlib;
        HPALETTE hPalette = NULL;
        int pixelFormat = GetPixelFormat(hDC);
        PIXELFORMATDESCRIPTOR pfd;
        LOGPALETTE* pPal;
        int paletteSize;

        DescribePixelFormat(hDC, pixelFormat, PIXELFORMATDESCRIPTOR.sizeof, &pfd);

        if (pfd.dwFlags & PFD_NEED_PALETTE) {
            paletteSize = 1 << pfd.cColorBits;
        } else {
            return null;
        }

        pPal = cast(LOGPALETTE*)
            malloc(LOGPALETTE.sizeof + paletteSize * PALETTEENTRY.sizeof);
        pPal.palVersion = 0x300;
        pPal.palNumEntries = cast(ushort)paletteSize;

        /* build a simple RGB color palette */
        {
            int redMask = (1 << pfd.cRedBits) - 1;
            int greenMask = (1 << pfd.cGreenBits) - 1;
            int blueMask = (1 << pfd.cBlueBits) - 1;
            int i;

            for (i=0; i<paletteSize; ++i) {
                pPal.palPalEntry[i].peRed = cast(ubyte)(
                    (((i >> pfd.cRedShift) & redMask) * 255) / redMask);
                pPal.palPalEntry[i].peGreen = cast(ubyte)(
                    (((i >> pfd.cGreenShift) & greenMask) * 255) / greenMask);
                pPal.palPalEntry[i].peBlue = cast(ubyte)(
                    (((i >> pfd.cBlueShift) & blueMask) * 255) / blueMask);
                pPal.palPalEntry[i].peFlags = 0;
            }
        }

        hPalette = CreatePalette(pPal);
        free(pPal);

        if (hPalette) {
            SelectPalette(hDC, hPalette, FALSE);
            RealizePalette(hDC);
        }

        return hPalette;
    }

    private __gshared bool BINDBC_GL3_RELOADED = false; // is this even used?
}

const uint CUSTOM_MESSAGE_ID = WM_USER + 1;

// HACK: To allow Drag & Drop when running as admin
extern(Windows) BOOL ChangeWindowMessageFilter(UINT message, DWORD dwFlag);
enum MSGFLT_ADD = 1;

static if (ENABLE_OPENGL) {

    alias PFNWGLCHOOSEPIXELFORMATARBPROC = extern(C) BOOL function(HDC hdc, const(int)* attributes, const(FLOAT)* fAttributes, UINT maxFormats, int* pixelFormat, UINT *numFormats);
    PFNWGLCHOOSEPIXELFORMATARBPROC wglChoosePixelFormatARB;

    alias PFNWGLCREATECONTEXTATTRIBSARBPROC = extern(C) HGLRC function(HDC hdc, HGLRC hShareContext, const int *attribList);
    PFNWGLCREATECONTEXTATTRIBSARBPROC wglCreateContextAttribsARB;

    /// Shared opengl context helper
    struct SharedGLContext {
        import bindbc.opengl;

        HGLRC _hGLRC; // opengl context
        HPALETTE _hPalette;
        bool _error;
        /// Init OpenGL context, if not yet initialized
        bool init(HDC hDC) {
            if (_hGLRC) {
                // just setup pixel format
                if (setupPixelFormat(hDC)) {
                    Log.i("OpenGL context already exists. Setting pixel format.");
                } else {
                    Log.e("Cannot setup pixel format");
                }
                return true;
            }
            if (_error)
                return false;
            if (setupPixelFormat(hDC)) {
                _hPalette = setupPalette(hDC);
                _hGLRC = wglCreateContext(hDC);
                if (_hGLRC) {
                    bind(hDC);
                    wglChoosePixelFormatARB = cast(PFNWGLCHOOSEPIXELFORMATARBPROC)wglGetProcAddress("wglChoosePixelFormatARB");
                    unbind(hDC);
                    return true;
                } else {
                    _error = true;
                    return false;
                }
            } else {
                Log.e("Cannot setup pixel format");
                _error = true;
                return false;
            }
        }

        bool initGLBindings(HDC hDC)
        {
            bind(hDC);
            scope(exit) unbind(hDC);
            // the only context, current while a window is painted: GL objects deleted at other times are queued
            glContextIsCurrentFunc = &wglContextIsCurrent;
            bool initialized = initGLSupport(Platform.instance.GLVersionMajor < 3);
            if (!initialized) {
                uninit();
                Log.e("Failed to init OpenGL shaders");
                _error = true;
                setOpenglEnabled(false); // for applications that ask, and for later windows
                return false;
            }
            return true;
        }

        /// A helper function to reinit a context to use multisampling; a failure doesn't set _error: init() can
        /// still create a context without multisampling (#1210)
        bool reinit(HDC hDC, int samples)
        {
            if(setupPixelFormat(hDC, samples))
            {
                _hPalette = setupPalette(hDC);
                _hGLRC = wglCreateContext(hDC);
                return _hGLRC !is null;
            }
            return false;
        }

        void uninit() {
            if (_hGLRC) {
                wglDeleteContext(_hGLRC);
                _hGLRC = null;
                // GL objects queued for deletion died with the context: their names may be reused by the next one
                // (re-created for every new window with multisampling) (#1250)
                discardPendingGLObjects();
            }
        }
        /// make this context current for DC
        void bind(HDC hDC) {
            if (!wglMakeCurrent(hDC, _hGLRC)) {
                import std.string : format;
                Log.e("wglMakeCurrent is failed. ", GetErrorMessage(GetLastError()));
            }
        }
        /// make null context current for DC
        void unbind(HDC hDC) {
            //wglMakeCurrent(hDC, null);
            wglMakeCurrent(null, null);
        }
        void swapBuffers(HDC hDC) {
            SwapBuffers(hDC);
        }

        private alias PFNWGLSWAPINTERVALEXTPROC = extern(Windows) BOOL function(int interval) nothrow @nogc;
        private alias PFNWGLGETEXTENSIONSSTRINGEXTPROC = extern(Windows) const(char)* function() nothrow @nogc;
        private alias PFNWGLGETEXTENSIONSSTRINGARBPROC = extern(Windows) const(char)* function(HDC hdc) nothrow @nogc;

        /// the context wglSwapIntervalEXT was looked up for (the context is re-created for multisampling)
        private HGLRC _swapIntervalContext;
        private PFNWGLSWAPINTERVALEXTPROC _wglSwapIntervalEXT;
        /// the interval for top-level windows: -1 (adaptive vsync, WGL_EXT_swap_control_tear) or 1
        private int _vsyncInterval;
        /// the interval last set and the window it was set for (null: none yet); the spec ties the interval to the
        /// window the context is bound to, some drivers to the context
        private int _swapInterval;
        private HWND _swapIntervalWindow;

        /// sets the swap interval for the window being painted, with the context current on its DC (#1435, as for
        /// SDL in #1434): vsync for top-level windows; without it each mouse move over a widget that changes its look
        /// redraws and swaps at once, as fast as the GPU can (DlangIDE #433); adaptive where supported, so that a late
        /// frame doesn't wait for the next vertical blank. 1 for windows with a parent: the default interval they
        /// would have with a context of their own (with SDL and X11 they keep the default); all windows share this
        /// context, so it would carry the value of the window painted before. Set when the value or the window
        /// changes.
        void setSwapInterval(HDC hDC, HWND hwnd, bool topLevel) {
            if (_swapIntervalContext !is _hGLRC) {
                _swapIntervalContext = _hGLRC;
                _swapIntervalWindow = null;
                _wglSwapIntervalEXT = null;
                // wglGetProcAddress returns a pointer only with a current context; the extension list says what works
                const(char)* p;
                if (auto getExtensionsEXT = cast(PFNWGLGETEXTENSIONSSTRINGEXTPROC)wglGetProcAddress(
                        "wglGetExtensionsStringEXT"))
                    p = getExtensionsEXT();
                else if (auto getExtensionsARB = cast(PFNWGLGETEXTENSIONSSTRINGARBPROC)wglGetProcAddress(
                        "wglGetExtensionsStringARB"))
                    p = getExtensionsARB(hDC);
                const(char)[] extensions = p ? fromStringz(p) : null;
                if (hasExtensionName(extensions, "WGL_EXT_swap_control"))
                    _wglSwapIntervalEXT = cast(PFNWGLSWAPINTERVALEXTPROC)wglGetProcAddress("wglSwapIntervalEXT");
                _vsyncInterval = hasExtensionName(extensions, "WGL_EXT_swap_control_tear") ? -1 : 1;
                if (!_wglSwapIntervalEXT)
                    Log.i("No vsync: no WGL_EXT_swap_control");
            }
            if (!_wglSwapIntervalEXT)
                return;
            int interval = topLevel ? _vsyncInterval : 1;
            if (interval == _swapInterval && hwnd is _swapIntervalWindow)
                return;
            if (!_wglSwapIntervalEXT(interval) && interval < 0) {
                // adaptive vsync refused: plain vsync
                _vsyncInterval = interval = 1;
                if (!_wglSwapIntervalEXT(interval))
                    Log.i("No vsync: wglSwapIntervalEXT failed");
            }
            _swapInterval = interval;
            _swapIntervalWindow = hwnd;
        }

        int multisampleFormat(HDC hdc, int samples)
        {
            GLint pixelFormat;
            BOOL valid;
            GLuint numFormats;

            float[] fattribs = [0.0f, 0.0f];

            int[] attribs =
            [
                WGL_DRAW_TO_WINDOW_ARB, GL_TRUE,
                WGL_SUPPORT_OPENGL_ARB, GL_TRUE,
                WGL_ACCELERATION_ARB, WGL_FULL_ACCELERATION_ARB,
                WGL_COLOR_BITS_ARB, 24,
                WGL_ALPHA_BITS_ARB, 8,
                WGL_DEPTH_BITS_ARB, 24,
                WGL_STENCIL_BITS_ARB, 0,
                WGL_DOUBLE_BUFFER_ARB, GL_TRUE,
                WGL_SAMPLE_BUFFERS_ARB, GL_TRUE,
                WGL_SAMPLES_ARB, samples,
                0
            ];

            valid = wglChoosePixelFormatARB(hdc, attribs.ptr, fattribs.ptr, 1, &pixelFormat, &numFormats);
            if(!valid)
            {
                Log.e("wglChoosePixelFormatARB failed. GetLastError=%x".format(GetLastError()));
                return 0;
            }
            if (numFormats == 0)
                return 0; // none with that many samples

            return pixelFormat;
        }

        bool createCoreRC(HDC hDC)
        {
            int[] attribs =
            [
                WGL_CONTEXT_MAJOR_VERSION_ARB, Platform.instance.GLVersionMajor,
                WGL_CONTEXT_MINOR_VERSION_ARB, Platform.instance.GLVersionMinor,
                WGL_CONTEXT_PROFILE_MASK_ARB, WGL_CONTEXT_COMPATIBILITY_PROFILE_BIT_ARB,
                0
            ];
            bind(hDC);
            wglCreateContextAttribsARB = cast(PFNWGLCREATECONTEXTATTRIBSARBPROC)wglGetProcAddress("wglCreateContextAttribsARB");
            HGLRC tmpRC = wglCreateContextAttribsARB ? wglCreateContextAttribsARB(hDC, null, attribs.ptr) : null;
            if(!tmpRC) {
                // the context from reinit() stays
                unbind(hDC);
                return false;
            }
            wglMakeCurrent(hDC, null);
            wglDeleteContext(_hGLRC);
            _hGLRC = tmpRC;
            wglMakeCurrent(hDC, tmpRC);
            unbind(hDC);
            return true;
        }
    }

    /// OpenGL context to share between windows
    __gshared SharedGLContext sharedGLContext;
}

interface UnknownWindowMessageHandler {
    /// return true if message is handled, put return value into result
    bool onUnknownWindowMessage(HWND hwnd, UINT message, WPARAM wParam, LPARAM lParam, ref LRESULT result);
}

/// WM_MOUSEHWHEEL (horizontal mouse wheel, #1053), defined here: not every druntime version has it
private enum uint WM_MOUSEHWHEEL_ = 0x020E;

class Win32Window : Window {
    Win32Platform _platform;
    /// the client size setWindowState() is setting, (0, 0) if none: kept if the window gets to a monitor with
    /// another scale on the way (WM_GETDPISCALEDSIZE, #1163)
    private Point _requestedClientSize;
    /// SCREEN_DPI when the client size last changed in the normal state: the DPI the size is made for, while
    /// SCREEN_DPI may have changed since for another window (#1163, #1187)
    private int _sizeDpi;
    /// setWindowState() is moving or resizing the window (#1187)
    private bool _inSetWindowState;
    /// the user is moving or sizing the window (between WM_ENTERSIZEMOVE and WM_EXITSIZEMOVE, #1187)
    private bool _inSizeMove;

    HWND _hwnd;
    dstring _caption;
    Win32ColorDrawBuf _drawbuf;
    private Win32Window _w32parent;
    /// the monitor a fullscreen window was created on, which show() covers (#1193)
    private Rect _fullscreenRect;
    /// the window covers its monitor as a popup: created with WindowFlag.Fullscreen, or switched by
    /// setWindowState(WindowState.fullscreen) (#1196); WM_WINDOWPOSCHANGED reports it as fullscreen
    private bool _fullscreen;
    /// the style and placement before setWindowState(WindowState.fullscreen), put back when it leaves (#1196)
    private LONG_PTR _styleBeforeFullscreen;
    /// ditto
    private WINDOWPLACEMENT _placementBeforeFullscreen;
    /// show() was called
    private bool _shown;
    /// setWindowState(WindowState.fullscreen) before show(): show() sizes and places the window as usual, then makes
    /// it fullscreen before showing it, so it leaves fullscreen with that size and position (#1196)
    private bool _fullscreenOnShow;
    /// setWindowState(WindowState.maximized) before show(): show() shows the window maximized, after sizing and
    /// placing it, so it is restored to that rectangle (#1200)
    private bool _maximizeOnShow;
    bool useOpengl;

    /// win32 only - return window handle
    @property HWND windowHandle() {
        return _hwnd;
    }

    this(Win32Platform platform, dstring windowCaption, Window parent, uint flags, uint width = 0, uint height = 0) {
        _w32parent = cast(Win32Window)parent;
        HWND parenthwnd = _w32parent ? _w32parent._hwnd : null;
        _dx = width;
        _dy = height;
        // default size is 600x400 at BASE_DPI, scaled like a size given in points (#806)
        if (!_dx)
            _dx = 600 * SCREEN_DPI / BASE_DPI;
        if (!_dy)
            _dy = 400 * SCREEN_DPI / BASE_DPI;
        _platform = platform;
        _sizeDpi = SCREEN_DPI;
        _caption = windowCaption;
        _windowState = WindowState.hidden;
        _flags = flags;
        _fullscreen = (flags & WindowFlag.Fullscreen) != 0;
        uint ws = WS_CLIPCHILDREN | WS_CLIPSIBLINGS;
        if (flags & WindowFlag.Resizable)
            ws |= WS_OVERLAPPEDWINDOW;
        else
            ws |= WS_OVERLAPPED | WS_CAPTION | WS_CAPTION | WS_BORDER | WS_SYSMENU;
        //if (flags & WindowFlag.Fullscreen)
        //    ws |= SDL_WINDOW_FULLSCREEN;
        // a fullscreen window covers its parent's monitor (#1193); without a parent, the primary one
        Rect screenRc = monitorRect(parenthwnd);
        Log.d("Screen dimensions: ", screenRc);

        int x = CW_USEDEFAULT;
        int y = CW_USEDEFAULT;

        if (flags & WindowFlag.Fullscreen) {
            // fullscreen
            _fullscreenRect = screenRc;
            x = screenRc.left;
            y = screenRc.top;
            _dx = screenRc.width;
            _dy = screenRc.height;
            ws = WS_POPUP;
        }
        if (flags & WindowFlag.Borderless) {
            ws = WS_POPUP | WS_SYSMENU;
        }


        // re-created below with multisampling, which needs OpenGL; the window that stays must get `this` as its
        // creation parameter, else WM_CREATE doesn't register it (#1186)
        bool recreateForMultisampling = platform.getMultisamples > 0 && openglEnabled;
        _hwnd = CreateWindowW(toUTF16z(WIN_CLASS_NAME),      // window class name
                            toUTF16z(windowCaption),  // window caption
                            ws,  // window style
                            x,        // initial x position
                            y,        // initial y position
                            _dx,        // initial x size
                            _dy,        // initial y size
                            parenthwnd,                 // parent window handle
                            null,                 // window menu handle
                            _hInstance,           // program instance handle
                            recreateForMultisampling ? cast(void*)null : cast(void*)this); // creation parameters
        static if (ENABLE_OPENGL) {
            /* initialize OpenGL rendering */
            HDC hDC = GetDC(_hwnd);

            if (openglEnabled) {
                useOpengl = sharedGLContext.init(hDC);

                if (recreateForMultisampling)
                {
                    // a multisampled pixel format is chosen with an extension function that init() loads with its
                    // context; without one (no OpenGL), the window is still re-created: see recreateForMultisampling
                    bool canMultisample = useOpengl && wglChoosePixelFormatARB !is null;
                    sharedGLContext.uninit();
                    ReleaseDC(_hwnd, hDC);

                    // Recreate window with multisampling (copy-paste from above)
                    DestroyWindow(_hwnd);
                    _hwnd = CreateWindowW(toUTF16z(WIN_CLASS_NAME),      // window class name
                        toUTF16z(windowCaption),  // window caption
                        ws,  // window style
                        x,        // initial x position
                        y,        // initial y position
                        _dx,        // initial x size
                        _dy,        // initial y size
                        parenthwnd,                 // parent window handle
                        null,                 // window menu handle
                        _hInstance,           // program instance handle
                        cast(void*)this);                // creation parameters

                    hDC = GetDC(_hwnd);
                    useOpengl = canMultisample && sharedGLContext.reinit(hDC, platform.multisamples);
                    if (useOpengl) {
                        if (!sharedGLContext.createCoreRC(hDC))
                            Log.w("Unable to create Core OpenGL context: using the multisampled default context");
                    } else if (canMultisample) {
                        // no pixel format with that many samples (e.g. more than the driver offers): OpenGL without
                        // multisampling, as without the setting, also for later windows; if that fails too, the window
                        // paints with GDI (#1210)
                        Log.w("No OpenGL pixel format with ", platform.multisamples, " samples: multisampling disabled");
                        platform.multisamples = 0;
                        // a window keeps a pixel format once it is set: if reinit() set one but got no context, this
                        // window paints with GDI (init() would fail and turn OpenGL off for later windows too)
                        if (GetPixelFormat(hDC) == 0)
                            useOpengl = sharedGLContext.init(hDC);
                    }
                }
            }
            // only with an OpenGL context: with OpenGL disabled (setOpenglEnabled(false)) there is none, and
            // initializing GL support without it crashed (#862); if it fails, the window paints with GDI
            if (useOpengl)
                useOpengl = sharedGLContext.initGLBindings(hDC);
        }
        // the first window created on a monitor with another scale than the primary one (#1163): the scale of that
        // monitor, and a window size for it; later windows (e.g. dialogs, moved over their parent afterwards) don't
        // rescale the others, they follow WM_DPICHANGED
        uint dpi = windowDpi(_hwnd);
        int oldDpi = SCREEN_DPI;
        if (dpi && platform._windowMap.length == 1 && !_w32parent && platform.setSystemScreenDpi(dpi)
                && !(flags & WindowFlag.Fullscreen)) {
            // the client size scaled; resizeWindow() adds the frame for the monitor's DPI
            RECT client;
            if (GetClientRect(_hwnd, &client))
                resizeWindow(Point(scaleForDpi(client.right, oldDpi, SCREEN_DPI),
                    scaleForDpi(client.bottom, oldDpi, SCREEN_DPI)));
        }

        isInitialized = true;

        RECT rect;
        GetWindowRect(_hwnd, &rect);
        handleWindowStateChange(WindowState.unspecified, Rect(rect.left, rect.top, _dx, _dy));

        // HACK: This allows drag and drop when ran as admin. Preferable solution is to implement IDragDrop as MS suggests
        // See https://stackoverflow.com/questions/64485600/wm-dropfiles-not-called-on-x64
        ChangeWindowMessageFilter (WM_DROPFILES, MSGFLT_ADD);
        ChangeWindowMessageFilter (WM_COPYDATA, MSGFLT_ADD);
        ChangeWindowMessageFilter (0x0049, MSGFLT_ADD);

        if (platform.defaultWindowIcon.length != 0)
            windowIconId = platform.defaultWindowIcon;
    }

    static if (ENABLE_OPENGL) {
        private void paintUsingOpenGL() {
            // hack to stop infinite WM_PAINT loop
            PAINTSTRUCT ps;
            BeginPaint(_hwnd, &ps);
            EndPaint(_hwnd, &ps);

            import bindbc.opengl; //3.gl3;
            import bindbc.opengl; //3.wgl;
            import dlangui.graphics.gldrawbuf;
            //Log.d("onPaint() start drawing opengl viewport: ", _dx, "x", _dy);
            //PAINTSTRUCT ps;
            //HDC hdc = BeginPaint(_hwnd, &ps);
            //scope(exit) EndPaint(_hwnd, &ps);
            HDC hdc = GetDC(_hwnd);
            sharedGLContext.bind(hdc);
            sharedGLContext.setSwapInterval(hdc, _hwnd, !_w32parent);
            //_glSupport = _gl;
            glDisable(GL_DEPTH_TEST);
            glViewport(0, 0, _dx, _dy);
            float a = 1.0f;
            float r = ((_backgroundColor >> 16) & 255) / 255.0f;
            float g = ((_backgroundColor >> 8) & 255) / 255.0f;
            float b = ((_backgroundColor >> 0) & 255) / 255.0f;
            glClearColor(r, g, b, a);
            glClear(GL_COLOR_BUFFER_BIT);

            GLDrawBuf buf = new GLDrawBuf(_dx, _dy, false);
            buf.beforeDrawing();
            onDraw(buf);
            buf.afterDrawing();
            sharedGLContext.swapBuffers(hdc);
            sharedGLContext.unbind(hdc);
            destroy(buf);
        }
    }

    /// the rectangle of the monitor of this window (the primary monitor before the window is created)
    protected Rect getScreenDimensions() {
        return monitorRect(_hwnd);
    }

    /// the rectangle of the monitor of window, or of the primary monitor if window is null or its monitor can't be
    /// read (e.g. it was just disconnected) (#1193)
    protected static Rect monitorRect(HWND window) {
        MONITORINFO info;
        info.cbSize = info.sizeof;
        HMONITOR hMonitor = window ? MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST) : null;
        if (!hMonitor || !GetMonitorInfo(hMonitor, &info)) {
            hMonitor = MonitorFromPoint(POINT(0, 0), MONITOR_DEFAULTTOPRIMARY);
            GetMonitorInfo(hMonitor, &info);
        }
        return Rect(info.rcMonitor.left, info.rcMonitor.top, info.rcMonitor.right, info.rcMonitor.bottom);
    }

    /// Limits an outer window rectangle (screen coordinates) to the work area of the monitor it is on, or of the
    /// monitor of onMonitor if given (the screen without the taskbar): shrinks it if it is bigger, then moves it
    /// inside (#806).
    protected void fitIntoWorkArea(ref int x, ref int y, ref int w, ref int h, RECT* onMonitor = null) {
        RECT rc = RECT(x, y, x + w, y + h);
        HMONITOR hMonitor = MonitorFromRect(onMonitor ? onMonitor : &rc, MONITOR_DEFAULTTONEAREST);
        MONITORINFO monitor_info;
        monitor_info.cbSize = monitor_info.sizeof;
        if (!hMonitor || !GetMonitorInfo(hMonitor, &monitor_info))
            return;
        RECT work = monitor_info.rcWork;
        Rect res = fitWindowRectIntoArea(Rect(x, y, x + w, y + h), Rect(work.left, work.top, work.right, work.bottom));
        x = res.left;
        y = res.top;
        w = res.width;
        h = res.height;
    }

    /// Moves and shrinks the window, if needed, to keep it inside the work area of its monitor (#806).
    protected void fitWindowIntoWorkArea() {
        if (!_hwnd || IsZoomed(_hwnd) || IsIconic(_hwnd) || _fullscreen)
            return;
        RECT rc;
        if (!GetWindowRect(_hwnd, &rc))
            return;
        int x = rc.left, y = rc.top, w = rc.right - rc.left, h = rc.bottom - rc.top;
        fitIntoWorkArea(x, y, w, h);
        if (x != rc.left || y != rc.top || w != rc.right - rc.left || h != rc.bottom - rc.top) {
            Log.d("Window ", Rect(rc.left, rc.top, rc.right, rc.bottom), " doesn't fit into the screen work area, changed to ", Rect(x, y, x + w, y + h));
            SetWindowPos(_hwnd, NULL, x, y, w, h, SWP_NOOWNERZORDER | SWP_NOZORDER | SWP_NOACTIVATE);
        }
    }

    /// centers the window on the work area of its monitor (#580)
    override void centerOnScreen() {
        if (!_hwnd || IsZoomed(_hwnd) || IsIconic(_hwnd) || _fullscreen)
            return;
        RECT rc;
        if (!GetWindowRect(_hwnd, &rc))
            return;
        HMONITOR hMonitor = MonitorFromRect(&rc, MONITOR_DEFAULTTONEAREST);
        MONITORINFO monitor_info;
        monitor_info.cbSize = monitor_info.sizeof;
        if (!hMonitor || !GetMonitorInfo(hMonitor, &monitor_info))
            return;
        RECT work = monitor_info.rcWork;
        // the outer size: moveWindow() places the outer rectangle
        moveWindow(centeredWindowPosition(rc.right - rc.left, rc.bottom - rc.top,
            Rect(work.left, work.top, work.right, work.bottom)));
    }

    /// WM_DPICHANGED: the window moved to a monitor with another scale, or the scale changed (#1163). SCREEN_DPI
    /// follows (it is global: with windows on monitors of different scales, the last change wins). The window takes
    /// the rectangle Windows suggests (while the user drags it, for a change of the system scale, for a snapped
    /// window), with the size from dpiScaledSize() in it when the user drags it (WM_GETDPISCALEDSIZE). Windows sends
    /// that message only for dragging, so when setWindowState() moves the window, or the content keeps its scale (an
    /// override), the size from dpiScaledSize() is applied here, kept in the work area of the new monitor (#1187;
    /// with an override this also applies to a snapped window, which then loses its snapped size). A fullscreen
    /// window covers the new monitor. A maximized or minimized one keeps its size (the suggested rectangle is for a
    /// restored window), only its frame is recomputed for the new DPI
    void onDpiChanged(uint dpi, RECT* suggested) {
        // the window icons for the new DPI (#1185)
        scope (exit)
            updateIconsForDpi(dpi);
        bool keepsScale = overrideScreenDPI != 0 || !isSupportedScreenDpi(dpi);
        int oldScreenDpi = SCREEN_DPI;
        _platform.setSystemScreenDpi(dpi);
        scaleClientSizeLimitsToScreenDpi(); // not holding the window at its old size
        if (IsIconic(_hwnd) || IsZoomed(_hwnd) || _fullscreen) {
            // the normal rectangle saved for it follows the scale, as the one Windows restores does (#1200)
            if (_normalWindowRect.right > 0 && _normalWindowRect.bottom > 0 && oldScreenDpi > 0) {
                _normalWindowRect.right = max(1, scaleForDpi(_normalWindowRect.right, oldScreenDpi, SCREEN_DPI));
                _normalWindowRect.bottom = max(1, scaleForDpi(_normalWindowRect.bottom, oldScreenDpi, SCREEN_DPI));
            }
        }
        if (IsIconic(_hwnd) || IsZoomed(_hwnd)) {
            SetWindowPos(_hwnd, null, 0, 0, 0, 0,
                SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
            return;
        }
        if (_fullscreen) {
            // the monitor the window moves to: the suggested rectangle is on it
            MONITORINFO monitor;
            monitor.cbSize = MONITORINFO.sizeof;
            HMONITOR hMonitor = suggested ? MonitorFromRect(suggested, MONITOR_DEFAULTTONEAREST)
                : MonitorFromWindow(_hwnd, MONITOR_DEFAULTTONEAREST);
            if (hMonitor && GetMonitorInfo(hMonitor, &monitor)) {
                RECT r = monitor.rcMonitor;
                SetWindowPos(_hwnd, null, r.left, r.top, r.right - r.left, r.bottom - r.top,
                    SWP_NOZORDER | SWP_NOACTIVATE);
            }
            return;
        }
        if (!suggested)
            return;
        int x = suggested.left;
        int y = suggested.top;
        int w = suggested.right - suggested.left;
        int h = suggested.bottom - suggested.top;
        SIZE size;
        if ((_inSetWindowState || (!_inSizeMove && keepsScale)) && dpiScaledSize(dpi, size)) {
            w = size.cx;
            h = size.cy;
            fitIntoWorkArea(x, y, w, h, suggested); // on the new monitor, not one the bigger size overlaps more
        }
        SetWindowPos(_hwnd, null, x, y, w, h, SWP_NOZORDER | SWP_NOACTIVATE);
        _sizeDpi = SCREEN_DPI; // also if the size didn't change
    }

    /// SCREEN_DPI after a change of the monitor DPI to dpi: dpi itself, or SCREEN_DPI with an override or an
    /// unsupported dpi
    private static int contentDpiAfterChange(uint dpi) {
        return overrideScreenDPI == 0 && isSupportedScreenDpi(dpi) ? dpi : SCREEN_DPI;
    }

    /// The window size for newDpi (#1163, #1187), with the frame for newDpi: the client size setWindowState() is
    /// setting, else the current one scaled from the SCREEN_DPI it was made for to the one after this change (newDpi;
    /// SCREEN_DPI with an override or an unsupported DPI), so that a dialog created on another monitor and moved over
    /// its parent keeps its size. Answers WM_GETDPISCALEDSIZE (sent while the user drags the window) and is applied
    /// by onDpiChanged() during setWindowState() and with an override. False for minimized, maximized and fullscreen
    /// windows
    bool dpiScaledSize(uint newDpi, ref SIZE size) {
        if (IsIconic(_hwnd) || IsZoomed(_hwnd) || _fullscreen)
            return false;
        Point client = _requestedClientSize;
        if (client == Point(0, 0)) {
            RECT rc;
            if (!GetClientRect(_hwnd, &rc))
                return false;
            int newScreenDpi = contentDpiAfterChange(newDpi);
            int sizeDpi = _sizeDpi > 0 ? _sizeDpi : SCREEN_DPI;
            client = Point(scaleForDpi(rc.right, sizeDpi, newScreenDpi),
                scaleForDpi(rc.bottom, sizeDpi, newScreenDpi));
        }
        RECT frame = windowFrame(_hwnd, newDpi);
        size.cx = client.x + frame.right - frame.left;
        size.cy = client.y + frame.bottom - frame.top;
        return true;
    }

    /// WM_GETMINMAXINFO: minClientSize and maxClientSize as outer sizes (#455); false if there are no limits.
    /// The system applies them to the user's resizing, to SetWindowPos and to the maximized size.
    bool getMinMaxInfo(MINMAXINFO* info) {
        // none for a fullscreen window, which covers its monitor (#1196)
        if (!_hwnd || _fullscreen || (_minClientSize == Point(0, 0) && _maxClientSize == Point(0, 0)))
            return false;
        RECT frame = windowFrame(_hwnd);
        int frameWidth = frame.right - frame.left;
        int frameHeight = frame.bottom - frame.top;
        // keep the system's own limits where they are stricter (the smallest size with the caption buttons)
        if (_minClientSize.x)
            info.ptMinTrackSize.x = max(info.ptMinTrackSize.x, _minClientSize.x + frameWidth);
        if (_minClientSize.y)
            info.ptMinTrackSize.y = max(info.ptMinTrackSize.y, _minClientSize.y + frameHeight);
        if (_maxClientSize.x)
            info.ptMaxTrackSize.x = min(info.ptMaxTrackSize.x, _maxClientSize.x + frameWidth);
        if (_maxClientSize.y)
            info.ptMaxTrackSize.y = min(info.ptMaxTrackSize.y, _maxClientSize.y + frameHeight);
        return true;
    }

    protected bool _destroying;
    ~this() {
        if (inGCFinalizer()) return; // finalized by the GC: a leak, touch nothing (#975)
        // before the native window goes: the file watch thread must not post to it any more (#1301)
        import dlangui.core.filewatch : FileWatchService;
        FileWatchService.cancelTarget(this);
        debug Log.d("Window destructor");
        _destroying = true;
        if (_drawbuf) {
            destroy(_drawbuf);
            _drawbuf = null;
        }
        destroyIcons();
        _iconImage.clear();

        /*
        static if (ENABLE_OPENGL) {
            import derelict.opengl3.wgl;
            if (_hGLRC) {
                //glSupport.uninitShaders();
                //destroy(_glSupport);
                //_glSupport = null;
                //_gl = null;
                wglMakeCurrent (null, null) ;
                wglDeleteContext(_hGLRC);
                _hGLRC = null;
            }
        }
        */
        if (_hwnd)
            DestroyWindow(_hwnd);
        _hwnd = null;
    }

    /// post event to handle in UI thread (this method can be used from background thread)
    override void postEvent(CustomEvent event) {
        super.postEvent(event);
        PostMessageW(_hwnd, CUSTOM_MESSAGE_ID, 0, event.uniqueId);
    }

    /// set handler for files dropped to app window
    override @property Window onFilesDropped(void delegate(string[]) handler) {
        super.onFilesDropped(handler);
        DragAcceptFiles(_hwnd, handler ? TRUE : FALSE);
        return this;
    }

    private long _nextExpectedTimerTs;
    private UINT_PTR _timerId = 1;

    /// schedule timer for interval in milliseconds - call window.onTimer when finished
    override protected void scheduleSystemTimer(long intervalMillis) {
        if (intervalMillis < 10)
            intervalMillis = 10;
        long nextts = currentTimeMillis + intervalMillis;
        if (_timerId && _nextExpectedTimerTs && _nextExpectedTimerTs < nextts + 10)
            return; // don't reschedule timer, timer event will be received soon
        if (_hwnd) {
            //_timerId =
            SetTimer(_hwnd, _timerId, cast(uint)intervalMillis, null);
            _nextExpectedTimerTs = nextts;
        }
    }

    void handleTimer(UINT_PTR timerId) {
        //Log.d("handleTimer id=", timerId);
        if (timerId == _timerId) {
            KillTimer(_hwnd, timerId);
            //_timerId = 0;
            _nextExpectedTimerTs = 0;
            onTimer();
        }
    }

    /// custom window message handler
    Signal!UnknownWindowMessageHandler onUnknownWindowMessage;
    private LRESULT handleUnknownWindowMessage(UINT message, WPARAM wParam, LPARAM lParam) {
        if (onUnknownWindowMessage.assigned) {
            LRESULT res;
            if (onUnknownWindowMessage(_hwnd, message, wParam, lParam, res))
                return res;
        }
        return DefWindowProc(_hwnd, message, wParam, lParam);
    }

    Win32ColorDrawBuf getDrawBuf() {
        //RECT rect;
        //GetClientRect(_hwnd, &rect);
        //int dx = rect.right - rect.left;
        //int dy = rect.bottom - rect.top;
        if (_drawbuf is null)
            _drawbuf = new Win32ColorDrawBuf(_dx, _dy);
        else
            _drawbuf.resize(_dx, _dy);
        _drawbuf.resetClipping();
        return _drawbuf;
    }
    override void show() {
        if (!_mainWidget) {
            Log.e("Window is shown without main widget");
            _mainWidget = new Widget();
        }
        ReleaseCapture();
        sizeWindowToContentOnShow();
        updateClientSizeLimits(true);

        // a fullscreen window stays on the monitor it was created on: centering it over its parent or fitting it into
        // a work area could move it to another monitor (#1193)
        if (!_fullscreen) {
            adjustPositionDuringShow();
            fitWindowIntoWorkArea();
        }

        if (_flags & WindowFlag.Fullscreen) {
            // the monitor it was created on, also if a content size change above moved it (only the primary
            // monitor is at (0, 0)) (#1193)
            Rect rc = _fullscreenRect;
            SetWindowPos(_hwnd, HWND_TOPMOST, rc.left, rc.top, rc.width, rc.height, SWP_SHOWWINDOW);
            _windowState = WindowState.fullscreen;
        } else {
            // requested before show(): made fullscreen now, sized and placed, still hidden (#1196)
            if (_fullscreenOnShow)
                enterFullscreen(false);
            _fullscreenOnShow = false;
            // (also a window made fullscreen while hidden by hideWindow()); maximized if requested before (#1200)
            bool maximize = _maximizeOnShow && !_fullscreen;
            _maximizeOnShow = false;
            ShowWindow(_hwnd, maximize ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL);
            _windowState = _fullscreen ? WindowState.fullscreen : maximize ? WindowState.maximized : WindowState.normal;
        }
        _shown = true;
        if (_mainWidget)
            _mainWidget.setFocus();
        SetFocus(_hwnd);
        //UpdateWindow(_hwnd);
    }

    override @property Window parentWindow() {
        return _w32parent;
    }

    override protected void handleWindowActivityChange(bool isWindowActive) {
        super.handleWindowActivityChange(isWindowActive);
    }

    override @property bool isActive() {
        return _hwnd == GetForegroundWindow();
    }

    override @property dstring windowCaption() const {
        return _caption;
    }

    override @property void windowCaption(dstring caption) {
        _caption = caption;
        if (_hwnd) {
            Log.d("windowCaption ", caption);
            SetWindowTextW(_hwnd, toUTF16z(_caption));
        }
    }

    /// change window state, position, or size; returns true if successful, false if not supported by platform
    override bool setWindowState(WindowState newState, bool activate = false, Rect newWindowRect = RECT_VALUE_IS_NOT_SET) {
        if (!_hwnd)
            return false;
        bool res = false;
        // change state and activate support
        switch(newState) {
            case WindowState.unspecified:
                if (activate) {
                    switch (_windowState) {
                        case WindowState.hidden:
                            // show hidden window
                            ShowWindow(_hwnd, SW_SHOW);
                            res = true;
                            break;
                        case WindowState.normal:
                            ShowWindow(_hwnd, SW_SHOWNORMAL);
                            res = true;
                            break;
                        case WindowState.fullscreen:
                            ShowWindow(_hwnd, SW_SHOWNORMAL);
                            res = true;
                            break;
                        case WindowState.minimized:
                            ShowWindow(_hwnd, SW_SHOWMINIMIZED);
                            res = true;
                            break;
                        case WindowState.maximized:
                            ShowWindow(_hwnd, SW_SHOWMAXIMIZED);
                            res = true;
                            break;
                        default:
                            break;
                    }
                    res = true;
                }
                break;
            case WindowState.maximized:
                _fullscreenOnShow = false;
                if (!_shown && !(_flags & WindowFlag.Fullscreen)) {
                    // shown maximized by show(), after sizing and placing it (#1200)
                    _maximizeOnShow = true;
                    res = true;
                    break;
                }
                if (_flags & WindowFlag.Fullscreen) {
                    // the flag keeps it fullscreen, as on X11: only restored from minimized, as for normal (#1196)
                    if (IsIconic(_hwnd)) {
                        ShowWindow(_hwnd, activate ? SW_RESTORE : SW_SHOWNOACTIVATE);
                        res = true;
                    }
                    break;
                }
                if (_fullscreen) {
                    leaveFullscreen(activate ? SW_SHOWMAXIMIZED : SW_MAXIMIZE);
                    res = true;
                } else if (_windowState != WindowState.maximized || activate) {
                    ShowWindow(_hwnd, activate ? SW_SHOWMAXIMIZED : SW_MAXIMIZE);
                    res = true;
                }
                break;
            case WindowState.minimized:
                _fullscreenOnShow = false;
                _maximizeOnShow = false;
                if (_windowState != WindowState.minimized || activate) {
                    ShowWindow(_hwnd, activate ? SW_SHOWMINIMIZED : SW_MINIMIZE);
                    res = true;
                }
                break;
            case WindowState.hidden:
                if (_windowState != WindowState.hidden) {
                    ShowWindow(_hwnd, SW_HIDE);
                    res = true;
                }
                break;
            case WindowState.fullscreen:
                if (!_shown) {
                    _maximizeOnShow = false;
                    _fullscreenOnShow = true; // made fullscreen by show(), after sizing and placing it
                    res = true;
                    break;
                }
                res = enterFullscreen(activate);
                break;
            case WindowState.normal:
                _fullscreenOnShow = false;
                _maximizeOnShow = false;
                if (!_shown && !activate) {
                    // shown by show(); a rectangle is applied below (restoreWindowState(), #1200)
                    res = true;
                    break;
                }
                if (_fullscreen && !(_flags & WindowFlag.Fullscreen)) {
                    // the style and placement from before (#1196)
                    leaveFullscreen(activate ? SW_SHOWNORMAL : SW_SHOWNOACTIVATE);
                    res = true;
                } else if (_fullscreen && !IsIconic(_hwnd)) {
                    // a WindowFlag.Fullscreen window stays fullscreen, as on X11; it is only restored from minimized
                    // (below)
                } else if (_windowState != WindowState.normal || activate) {
                    // SW_SHOWNOACTIVATE restores a maximized or minimized window too; SW_SHOWNA kept it in its
                    // state (#1191)
                    ShowWindow(_hwnd, activate ? SW_SHOWNORMAL : SW_SHOWNOACTIVATE);
                    res = true;
                }
                break;

            default:
                break;
        }
        // change size and/or position
        bool rectChanged = false;
        // not for a fullscreen window, which covers its monitor (#1196)
        if (newWindowRect != RECT_VALUE_IS_NOT_SET && (newState == WindowState.normal || newState == WindowState.unspecified)
                && !_fullscreen) {
            UINT flags = SWP_NOOWNERZORDER | SWP_NOZORDER;
            if (!activate)
                flags |= SWP_NOACTIVATE;
            bool positionSet = newWindowRect.top != int.min && newWindowRect.left != int.min;
            bool sizeSet = newWindowRect.bottom != int.min && newWindowRect.right != int.min;
            if (positionSet || sizeSet) {
                // the size is the client size; the outer size adds the frame and the caption
                // of this window's style (dialog frame metrics are too thin for a resizable window,
                // and a restored window got smaller on every start)
                RECT frame = windowFrame(_hwnd);
                int frameWidth = frame.right - frame.left;
                int frameHeight = frame.bottom - frame.top;
                RECT current;
                GetWindowRect(_hwnd, &current);
                int x = positionSet ? newWindowRect.left : current.left;
                int y = positionSet ? newWindowRect.top : current.top;
                int w = sizeSet ? newWindowRect.right + frameWidth : current.right - current.left;
                int h = sizeSet ? newWindowRect.bottom + frameHeight : current.bottom - current.top;
                // keep the window on the screen: e.g. a restored position from a monitor that is gone,
                // or a size measured from content bigger than the screen (#806)
                fitIntoWorkArea(x, y, w, h);
                if (x == current.left && y == current.top)
                    flags |= SWP_NOMOVE;
                if (!sizeSet && w == current.right - current.left && h == current.bottom - current.top)
                    flags |= SWP_NOSIZE;
                // a move to a monitor with another scale on the way keeps the requested client size (#1163)
                Point savedRequest = _requestedClientSize;
                bool savedInSetWindowState = _inSetWindowState;
                _requestedClientSize = sizeSet ? Point(w - frameWidth, h - frameHeight) : Point(0, 0);
                _inSetWindowState = true;
                SetWindowPos(_hwnd, NULL, x, y, w, h, flags);
                _requestedClientSize = savedRequest;
                _inSetWindowState = savedInSetWindowState;
                // the rectangle reached, of a window in normal state (a minimized one has an iconic rectangle)
                RECT reached;
                RECT client;
                if (!IsIconic(_hwnd) && !IsZoomed(_hwnd) && GetWindowRect(_hwnd, &reached)
                        && GetClientRect(_hwnd, &client))
                    newWindowRect = Rect(reached.left, reached.top, client.right, client.bottom);
                else
                    newWindowRect = Rect(x, y, sizeSet ? w - frameWidth : int.min, sizeSet ? h - frameHeight : int.min);
                rectChanged = true;
                res = true;
            }
        }

        // the state isn't recorded here: WM_WINDOWPOSCHANGED reports the one reached (sent during ShowWindow() and
        // SetWindowPos()), so a request that Windows ignores or changes isn't recorded as requested (#1195)
        if (rectChanged) {
            handleWindowStateChange(WindowState.unspecified, Rect(newWindowRect.left == int.min ? _windowRect.left : newWindowRect.left,
                newWindowRect.top == int.min ? _windowRect.top : newWindowRect.top, newWindowRect.right == int.min ? _windowRect.right : newWindowRect.right,
                newWindowRect.bottom == int.min ? _windowRect.bottom : newWindowRect.bottom));
        }

        return res;
    }

    /// styles a fullscreen window doesn't have: the frame, caption and system menu
    private enum LONG_PTR STYLES_NOT_IN_FULLSCREEN = WS_CAPTION | WS_THICKFRAME | WS_SYSMENU | WS_MINIMIZEBOX
        | WS_MAXIMIZEBOX | WS_BORDER | WS_DLGFRAME | WS_MAXIMIZE;

    /// switches to fullscreen at runtime (#1196): a popup covering the window's monitor; the style and placement
    /// (normal rectangle, maximized) are saved for leaveFullscreen(). A minimized window is restored first. A hidden
    /// one stays hidden (show() shows it)
    private bool enterFullscreen(bool activate) {
        if (_fullscreen) {
            if (IsIconic(_hwnd))
                ShowWindow(_hwnd, activate ? SW_RESTORE : SW_SHOWNOACTIVATE);
            else if (activate && !IsWindowVisible(_hwnd))
                ShowWindow(_hwnd, SW_SHOW); // hidden by hideWindow()
            else if (activate)
                SetForegroundWindow(_hwnd);
            return true;
        }
        if (IsIconic(_hwnd))
            ShowWindow(_hwnd, activate ? SW_RESTORE : SW_SHOWNOACTIVATE);
        _placementBeforeFullscreen.length = WINDOWPLACEMENT.sizeof;
        if (!GetWindowPlacement(_hwnd, &_placementBeforeFullscreen))
            return false;
        _styleBeforeFullscreen = GetWindowLongPtr(_hwnd, GWL_STYLE);
        Rect rc = getScreenDimensions();
        _fullscreen = true; // before SetWindowPos: WM_WINDOWPOSCHANGED reports fullscreen
        SetWindowLongPtr(_hwnd, GWL_STYLE, (_styleBeforeFullscreen & ~STYLES_NOT_IN_FULLSCREEN) | WS_POPUP);
        // HWND_TOP, not HWND_TOPMOST as for WindowFlag.Fullscreen: a topmost window would stay above the other
        // applications after switching to them
        SetWindowPos(_hwnd, HWND_TOP, rc.left, rc.top, rc.width, rc.height,
            SWP_NOOWNERZORDER | SWP_FRAMECHANGED | (activate ? 0 : SWP_NOACTIVATE));
        return true;
    }

    /// leaves the fullscreen set by enterFullscreen(): the saved style, and the saved placement shown with showCmd
    /// (SW_SHOWNORMAL, SW_MAXIMIZE, ...; also a hidden window, as ShowWindow() does without fullscreen) (#1196)
    private void leaveFullscreen(int showCmd) {
        _fullscreen = false; // before the placement: WM_WINDOWPOSCHANGED reports the state reached
        // the frame and caption from before; the state bits of now (the style saved before show() has no
        // WS_VISIBLE, a minimized window keeps WS_MINIMIZE, WS_DISABLED may have changed since), the placement
        // below decides maximized or normal
        enum LONG_PTR stateBits = WS_VISIBLE | WS_MINIMIZE | WS_MAXIMIZE | WS_DISABLED;
        LONG_PTR current = GetWindowLongPtr(_hwnd, GWL_STYLE);
        SetWindowLongPtr(_hwnd, GWL_STYLE, (_styleBeforeFullscreen & ~stateBits) | (current & stateBits));
        WINDOWPLACEMENT placement = _placementBeforeFullscreen;
        placement.showCmd = showCmd;
        SetWindowPlacement(_hwnd, &placement);
        SetWindowPos(_hwnd, null, 0, 0, 0, 0,
            SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_FRAMECHANGED | SWP_NOACTIVATE);
    }

    void onCreate() {
        Log.d("Window onCreate");
        _platform.onWindowCreated(_hwnd, this);
    }
    void onDestroy() {
        Log.d("Window onDestroy");
        _platform.onWindowDestroyed(_hwnd, this);
    }

    protected bool _closeCalled;
    /// close window
    override void close() {
        if (_closeCalled)
            return;
        _closeCalled = true;
        Log.d("Window.close()");
        _platform.closeWindow(this);
    }

    override protected void handleWindowStateChange(WindowState newState, Rect newWindowRect = RECT_VALUE_IS_NOT_SET) {
        if (_destroying)
            return;
        super.handleWindowStateChange(newState, newWindowRect);
    }

    /// not maximized, minimized or fullscreen now (the state Windows reports): the rectangle is the normal one (#1200)
    override protected bool isNormalStateNow() {
        return _hwnd && !IsZoomed(_hwnd) && !IsIconic(_hwnd) && !_fullscreen;
    }

    HICON _icon; // ICON_BIG
    HICON _iconSmall; // ICON_SMALL
    // the sizes of _iconSmall and _icon
    private int _iconSmallSize, _iconBigSize;
    // the image set with windowIcon, to create the icons again for another DPI (#1185); an icon set from a resource
    // is created again from Window._iconResourceId
    private DrawBufRef _iconImage;
    // the DPI whose icon sizes setWindowIconFromResource() uses while updateIconsForDpi() runs; else 0: the window's
    private uint _iconDpi;

    uint _cursorType;

    HANDLE[ushort] _cursorCache;

    HANDLE loadCursor(ushort id) {
        if (id in _cursorCache)
            return _cursorCache[id];
        HANDLE h = LoadCursor(null, MAKEINTRESOURCE(id));
        _cursorCache[id] = h;
        return h;
    }

    void onSetCursorType() {
        HANDLE winCursor = null;
        switch (_cursorType) with(CursorType)
        {
            case None:
                winCursor = null;
                break;
            case NotSet:
                break;
            case Arrow:
                winCursor = loadCursor(IDC_ARROW);
                break;
            case IBeam:
                winCursor = loadCursor(IDC_IBEAM);
                break;
            case Wait:
                winCursor = loadCursor(IDC_WAIT);
                break;
            case Crosshair:
                winCursor = loadCursor(IDC_CROSS);
                break;
            case WaitArrow:
                winCursor = loadCursor(IDC_APPSTARTING);
                break;
            case SizeNWSE:
                winCursor = loadCursor(IDC_SIZENWSE);
                break;
            case SizeNESW:
                winCursor = loadCursor(IDC_SIZENESW);
                break;
            case SizeWE:
                winCursor = loadCursor(IDC_SIZEWE);
                break;
            case SizeNS:
                winCursor = loadCursor(IDC_SIZENS);
                break;
            case SizeAll:
                winCursor = loadCursor(IDC_SIZEALL);
                break;
            case No:
                winCursor = loadCursor(IDC_NO);
                break;
            case Hand:
                winCursor = loadCursor(IDC_HAND);
                break;
            default:
                break;
        }
        SetCursor(winCursor);
    }

    /// sets cursor type for window
    override protected void setCursorType(uint cursorType) {
        // override to support different mouse cursors
        _cursorType = cursorType;
        onSetCursorType();
    }

    /// window icon sizes for DPI dpi: ICON_SMALL (title bar) and ICON_BIG (taskbar, Alt+Tab) (#835). With per-monitor
    /// DPI awareness, Windows doesn't scale the icons of a window on a monitor with another scale than the system's:
    /// GetSystemMetricsForDpi (Windows 10 1607+); without it or for dpi 0, the system DPI's sizes (#1185)
    private static void iconSizesForDpi(uint dpi, out int small, out int big) {
        alias GetSystemMetricsForDpiFunc = extern(Windows) int function(int, UINT);
        static GetSystemMetricsForDpiFunc metricsForDpi;
        static bool loaded;
        if (!loaded) {
            loaded = true;
            if (HMODULE user32 = GetModuleHandleA("user32.dll"))
                metricsForDpi = cast(GetSystemMetricsForDpiFunc)GetProcAddress(user32, "GetSystemMetricsForDpi");
        }
        if (dpi && metricsForDpi) {
            small = metricsForDpi(SM_CXSMICON, dpi);
            big = metricsForDpi(SM_CXICON, dpi);
        } else {
            small = GetSystemMetrics(SM_CXSMICON);
            big = GetSystemMetrics(SM_CXICON);
        }
        if (small <= 0)
            small = 16;
        if (big <= 0)
            big = 32;
    }

    /// window icon sizes for the DPI of the window's monitor
    private void windowIconSizes(out int small, out int big) {
        iconSizesForDpi(_hwnd ? windowDpi(_hwnd) : 0, small, big);
    }

    /// creates the icons from their source again if the icon sizes for DPI dpi differ (#1185)
    private void updateIconsForDpi(uint dpi) {
        int smallSize, bigSize;
        iconSizesForDpi(dpi, smallSize, bigSize);
        if (smallSize == _iconSmallSize && bigSize == _iconBigSize)
            return;
        if (_iconResourceId.length) {
            _iconDpi = dpi;
            scope (exit)
                _iconDpi = 0;
            reapplyIconResource();
        } else if (!_iconImage.isNull)
            setIcons(cast(ColorDrawBuf)_iconImage.get, cast(ColorDrawBuf)_iconImage.get, smallSize, bigSize);
    }

    /// HICON from image, scaled to size x size if it has another size; null on failure
    private static HICON createIcon(ColorDrawBuf image, int size) {
        Win32ColorDrawBuf buf = new Win32ColorDrawBuf(image, size, size);
        buf.invertAlpha();
        ICONINFO ii;
        HBITMAP mask = buf.createTransparencyBitmap();
        HBITMAP color = buf.destroyLeavingBitmap();
        ii.fIcon = TRUE;
        ii.xHotspot = 0;
        ii.yHotspot = 0;
        ii.hbmMask = mask;
        ii.hbmColor = color;
        HICON res = CreateIconIndirect(&ii);
        if (mask)
            DeleteObject(mask);
        DeleteObject(color);
        return res;
    }

    private void destroyIcons() {
        if (_icon)
            DestroyIcon(_icon);
        if (_iconSmall)
            DestroyIcon(_iconSmall);
        _icon = null;
        _iconSmall = null;
    }

    /// sets ICON_SMALL and ICON_BIG of sizes smallSize and bigSize from images (scaled if they have other sizes);
    /// false if the icons can't be created
    private bool setIcons(ColorDrawBuf small, ColorDrawBuf big, int smallSize, int bigSize) {
        HICON iconSmall = createIcon(small, smallSize);
        HICON icon = createIcon(big, bigSize);
        if (!iconSmall || !icon) {
            Log.e("failed to create icon");
            if (iconSmall)
                DestroyIcon(iconSmall);
            if (icon)
                DestroyIcon(icon);
            return false;
        }
        SendMessageW(_hwnd, WM_SETICON, ICON_SMALL, cast(LPARAM)iconSmall);
        SendMessageW(_hwnd, WM_SETICON, ICON_BIG, cast(LPARAM)icon);
        destroyIcons(); // the old icons, no longer used by the window
        _iconSmall = iconSmall;
        _icon = icon;
        _iconSmallSize = smallSize;
        _iconBigSize = bigSize;
        debug Log.d("Window icon sizes: ", smallSize, " and ", bigSize);
        return true;
    }

    /// sets window icon: scaled to the icon sizes for the window's DPI. The window keeps the image and scales it again
    /// when the DPI changes (#1185): don't draw into it afterwards
    @property override void windowIcon(DrawBufRef buf) {
        ColorDrawBuf icon = cast(ColorDrawBuf)buf.get;
        if (!icon) {
            Log.e("Trying to set null icon for window");
            return;
        }
        _iconResourceId = null;
        _iconImage = buf;
        int smallSize, bigSize;
        windowIconSizes(smallSize, bigSize);
        setIcons(icon, icon, smallSize, bigSize);
    }

    /// sets the icons from a resource (windowIconId; again on a theme change, #1259, #1268): an SVG resource is
    /// rendered at the icon sizes for the window's DPI (#835); false if it isn't found or the icons aren't created
    override protected bool setWindowIconFromResource(string resourceId) {
        int smallSize, bigSize;
        if (_iconDpi)
            iconSizesForDpi(_iconDpi, smallSize, bigSize);
        else
            windowIconSizes(smallSize, bigSize);
        ColorDrawBuf small = windowIconImage(resourceId, smallSize);
        ColorDrawBuf big = windowIconImage(resourceId, bigSize);
        scope(exit) {
            if (small)
                destroy(small);
            if (big)
                destroy(big);
        }
        if (!small || !big || !setIcons(small, big, smallSize, bigSize))
            return false;
        _iconImage.clear();
        return true;
    }

    private void paintUsingGDI() {
        PAINTSTRUCT ps;
        HDC hdc = BeginPaint(_hwnd, &ps);
        scope(exit) EndPaint(_hwnd, &ps);

        Win32ColorDrawBuf buf = getDrawBuf();
        buf.fill(_backgroundColor);
        onDraw(buf);
        buf.drawTo(hdc, 0, 0);
    }

    void onPaint() {
        debug(DebugRedraw) Log.d("onPaint()");
        long paintStart = currentTimeMillis;
        static if (ENABLE_OPENGL) {
            if (useOpengl && sharedGLContext._hGLRC) {
                paintUsingOpenGL();
            } else {
                paintUsingGDI();
            }
        } else {
            paintUsingGDI();
        }
        long paintEnd = currentTimeMillis;
        debug(DebugRedraw) Log.d("WM_PAINT handling took ", paintEnd - paintStart, " ms");
    }

    protected ButtonDetails _lbutton;
    protected ButtonDetails _mbutton;
    protected ButtonDetails _rbutton;

    private void updateButtonsState(uint flags) {
        if (!(flags & MK_LBUTTON) && _lbutton.isDown)
            _lbutton.reset();
        if (!(flags & MK_MBUTTON) && _mbutton.isDown)
            _mbutton.reset();
        if (!(flags & MK_RBUTTON) && _rbutton.isDown)
            _rbutton.reset();
    }

    private bool _mouseTracking;
    // raw wheel deltas not yet a whole step, vertical and horizontal (#1313)
    private WheelDeltaAccumulator _wheelDeltaV, _wheelDeltaH;
    private bool onMouse(uint message, uint flags, short x, short y) {
        debug(DebugMouseEvents) Log.d("Win32 Mouse Message ", message, " flags=", flags, " x=", x, " y=", y);
        MouseButton button = MouseButton.None;
        MouseAction action = MouseAction.ButtonDown;
        ButtonDetails * pbuttonDetails = null;
        short wheelDelta = 0;
        switch (message) {
            case WM_MOUSEMOVE:
                action = MouseAction.Move;
                updateButtonsState(flags);
                break;
            case WM_LBUTTONDOWN:
                action = MouseAction.ButtonDown;
                button = MouseButton.Left;
                pbuttonDetails = &_lbutton;
                SetFocus(_hwnd);
                break;
            case WM_RBUTTONDOWN:
                action = MouseAction.ButtonDown;
                button = MouseButton.Right;
                pbuttonDetails = &_rbutton;
                SetFocus(_hwnd);
                break;
            case WM_MBUTTONDOWN:
                action = MouseAction.ButtonDown;
                button = MouseButton.Middle;
                pbuttonDetails = &_mbutton;
                SetFocus(_hwnd);
                break;
            case WM_LBUTTONUP:
                action = MouseAction.ButtonUp;
                button = MouseButton.Left;
                pbuttonDetails = &_lbutton;
                break;
            case WM_RBUTTONUP:
                action = MouseAction.ButtonUp;
                button = MouseButton.Right;
                pbuttonDetails = &_rbutton;
                break;
            case WM_MBUTTONUP:
                action = MouseAction.ButtonUp;
                button = MouseButton.Middle;
                pbuttonDetails = &_mbutton;
                break;
            case WM_MOUSELEAVE:
                debug(DebugMouseEvents) Log.d("WM_MOUSELEAVE");
                action = MouseAction.Leave;
                break;
            case WM_MOUSEWHEEL:
            case WM_MOUSEHWHEEL_:
                {
                    action = MouseAction.Wheel;
                    // high-resolution wheels and touchpads send parts of a notch (120): an event for each whole
                    // step, none until the parts add up to one (#1313). Shift and Ctrl choose what the wheel
                    // scrolls: a change drops the remainder
                    short rawDelta = cast(short)(flags >> 16);
                    uint time = cast(uint)GetMessageTime();
                    uint context = flags & (MK_SHIFT | MK_CONTROL);
                    wheelDelta = message == WM_MOUSEHWHEEL_ ? _wheelDeltaH.add(rawDelta, time, context)
                        : _wheelDeltaV.add(rawDelta, time, context);
                    if (message == WM_MOUSEHWHEEL_) {
                        // horizontal wheel (#1053): Shift + wheel, as scroll widgets expect; right is positive here,
                        // left +1 / right -1 as in the other backends
                        wheelDelta = cast(short)-wheelDelta;
                        flags |= MK_SHIFT;
                    }
                    POINT pt;
                    pt.x = x;
                    pt.y = y;
                    ScreenToClient(_hwnd, &pt);
                    x = cast(short)pt.x;
                    y = cast(short)pt.y;
                }
                break;
            default:
                // unsupported event
                return false;
        }
        if (action == MouseAction.ButtonDown) {
            pbuttonDetails.down(x, y, cast(ushort)flags);
        } else if (action == MouseAction.ButtonUp) {
            pbuttonDetails.up(x, y, cast(ushort)flags);
        }
        // Capture the mouse only while a button is pressed, to get mouse events when dragging outside the window.
        // Capturing it on hover redirected mouse input of other windows of this thread, e.g. of a child window
        // lying over this one (#431). Mouse leave is detected with TrackMouseEvent instead.
        bool anyButtonDown = _lbutton.isDown || _rbutton.isDown || _mbutton.isDown;
        if (message == WM_LBUTTONDOWN || message == WM_RBUTTONDOWN || message == WM_MBUTTONDOWN) {
            debug(DebugMouseEvents) Log.d("Win32Window.onMouse setting capture");
            SetCapture(_hwnd);
        } else if (!anyButtonDown && GetCapture() == _hwnd) {
            debug(DebugMouseEvents) Log.d("Win32Window.onMouse releasing capture");
            ReleaseCapture();
        }
        if (message == WM_MOUSELEAVE) {
            _mouseTracking = false; // TrackMouseEvent tracking is over, action is Leave
        } else if ((x < 0 || y < 0 || x >= _dx || y >= _dy) && _mouseTracking) {
            if (!isMouseCaptured() || !anyButtonDown) {
                action = MouseAction.Leave;
                _mouseTracking = false;
            }
        }
        if (message != WM_MOUSELEAVE && !_mouseTracking) {
            if (x >=0 && y >= 0 && x < _dx && y < _dy) {
                debug(DebugMouseEvents) Log.d("Win32Window.onMouse tracking mouse leave");
                TRACKMOUSEEVENT tme;
                tme.cbSize = TRACKMOUSEEVENT.sizeof;
                tme.dwFlags = TME_LEAVE;
                tme.hwndTrack = _hwnd;
                _mouseTracking = TrackMouseEvent(&tme) != 0;
            }
        }
        // a part of a wheel notch: no event until the parts add up to a step (#1313)
        if (action == MouseAction.Wheel && !wheelDelta)
            return true;
        MouseEvent event = new MouseEvent(action, button, cast(ushort)flags, x, y, wheelDelta);
        event.lbutton = _lbutton;
        event.rbutton = _rbutton;
        event.mbutton = _mbutton;
        bool res = dispatchMouseEvent(event);
        if (res) {
            //Log.v("Calling update() after mouse event");
            update();
        }
        return res;
    }


    protected uint _keyFlags;
    /// true if the app handled the last WM_SYSKEYDOWN: the WM_SYSCHAR that TranslateMessage makes of the same key
    /// doesn't go to DefWindowProc, which would look for it in the window's native menu and beep (#1239)
    protected bool _sysKeyDownHandled;
    /// the key code of the last WM_SYSKEYDOWN (0 after other key messages): onSysChar() tries an ASCII letter only if
    /// that key wasn't tried as one (#1254)
    protected uint _sysKeyDownVk;

    protected void updateKeyFlags(KeyAction action, KeyFlag flag, uint preserveFlag) {
        if (action == KeyAction.KeyDown)
            _keyFlags |= flag;
        else {
            if (preserveFlag && (_keyFlags & preserveFlag) == preserveFlag) {
                // e.g. when both lctrl and rctrl are pressed, and lctrl is up, preserve rctrl flag
                _keyFlags = (_keyFlags & ~flag) | preserveFlag;
            } else {
                _keyFlags &= ~flag;
            }
        }
    }

    bool onKey(KeyAction action, uint keyCode, int repeatCount, dchar character = 0, bool syskey = false) {
        debug(KeyInput) Log.d("enter onKey action=", action, " keyCode=", keyCode, " char=", character, "(", cast(int)character, ")", " syskey=", syskey, "    _keyFlags=", "%04x"d.format(_keyFlags));
        KeyEvent event;
        if (syskey)
            _keyFlags |= KeyFlag.Alt;
        //else
        //    _keyFlags &= ~KeyFlag.Alt;
        uint oldFlags = _keyFlags;
        if (action == KeyAction.KeyDown || action == KeyAction.KeyUp) {
            switch(keyCode) {
                case KeyCode.LSHIFT:
                    updateKeyFlags(action, KeyFlag.LShift, KeyFlag.RShift);
                    break;
                case KeyCode.RSHIFT:
                    updateKeyFlags(action, KeyFlag.RShift, KeyFlag.LShift);
                    break;
                case KeyCode.LCONTROL:
                    updateKeyFlags(action, KeyFlag.LControl, KeyFlag.RControl);
                    break;
                case KeyCode.RCONTROL:
                    updateKeyFlags(action, KeyFlag.RControl, KeyFlag.LControl);
                    break;
                case KeyCode.LALT:
                    updateKeyFlags(action, KeyFlag.LAlt, KeyFlag.RAlt);
                    break;
                case KeyCode.RALT:
                    updateKeyFlags(action, KeyFlag.RAlt, KeyFlag.LAlt);
                    break;
                case KeyCode.LWIN:
                    updateKeyFlags(action, KeyFlag.LMenu, KeyFlag.RMenu);
                    break;
                case KeyCode.RWIN:
                    updateKeyFlags(action, KeyFlag.RMenu, KeyFlag.LMenu);
                    break;
                //case KeyCode.WIN:
                case KeyCode.CONTROL:
                case KeyCode.SHIFT:
                case KeyCode.ALT:
                //case KeyCode.WIN:
                    break;
                default:
                    updateKeyFlags((GetKeyState(VK_LCONTROL) & 0x8000) != 0 ? KeyAction.KeyDown : KeyAction.KeyUp, KeyFlag.LControl, KeyFlag.RControl);
                    updateKeyFlags((GetKeyState(VK_RCONTROL) & 0x8000) != 0 ? KeyAction.KeyDown : KeyAction.KeyUp, KeyFlag.RControl, KeyFlag.LControl);
                    updateKeyFlags((GetKeyState(VK_LSHIFT) & 0x8000) != 0 ? KeyAction.KeyDown : KeyAction.KeyUp, KeyFlag.LShift, KeyFlag.RShift);
                    updateKeyFlags((GetKeyState(VK_RSHIFT) & 0x8000) != 0 ? KeyAction.KeyDown : KeyAction.KeyUp, KeyFlag.RShift, KeyFlag.LShift);
                    updateKeyFlags((GetKeyState(VK_LWIN) & 0x8000) != 0 ? KeyAction.KeyDown : KeyAction.KeyUp, KeyFlag.LMenu, KeyFlag.RMenu);
                    updateKeyFlags((GetKeyState(VK_RWIN) & 0x8000) != 0 ? KeyAction.KeyDown : KeyAction.KeyUp, KeyFlag.RMenu, KeyFlag.LMenu);
                    updateKeyFlags((GetKeyState(VK_LMENU) & 0x8000) != 0 ? KeyAction.KeyDown : KeyAction.KeyUp, KeyFlag.LAlt, KeyFlag.RAlt);
                    updateKeyFlags((GetKeyState(VK_RMENU) & 0x8000) != 0 ? KeyAction.KeyDown : KeyAction.KeyUp, KeyFlag.RAlt, KeyFlag.LAlt);
                    //updateKeyFlags((GetKeyState(VK_LALT) & 0x8000) != 0 ? KeyAction.KeyDown : KeyAction.KeyUp, KeyFlag.LAlt, KeyFlag.RAlt);
                    //updateKeyFlags((GetKeyState(VK_RALT) & 0x8000) != 0 ? KeyAction.KeyDown : KeyAction.KeyUp, KeyFlag.RAlt, KeyFlag.LAlt);
                    break;
            }
            //updateKeyFlags((GetKeyState(VK_CONTROL) & 0x8000) != 0 ? KeyAction.KeyDown : KeyAction.KeyUp, KeyFlag.Control);
            //updateKeyFlags((GetKeyState(VK_SHIFT) & 0x8000) != 0 ? KeyAction.KeyDown : KeyAction.KeyUp, KeyFlag.Shift);
            //updateKeyFlags((GetKeyState(VK_MENU) & 0x8000) != 0 ? KeyAction.KeyDown : KeyAction.KeyUp, KeyFlag.Alt);
            keyCode = keyCodeOfVirtualKey(keyCode);

            debug(KeyInput) {
                if (oldFlags != _keyFlags) {
                    debug(KeyInput) Log.d(" flags updated: onKey action=", action, " keyCode=", keyCode, " char=", character, "(", cast(int)character, ")", " syskey=", syskey, "    _keyFlags=", "%04x"d.format(_keyFlags));
                }
                //if (action == KeyAction.KeyDown)
                //    Log.d("keydown, keyFlags=", _keyFlags);
            }

            // a KeyDown may carry the key's character in the keyboard layout (#1245)
            dstring text = action == KeyAction.KeyDown && character ? [character].idup : null;
            event = new KeyEvent(action, keyCode, _keyFlags, text);
        } else if (action == KeyAction.Text && character != 0) {
            bool ctrlAZKeyCode = (character >= 1 && character <= 26);
            if ((_keyFlags & (KeyFlag.Control | KeyFlag.Alt)) && ctrlAZKeyCode) {
                event = new KeyEvent(action, KeyCode.KEY_A + character - 1, _keyFlags);
            } else {
                dchar[] text;
                text ~= character;
                uint newFlags = _keyFlags;
                if ((newFlags & KeyFlag.Alt) && (newFlags & KeyFlag.Control)) {
                    newFlags &= (~(KeyFlag.LRAlt)) & (~(KeyFlag.LRControl));
                    debug(KeyInput) Log.d(" flags updated for text: onKey action=", action, " keyCode=", keyCode, " char=", character, "(", cast(int)character, ")", " syskey=", syskey, "    _keyFlags=", "%04x"d.format(_keyFlags));
                }
                event = new KeyEvent(action, 0, newFlags, cast(dstring)text);
            }
        }
        bool res = false;
        if (event !is null) {
            res = dispatchKeyEvent(event);
        }
        if (res) {
            debug(DebugRedraw) Log.d("Calling update() after key event");
            update();
        }
        return res;
    }

    /// the characters onSysChar() tries as hotkeys: letters outside ASCII. ASCII letters are tried as keys
    /// (KEY_A..KEY_Z), and digits and punctuation aren't Alt hotkeys on Win32 (#1240)
    static bool isSysCharHotkey(dchar ch) {
        import std.uni : isAlpha;
        return ch >= 0x80 && isAlpha(ch); // also no halves of surrogate pairs (not letters)
    }

    unittest {
        assert(isSysCharHotkey('ф') && isSysCharHotkey('Ф') && isSysCharHotkey('é') && isSysCharHotkey('ά'));
        assert(!isSysCharHotkey('a') && !isSysCharHotkey('F')); // tried as keys
        assert(!isSysCharHotkey('1') && !isSysCharHotkey('.') && !isSysCharHotkey(' ') && !isSysCharHotkey('\x1B'));
        assert(!isSysCharHotkey(0xD83D) && !isSysCharHotkey('§'));
    }

    /// the characters of WM_SYSCHAR that onSysChar() tries as hotkeys: those of isSysCharHotkey(), and ASCII letters
    /// of keys other than VK_A..VK_Z, which weren't tried as key codes, e.g. "i" on the Turkish Q layout, whose key
    /// is VK_OEM_7 (#1254); keyDownVk: the key of the WM_SYSKEYDOWN before, 0 if none (then not tried, as before)
    static bool isSysCharHotkey(dchar ch, uint keyDownVk) {
        import std.ascii : isAlpha;
        if (ch < 0x80 && isAlpha(ch))
            return keyDownVk != 0 && (keyDownVk < 'A' || keyDownVk > 'Z');
        return isSysCharHotkey(ch);
    }

    unittest {
        enum VK_OEM_7 = 0xDE;
        assert(isSysCharHotkey('i', VK_OEM_7) && isSysCharHotkey('I', VK_OEM_7)); // Turkish Q: the "i" key
        assert(!isSysCharHotkey('i', 0)); // no key before
        assert(!isSysCharHotkey('i', 'I') && !isSysCharHotkey('a', 'Q')); // tried as keys (AZERTY's "a" is VK_Q)
        assert(isSysCharHotkey('ф', 'A') && isSysCharHotkey('ı', 'I')); // letters outside ASCII, as before
        assert(!isSysCharHotkey('1', VK_OEM_7) && !isSysCharHotkey('.', VK_OEM_7) && !isSysCharHotkey(' ', 0));
    }

    /// the character of letter key vk (VK_A..VK_Z, the keys MainMenu also matches by key code) with scan code
    /// scancode in the thread's keyboard layout, without modifiers; 0 for other keys, a dead key or no character (#1245)
    static dchar layoutLetterKeyChar(uint vk, uint scancode) {
        if (vk < 'A' || vk > 'Z')
            return 0;
        // ToUnicodeEx leaves the keyboard state (a pending dead key) alone only with DONT_CHANGE_KEYBOARD_STATE,
        // Windows 10 1607+; older versions ignore the flag: no layout character there. GetDpiForWindow is new in
        // the same version
        static bool supported, checked;
        if (!checked) {
            checked = true;
            HMODULE user32 = GetModuleHandleA("user32.dll");
            supported = user32 && GetProcAddress(user32, "GetDpiForWindow") !is null;
        }
        if (!supported)
            return 0;
        // (MapVirtualKeyEx(MAPVK_VK_TO_CHAR) gives the Latin letter for these keys in any layout)
        HKL layout = GetKeyboardLayout(0);
        ubyte[256] noModifiers;
        wchar[4] buf;
        enum DONT_CHANGE_KEYBOARD_STATE = 4;
        int count = ToUnicodeEx(vk, scancode, noModifiers.ptr, buf.ptr, cast(int)buf.length,
                DONT_CHANGE_KEYBOARD_STATE, layout);
        return count == 1 ? cast(dchar)buf[0] : 0;
    }

    /// the character of an Alt+key that no widget took as a key (WM_SYSCHAR): tried as a hotkey of an open popup menu,
    /// then of widgets with wantsKeyTracking (MainMenu), e.g. Alt+Ф for "&Файл", whose key arrives as KEY_A; never
    /// typed into another focused widget (#1240, #1254)
    protected bool onSysChar(dchar ch) {
        if (!isSysCharHotkey(ch, _sysKeyDownVk))
            return false;
        import dlangui.widgets.menu : PopupMenu;
        dchar[1] text = [ch];
        auto event = new KeyEvent(KeyAction.Text, 0, _keyFlags | KeyFlag.Alt, text.idup);
        // an open popup menu first, as for a KeyDown: the letter of one of its items. The KeyDown of a key outside
        // VK_A..VK_Z carries no letter, e.g. "i" on the Turkish Q layout (#1254)
        bool res = cast(PopupMenu)focusedWidget ? dispatchKeyEvent(event) : dispatchKeyTrackingEvent(event);
        if (res)
            update();
        return res;
    }

    /// request window redraw
    override void invalidate() {
        InvalidateRect(_hwnd, null, FALSE);
        //UpdateWindow(_hwnd);
    }

    /// after drawing, call to schedule redraw if animation is active
    override void scheduleAnimation() {
        invalidate();
    }

}

class Win32Platform : Platform {
    this() {
    }
    bool registerWndClass() {
        //MSG  msg;
        WNDCLASSW wndclass;

        wndclass.style         = CS_HREDRAW | CS_VREDRAW | CS_OWNDC;
        wndclass.lpfnWndProc   = cast(WNDPROC)&WndProc;
        wndclass.cbClsExtra    = 0;
        wndclass.cbWndExtra    = 0;
        wndclass.hInstance     = _hInstance;
        wndclass.hIcon         = LoadIcon(null, IDI_APPLICATION);
        wndclass.hCursor       = LoadCursor(null, IDC_ARROW);
        wndclass.hbrBackground = cast(HBRUSH)GetStockObject(WHITE_BRUSH);
        wndclass.lpszMenuName  = null;
        wndclass.lpszClassName = toUTF16z(WIN_CLASS_NAME);

        if(!RegisterClassW(&wndclass))
        {
            return false;
        }
        HDC dc = CreateCompatibleDC(NULL);
        SCREEN_DPI = GetDeviceCaps(dc, LOGPIXELSY);
        DeleteObject(dc);

        return true;
    }
    override int enterMessageLoop() {
        MSG  msg;
        while (GetMessage(&msg, null, 0, 0))
        {
            TranslateMessage(&msg);
            DispatchMessage(&msg);
            destroyClosedWindows();
        }
        return cast(int)msg.wParam;
    }

    private Win32Window[ulong] _windowMap;
    private Win32Window[] _windowList;

    /// add window to window map
    void onWindowCreated(HWND hwnd, Win32Window window) {
        Log.v("created window, adding to map");
        _windowMap[cast(ulong)hwnd] = window;
        _windowList ~= window;
    }
    /// remove window from window map, returns true if there are some more windows left in map
    bool onWindowDestroyed(HWND hwnd, Win32Window window) {
        Log.v("destroyed window, removing from map");
        Win32Window wnd = getWindow(hwnd);
        if (wnd) {
            _windowMap.remove(cast(ulong)hwnd);
            _windowsToDestroy ~= window;
            //destroy(window);
        }
        for (uint i = 0; i < _windowList.length; i++) {
            if (window is _windowList[i]) {
                for (uint j = i; j + 1 < _windowList.length; j++)
                    _windowList[j] = _windowList[j + 1];
                _windowList[$ - 1] = null;
                _windowList.length--;
                break;
            }
        }
        return _windowMap.length > 0;
    }
    /// returns number of currently active windows
    @property int windowCount() {
        return cast(int)_windowMap.length;
    }
    /// returns window instance by HWND
    Win32Window getWindow(HWND hwnd) {
        if ((cast(ulong)hwnd) in _windowMap)
            return _windowMap[cast(ulong)hwnd];
        return null;
    }
    override Window createWindow(dstring windowCaption, Window parent, uint flags = WindowFlag.Resizable, uint width = 0, uint height = 0) {
        Log.d("Platform.createWindow is called");
        width = pointsToPixels(width);
        height = pointsToPixels(height);
        Log.v("Platform.createWindow : setDefaultLanguageAndThemeIfNecessary");
        setDefaultLanguageAndThemeIfNecessary();
        Log.v("Platform.createWindow : new Win32Window");
        return new Win32Window(this, windowCaption, parent, flags, width, height);
    }

    /// calls request layout for all windows
    override void requestLayout() {
        foreach(w; _windowMap) {
            w.requestLayout();
            w.invalidate();
        }
    }

    /// returns true if there is some modal window opened above this window, and this window should not process mouse/key input and should not allow closing
    override bool hasModalWindowsAbove(Window w) {
        // override in platform specific class
        for (uint i = 0; i + 1 < _windowList.length; i++) {
            if (_windowList[i] is w) {
                for (uint j = i + 1; j < _windowList.length; j++) {
                    if (_windowList[j].flags & WindowFlag.Modal && _windowList[j].windowState != WindowState.hidden)
                        return true;
                }
                return false;
            }
        }
        return false;
    }

    /// calls dg for each window (Platform.forEachWindow: theme changes reach all windows, #1173)
    override protected void forEachWindow(scope void delegate(Window) dg) {
        foreach(w; _windowMap)
            dg(w);
    }

    /// list of windows for deferred destroy in message loop
    Win32Window[] _windowsToDestroy;

    /// close window
    override void closeWindow(Window w) {
        Win32Window window = cast(Win32Window)w;
        _windowsToDestroy ~= window;
        SendMessage(window._hwnd, WM_CLOSE, 0, 0);
        //window
    }

    /// destroy window objects planned for destroy
    void destroyClosedWindows() {
        foreach(Window w; _windowsToDestroy) {
            destroy(w);
        }
        _windowsToDestroy.length = 0;
    }

    /// check has clipboard text
    override bool hasClipboardText(bool mouseBuffer = false) {
        if (mouseBuffer)
            return false;
        return (IsClipboardFormatAvailable(CF_UNICODETEXT) != 0);
    }

    /// retrieves text from clipboard (when mouseBuffer == true, use mouse selection clipboard - under linux)
    override dstring getClipboardText(bool mouseBuffer = false) {
        dstring res = null;
        if (mouseBuffer)
            return res; // not supporetd under win32
        if (!IsClipboardFormatAvailable(CF_UNICODETEXT))
            return res;
        if (!OpenClipboard(NULL))
            return res;

        HGLOBAL hglb = GetClipboardData(CF_UNICODETEXT);
        if (hglb != NULL)
        {
            LPWSTR lptstr = cast(LPWSTR)GlobalLock(hglb);
            if (lptstr != NULL)
            {
                wstring w = fromWStringz(lptstr);
                res = normalizeEndOfLineCharacters(toUTF32(w));

                GlobalUnlock(hglb);
            }
        }

        CloseClipboard();
        //Log.d("getClipboardText(", res, ")");
        return res;
    }

    /// sets text to clipboard (when mouseBuffer == true, use mouse selection clipboard - under linux)
    override void setClipboardText(dstring text, bool mouseBuffer = false) {
        //Log.d("setClipboardText(", text, ")");
        if (text.length < 1 || mouseBuffer)
            return;
        if (!OpenClipboard(NULL))
            return;
        EmptyClipboard();
        wstring w = toUTF16(text);
        HGLOBAL hglbCopy = GlobalAlloc(GMEM_MOVEABLE,
                           cast(uint)((w.length + 1) * TCHAR.sizeof));
        if (hglbCopy == NULL) {
            CloseClipboard();
            return;
        }
        LPWSTR lptstrCopy = cast(LPWSTR)GlobalLock(hglbCopy);
        for (int i = 0; i < w.length; i++) {
            lptstrCopy[i] = w[i];
        }
        lptstrCopy[w.length] = 0;
        GlobalUnlock(hglbCopy);
        SetClipboardData(CF_UNICODETEXT, hglbCopy);

        CloseClipboard();
    }
}

/// sent to a per-monitor DPI aware window when its DPI changes (winuser.h; not in druntime)
private enum UINT WM_DPICHANGED = 0x02E0;
/// ditto, before WM_DPICHANGED: asks the window for its size at the new DPI (per monitor v2, Windows 10 1703+)
private enum UINT WM_GETDPISCALEDSIZE = 0x02E4;

/// declares the process DPI aware, so that Windows doesn't stretch its windows as bitmaps: per monitor where
/// available (Windows 10 1703+), getting WM_DPICHANGED when a window moves to a monitor with another scale or the scale
/// changes (#1163), else system DPI aware
private void setProcessDpiAwareness() {
    HMODULE user32 = LoadLibraryA("user32.dll");
    if (!user32)
        return;
    alias SetProcessDpiAwarenessContextFunc = extern(Windows) BOOL function(HANDLE);
    auto setContext = cast(SetProcessDpiAwarenessContextFunc)GetProcAddress(user32, "SetProcessDpiAwarenessContext");
    enum HANDLE DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = cast(HANDLE)-4;
    if (setContext && setContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2))
        return;
    alias SetProcessDPIAwareFunc = extern(Windows) BOOL function();
    auto setAware = cast(SetProcessDPIAwareFunc)GetProcAddress(user32, "SetProcessDPIAware");
    if (setAware)
        setAware();
}

/// the frame and caption around a client area of window hwnd, for dpi or else the DPI of its monitor (#1163):
/// AdjustWindowRectExForDpi where available (Windows 10 1607+), else AdjustWindowRectEx (system DPI metrics)
private RECT windowFrame(HWND hwnd, uint dpi = 0) {
    alias AdjustWindowRectExForDpiFunc = extern(Windows) BOOL function(RECT*, DWORD, BOOL, DWORD, UINT);
    static AdjustWindowRectExForDpiFunc adjustForDpi;
    static bool loaded;
    if (!loaded) {
        loaded = true;
        if (HMODULE user32 = GetModuleHandleA("user32.dll"))
            adjustForDpi = cast(AdjustWindowRectExForDpiFunc)GetProcAddress(user32, "AdjustWindowRectExForDpi");
    }
    RECT frame = RECT(0, 0, 0, 0);
    DWORD style = cast(DWORD)GetWindowLongW(hwnd, GWL_STYLE);
    DWORD exStyle = cast(DWORD)GetWindowLongW(hwnd, GWL_EXSTYLE);
    if (!dpi)
        dpi = windowDpi(hwnd);
    if (!adjustForDpi || !dpi || !adjustForDpi(&frame, style, FALSE, exStyle, dpi))
        AdjustWindowRectEx(&frame, style, FALSE, exStyle);
    return frame;
}

/// DPI of the monitor the window is on (GetDpiForWindow, Windows 10 1607+), 0 if not available
private uint windowDpi(HWND hwnd) {
    alias GetDpiForWindowFunc = extern(Windows) UINT function(HWND);
    static GetDpiForWindowFunc getDpi;
    static bool loaded;
    if (!loaded) {
        loaded = true;
        if (HMODULE user32 = GetModuleHandleA("user32.dll"))
            getDpi = cast(GetDpiForWindowFunc)GetProcAddress(user32, "GetDpiForWindow");
    }
    return getDpi ? getDpi(hwnd) : 0;
}

// catches Throwable to show uncaught errors in a message box (GUI apps have no console)
@("nolint(dscanner.suspicious.catch_em_all)")
extern(Windows)
int DLANGUIWinMain(void* hInstance, void* hPrevInstance,
            char* lpCmdLine, int nCmdShow) {
    int result;

    try {
        Runtime.initialize();

        setProcessDpiAwareness();

        result = myWinMain(hInstance, hPrevInstance, lpCmdLine, nCmdShow);
        // TODO: fix hanging on multithreading app
        Runtime.terminate();
    }
    catch (Throwable e) // catch any uncaught exceptions
    {
        MessageBoxW(null, toUTF16z(e.toString()), "Error",
                    MB_OK | MB_ICONEXCLAMATION);
        result = 0;     // failed
    }

    return result;
}

// catches Throwable to show uncaught errors in a message box (GUI apps have no console)
@("nolint(dscanner.suspicious.catch_em_all)")
extern(Windows)
int DLANGUIWinMainProfile(string[] args)
{
    int result;

    try {
        setProcessDpiAwareness();

        result = myWinMainProfile(args);
    }
    catch (Throwable e) // catch any uncaught exceptions
    {
        MessageBoxW(null, toUTF16z(e.toString()), "Error",
                    MB_OK | MB_ICONEXCLAMATION);
        result = 0;     // failed
    }

    return result;
}

/// split command line arg list; prepend with executable file name
string[] splitCmdLine(string line) {
    string[] res;
    res ~= exeFilename();
    int start = 0;
    bool insideQuotes = false;
    for (int i = 0; i <= line.length; i++) {
        char ch = i < line.length ? line[i] : 0;
        if (ch == '\"') {
            if (insideQuotes) {
                if (i > start)
                    res ~= line[start .. i];
                start = i + 1;
                insideQuotes = false;
            } else {
                insideQuotes = true;
                start = i + 1;
            }
        } else if (!insideQuotes && (ch == ' ' || ch == '\t' || ch == 0)) {
            if (i > start) {
                res ~= line[start .. i];
            }
            start = i + 1;
        }
    }
    return res;
}

private __gshared Win32Platform w32platform;

static if (ENABLE_OPENGL) {
    import bindbc.opengl;
    import bindbc.opengl.config : GLSupportVersion = GLSupport;

    void initOpenGL() {
        try {
            Log.d("Loading bindbc-opengl");
            auto glVer = loadOpenGL();
            if(glVer < GLSupportVersion.gl32) {
                import std.format : format;
                throw new Exception(format!"OpenGL 3.2 or higher is required, got: %s"(glVer));
            }
            Log.d("bindbc-opengl - loaded");
            //
            //// just to check OpenGL context
            //Log.i("Trying to setup OpenGL context");
            //Win32Window tmpWindow = new Win32Window(w32platform, ""d, null, 0);
            //destroy(tmpWindow);
            //if (openglEnabled)
            //    Log.i("OpenGL support is enabled");
            //else
            //    Log.w("OpenGL support is disabled");
            //// process messages
            //platform.enterMessageLoop();
        } catch (Exception e) {
            Log.e("Exception while trying to init OpenGL", e);
            setOpenglEnabled(false);
        }
    }
}


int myWinMain(void* hInstance, void* hPrevInstance, char* lpCmdLine, int iCmdShow)
{
    initLogs();

    Log.d("myWinMain()");
    Log.i("Current executable: ", exePath());
    string cmdline = fromStringz(lpCmdLine).dup;
    Log.i("Command line: ", cmdline);
    string[] args = splitCmdLine(cmdline);
    Log.i("Command line params: ", args);

    _cmdShow = iCmdShow;
    _hInstance = hInstance;

    Log.v("Creating platform");
    w32platform = new Win32Platform();
    Log.v("Registering window class");
    if (!w32platform.registerWndClass()) {
        MessageBoxA(null, "This program requires Windows NT!", "DLANGUI App".toStringz, MB_ICONERROR);
        return 0;
    }
    Platform.setInstance(w32platform);

    DOUBLE_CLICK_THRESHOLD_MS = GetDoubleClickTime();
    // max distance between presses of a double click: half of the system double click rectangle (#633)
    DOUBLE_CLICK_DISTANCE = systemDoubleClickDistance();

    Log.v("Initializing font manager");
    if (!initFontManager()) {
        Log.e("******************************************************************");
        Log.e("No font files found!!!");
        Log.e("Currently, only hardcoded font paths implemented.");
        Log.e("Probably you can modify sdlapp.d to add some fonts for your system.");
        Log.e("******************************************************************");
        assert(false);
    }
    initResourceManagers();

    currentTheme = createDefaultTheme();

    Log.i("Entering UIAppMain: ", args);
    int result = -1;
    try {
        result = callUIAppMain(args);
        Log.i("UIAppMain returned ", result);
    } catch (Exception e) {
        Log.e("Abnormal UIAppMain termination");
        Log.e("UIAppMain exception: ", e);
    }

    // destroy the platform before releasing resources, as other backends do: it owns the icon provider and its
    // cached icon images (#876)
    Log.d("Destroying Win32 platform");
    Platform.setInstance(null);
    // no GL context is current outside of window painting, and no window is left: don't call GL to delete
    // textures of the GL caches, they are freed with the context (#876)
    static if (ENABLE_OPENGL)
        glNoContext = true;

    releaseResourcesOnAppExit();

    static if (ENABLE_OPENGL)
        sharedGLContext.uninit();

    Log.d("Exiting main");
    debug {
        APP_IS_SHUTTING_DOWN = true;
        import core.memory : GC;
        Log.d("Calling GC.collect");
        GC.collect();
        if (DrawBuf.instanceCount)
            Log.d("Non-zero DrawBuf instance count when exiting: ", DrawBuf.instanceCount);
    }

    return result;
}

int myWinMainProfile(string[] args)
{
    initLogs();

    Log.d("myWinMain()");
    Log.i("Current executable: ", exePath());
    Log.i("Command line params: ", args);

    _cmdShow = SW_SHOW;
    _hInstance = GetModuleHandle(NULL);

    Log.v("Creating platform");
    w32platform = new Win32Platform();
    Log.v("Registering window class");
    if (!w32platform.registerWndClass()) {
        MessageBoxA(null, "This program requires Windows NT!", "DLANGUI App".toStringz, MB_ICONERROR);
        return 0;
    }
    Platform.setInstance(w32platform);

    DOUBLE_CLICK_THRESHOLD_MS = GetDoubleClickTime();
    // max distance between presses of a double click: half of the system double click rectangle (#633)
    DOUBLE_CLICK_DISTANCE = systemDoubleClickDistance();

    Log.v("Initializing font manager");
    if (!initFontManager()) {
        Log.e("******************************************************************");
        Log.e("No font files found!!!");
        Log.e("Currently, only hardcoded font paths implemented.");
        Log.e("Probably you can modify sdlapp.d to add some fonts for your system.");
        Log.e("******************************************************************");
        assert(false);
    }
    initResourceManagers();

    currentTheme = createDefaultTheme();

    Log.i("Entering UIAppMain: ", args);
    int result = -1;
    try {
        result = callUIAppMain(args);
        Log.i("UIAppMain returned ", result);
    } catch (Exception e) {
        Log.e("Abnormal UIAppMain termination");
        Log.e("UIAppMain exception: ", e);
    }

    // destroy the platform before releasing resources, as other backends do: it owns the icon provider and its
    // cached icon images (#876)
    Log.d("Destroying Win32 platform");
    Platform.setInstance(null);
    // no GL context is current outside of window painting, and no window is left: don't call GL to delete
    // textures of the GL caches, they are freed with the context (#876)
    static if (ENABLE_OPENGL)
        glNoContext = true;

    releaseResourcesOnAppExit();

    static if (ENABLE_OPENGL)
        sharedGLContext.uninit();

    Log.d("Exiting main");
    debug {
        APP_IS_SHUTTING_DOWN = true;
        import core.memory : GC;
        Log.d("Calling GC.collect");
        GC.collect();
        if (DrawBuf.instanceCount)
            Log.d("Non-zero DrawBuf instance count when exiting: ", DrawBuf.instanceCount);
    }

    return result;
}


extern(Windows)
LRESULT WndProc(HWND hwnd, UINT message, WPARAM wParam, LPARAM lParam)
{
    RECT rect;

    void * p = cast(void*)GetWindowLongPtr(hwnd, GWLP_USERDATA);
    Win32Window windowParam = p is null ? null : cast(Win32Window)(p);
    Win32Window window = w32platform.getWindow(hwnd);
    if (windowParam !is null && window !is null)
        assert(window is windowParam);
    if (window is null && windowParam !is null) {
        Log.e("Cannot find window in map by HWND");
    }

    switch (message)
    {
        case WM_CREATE:
            {
                CREATESTRUCT * pcreateStruct = cast(CREATESTRUCT*)lParam;
                window = cast(Win32Window)pcreateStruct.lpCreateParams;
                if(window !is null)
                {
                    void * ptr = cast(void*) window;
                    SetWindowLongPtr(hwnd, GWLP_USERDATA, cast(LONG_PTR)ptr);
                    window._hwnd = hwnd;
                    window.onCreate();
                }
                //window.handleUnknownWindowMessage(message, wParam, lParam);
            }
            return 0;
        case WM_DESTROY:
            if (window !is null) {
                //window.handleUnknownWindowMessage(message, wParam, lParam);
                window.onDestroy();
            }
            // the window is removed from the window map: forget it for the messages that still come (WM_NCDESTROY),
            // they logged "Cannot find window in map by HWND" (#876)
            SetWindowLongPtr(hwnd, GWLP_USERDATA, 0);
            if (w32platform.windowCount == 0 && isInitialized)
                PostQuitMessage(0);
            return 0;
        case WM_WINDOWPOSCHANGED:
            {
                if (window !is null) {

                    if (IsIconic(hwnd)) {
                        window.handleWindowStateChange(WindowState.minimized);
                    }
                    else {
                        GetClientRect(hwnd, &rect);
                        int dx = rect.right - rect.left;
                        int dy = rect.bottom - rect.top;
                        WindowState state = WindowState.unspecified;
                        if (IsZoomed(hwnd))
                            state = WindowState.maximized;
                        else if (IsIconic(hwnd))
                            state = WindowState.minimized;
                        else if (IsWindowVisible(hwnd))
                            state = window._fullscreen ? WindowState.fullscreen : WindowState.normal; // #1196
                        else
                            state = WindowState.hidden;
                        // the position reached: WINDOWPOS has the position passed, also with SWP_NOMOVE (e.g. the
                        // frame change when the window leaves fullscreen, #1196)
                        RECT outer;
                        GetWindowRect(hwnd, &outer);
                        window.handleWindowStateChange(state,
                            Rect(outer.left, outer.top, dx, dy));
                        if (window.width != dx || window.height != dy) {
                            // the size is made for it (#1163); a maximized or minimized one's isn't (#1187)
                            if (state == WindowState.normal || state == WindowState.hidden)
                                window._sizeDpi = SCREEN_DPI;
                            window.onResize(dx, dy);
                            InvalidateRect(hwnd, null, FALSE);
                        }
                    }
                }
            }
            return 0;
        case WM_ACTIVATE:
            {
                if (window) {
                    if (wParam == WA_INACTIVE)
                        window.handleWindowActivityChange(false);
                    else if (wParam == WA_ACTIVE || wParam == WA_CLICKACTIVE)
                        window.handleWindowActivityChange(true);
                }
            }
            return 0;
        case CUSTOM_MESSAGE_ID:
            if (window !is null) {
                window.handlePostedEvent(cast(uint)lParam);
            }
            return 1;
        case WM_ERASEBKGND:
            // processed
            return 1;
        case WM_PAINT:
            {
                if (window !is null)
                    window.onPaint();
            }
            return 0; // processed
        case WM_SETCURSOR:
            {
                if (window !is null) {
                    if (LOWORD(lParam) == HTCLIENT) {
                        window.onSetCursorType();
                        return 1;
                    }
                }
            }
            break;
        case WM_MOUSELEAVE:
        case WM_MOUSEMOVE:
        case WM_LBUTTONDOWN:
        case WM_MBUTTONDOWN:
        case WM_RBUTTONDOWN:
        case WM_LBUTTONUP:
        case WM_MBUTTONUP:
        case WM_RBUTTONUP:
        case WM_MOUSEWHEEL:
        case WM_MOUSEHWHEEL_:
            if (window !is null) {
                if (window.onMouse(message, cast(uint)wParam, cast(short)(lParam & 0xFFFF), cast(short)((lParam >> 16) & 0xFFFF)))
                    return 0; // processed
            }
            // not processed - default handling
            return DefWindowProc(hwnd, message, wParam, lParam);
        case WM_KEYDOWN:
        case WM_SYSKEYDOWN:
        case WM_KEYUP:
        case WM_SYSKEYUP:
            if (window !is null) {
                int repeatCount = lParam & 0xFFFF;
                WPARAM vk = wParam;
                WPARAM new_vk = vk;
                UINT scancode = (lParam & 0x00ff0000) >> 16;
                int extended  = (lParam & 0x01000000) != 0;
                switch (vk) {
                    case VK_SHIFT:
                        new_vk = MapVirtualKey(scancode, 3); //MAPVK_VSC_TO_VK_EX
                        break;
                    case VK_CONTROL:
                        new_vk = extended ? VK_RCONTROL : VK_LCONTROL;
                        break;
                    case VK_MENU:
                        new_vk = extended ? VK_RMENU : VK_LMENU;
                        break;
                    default:
                        // not a key we map from generic to left/right specialized
                        //  just return it.
                        new_vk = vk;
                        break;
                }

                // Alt+letter key whose letter in the keyboard layout isn't Latin: the KeyDown carries that character,
                // MainMenu tries it as a hotkey before the key code's Latin letter, e.g. Alt+Ф (KEY_A) opens "&Файл"
                // even if a "Save &As" item exists (#1245)
                dchar layoutChar = message == WM_SYSKEYDOWN ? Win32Window.layoutLetterKeyChar(cast(uint)vk, scancode) : 0;
                if (!Win32Window.isSysCharHotkey(layoutChar))
                    layoutChar = 0;
                bool handled = window.onKey(message == WM_KEYDOWN || message == WM_SYSKEYDOWN ? KeyAction.KeyDown : KeyAction.KeyUp, cast(uint)new_vk, repeatCount, layoutChar, message == WM_SYSKEYUP || message == WM_SYSKEYDOWN);
                // set by every key message: only the WM_SYSCHAR right after a handled WM_SYSKEYDOWN is dropped
                window._sysKeyDownHandled = message == WM_SYSKEYDOWN && handled;
                window._sysKeyDownVk = message == WM_SYSKEYDOWN ? cast(uint)vk : 0;
                if (handled)
                    return 0; // processed
            }
            break;
        case WM_SYSCHAR:
            // the character of an Alt+key the app handled (e.g. a MainMenu hotkey): not a native menu key (#1239).
            // Otherwise the character may be a hotkey the key code doesn't give, e.g. a non-Latin one (#1240).
            // Alt+Space still opens the window menu: an app doesn't take that system shortcut (#1238)
            if (window !is null) {
                bool keyHandled = window._sysKeyDownHandled;
                window._sysKeyDownHandled = false;
                scope(exit) window._sysKeyDownVk = 0;
                if (wParam != ' ' && (keyHandled || window.onSysChar(cast(dchar)wParam)))
                    return 0;
            }
            break;
        case WM_UNICHAR:
            if (window !is null) {
                int repeatCount = lParam & 0xFFFF;
                dchar ch = wParam == UNICODE_NOCHAR ? 0 : cast(uint)wParam;
                debug(KeyInput) Log.d("WM_UNICHAR ", ch, " (", cast(int)ch, ")");
                if (window.onKey(KeyAction.Text, cast(uint)wParam, repeatCount, ch))
                    return 1; // processed
                return 1;
            }
            break;
        case WM_CHAR:
            if (window !is null) {
                int repeatCount = lParam & 0xFFFF;
                dchar ch = wParam == UNICODE_NOCHAR ? 0 : cast(uint)wParam;
                debug(KeyInput) Log.d("WM_CHAR ", ch, " (", cast(int)ch, ")");
                if (window.onKey(KeyAction.Text, cast(uint)wParam, repeatCount, ch))
                    return 1; // processed
                return 1;
            }
            break;
        case WM_TIMER:
            if (window !is null) {
                window.handleTimer(wParam);
                return 0;
            }
            break;
        case WM_DROPFILES:
            if (window !is null) {
                HDROP hdrop = cast(HDROP)wParam;
                string[] files;
                wchar[] buf;
                auto count = DragQueryFileW(hdrop, 0xFFFFFFFF, cast(wchar*)NULL, 0);
                for (int i = 0; i < count; i++) {
                    auto sz = DragQueryFileW(hdrop, i, cast(wchar*)NULL, 0);
                    buf.length = sz + 2;
                    sz = DragQueryFileW(hdrop, i, buf.ptr, sz + 1);
                    files ~= toUTF8(buf[0..sz]);
                }
                if (files.length)
                    window.handleDroppedFiles(files);
                DragFinish(hdrop);
            }
            return 0;
        case WM_ENTERSIZEMOVE:
            if (window !is null)
                window._inSizeMove = true;
            break;
        case WM_EXITSIZEMOVE:
            if (window !is null)
                window._inSizeMove = false;
            break;
        case WM_GETDPISCALEDSIZE:
            // before WM_DPICHANGED: the window size at the new DPI, if not scaled linearly (#1163)
            if (window !is null && lParam && window.dpiScaledSize(cast(uint)wParam, *cast(SIZE*)lParam))
                return TRUE;
            return FALSE;
        case WM_DPICHANGED:
            // the window moved to a monitor with another scale, or the scale changed (#1163)
            if (window !is null)
                window.onDpiChanged(HIWORD(wParam), cast(RECT*)lParam);
            else if (RECT* suggested = cast(RECT*)lParam) // the rectangle Windows suggests for the new DPI
                SetWindowPos(hwnd, null, suggested.left, suggested.top, suggested.right - suggested.left,
                    suggested.bottom - suggested.top, SWP_NOZORDER | SWP_NOACTIVATE);
            return 0;
        case WM_CLOSE:
            if (window !is null) {
                bool canClose = window.handleCanClose();
                if (!canClose) {
                    Log.d("WM_CLOSE: canClose is false");
                    return 0; // prevent closing
                }
                Log.d("WM_CLOSE: closing window ");
                // DefWindowProc destroys the window, hiding it first: keep the last real state and rectangle
                // for onClose, which is called later from the destructor and may save them (#830)
                window._destroying = true;
                //destroy(window);
            }
            // default handler inside DefWindowProc will close window
            break;
        case WM_GETMINMAXINFO:
            if (window !is null && window.getMinMaxInfo(cast(MINMAXINFO*)lParam))
                return 0;
            break;
        case WM_NCCREATE:
        case WM_NCCALCSIZE:
        default:
            //Log.d("Unhandled message ", message);
            break;
    }
    if (window)
        return window.handleUnknownWindowMessage(message, wParam, lParam);
    return DefWindowProc(hwnd, message, wParam, lParam);
}

//===========================================
// end of version(Windows)
//===========================================


/// max distance in pixels between presses of a double click, from Windows settings: half of the double click rectangle
int systemDoubleClickDistance() {
    int cx = GetSystemMetrics(SM_CXDOUBLECLK);
    int cy = GetSystemMetrics(SM_CYDOUBLECLK);
    int d = (cx > cy ? cx : cy) / 2;
    return d > 0 ? d : 1;
}
