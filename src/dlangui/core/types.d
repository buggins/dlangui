// Written in the D programming language.

/**
This module declares basic data types for usage in dlangui library.

Contains reference counting support, point and rect structures, character glyph structure, misc utility functions.

Synopsis:

----
import dlangui.core.types;

// points
Point p(5, 10);

// rectangles
Rect r(5, 13, 120, 200);
writeln(r);

// reference counted objects, useful for RAII / resource management.
class Foo : RefCountedObject {
    int[] resource;
    ~this() {
        writeln("freeing Foo resources");
    }
}
{
    Ref!Foo ref1;
    {
        Ref!Foo fooRef = new RefCountedObject();
        ref1 = fooRef;
    }
    // RAII: will destroy object when no more references
}

----

Copyright: Vadim Lopatin, 2014
License:   Boost License 1.0
Authors:   Vadim Lopatin, coolreader.org@gmail.com
*/
module dlangui.core.types;

public import dlangui.core.config;

import std.algorithm;
import dlangui.core.logger : destroyedByGC, inGCFinalizer;

/// 2D point
struct Point {
    int x;
    int y;

@safe pure nothrow @nogc:
    Point opBinary(string op)(Point v) const if (op == "+") {
        return Point(x + v.x, y + v.y);
    }
    Point opBinary(string op)(int n) const if (op == "*") {
        return Point(x * n, y * n);
    }
    Point opBinary(string op)(Point v) const if (op == "-") {
        return Point(x - v.x, y - v.y);
    }
    Point opUnary(string op)() const if (op == "-") {
        return Point(-x, -y);
    }
    int opCmp(ref const Point b) const {
        if (x == b.x) return y - b.y;
        return x - b.x;
    }
    int opCmp(const Point b) const {
        if (x == b.x) return y - b.y;
        return x - b.x;
    }
}

// Point unittest
@safe pure nothrow @nogc unittest
{
    immutable testA = Point(100, 100);
    immutable testB = Point(50, 50);
    assert(testA + testA == Point(200, 200));
    assert(testA * 2 == Point(200, 200));
    assert(testA - testA == Point(0, 0));
    assert(-testA == Point(-100, -100));
    assert(testA > Point(50, 50));
    assert(testA > testB);
}

/** 2D rectangle
    Note: Rect(0,0,20,10) size is 20x10 -- right and bottom sides are non-inclusive -- if you draw such rect, rightmost drawn pixel will be x=19 and bottom pixel y=9
*/
struct Rect {
    /// x coordinate of top left corner
    int left;
    /// y coordinate of top left corner
    int top;
    /// x coordinate of bottom right corner (non-inclusive)
    int right;
    /// y coordinate of bottom right corner (non-inclusive)
    int bottom;

@safe pure nothrow @nogc:
    /// returns average of left, right
    @property int middlex() const { return (left + right) / 2; }
    /// returns average of top, bottom
    @property int middley() const { return (top + bottom) / 2; }
    /// returns middle point
    @property Point middle() const { return Point(middlex, middley); }

    /// returns top left point of rectangle
    @property Point topLeft() const { return Point(left, top); }
    /// returns bottom right point of rectangle
    @property Point bottomRight() const { return Point(right, bottom); }
    /// returns top right point of rectangel
    @property Point topRight() const { return Point(right, top); }
    /// returns bottom left point of rectangle
    @property Point bottomLeft() const { return Point(left, bottom); }

    /// returns size (width, height) in Point
    @property Point size() const { return Point(right - left, bottom - top); }

    /// add offset to horizontal and vertical coordinates
    void offset(int dx, int dy) {
        left += dx;
        right += dx;
        top += dy;
        bottom += dy;
    }
    /// expand rectangle dimensions
    void expand(int dx, int dy) {
        left -= dx;
        right += dx;
        top -= dy;
        bottom += dy;
    }
    /// shrink rectangle dimensions
    void shrink(int dx, int dy) {
        left += dx;
        right -= dx;
        top += dy;
        bottom -= dy;
    }
    /// for all fields, sets this.field to rc.field if rc.field > this.field
    void setMax(Rect rc) {
        if (left < rc.left)
            left = rc.left;
        if (right < rc.right)
            right = rc.right;
        if (top < rc.top)
            top = rc.top;
        if (bottom < rc.bottom)
            bottom = rc.bottom;
    }
    /// returns width of rectangle (right - left)
    @property int width() const { return right - left; }
    /// returns height of rectangle (bottom - top)
    @property int height() const { return bottom - top; }
    /// constructs rectangle using left, top, right, bottom coordinates
    this(int x0, int y0, int x1, int y1) {
        left = x0;
        top = y0;
        right = x1;
        bottom = y1;
    }
    /// constructs rectangle using two points - (left, top), (right, bottom) coordinates
    this(Point pt0, Point pt1) {
        this(pt0.x, pt0.y, pt1.x, pt1.y);
    }
    /// returns true if rectangle is empty (right <= left || bottom <= top)
    @property bool empty() const {
        return right <= left || bottom <= top;
    }
    /// translate rectangle coordinates by (x,y) - add deltax to x coordinates, and deltay to y coordinates
    alias moveBy = offset;
    /// moves this rect to fit rc bounds, retaining the same size
    void moveToFit(ref Rect rc) {
        if (right > rc.right)
            moveBy(rc.right - right, 0);
        if (bottom > rc.bottom)
            moveBy(0, rc.bottom - bottom);
        if (left < rc.left)
            moveBy(rc.left - left, 0);
        if (top < rc.top)
            moveBy(0, rc.top - top);

    }
    /// updates this rect to intersection with rc, returns true if result is non empty
    bool intersect(Rect rc) {
        if (left < rc.left)
            left = rc.left;
        if (top < rc.top)
            top = rc.top;
        if (right > rc.right)
            right = rc.right;
        if (bottom > rc.bottom)
            bottom = rc.bottom;
        return right > left && bottom > top;
    }
    /// returns true if this rect has nonempty intersection with rc
    bool intersects(Rect rc) const {
        if (rc.left >= right || rc.top >= bottom || rc.right <= left || rc.bottom <= top)
            return false;
        return true;
    }
    /// returns true if point is inside of this rectangle
    bool isPointInside(Point pt) const {
        return pt.x >= left && pt.x < right && pt.y >= top && pt.y < bottom;
    }
    /// returns true if point is inside of this rectangle
    bool isPointInside(int x, int y) const {
        return x >= left && x < right && y >= top && y < bottom;
    }
    /// this rectangle is completely inside rc
    bool isInsideOf(Rect rc) const {
        return left >= rc.left && right <= rc.right && top >= rc.top && bottom <= rc.bottom;
    }

    bool opEquals(Rect rc) const {
        return left == rc.left && right == rc.right && top == rc.top && bottom == rc.bottom;
    }
    /// hash consistent with opEquals
    size_t toHash() const @safe pure nothrow {
        return hashOf(bottom, hashOf(right, hashOf(top, hashOf(left))));
    }
}

// Rect unittests
@safe pure nothrow @nogc unittest
{
    immutable testA = Rect(0, 0, 100, 100);
    assert(testA.width == 100);
    assert(testA.height == 100);
    assert(testA.middlex == 50);
    assert(testA.middley == 50);
    assert(testA.middle == Point(50, 50));
    assert(testA == Rect(0, 0, 100, 100));
    assert(testA == Rect(Point(0, 0), Point(100, 100)));
    assert(testA.topLeft == Point(0, 0));
    assert(testA.topRight == Point(100, 0));
    assert(testA.bottomLeft == Point(0, 100));
    assert(testA.bottomRight == Point(100, 100));
    assert(testA.size == Point(100, 100));
    assert(!testA.empty);
}

/// constant acting as "rectangle not set" value
immutable Rect RECT_VALUE_IS_NOT_SET = Rect(int.min, int.min, int.min, int.min);

/// widget state bit flags
enum State : uint {
    /// state not specified / normal
    Normal = 4 | 256, // Normal is Enabled
    /// pressed (e.g. clicked by mouse)
    Pressed = 1,
    /// widget has focus
    Focused = 2,
    /// widget can process mouse and key events
    Enabled = 4,
    /// mouse pointer is over this widget
    Hovered = 8, // mouse pointer is over control, buttons not pressed
    /// widget is selected
    Selected = 16,
    /// widget can be checked
    Checkable = 32,
    /// widget is checked
    Checked = 64,
    /// widget is activated
    Activated = 128,
    /// window is focused
    WindowFocused = 256,
    /// widget is default control for form (should be focused when window gains focus first time)
    Default = 512, // widget is default for form (e.g. default button will be focused on show)
    /// widget has been focused by keyboard navigation
    KeyboardFocused = 1024,
    /// a check box shows the third, "partly checked" state (CheckBox.indeterminate, #254)
    Indeterminate = 2048,
    /// return state of parent instead of widget's state when requested
    Parent = 0x10000, // use parent's state
}


// Layout size constants
/// layout option, to occupy all available place
enum int FILL_PARENT = 0x4000_0000;
/// layout option, for size based on content
enum int WRAP_CONTENT = 0x2000_0000;
/// use as widget.layout() param to avoid applying of parent size
enum int SIZE_UNSPECIFIED = 0x6000_0000;

/// use in styles to specify size in points (1/72 inch)
enum int SIZE_IN_POINTS_FLAG = 0x1000_0000;
/// (RESERVED) use in styles to specify size in percents * 100 (e.g. 0 == 0%, 10000 == 100%, 100 = 1%)
enum int SIZE_IN_PERCENTS_FLAG = 0x0800_0000;


/// convert custom size to pixels (sz can be either pixels, or points if SIZE_IN_POINTS_FLAG bit set)
int toPixels(int sz) @safe nothrow @nogc {
    if (sz > 0 && (sz & SIZE_IN_POINTS_FLAG) != 0) {
        return pointsToPixels(sz ^ SIZE_IN_POINTS_FLAG);
    }
    return sz;
}

/// convert custom size Point to pixels (sz can be either pixels, or points if SIZE_IN_POINTS_FLAG bit set)
Point toPixels(const Point sz) @safe nothrow @nogc {
    return Point(toPixels(sz.x), toPixels(sz.y));
}

/// convert custom size Rect to pixels (sz can be either pixels, or points if SIZE_IN_POINTS_FLAG bit set)
Rect toPixels(const Rect sz) @safe nothrow @nogc {
    return Rect(toPixels(sz.left), toPixels(sz.top), toPixels(sz.right), toPixels(sz.bottom));
}

/// make size value with SIZE_IN_POINTS_FLAG set
int makePointSize(int pt) @safe pure nothrow @nogc {
    return pt | SIZE_IN_POINTS_FLAG;
}

/// make Rect (e.g. padding, margins) with SIZE_IN_POINTS_FLAG set in its values; special sizes (SIZE_UNSPECIFIED,
/// FILL_PARENT, WRAP_CONTENT) and negative values are kept as they are
Rect makePointSize(Rect pt) @safe pure nothrow @nogc {
    static int points(int v) @safe pure nothrow @nogc {
        return v < 0 || isSpecialSize(v) ? v : makePointSize(v);
    }
    return Rect(points(pt.left), points(pt.top), points(pt.right), points(pt.bottom));
}

/// make size value with SIZE_IN_PERCENTS_FLAG set
int makePercentSize(int percent) @safe pure nothrow @nogc {
    return (percent * 100) | SIZE_IN_PERCENTS_FLAG;
}

/// make size value with SIZE_IN_PERCENTS_FLAG set
int makePercentSize(double percent) @safe pure nothrow @nogc {
    return cast(int)(percent * 100) | SIZE_IN_PERCENTS_FLAG;
}

/// returns true for WRAP_CONTENT, WRAP_CONTENT, SIZE_UNSPECIFIED
bool isSpecialSize(int sz) @safe pure nothrow @nogc {
    // don't forget to update if more special constants added
    return (sz & (WRAP_CONTENT | FILL_PARENT | SIZE_UNSPECIFIED)) != 0;
}

/// returns true if size has SIZE_IN_PERCENTS_FLAG bit set
bool isPercentSize(int size) @safe pure nothrow @nogc {
    return (size & SIZE_IN_PERCENTS_FLAG) != 0;
}

/// if size has SIZE_IN_PERCENTS_FLAG bit set, returns percent of baseSize, otherwise returns size unchanged
int fromPercentSize(int size, int baseSize) @safe pure nothrow @nogc {
    if (isPercentSize(size))
        return cast(int)(cast(long)(size & ~SIZE_IN_PERCENTS_FLAG) * baseSize / 10000);
    return size;
}

/// Reference DPI: the screen DPI of 100% scaling (Windows at 100%, X11 and GTK/Qt default, CSS and SVG px).
/// Sizes of images (1x images, SVG content size, `name.24x24.svg` suffix) and default sizes in pixels are given
/// for this DPI and scaled by SCREEN_DPI / BASE_DPI; 2x (hdpi) images are made for 2 * BASE_DPI.
enum int BASE_DPI = 96;

// The DPI accessors below are @trusted: @safe code can't access __gshared data (because of data races), and
// dlangui is used from the UI thread only; each accessor reads or writes a single int.

/// screen dots per inch
private __gshared int PRIVATE_SCREEN_DPI = BASE_DPI;
/// value to override detected system DPI, 0 to disable overriding
private __gshared int PRIVATE_SCREEN_DPI_OVERRIDE = 0;

/// get current screen DPI used for scaling while drawing
@property int SCREEN_DPI() @trusted nothrow @nogc {
    return PRIVATE_SCREEN_DPI_OVERRIDE ? PRIVATE_SCREEN_DPI_OVERRIDE : PRIVATE_SCREEN_DPI;
}

/// get screen DPI detection override value, if non 0 - this value is used instead of DPI detected by platform, if 0, value detected by platform will be used
@property int overrideScreenDPI() @trusted nothrow @nogc {
    return PRIVATE_SCREEN_DPI_OVERRIDE;
}

/// true if dpi is in the range SCREEN_DPI and overrideScreenDPI accept (72 .. 500); other values are ignored
bool isSupportedScreenDpi(int dpi) @safe pure nothrow @nogc {
    return dpi >= 72 && dpi <= 500;
}

/// value (a size in pixels) made for fromDpi, scaled to toDpi, rounded to the nearest pixel: sizes scaled back and
/// forth don't drift by more than a pixel (#1187); value itself if fromDpi isn't positive
int scaleForDpi(int value, int fromDpi, int toDpi) @safe pure nothrow @nogc {
    if (fromDpi <= 0 || fromDpi == toDpi)
        return value;
    long scaled = cast(long)value * toDpi;
    return cast(int)((scaled >= 0 ? scaled + fromDpi / 2 : scaled - fromDpi / 2) / fromDpi);
}

///
unittest {
    assert(scaleForDpi(1001, 96, 144) == 1502); // 1501.5
    assert(scaleForDpi(1502, 144, 96) == 1001); // 1001.33: back where it was
    assert(scaleForDpi(1000, 96, 120) == 1250);
    assert(scaleForDpi(7, 96, 96) == 7);
    assert(scaleForDpi(7, 0, 96) == 7);
    assert(scaleForDpi(-3, 2, 3) == -5); // -4.5, rounded away from zero like positive values
}

/// call to disable automatic screen DPI detection, use provided one instead (pass 0 to disable override and use value detected by platform)
@property void overrideScreenDPI(int dpi = BASE_DPI) @trusted nothrow @nogc {
    static if (WIDGET_STYLE_CONSOLE) {
    } else {
        if (isSupportedScreenDpi(dpi) || dpi == 0)
            PRIVATE_SCREEN_DPI_OVERRIDE = dpi;
    }
}

/// set screen DPI detected by platform
@property void SCREEN_DPI(int dpi) @trusted nothrow @nogc {
    static if (WIDGET_STYLE_CONSOLE) {
        PRIVATE_SCREEN_DPI = dpi;
    } else {
        if (isSupportedScreenDpi(dpi)) {
            if (PRIVATE_SCREEN_DPI != dpi) {
                // changed DPI
                PRIVATE_SCREEN_DPI = dpi;
            }
        }
    }
}

/// returns DPI detected by platform w/o override
@property int systemScreenDPI() @trusted nothrow @nogc {
    return PRIVATE_SCREEN_DPI;
}

/// one point is 1/72 of inch
enum POINTS_PER_INCH = 72;

/// convert length in points (1/72in units) to pixels according to SCREEN_DPI
int pointsToPixels(int pt) @safe nothrow @nogc {
    return pt * SCREEN_DPI / POINTS_PER_INCH;
}

/// font size in points to pixels, rounded to the nearest pixel as Windows applications do with
/// MulDiv(pt, dpi, 72) (#869); pointsToPixels() truncates, which the theme metrics in points rely on
int fontPointsToPixels(int pt, int dpi = SCREEN_DPI) pure nothrow @nogc @safe {
    return (pt * dpi + POINTS_PER_INCH / 2) / POINTS_PER_INCH;
}

/// font size to pixels: sz in pixels, or in points if SIZE_IN_POINTS_FLAG is set (rounded, see fontPointsToPixels)
int fontSizeToPixels(int sz) @safe nothrow @nogc {
    if (sz > 0 && (sz & SIZE_IN_POINTS_FLAG) != 0)
        return fontPointsToPixels(sz ^ SIZE_IN_POINTS_FLAG);
    return sz;
}

@safe unittest {
    // the same pixel sizes as -MulDiv(pt, dpi, 72) in Windows applications
    assert(fontPointsToPixels(9, 96) == 12 && fontPointsToPixels(10, 96) == 13);
    assert(fontPointsToPixels(9, 120) == 15 && fontPointsToPixels(10, 120) == 17); // truncated: 16
    assert(fontPointsToPixels(10, 144) == 20 && fontPointsToPixels(10, 192) == 27); // truncated: 26
    assert(fontPointsToPixels(8, 120) == 13); // 13.33
    assert(fontSizeToPixels(15) == 15); // pixels unchanged
}

/// rectangle coordinates in points (1/72in units) to pixels according to SCREEN_DPI
Rect pointsToPixels(Rect rc) @safe nothrow @nogc {
    return Rect(rc.left.pointsToPixels, rc.top.pointsToPixels, rc.right.pointsToPixels, rc.bottom.pointsToPixels);
}

/// length in pixels at BASE_DPI (100% scaling) to pixels at SCREEN_DPI, for default sizes given in pixels in code
/// (#840): exact at 100%, truncated like pointsToPixels() otherwise; console builds: unchanged (character cells)
int scaledPixels(int px) @safe nothrow @nogc {
    static if (WIDGET_STYLE_CONSOLE)
        return px;
    else
        return px * SCREEN_DPI / BASE_DPI;
}

static if (!WIDGET_STYLE_CONSOLE) @safe unittest {
    immutable int saved = overrideScreenDPI;
    scope(exit) overrideScreenDPI = saved;
    overrideScreenDPI = BASE_DPI;
    assert(scaledPixels(3) == 3 && scaledPixels(16) == 16);
    assert(toPixels(makePointSize(Rect(8, 0, 3, 450))) == Rect(10, 0, 4, 600)); // padding/margins in points
    assert(makePointSize(Rect(SIZE_UNSPECIFIED, -1, 0, 0)).left == SIZE_UNSPECIFIED); // special values kept
    assert(makePointSize(Rect(SIZE_UNSPECIFIED, -1, 0, 0)).top == -1);
    overrideScreenDPI = 120; // 125%
    assert(scaledPixels(3) == 3 && scaledPixels(4) == 5 && scaledPixels(16) == 20);
    overrideScreenDPI = 192; // 200%
    assert(scaledPixels(3) == 6 && scaledPixels(16) == 32);
}

/// convert points (1/72in units) to pixels according to SCREEN_DPI
int pixelsToPoints(int px) @safe nothrow @nogc {
    return px * POINTS_PER_INCH / SCREEN_DPI;
}

/// Subpixel rendering mode for fonts (aka ClearType)
enum SubpixelRenderingMode : ubyte {
    /// no sub
    None,
    /// subpixel rendering on, subpixel order on device: B,G,R
    BGR,
    /// subpixel rendering on, subpixel order on device: R,G,B
    RGB,
    /// the mode detected for the platform (FontManager.systemSubpixelRenderingMode): ClearType settings on Windows,
    /// Xft.rgba or fontconfig on Linux; only for FontManager.subpixelRenderingMode, never a glyph's mode (#882)
    Auto,
}

/**
    Character glyph.

    Holder for glyph metrics as well as image.
*/
align(1)
struct Glyph
{
    static if (ENABLE_OPENGL) {
        /// 0: unique id of glyph (for drawing in hardware accelerated scenes)
        uint    id;
    }

    /// 0: width of glyph black box
    ushort   blackBoxX;

    @property ushort correctedBlackBoxX() const @safe pure nothrow @nogc { return subpixelMode ? (blackBoxX + 2) / 3 : blackBoxX; }


    /// 2: height of glyph black box
    ubyte   blackBoxY;
    /// 3: X origin for glyph
    byte    originX;
    /// 4: Y origin for glyph
    byte    originY;

    /// 5: full width of glyph
    ubyte   widthPixels;
    /// 6: full width of glyph scaled * 64
    ushort   widthScaled;
    /// 8: subpixel rendering mode - if !=SubpixelRenderingMode.None, glyph data contains 3 bytes per pixel instead of 1
    SubpixelRenderingMode subpixelMode;
    /// 9: usage flag, to handle cleanup of unused glyphs
    ubyte   lastUsage;

    ///< 10: glyph data, arbitrary size (blackBoxX * blackBoxY)
    ubyte[] glyph;
}

/**
    Base class for reference counted objects, maintains reference counter inplace.

    If some class is not inherited from RefCountedObject, additional object will be required to hold counters.
*/
class RefCountedObject {
    /// count of references to this object from Ref
    protected int _refCount;
    /// returns current value of reference counter
    @property int refCount() const { return _refCount; }
    /// increments reference counter
    void addRef() {
        _refCount++;
    }
    /// decrement reference counter, destroy object if no more references left
    void releaseRef() {
        if (--_refCount == 0)
            destroy(this);
    }
    /// objects are destroyed by Ref, or explicitly: destruction by the GC is a leak (#975)
    ~this() {
        destroyedByGC(this.classinfo.name);
    }
}

/**
    Reference counting support.

    Implemented for case when T is RefCountedObject.
    Similar to shared_ptr in C++.
    Allows to share object, destroying it when no more references left.

    Useful for automatic destroy of objects.
*/
struct Ref(T) { // if (T is RefCountedObject)
    private T _data;
    alias get this;
    /// returns true if object is not assigned
    @property bool isNull() const { return _data is null; }
    /// returns counter of references
    @property int refCount() const { return _data !is null ? _data.refCount : 0; }
    /// init from T
    this(T data) {
        _data = data;
        if (_data !is null)
            _data.addRef();
    }
    /// after blit
    this(this) {
        if (_data !is null)
            _data.addRef();
    }
    /// assign from another refcount by reference
    ref Ref opAssign(ref Ref data) {
        if (data._data == _data)
            return this;
        if (_data !is null)
            _data.releaseRef();
        _data = data._data;
        if (_data !is null)
            _data.addRef();
        return this;
    }
    /// assign from another refcount by value
    ref Ref opAssign(Ref data) {
        if (data._data == _data)
            return this;
        if (_data !is null)
            _data.releaseRef();
        _data = data._data;
        if (_data !is null)
            _data.addRef();
        return this;
    }
    /// assign object
    ref Ref opAssign(T data) {
        if (data == _data)
            return this;
        if (_data !is null)
            _data.releaseRef();
        _data = data;
        if (_data !is null)
            _data.addRef();
        return this;
    }
    /// clears reference
    void clear() {
        if (_data !is null) {
            _data.releaseRef();
            _data = null;
        }
    }
    /// returns object reference (null if not assigned)
    @property T get() {
        return _data;
    }
    /// returns const reference from const object
    @property const(T) get() const {
        return _data;
    }
    /// decreases counter, and destroys object if no more references left
    ~this() {
        // finalized by the GC (the owner leaked): the object may be finalized already, so it isn't released; a shared
        // one (cached font, drawable) then stays referenced and is reported as a leak too: fix the first leak (#975)
        if (inGCFinalizer()) return;
        if (_data !is null)
            _data.releaseRef();
    }
}


/**
    This struct allows to not execute some code if some variables was not changed since the last check.
    Used for optimizations.

    Reference types, arrays and pointers are compared by reference.
 */
struct CalcSaver(Params...) {
    import std.typecons : Tuple;
    Tuple!Params values;

    bool check(Params args) {
        bool changed;
        foreach (i, arg; args) {
            if (values[i] !is arg) {
                values[i] = arg;
                changed = true;
            }
        }
        return changed;
    }
}

///
@safe unittest {

    class A { }

    CalcSaver!(uint, double[], A) saver;

    uint x = 5;
    double[] arr = [1, 2, 3];
    A a = new A();

    assert(saver.check(x, arr, a));
    // values are not changing
    assert(!saver.check(x, arr, a));
    assert(!saver.check(x, arr, a));
    assert(!saver.check(x, arr, a));
    assert(!saver.check(x, arr, a));

    x = 8;
    arr ~= 25;
    a = new A();
    // values are changed
    assert(saver.check(x, arr, a));
    assert(!saver.check(x, arr, a));
}


//================================================================================
// some utility functions

/** conversion from wchar z-string */
wstring fromWStringz(const(wchar[]) s) @safe pure nothrow {
    if (s is null)
        return null;
    int i = 0;
    while(s[i])
        i++;
    return s[0..i].idup;
}

/** conversion from wchar z-string */
wstring fromWStringz(const(wchar) * s) @system pure nothrow {
    if (s is null)
        return null;
    int i = 0;
    while(s[i])
        i++;
    return cast(wstring)(s[0..i].dup);
}

/** Deprecated: use std.uni.toUpper instead.
    Uppercase unicode character.
*/
deprecated dchar dcharToUpper(dchar ch) {
    static import std.uni;
    return std.uni.toUpper(ch);
}

/// decodes hex digit (0..9, a..f, A..F), returns uint.max if invalid
uint parseHexDigit(T)(T ch) @safe pure nothrow @nogc {
    if (ch >= '0' && ch <= '9')
        return ch - '0';
    else if (ch >= 'a' && ch <= 'f')
        return ch - 'a' + 10;
    else if (ch >= 'A' && ch <= 'F')
        return ch - 'A' + 10;
    return uint.max;
}

/// replacement of deprecated std.utf.toUTF8
string toUTF8(dstring str) @safe pure nothrow {
    import std.utf : codeLength, byUTF;
    char[] buf;
    buf.length = codeLength!char(str);
    size_t pos = 0;
    foreach(ch; str.byUTF!char) {
        buf[pos++] = ch;
    }
    // buf is a new array, not referenced anywhere else
    return (() @trusted => cast(string)buf)();
}

/// normalize end of line style - convert to '\n'
dstring normalizeEndOfLineCharacters(dstring s) @safe pure nothrow {
    bool crFound = false;
    foreach(ch; s) {
        if (ch == '\r') {
            crFound = true;
            break;
        }
    }
    if (!crFound)
        return s;
    dchar[] res;
    res.reserve(s.length);
    dchar prevCh = 0;
    foreach(ch; s) {
        if (ch == '\r') {
            res ~= '\n';
        } else if (ch == '\n') {
            if (prevCh != '\r')
                res ~= '\n';
        } else {
            res ~= ch;
        }
        prevCh = ch;
    }
    // res is a new array, not referenced anywhere else
    return (() @trusted => cast(dstring)res)();
}

/// C malloc allocated array wrapper
struct MallocBuf(T) {
    import core.stdc.stdlib : realloc, free;
    private T * _allocated;
    private uint _allocatedSize;
    private uint _length;
    /// get pointer
    @property T * ptr() { return _allocated; }
    /// get length
    @property uint length() { return _length; }
    /// set new length
    @property void length(uint len) {
        if (len > _allocatedSize) {
            reserve(_allocatedSize ? len * 2 : len);
        }
        _length = len;
    }
    /// const array[index];
    T opIndex(uint index) const {
        assert(index < _length);
        return _allocated[index];
    }
    /// ref array[index];
    ref T opIndex(uint index) {
        assert(index < _length);
        return _allocated[index];
    }
    /// array[index] = value;
    void opIndexAssign(uint index, T value) {
        assert(index < _length);
        _allocated[index] = value;
    }
    /// array[index] = value;
    void opIndexAssign(uint index, T[] values) {
        assert(index + values.length < _length);
        _allocated[index .. index + values.length] = values[];
    }
    /// array[a..b]
    T[] opSlice(uint a, uint b) {
        assert(a <= b && b <= _length);
        return _allocated[a .. b];
    }
    /// array[]
    T[] opSlice() {
        return _allocated ? _allocated[0 .. _length] : null;
    }
    /// array[$]
    uint opDollar() { return _length; }
    ~this() {
        clear();
    }
    /// free allocated memory, set length to 0
    void clear() {
        if (_allocated)
            free(_allocated);
        _allocatedSize = 0;
        _length = 0;
    }
    /// make sure buffer capacity is at least (size) items
    void reserve(uint size) {
        if (_allocatedSize < size) {
            _allocated = cast(T*)realloc(_allocated, T.sizeof * size);
            _allocatedSize = size;
        }
    }
    /// fill buffer with specified value
    void fill(T value) {
        if (_length) {
            _allocated[0 .. _length] = value;
        }
    }
}
