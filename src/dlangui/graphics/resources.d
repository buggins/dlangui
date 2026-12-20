// Written in the D programming language.

/**
This module contains resource management and drawables implementation.

imageCache is RAM cache of decoded images (as DrawBuf).

drawableCache is cache of Drawables.

Supports nine-patch PNG images in .9.png files (like in Android).

Supports state drawables using XML files similar to ones in Android.



When your application uses custom resources, you can embed resources into executable and/or specify external resource directory(s).

To embed resources, put them into views/res directory, and create file views/resources.list with list of all files to embed.

Use following code to embed resources:

----
/// entry point for dlangui based application
extern (C) int UIAppMain(string[] args) {

    // embed non-standard resources listed in views/resources.list into executable
    embeddedResourceList.addResources(embedResourcesFromList!("resources.list")());

    ...
----

Resource list resources.list file may look similar to following:

----
res/i18n/en.ini
res/i18n/ru.ini
res/mdpi/cr3_logo.png
res/mdpi/document-open.png
res/mdpi/document-properties.png
res/mdpi/document-save.png
res/mdpi/edit-copy.png
res/mdpi/edit-paste.png
res/mdpi/edit-undo.png
res/mdpi/tx_fabric.jpg
res/theme_custom1.xml
----

As well you can specify list of external directories to get resources from.

----

/// entry point for dlangui based application
extern (C) int UIAppMain(string[] args) {
    // resource directory search paths
    string[] resourceDirs = [
        appendPath(exePath, "../../../res/"),   // for Visual D and DUB builds
        appendPath(exePath, "../../../res/mdpi/"),   // for Visual D and DUB builds
        appendPath(exePath, "../../../../res/"),// for Mono-D builds
        appendPath(exePath, "../../../../res/mdpi/"),// for Mono-D builds
        appendPath(exePath, "res/"), // when res dir is located at the same directory as executable
        appendPath(exePath, "../res/"), // when res dir is located at project directory
        appendPath(exePath, "../../res/"), // when res dir is located at the same directory as executable
        appendPath(exePath, "res/mdpi/"), // when res dir is located at the same directory as executable
        appendPath(exePath, "../res/mdpi/"), // when res dir is located at project directory
        appendPath(exePath, "../../res/mdpi/") // when res dir is located at the same directory as executable
    ];
    // setup resource directories - will use only existing directories
    Platform.instance.resourceDirs = resourceDirs;

----

When same file exists in both embedded and external resources, one from external resource directory will be used - it's useful for developing
and testing of resources.


Synopsis:

----
import dlangui.graphics.resources;

// embed non-standard resources listed in views/resources.list into executable
embeddedResourceList.addResources(embedResourcesFromList!("resources.list")());
----

Copyright: Vadim Lopatin, 2014
License:   Boost License 1.0
Authors:   Vadim Lopatin, coolreader.org@gmail.com

*/

module dlangui.graphics.resources;

import dlangui.core.config;

import dlangui.core.logger;
import dlangui.core.types;
static if (BACKEND_GUI) {
    import dlangui.graphics.images;
}
import dlangui.graphics.colors;
import dlangui.graphics.drawbuf;
import std.file;
import std.algorithm;
import arsd.dom;
import std.string : strip; // arsd.dom (since 12.0) has its own `strip`
import std.conv;
import std.string;
import std.path;

/// filename prefix for embedded resources
immutable string EMBEDDED_RESOURCE_PREFIX = "@embedded@/";

struct EmbeddedResource {
    immutable string name;
    immutable ubyte[] data;
    immutable string dir;
    this(immutable string name, immutable ubyte[] data, immutable string dir = null) {
        this.name = name;
        this.data = data;
        this.dir = dir;
    }
}

struct EmbeddedResourceList {
    private EmbeddedResource[] list;
    void addResources(EmbeddedResource[] resources) {
        list ~= resources;
    }

    void dumpEmbeddedResources() {
        foreach(r; list) {
            Log.d("EmbeddedResource: ", r.name);
        }
    }

    /// find by exact file name
    EmbeddedResource * find(string name) {
        // search backwards to allow overriding standard resources (which are added first)
        if (preferHdpiImages && (name.endsWith(".png") || name.endsWith(".jpg") || name.endsWith(".jpeg"))) {
            // HIGH DPI resources are in /hdpi/ directory and started with hdpi_ prefix
            string prefixedName = "hdpi_" ~ name;
            for (int i = cast(int)list.length - 1; i >= 0; i--)
                if (prefixedName.equal(list[i].name)) {
                    Log.d("found hdpi resource ", prefixedName);
                    return &list[i];
                }
        }
        for (int i = cast(int)list.length - 1; i >= 0; i--)
            if (name.equal(list[i].name))
                return &list[i];
        return null;
    }

    /// find by name w/o extension
    EmbeddedResource * findAutoExtension(string name) {
        string xmlname = name ~ ".xml";
        string pngname = name ~ ".png";
        string png9name = name ~ ".9.png";
        string jpgname = name ~ ".jpg";
        string jpegname = name ~ ".jpeg";
        string xpmname = name ~ ".xpm";
        string timname = name ~ ".tim";
        string bmpname = name ~ ".bmp";
        string iconame = name ~ ".ico";
        string svgname = name ~ ".svg";
        string gifname = name ~ ".gif"; // found to report that GIF is not supported
        // search backwards to allow overriding standard resources (which are added first)
        for (int i = cast(int)list.length - 1; i >= 0; i--) {
            string s = list[i].name;
            if (s.equal(name) || s.equal(xmlname) || s.equal(pngname) || s.equal(png9name)
                    || s.equal(jpgname) || s.equal(jpegname) || s.equal(xpmname) || s.equal(timname)
                    || s.equal(bmpname) || s.equal(iconame) || s.equal(svgname) || s.equal(gifname)
                    || svgSuffixedResourceId(s) == name) // name.WxH.svg, name.9.<frame>.svg (#847)
                return &list[i];
        }
        return null;
    }
}

__gshared EmbeddedResourceList embeddedResourceList;

/// screen DPI an image variant is made for (#794): images from hdpi (`hdpi_` prefix or `hdpi` directory)
/// are 2x, 2 * BASE_DPI (192); all others are 1x, BASE_DPI (96). SVG images (#843) are always rendered from
/// their size at BASE_DPI.
int imageVariantDpi(string filename) {
    import std.path : baseName;
    string name = baseName(filename);
    if (isSvgFilename(name))
        return BASE_DPI;
    if (name.startsWith("hdpi_") || filename.canFind("/hdpi/") || filename.canFind("\\hdpi\\"))
        return 2 * BASE_DPI;
    return BASE_DPI;
}

/// true if hdpi (2x) image variants are preferred for the current SCREEN_DPI: from 10% above BASE_DPI
/// (106 DPI), where a 1x image would have to be upscaled
@property bool preferHdpiImages() {
    return SCREEN_DPI * 10 >= BASE_DPI * 11;
}

/// the file actually loaded for filename: for an embedded image, the hdpi_ variant when it is preferred
/// (EmbeddedResourceList.find substitutes it)
string resolvedImageFilename(string filename) {
    if (filename.startsWith(EMBEDDED_RESOURCE_PREFIX)) {
        EmbeddedResource * embedded = embeddedResourceList.find(filename[EMBEDDED_RESOURCE_PREFIX.length .. $]);
        if (embedded)
            return EMBEDDED_RESOURCE_PREFIX ~ embedded.name;
    }
    return filename;
}

/// parts of the name of an SVG file (#843, #847): `id[.9.<frame>[.<padding>]][.WxH].svg`, see parseSvgFileName
struct SvgFileName {
    /// resource id: the file name without directory, nine-patch and size suffixes and extension
    string id;
    /// size at BASE_DPI from the `.WxH` suffix; 0 if there is none (the size of the SVG content is used)
    int width, height;
    /// true for a nine-patch image (`.9.<frame>[.<padding>]` suffix)
    bool ninePatch;
    /// nine-patch: non-stretching border, px at BASE_DPI (left, top, right, bottom)
    Rect frame;
    /// nine-patch: content padding, px at BASE_DPI; the frame if the name gives none
    Rect padding;
}

/// rectangle from 1, 2 or 4 numbers joined by '-': all edges, horizontal-vertical, or left-top-right-bottom
private bool parseRectSuffix(string s, out Rect r) pure nothrow @safe {
    int[4] v;
    int n = 0;
    int digits = 0;
    foreach (c; s) {
        if (c >= '0' && c <= '9') {
            if (n >= 4 || ++digits > 4)
                return false;
            v[n] = v[n] * 10 + (c - '0');
        } else if (c == '-' && digits) {
            n++;
            digits = 0;
        } else
            return false;
    }
    if (!digits)
        return false;
    n++;
    if (n == 1)
        r = Rect(v[0], v[0], v[0], v[0]);
    else if (n == 2)
        r = Rect(v[0], v[1], v[0], v[1]);
    else if (n == 4)
        r = Rect(v[0], v[1], v[2], v[3]);
    else
        return false;
    return true;
}

/// size suffix "WxH": up to 4 digits each, both > 0
private bool parseSizeSuffix(string s, out int width, out int height) pure nothrow @safe {
    int w = 0, h = 0;
    bool x = false;
    size_t digits = 0;
    foreach (c; s) {
        if (c >= '0' && c <= '9') {
            if (++digits > 4)
                return false;
            if (x)
                h = h * 10 + (c - '0');
            else
                w = w * 10 + (c - '0');
        } else if ((c == 'x' || c == 'X') && !x && digits) {
            x = true;
            digits = 0;
        } else
            return false;
    }
    if (!x || !digits || w <= 0 || h <= 0)
        return false;
    width = w;
    height = h;
    return true;
}

/**
    Parses the name of an SVG file (#843, #847), with or without directory:
    `id[.9.<frame>[.<padding>]][.WxH].svg`.

    - `.WxH`: the size at BASE_DPI (96), whatever size the SVG content has, so images from different sources can be
      used without editing them (`edit-copy.24x24.svg` is 24x24 px at 100%).
    - `.9.<frame>[.<padding>]`: a nine-patch image (like `.9.png`). `<frame>` is the non-stretching border, `<padding>`
      the content padding (the frame if omitted); each is 1, 2 or 4 numbers joined by `-` (all edges,
      horizontal-vertical, or left-top-right-bottom), px at BASE_DPI. E.g. `btn_normal.9.4.6-3.48x24.svg`.

    The suffixes are not part of the resource id: such files are used by their plain id (`edit-copy`,
    `btn_normal`). Returns false if the name doesn't end with `.svg`.
 */
bool parseSvgFileName(string filename, out SvgFileName res) pure nothrow @safe {
    // file name without directory
    size_t start = 0;
    foreach (i, c; filename)
        if (c == '/' || c == '\\')
            start = i + 1;
    string name = filename[start .. $];
    if (name.length < 5 || (name[$ - 4 .. $] != ".svg" && name[$ - 4 .. $] != ".SVG"))
        return false;
    name = name[0 .. $ - 4];
    // split into dot-separated parts
    string[] parts;
    size_t partStart = 0;
    foreach (i, c; name)
        if (c == '.') {
            parts ~= name[partStart .. i];
            partStart = i + 1;
        }
    parts ~= name[partStart .. $];
    size_t n = parts.length; // parts of the id: parts[0 .. n]
    int w, h;
    if (n >= 2 && parseSizeSuffix(parts[n - 1], w, h)) {
        res.width = w;
        res.height = h;
        n--;
    }
    Rect frame, padding;
    if (n >= 4 && parts[n - 3] == "9" && parseRectSuffix(parts[n - 2], frame) && parseRectSuffix(parts[n - 1], padding)) {
        res.ninePatch = true;
        res.frame = frame;
        res.padding = padding;
        n -= 3;
    } else if (n >= 3 && parts[n - 2] == "9" && parseRectSuffix(parts[n - 1], frame)) {
        res.ninePatch = true;
        res.frame = frame;
        res.padding = frame;
        n -= 2;
    }
    // the id: the remaining parts, with their dots
    size_t idLength = 0;
    foreach (i; 0 .. n)
        idLength += parts[i].length + (i ? 1 : 0);
    res.id = name[0 .. idLength];
    if (!res.id.length) {
        res = SvgFileName.init;
        return false;
    }
    return true;
}

/// Size at BASE_DPI (96) given in the name of an SVG file (#843): `name.24x24.svg` is drawn as 24x24 px at 96 DPI,
/// whatever size the SVG content has, so icons from different sources can be used without editing them.
/// filename is a file name with or without directory. Returns the resource id (`name`, without directory and
/// suffixes, see parseSvgFileName) and the size, or null if the name has no size suffix.
string svgSizeSuffix(string filename, out int width, out int height) pure nothrow @safe {
    SvgFileName p;
    if (!parseSvgFileName(filename, p) || !p.width)
        return null;
    width = p.width;
    height = p.height;
    return p.id;
}

@safe unittest {
    // SVG file names with nine-patch and size suffixes (#847)
    SvgFileName p;
    assert(parseSvgFileName("btn_normal.9.4.48x24.svg", p));
    assert(p.id == "btn_normal" && p.width == 48 && p.height == 24 && p.ninePatch);
    assert(p.frame == Rect(4, 4, 4, 4) && p.padding == Rect(4, 4, 4, 4)); // padding = frame
    assert(parseSvgFileName("res/btn_normal.9.4.6-3.48x24.svg", p));
    assert(p.id == "btn_normal" && p.frame == Rect(4, 4, 4, 4) && p.padding == Rect(6, 3, 6, 3));
    assert(parseSvgFileName("tab_up.9.3-4-3-0.6-2.40x24.svg", p));
    assert(p.id == "tab_up" && p.frame == Rect(3, 4, 3, 0) && p.padding == Rect(6, 2, 6, 2));
    assert(parseSvgFileName("c:\\icons\\frame.9.2.svg", p)); // no size: the SVG's own size
    assert(p.id == "frame" && p.ninePatch && !p.width && p.frame == Rect(2, 2, 2, 2));
    // not nine-patch
    assert(parseSvgFileName("edit-copy.24x24.svg", p) && p.id == "edit-copy" && !p.ninePatch && p.width == 24);
    assert(parseSvgFileName("a.b.16X20.SVG", p) && p.id == "a.b" && p.width == 16 && p.height == 20);
    assert(parseSvgFileName("x.9.1-2-3.svg", p) && p.id == "x.9.1-2-3" && !p.ninePatch); // 3 numbers: invalid
    assert(parseSvgFileName("x.9.svg", p) && p.id == "x.9" && !p.ninePatch);
    assert(parseSvgFileName("x.9.4-.svg", p) && !p.ninePatch);
    assert(!parseSvgFileName("x.9.4.png", p));
    assert(!parseSvgFileName(".9.4.svg", p)); // no id
    // resource ids
    assert(svgSuffixedResourceId("btn.9.4.svg") == "btn");
    assert(svgSuffixedResourceId("edit-copy.24x24.svg") == "edit-copy");
    assert(svgSuffixedResourceId("edit-copy.svg") is null);
    int w, h;
    assert(svgSizeSuffix("btn.9.4.48x24.svg", w, h) == "btn" && w == 48 && h == 24);
    assert(svgSizeSuffix("btn.9.4.svg", w, h) is null);
}

/// resource id of an SVG file name with a size or nine-patch suffix (`name.24x24.svg`, `name.9.4.svg`), see
/// parseSvgFileName; null if the name has no suffix (a plain `name.svg`) or isn't an SVG file name
string svgSuffixedResourceId(string filename) pure nothrow @safe {
    SvgFileName p;
    if (!parseSvgFileName(filename, p) || (!p.width && !p.ninePatch))
        return null;
    return p.id;
}

unittest {
    int w, h;
    assert(svgSizeSuffix("res/icons/edit-copy.24x24.svg", w, h) == "edit-copy" && w == 24 && h == 24);
    assert(svgSizeSuffix("a.b.16X20.SVG", w, h) == "a.b" && w == 16 && h == 20);
    assert(svgSizeSuffix("edit-copy.svg", w, h) is null);
    assert(svgSizeSuffix("edit-copy.24x.svg", w, h) is null);
    assert(svgSizeSuffix("edit-copy.x24.svg", w, h) is null);
    assert(svgSizeSuffix("edit-copy.0x24.svg", w, h) is null);
    assert(svgSizeSuffix(".24x24.svg", w, h) is null);
    assert(svgSizeSuffix("edit-copy.24x24.png", w, h) is null);
}

/// true if filename has the .svg extension (#843)
bool isSvgFilename(string filename) {
    import std.uni : toLower;
    return filename.length > 4 && filename[$ - 4 .. $].toLower == ".svg";
}

static if (BACKEND_GUI) {
    /**
        Image of resource id for a window icon, size x size pixels (#835): an SVG resource is rendered at that size, so
        it is sharp at every size the desktop asks for; another image is scaled. Returns null if the resource is not
        found or can't be decoded, or if a non-SVG image is smaller than size and upscale is false. The caller destroys
        the returned buffer.
     */
    ColorDrawBuf windowIconImage(string id, int size, bool upscale = true) {
        if (size <= 0 || !drawableCache)
            return null;
        string filename = drawableCache.findResource(id);
        if (!filename.length || filename[0] == '#' || filename[0] == '{')
            return null;
        immutable ubyte[] data = loadResourceBytes(filename);
        if (!data.length)
            return null;
        ColorDrawBuf src;
        if (isSvgFilename(filename)) {
            src = renderSvgToSize(data, size, svgCurrentColor, filename);
            if (src && src.width == size && src.height == size)
                return src;
        } else {
            src = loadImage(data, filename);
            if (src && !upscale && (src.width < size || src.height < size)) {
                destroy(src);
                return null;
            }
        }
        if (!src)
            return null;
        scope(exit) destroy(src);
        // scaled, or (an SVG that isn't square) centered, in a size x size image
        ColorDrawBuf res = new ColorDrawBuf(size, size);
        res.fill(COLOR_TRANSPARENT);
        if (src.width <= size && src.height <= size && isSvgFilename(filename))
            res.drawImage((size - src.width) / 2, (size - src.height) / 2, src);
        else
            res.drawRescaled(Rect(0, 0, size, size), src, Rect(0, 0, src.width, src.height));
        return res;
    }

    unittest {
        // window icon images at exact sizes from SVG resources (#835)
        import std.file : mkdirRecurse, rmdirRecurse, tempDir, write;
        import std.path : buildPath;
        import std.process : thisProcessID;
        import std.conv : to;
        string dir = buildPath(tempDir, "dlangui-icon-test-" ~ to!string(thisProcessID));
        mkdirRecurse(dir);
        scope(exit) rmdirRecurse(dir);
        // a red square filling the image, and a 20x10 green bar
        write(buildPath(dir, "sq.16x16.svg"), `<svg width="16" height="16" viewBox="0 0 16 16" xmlns="http://www.w3.org/2000/svg"><rect width="16" height="16" fill="#FF0000"/></svg>`);
        write(buildPath(dir, "wide.svg"), `<svg width="20" height="10" viewBox="0 0 20 10" xmlns="http://www.w3.org/2000/svg"><rect width="20" height="10" fill="#00FF00"/></svg>`);
        DrawableCache saved = _drawableCache;
        _drawableCache = new DrawableCache();
        scope(exit) {
            destroy(_drawableCache);
            _drawableCache = saved;
        }
        _drawableCache.setResourcePaths(dir ~ dirSeparator); // resource paths end with a separator
        foreach (size; [16, 48]) {
            ColorDrawBuf img = windowIconImage("sq", size);
            assert(img && img.width == size && img.height == size);
            assert((img.scanLine(size / 2)[size / 2] & 0xFFFFFF) == 0xFF0000);
            destroy(img);
        }
        // not square: centered in a square image, transparent above and below
        ColorDrawBuf w = windowIconImage("wide", 40);
        assert(w && w.width == 40 && w.height == 40);
        assert((w.scanLine(20)[20] & 0xFFFFFF) == 0x00FF00 && (w.scanLine(2)[20] >> 24) == 0xFF);
        destroy(w);
        assert(windowIconImage("missing", 32) is null);
        assert(windowIconImage("#FF0000", 32) is null);
    }

    unittest {
        // an SVG nine-patch resource is used by its plain id (#847)
        import std.file : mkdirRecurse, rmdirRecurse, tempDir, write;
        import std.path : buildPath;
        import std.process : thisProcessID;
        import std.conv : to;
        string dir = buildPath(tempDir, "dlangui-ninepatch-test-" ~ to!string(thisProcessID));
        mkdirRecurse(dir);
        scope(exit) rmdirRecurse(dir);
        write(buildPath(dir, "frame.9.4.6-3.24x24.svg"), `<svg width="24" height="24" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><rect x="0.5" y="0.5" width="23" height="23" fill="#FFFFFF" stroke="#000000"/></svg>`);
        DrawableCache savedDrawables = _drawableCache;
        ImageCache savedImages = _imageCache;
        _drawableCache = new DrawableCache();
        _imageCache = new ImageCache();
        scope(exit) {
            destroy(_drawableCache);
            _drawableCache = savedDrawables;
            destroy(_imageCache);
            _imageCache = savedImages;
        }
        _drawableCache.setResourcePaths(dir ~ dirSeparator);
        DrawableRef d = _drawableCache.get("frame");
        assert(!d.isNull);
        import std.math : lround;
        double scale = cast(double)SCREEN_DPI / BASE_DPI;
        int s(int v) { return cast(int)lround(v * scale); }
        assert(d.width == s(24) && d.height == s(24));
        assert(d.padding == Rect(s(6), s(3), s(6), s(3)));
    }
}

private __gshared uint _svgCurrentColor = 0x000000;
/// color (0xRRGGBB) that replaces `currentColor` in SVG images (#843); the text color of the current theme
@property uint svgCurrentColor() {
    return _svgCurrentColor;
}
/// set the color that replaces `currentColor` in SVG images; when it changes, SVG images are rendered again
@property void svgCurrentColor(uint color) {
    color &= 0xFFFFFF;
    if (color == _svgCurrentColor)
        return;
    _svgCurrentColor = color;
    static if (BACKEND_GUI) {
        if (_imageCache)
            _imageCache.onSvgCurrentColorChanged();
        if (_drawableCache)
            _drawableCache.onSvgCurrentColorChanged();
    }
}

unittest {
    // SVG images are rendered from their size at BASE_DPI, wherever they are (#843)
    assert(imageVariantDpi("res/hdpi/icon.svg") == BASE_DPI);
    assert(imageVariantDpi("hdpi_icon.svg") == BASE_DPI);
    assert(imageVariantDpi("res/hdpi/icon.png") == 2 * BASE_DPI);
    assert(imageVariantDpi("res/mdpi/icon.png") == BASE_DPI);
    assert(isSvgFilename("a/b/Icon.SVG") && !isSvgFilename("svg"));
}

/// factor to scale an image file for the current SCREEN_DPI (#794); 1.0 when the image is within 10% of the
/// wanted size, so that images stay pixel exact at 100-110% and 2x images at 180-210%;
/// filename is the file actually loaded (see resolvedImageFilename)
double imageScaleForScreen(string filename) {
    import std.math : abs;
    double scale = SCREEN_DPI / cast(double)imageVariantDpi(filename);
    return abs(scale - 1) < 0.1 ? 1.0 : scale;
}

//immutable string test_res = import("res/background.xml");
// Unfortunately, import with full pathes does not work on Windows
version = USE_FULL_PATH_FOR_RESOURCES;

string resDirName(string fullname) {
    immutable string step0 = fullname.dirName;
    immutable string step1 = step0.startsWith("res/") ? step0[4 .. $] : step0;
    return step1 == "." ? null : step1;
}

EmbeddedResource[] embedResource(string resourceName)() {
    static if (resourceName.startsWith("#")) {
        return [];
    } else {
        version (USE_FULL_PATH_FOR_RESOURCES) {
            immutable string name = resourceName;
        } else {
            immutable string name = baseName(resourceName);
        }
        static if (name.length > 0) {
            // SVG: without the leading comments, the license notices of icon sets (#1033)
            static if (name.endsWith(".svg") || name.endsWith(".SVG")) {
                enum string svgText = stripLeadingXmlComments(import(name)); // enum: evaluated at compile time
                immutable ubyte[] data = cast(immutable ubyte[])svgText;
            } else
                immutable ubyte[] data = cast(immutable ubyte[])import(name);
            immutable string resname = baseName(name);
            immutable string resdir = resDirName(name);
            static if (data.length > 0)
                return [EmbeddedResource(resname, data, resdir)];
            else
                return [];
        } else
            return [];
    }
}

/**
    The text without the XML comments (and whitespace) at its start, used for SVG files embedded at compile time
    (#1033): the license notice comments of icon sets are about 14% of the SVG data. The files keep their notices;
    an app that ships the embedded resources includes the license files (e.g. LICENSE_JetBrains_icons.txt).
    The text is returned unchanged when it doesn't start with a comment, or a comment isn't closed.
*/
string stripLeadingXmlComments(string text) pure @safe {
    import std.string : indexOf, stripLeft;
    string res = text;
    for (;;) {
        string s = res.stripLeft;
        if (!s.startsWith("<!--"))
            return res;
        immutable ptrdiff_t end = s.indexOf("-->");
        if (end < 0)
            return text;
        res = s[end + 3 .. $].stripLeft;
    }
}

@safe unittest {
    assert(stripLeadingXmlComments("<svg/>") == "<svg/>");
    assert(stripLeadingXmlComments("<!-- notice -->\n<svg/>\n") == "<svg/>\n");
    assert(stripLeadingXmlComments("  <!-- a -->  <!-- b -->\r\n<svg/>") == "<svg/>");
    assert(stripLeadingXmlComments("<svg><!-- inside --></svg>") == "<svg><!-- inside --></svg>");
    assert(stripLeadingXmlComments("<!-- not closed <svg/>") == "<!-- not closed <svg/>");
    assert(stripLeadingXmlComments("") == "");
}

/// embed all resources from list
EmbeddedResource[] embedResources(string[] resourceNames)() {
    version(DigitalMars)
    {
        pragma(inline, false); // needed because https://issues.dlang.org/show_bug.cgi?id=24052
    }

    static if (resourceNames.length == 0)
        return [];
    else static if (resourceNames.length == 1)
        return embedResource!(resourceNames[0])();
    else
        return embedResources!(resourceNames[0 .. $/2])() ~ embedResources!(resourceNames[$/2 .. $])();
}

/// embed all resources from list
EmbeddedResource[] embedResourcesFromList(string resourceList)() {
    static if (WIDGET_STYLE_CONSOLE) {
        return embedResources!(splitLines(import("console_" ~ resourceList)))();
    } else {
        return embedResources!(splitLines(import(resourceList)))();
    }
}


/// references from the XML files (themes, state drawables) of a resource list to images and drawables
/// that are not in that list
private string[] missingResourceReferences(string resourceList)() {
    import std.algorithm : endsWith, startsWith;
    import std.path : baseName;
    import std.regex : matchAll, regex;
    import std.string : splitLines, strip;
    enum string[] files = splitLines(import(resourceList));
    // resource id = file name without directory, extension and hdpi_ prefix
    bool[string] ids;
    foreach (f; files) {
        string name = baseName(f.strip);
        string sized = svgSuffixedResourceId(name);
        if (sized !is null)
            name = sized; // name.WxH.svg, name.9.<frame>[.<padding>][.WxH].svg (#847)
        else
            foreach (ext; [".9.png", ".png", ".jpg", ".jpeg", ".svg", ".xml", ".tim"])
                if (name.endsWith(ext)) {
                    name = name[0 .. $ - ext.length];
                    break;
                }
        if (name.startsWith("hdpi_"))
            name = name[5 .. $];
        ids[name] = true;
    }
    auto refRegex = regex(`(?:android:drawable|backgroundImageId)="([^"]*)"|<drawable\b[^>]*\bvalue="([^"]*)"`);
    string[] missing;
    static foreach (f; files) {
        static if (f.endsWith(".xml")) {{
            foreach (m; matchAll(import(f), refRegex)) {
                string id = m[1].length ? m[1] : m[2];
                if (id.startsWith("@drawable/")) // Android style reference
                    id = id[10 .. $];
                // skip @null, colors, inline drawable definitions and other non-resource values
                if (!id.length || id[0] == '@' || id[0] == '#' || id[0] == '{' || (id[0] >= '0' && id[0] <= '9'))
                    continue;
                if (id.endsWith(".tiled")) // drawable option, see DrawableCache.get()
                    id = id[0 .. $ - 6];
                if (id !in ids)
                    missing ~= f ~ ": " ~ id;
            }
        }}
    }
    return missing;
}

/// all images and drawables referenced from standard resource XML files (themes, state drawables) exist,
/// in the GUI (#668) and in the console resource lists (#728)
unittest {
    static foreach (list; ["standard_resources.list", "console_standard_resources.list"]) {{
        string[] missing = missingResourceReferences!list();
        assert(!missing.length, "missing resources referenced from " ~ list ~ ": " ~ (){ string s; foreach (m; missing) s ~= "\n  " ~ m; return s; }());
    }}
}

/// the embedded standard SVG icons have no leading comment, and are otherwise the files (#1033)
unittest {
    static if (!WIDGET_STYLE_CONSOLE) {
        size_t svgCount;
        foreach (r; embedResourcesFromList!("standard_resources.list")()) {
            if (!r.name.endsWith(".svg"))
                continue;
            svgCount++;
            string text = cast(string)r.data;
            assert(text.startsWith("<svg"), r.name ~ " starts with: " ~ text[0 .. min(20, $)]);
        }
        assert(svgCount > 0);
        // a file with the JetBrains notice: the embedded data is its end
        enum string file = import("res/icons/dialog-error.16x16.svg");
        static assert(file.startsWith("<!--"));
        foreach (r; embedResourcesFromList!("standard_resources.list")())
            if (r.name == "dialog-error.16x16.svg")
                assert(file.endsWith(cast(string)r.data) && r.data.length < file.length);
    }
}

void embedStandardDlangUIResources() {
    version (EmbedStandardResources) {
        embeddedResourceList.addResources(embedResourcesFromList!("standard_resources.list")());
    }
}

/// load resource bytes from embedded resource or file
immutable(ubyte[]) loadResourceBytes(string filename) {
    if (filename.startsWith(EMBEDDED_RESOURCE_PREFIX)) {
        EmbeddedResource * embedded = embeddedResourceList.find(filename[EMBEDDED_RESOURCE_PREFIX.length .. $]);
        if (embedded)
            return embedded.data;
        return null;
    } else {
        try {
            immutable ubyte[] data = cast(immutable ubyte[])std.file.read(filename);
            return data;
        } catch (Exception e) {
            Log.e("exception while loading file ", filename);
            return null;
        }
    }
}

/// file name extensions of font files, tried by findFontResource()
immutable string[] FONT_FILE_EXTENSIONS = [".ttf", ".otf", ".ttc"];

/**
    Finds a font file resource (#652) by id: a file name without directory, with or without its extension
    (`.ttf`, `.otf`, `.ttc` are tried). Embedded resources are searched first (the result starts with
    EMBEDDED_RESOURCE_PREFIX), then the resource directories (DrawableCache.resourcePaths). A file path with a
    directory part (e.g. `fonts/MyFont.ttf`) is also accepted. Returns: name for loadResourceBytes(), null if
    not found.
*/
string findFontResource(string id) {
    if (!id.length)
        return null;
    string[] names = [id];
    foreach (ext; FONT_FILE_EXTENSIONS)
        names ~= id ~ ext;
    foreach (name; names)
        if (EmbeddedResource * embedded = embeddedResourceList.find(name))
            return EMBEDDED_RESOURCE_PREFIX ~ embedded.name;
    if (drawableCache !is null)
        foreach (path; drawableCache.resourcePaths)
            foreach (name; names) {
                string fn = buildPath(path, name);
                if (exists(fn) && isFile(fn))
                    return fn;
            }
    // a path; not a bare name, which would depend on the current directory
    if (dirName(id) != "." && exists(id) && isFile(id))
        return id;
    return null;
}

/// Base class for all drawables
class Drawable : RefCountedObject {
    debug static __gshared int _instanceCount;
    debug @property static int instanceCount() { return _instanceCount; }

    this() {
        debug ++_instanceCount;
        //Log.d("Created drawable, count=", ++_instanceCount);
    }
    ~this() {
        if (inGCFinalizer()) return; // finalized by the GC: a leak, touch nothing (#975)
        //Log.d("Destroyed drawable, count=", --_instanceCount);
        debug --_instanceCount;
    }
    abstract void drawTo(DrawBuf buf, Rect rc, uint state = 0, int tilex0 = 0, int tiley0 = 0);
    @property abstract int width();
    @property abstract int height();
    @property Rect padding() { return Rect(0,0,0,0); }
}

static if (ENABLE_OPENGL) {
    /// Custom drawing inside openGL
    class OpenGLDrawable : Drawable {

        private OpenGLDrawableDelegate _drawHandler;

        @property OpenGLDrawableDelegate drawHandler() { return _drawHandler; }
        @property OpenGLDrawable drawHandler(OpenGLDrawableDelegate handler) { _drawHandler = handler; return this; }

        this(OpenGLDrawableDelegate drawHandler = null) {
            _drawHandler = drawHandler;
        }

        void onDraw(Rect windowRect, Rect rc) {
            // either override this method or assign draw handler
            if (_drawHandler) {
                _drawHandler(windowRect, rc);
            }
        }

        override void drawTo(DrawBuf buf, Rect rc, uint state = 0, int tilex0 = 0, int tiley0 = 0) {
            buf.drawCustomOpenGLScene(rc, &onDraw);
        }

        override @property int width() {
            return 20; // dummy size
        }
        override @property int height() {
            return 20; // dummy size
        }
    }
}

class EmptyDrawable : Drawable {
    override void drawTo(DrawBuf buf, Rect rc, uint state = 0, int tilex0 = 0, int tiley0 = 0) {
    }
    @property override int width() { return 0; }
    @property override int height() { return 0; }
}

class SolidFillDrawable : Drawable {
    protected uint _color;
    this(uint color) {
        _color = color;
    }
    override void drawTo(DrawBuf buf, Rect rc, uint state = 0, int tilex0 = 0, int tiley0 = 0) {
        if (!_color.isFullyTransparentColor)
            buf.fillRect(rc, _color);
    }
    @property override int width() { return 1; }
    @property override int height() { return 1; }
}

class GradientDrawable : Drawable {
    protected uint _color1; // top left
    protected uint _color2; // bottom left
    protected uint _color3; // top right
    protected uint _color4; // bottom right

    this(uint angle, uint color1, uint color2) {
        // rotate a gradient; angle goes clockwise
        import std.math;
        float radians = angle * PI / 180;
        float c = cos(radians);
        float s = sin(radians);
        if (s >= 0) {
            if (c >= 0) {
                // 0-90 degrees
                _color1 = blendARGB(color1, color2, cast(uint)(255 * c));
                _color2 = color2;
                _color3 = color1;
                _color4 = blendARGB(color1, color2, cast(uint)(255 * s));
            } else {
                // 90-180 degrees
                _color1 = color2;
                _color2 = blendARGB(color1, color2, cast(uint)(255 * -c));
                _color3 = blendARGB(color1, color2, cast(uint)(255 * s));
                _color4 = color1;
            }
        } else {
            if (c < 0) {
                // 180-270 degrees
                _color1 = blendARGB(color1, color2, cast(uint)(255 * -s));
                _color2 = color1;
                _color3 = color2;
                _color4 = blendARGB(color1, color2, cast(uint)(255 * -c));
            } else {
                // 270-360 degrees
                _color1 = color1;
                _color2 = blendARGB(color1, color2, cast(uint)(255 * -s));
                _color3 = blendARGB(color1, color2, cast(uint)(255 * c));
                _color4 = color2;
            }
        }
    }

    override void drawTo(DrawBuf buf, Rect rc, uint state = 0, int tilex0 = 0, int tiley0 = 0) {
        buf.fillGradientRect(rc, _color1, _color2, _color3, _color4);
    }

    @property override int width() { return 1; }
    @property override int height() { return 1; }
}

/// solid borders (may be of different width) and, optionally, solid inner area
class BorderDrawable : Drawable {
    protected uint _borderColor;
    protected Rect _borderWidths; // left, top, right, bottom border widths, in pixels
    protected uint _middleColor; // middle area color (may be transparent)

    this(uint borderColor, Rect borderWidths, uint innerAreaColor = 0xFFFFFFFF) {
        _borderColor = borderColor;
        _borderWidths = borderWidths;
        _middleColor = innerAreaColor;
    }

    this(uint borderColor, int borderWidth, uint innerAreaColor = 0xFFFFFFFF) {
        _borderColor = borderColor;
        _borderWidths = Rect(borderWidth, borderWidth, borderWidth, borderWidth);
        _middleColor = innerAreaColor;
    }

    override void drawTo(DrawBuf buf, Rect rc, uint state = 0, int tilex0 = 0, int tiley0 = 0) {
        buf.drawFrame(rc, _borderColor, _borderWidths, _middleColor);
    }

    @property override int width() { return 1 + _borderWidths.left + _borderWidths.right; }
    @property override int height() { return 1 + _borderWidths.top + _borderWidths.bottom; }
    @property override Rect padding() { return _borderWidths; }
}
deprecated alias FrameDrawable = BorderDrawable;

/// box shadows, can be blurred
class BoxShadowDrawable : Drawable {
    protected int _offsetX;
    protected int _offsetY;
    protected int _blurSize;
    protected uint _color;
    protected Ref!ColorDrawBuf texture;

    this(int offsetX, int offsetY, uint blurSize = 0, uint color = 0x0) {
        _offsetX = offsetX;
        _offsetY = offsetY;
        _blurSize = blurSize;
        _color = color;
        // now create a texture which will contain the shadow
        uint size = 4 * blurSize + 1;
        texture = new ColorDrawBuf(size, size); // TODO: get from/put to cache
        // clear
        texture.fill(color | 0xFF000000);
        // draw a square in center of the texture
        texture.fillRect(Rect(blurSize, blurSize, size - blurSize, size - blurSize), color);
        // blur the square
        texture.blur(blurSize);
    }

    override void drawTo(DrawBuf buf, Rect rc, uint state = 0, int tilex0 = 0, int tiley0 = 0) {
        // this is a size of blurred part
        uint b = _blurSize + _blurSize / 2 + 1;
        // move and expand the shadow
        rc.left += _offsetX - b;
        rc.top += _offsetY - b;
        rc.right += _offsetX + b;
        rc.bottom += _offsetY + b;

        // apply new clipping to the DrawBuf to draw outside of the widget
        auto _ = ClipRectSaver(buf, rc, 0, false);

        if (_blurSize > 0) {
            // Manual nine-patch
            uint w = texture.width;
            uint h = texture.height;

            buf.drawFragment(rc.left, rc.top, texture, Rect(0, 0, b, b)); // top left
            buf.drawRescaled(Rect(rc.left + b, rc.top, rc.right - b, rc.top + b), texture, Rect(b, 0, w - b, b)); // top center
            buf.drawFragment(rc.right - b, rc.top, texture, Rect(w - b, 0, w, b)); // top right

            buf.drawRescaled(Rect(rc.left, rc.top + b, rc.left + b, rc.bottom - b), texture, Rect(0, b, b, h - b)); // middle left
            buf.drawRescaled(Rect(rc.left + b, rc.top + b, rc.right - b, rc.bottom - b), texture, Rect(b, b, w - b, h - b)); // middle center
            buf.drawRescaled(Rect(rc.right - b, rc.top + b, rc.right, rc.bottom - b), texture, Rect(w - b, b, w, h - b)); // middle right

            buf.drawFragment(rc.left, rc.bottom - b, texture, Rect(0, h - b, b, h)); // bottom left
            buf.drawRescaled(Rect(rc.left + b, rc.bottom - b, rc.right - b, rc.bottom), texture, Rect(b, h - b, w - b, h)); // bottom center
            buf.drawFragment(rc.right - b, rc.bottom - b, texture, Rect(w - b, h - b, w, h)); // bottom right

            // debug
            //~ buf.drawFragment(rc.left, rc.top, texture, Rect(0, 0, w, h));
        } else {
            buf.fillRect(rc, _color);
        }
    }

    @property override int width() { return 1; }
    @property override int height() { return 1; }
}


enum DimensionUnits {
    pixels,
    points,
    percents
}

/// decode size string, e.g. 1px or 2 or 3pt
static uint decodeDimension(string s) {
    uint value = 0;
    DimensionUnits units = DimensionUnits.pixels;
    bool dotFound = false;
    uint afterPointValue = 0;
    uint afterPointDivider = 1;
    foreach(c; s) {
        int digit = -1;
        if (c >='0' && c <= '9')
            digit = c - '0';
        if (digit >= 0) {
            if (dotFound) {
                afterPointValue = afterPointValue * 10 + digit;
                afterPointDivider *= 10;
            } else {
                value = value * 10 + digit;
            }
        } else if (c == 't') // just test by containing 't' - for NNNpt
            units = DimensionUnits.points; // "pt"
        else if (c == '%')
            units = DimensionUnits.percents;
        else if (c == '.')
            dotFound = true;
    }
    // TODO: convert points to pixels
    switch(units) {
    case DimensionUnits.points:
        // need to convert points to pixels
        value |= SIZE_IN_POINTS_FLAG;
        break;
    case DimensionUnits.percents:
        // need to convert percents
        value = ((value * 100) + (afterPointValue * 100 / afterPointDivider)) | SIZE_IN_PERCENTS_FLAG;
        break;
    default:
        break;
    }
    return value;
}

/// decode angle; only Ndeg format for now
static uint decodeAngle(string s) {
    int angle;
    if (s.endsWith("deg"))
        angle = to!int(s[0 .. $ - 3]);
    else
        Log.e("Invalid angle format: ", s);

    // transform the angle to [0, 360)
    return ((angle % 360) + 360) % 360;
}

static if (WIDGET_STYLE_CONSOLE) {
    /**
    Sample format:
    {
        text: [
            "╔═╗",
            "║ ║",
            "╚═╝"],
        backgroundColor: [0x000080], // put more values for individual colors of cells
        textColor: [0xFF0000], // put more values for individual colors of cells
        ninepatch: [1,1,1,1]
    }
    */
    static Drawable createTextDrawable(string s) {
        TextDrawable drawable = new TextDrawable(s);
        if (drawable.width == 0 || drawable.height == 0) {
            destroy(drawable); // not returned: destroy it here, not by the GC (#1027)
            return null;
        }
        return drawable;
    }
}

// an empty text drawable isn't returned, and is destroyed at once instead of by the GC (#1027)
static if (WIDGET_STYLE_CONSOLE) debug unittest {
    immutable int before = Drawable.instanceCount;
    assert(createTextDrawable("{'' #FFFF00}") is null);
    assert(Drawable.instanceCount == before);
}

/// decode solid color / gradient / border drawable from string like #AARRGGBB, e.g. #5599AA
///
/// SolidFillDrawable: #AARRGGBB  - e.g. #8090A0 or #80ffffff
/// GradientDrawable: #linear,Ndeg,firstColor,secondColor
/// BorderDrawable: #border,borderColor,borderWidth[,middleColor]
///             or #border,borderColor,leftBorderWidth,topBorderWidth,rightBorderWidth,bottomBorderWidth[,middleColor]
///                e.g. #border,#000000,2,#C0FFFFFF - black border of width 2 with 75% transparent white middle
///                e.g. #border,#0000FF,2,3,4,5,#FFFFFF - blue border with left,top,right,bottom borders of width 2,3,4,5 and white inner area
static Drawable createColorDrawable(string s) {
    Log.d("creating color drawable ", s);

    enum DrawableType { SolidColor, LinearGradient, Border, BoxShadow }
    auto type = DrawableType.SolidColor;

    string[] items = s.split(',');
    uint[] values;
    int[] ivalues;
    if (items.length != 0) {
        if (items[0] == "#linear")
            type = DrawableType.LinearGradient;
        else if (items[0] == "#border")
            type = DrawableType.Border;
        else if (items[0] == "#box-shadow")
            type = DrawableType.BoxShadow;
        else if (items[0].startsWith("#"))
            values ~= decodeHexColor(items[0]);

        foreach (i, item; items[1 .. $]) {
            if (item.startsWith("#"))
                values ~= decodeHexColor(item);
            else if (item.endsWith("deg"))
                values ~= decodeAngle(item);
            else if (type == DrawableType.BoxShadow) // offsets may be negative
                ivalues ~= item.startsWith("-") ? -decodeDimension(item) : decodeDimension(item);
            else
                values ~= decodeDimension(item);
            if (i >= 6)
                break;
        }
    }

    if (type == DrawableType.SolidColor && values.length == 1) // only color #AARRGGBB
        return new SolidFillDrawable(values[0]);
    else if (type == DrawableType.LinearGradient && values.length == 3) // angle and two gradient colors
        return new GradientDrawable(values[0], values[1], values[2]);
    else if (type == DrawableType.Border) {
        if (values.length == 2) // border color and border width, with transparent inner area - #AARRGGBB,NN
            return new BorderDrawable(values[0], values[1]);
        else if (values.length == 3) // border color, border width, inner area color - #AARRGGBB,NN,#AARRGGBB
            return new BorderDrawable(values[0], values[1], values[2]);
        else if (values.length == 5) // border color, border widths for left,top,right,bottom and transparent inner area - #AARRGGBB,NNleft,NNtop,NNright,NNbottom
            return new BorderDrawable(values[0], Rect(values[1], values[2], values[3], values[4]));
        else if (values.length == 6) // border color, border widths for left,top,right,bottom, inner area color - #AARRGGBB,NNleft,NNtop,NNright,NNbottom,#AARRGGBB
            return new BorderDrawable(values[0], Rect(values[1], values[2], values[3], values[4]), values[5]);
    } else if (type == DrawableType.BoxShadow) {
        if (ivalues.length == 2 && values.length == 0) // shadow X and Y offsets
            return new BoxShadowDrawable(ivalues[0], ivalues[1]);
        else if (ivalues.length == 3 && values.length == 0) // shadow offsets and blur size
            return new BoxShadowDrawable(ivalues[0], ivalues[1], ivalues[2]);
        else if (ivalues.length == 3 && values.length == 1) // shadow offsets, blur size and color
            return new BoxShadowDrawable(ivalues[0], ivalues[1], ivalues[2], values[0]);
    }
    Log.e("Invalid drawable string format: ", s);
    return new EmptyDrawable(); // invalid format - just return empty drawable
}

static if (WIDGET_STYLE_CONSOLE) {
    /**
        Text image drawable.
        Resource file extension: .tim
        Image format is JSON based. Sample:
                {
                    text: [
                       "╔═╗",
                       "║ ║",
                       "╚═╝"],
                    backgroundColor: [0x000080],
                    textColor: [0xFF0000],
                    ninepatch: [1,1,1,1]
                }

        Short form:

    {'╔═╗' '║ ║' '╚═╝' bc 0x000080 tc 0xFF0000 ninepatch 1 1 1 1}

    */

    abstract class ConsoleDrawBuf : DrawBuf
    {
        abstract void drawChar(int x, int y, dchar ch, uint color, uint bgcolor);
    }

    class TextDrawable : Drawable {
        private int _width;
        private int _height;
        private dchar[] _text;
        private uint[] _bgColors;
        private uint[] _textColors;
        private Rect _padding;
        private Rect _ninePatch;
        private bool _tiled;
        private bool _stretched;
        private bool _hasNinePatch;
        this(int dx, int dy, dstring text, uint textColor, uint bgColor) {
            _width = dx;
            _height = dy;
            _text.assumeSafeAppend;
            for (int i = 0; i < text.length && i < dx * dy; i++)
                _text ~= text[i];
            for (int i = cast(int)_text.length; i < dx * dy; i++)
                _text ~= ' ';
            _textColors.assumeSafeAppend;
            _bgColors.assumeSafeAppend;
            for (int i = 0; i < dx * dy; i++) {
                _textColors ~= textColor;
                _bgColors ~= bgColor;
            }
        }
        this(string src) {
            import std.utf;
            this(toUTF32(src));
        }
        /**
           Create from text drawable source file format:
           {
            text:
           "text line 1"
           "text line 2"
           "text line 3"
           backgroundColor: 0xFFFFFF [,0xFFFFFF]*
           textColor: 0x000000, [,0x000000]*
           ninepatch: left,top,right,bottom
           padding: left,top,right,bottom
            }

           Text lines may be in "" or '' or `` quotes.
           bc can be used instead of backgroundColor, tc instead of textColor

           Sample short form:
           { 'line1' 'line2' 'line3' bc 0xFFFFFFFF tc 0x808080 stretch }
        */
        this(dstring src) {
            import dlangui.dml.tokenizer;
            import std.utf;
            Token[] tokens = tokenize(toUTF8(src), ["//"], true, true, true);
            dstring[] lines;
            enum Mode {
                None,
                Text,
                BackgroundColor,
                TextColor,
                Padding,
                NinePatch,
            }
            Mode mode = Mode.Text;
            uint[] pad;
            uint[] nine;
            for (int i; i < tokens.length; i++) {
                if (tokens[i].type == TokenType.ident) {
                    if (tokens[i].text == "backgroundColor" || tokens[i].text == "bc")
                        mode = Mode.BackgroundColor;
                    else if (tokens[i].text == "textColor" || tokens[i].text == "tc")
                        mode = Mode.TextColor;
                    else if (tokens[i].text == "text")
                        mode = Mode.Text;
                    else if (tokens[i].text == "stretch")
                        _stretched = true;
                    else if (tokens[i].text == "tile")
                        _tiled = true;
                    else if (tokens[i].text == "padding") {
                        mode = Mode.Padding;
                    } else if (tokens[i].text == "ninepatch") {
                        _hasNinePatch = true;
                        mode = Mode.NinePatch;
                    } else
                        mode = Mode.None;
                } else if (tokens[i].type == TokenType.integer) {
                    switch(mode) {
                        case Mode.BackgroundColor: _bgColors ~= tokens[i].intvalue; break;
                        case Mode.TextColor:
                        case Mode.Text:
                            _textColors ~= tokens[i].intvalue; break;
                        case Mode.Padding: pad ~= tokens[i].intvalue; break;
                        case Mode.NinePatch: nine ~= tokens[i].intvalue; break;
                        default:
                            break;
                    }
                } else if (tokens[i].type == TokenType.str && mode == Mode.Text) {
                    dstring line = toUTF32(tokens[i].text);
                    lines ~= line;
                    if (_width < line.length)
                        _width = cast(int)line.length;
                }
            }
            // pad and convert text
            _height = cast(int)lines.length;
            if (!_height) {
                _width = 0;
                return;
            }
            for (int y = 0; y < _height; y++) {
                for (int x = 0; x < _width; x++) {
                    if (x < lines[y].length)
                        _text ~= lines[y][x];
                    else
                        _text ~= ' ';
                }
            }
            // pad padding and ninepatch
            for (int k = 1; k <= 4; k++) {
                if (nine.length < k)
                    nine ~= 0;
                if (pad.length < k)
                    pad ~= 0;
                //if (pad[k-1] < nine[k-1])
                //    pad[k-1] = nine[k-1];
            }
            _padding = Rect(pad[0], pad[1], pad[2], pad[3]);
            _ninePatch = Rect(nine[0], nine[1], nine[2], nine[3]);
            // pad colors
            for (int k = 1; k <= _width * _height; k++) {
                if (_textColors.length < k)
                    _textColors ~= _textColors.length ? _textColors[$ - 1] : 0;
                if (_bgColors.length < k)
                    _bgColors ~= _bgColors.length ? _bgColors[$ - 1] : 0xFFFFFFFF;
            }
        }
        @property override int width() {
            return _width;
        }
        @property override int height() {
            return _height;
        }
        @property override Rect padding() {
            return _padding;
        }

        protected void drawChar(ConsoleDrawBuf buf, int srcx, int srcy, int dstx, int dsty) {
            if (srcx < 0 || srcx >= _width || srcy < 0 || srcy >= _height)
                return;
            int index = srcy * _width + srcx;
            if (_textColors[index].isFullyTransparentColor && _bgColors[index].isFullyTransparentColor)
                return; // do not draw
            buf.drawChar(dstx, dsty, _text[index], _textColors[index], _bgColors[index]);
        }

        private static int wrapNinePatch(int v, int width, int ninewidth, int left, int right) {
            if (v < left)
                return v;
            if (v >= width - right)
                return v - (width - right) + (ninewidth - right);
            return left + (ninewidth - left - right) * (v - left) / (width - left - right);
        }

        override void drawTo(DrawBuf drawbuf, Rect rc, uint state = 0, int tilex0 = 0, int tiley0 = 0) {
            if (!_width || !_height)
                return; // empty image
            ConsoleDrawBuf buf = cast(ConsoleDrawBuf)drawbuf;
            if (!buf) // wrong draw buffer
                return;
            if (_hasNinePatch || _tiled || _stretched) {
                for (int y = 0; y < rc.height; y++) {
                    for (int x = 0; x < rc.width; x++) {
                        int srcx = wrapNinePatch(x, rc.width, _width, _ninePatch.left, _ninePatch.right);
                        int srcy = wrapNinePatch(y, rc.height, _height, _ninePatch.top, _ninePatch.bottom);
                        drawChar(buf, srcx, srcy, rc.left + x, rc.top + y);
                    }
                }
            } else {
                for (int y = 0; y < rc.height && y < _height; y++) {
                    for (int x = 0; x < rc.width && x < _width; x++) {
                        drawChar(buf, x, y, rc.left + x, rc.top + y);
                    }
                }
            }
            //buf.drawImage(rc.left, rc.top, _image);
        }
    }
}

class ImageDrawable : Drawable {
    protected DrawBufRef _image;
    protected bool _tiled;

    debug static __gshared int _instanceCount;
    debug @property static int instanceCount() { return _instanceCount; }

    this(ref DrawBufRef image, bool tiled = false, bool ninePatch = false) {
        _image = image;
        _tiled = tiled;
        if (ninePatch)
            _image.detectNinePatch();
        debug _instanceCount++;
        debug(resalloc) Log.d("Created ImageDrawable, count=", _instanceCount);
    }
    ~this() {
        if (inGCFinalizer()) return; // finalized by the GC: a leak, touch nothing (#975)
        _image.clear();
        debug _instanceCount--;
        debug(resalloc) Log.d("Destroyed ImageDrawable, count=", _instanceCount);
    }

    @property override int width() {
        if (_image.isNull)
            return 0;
        if (_image.hasNinePatch)
            return _image.width - 2;
        return _image.width;
    }

    @property override int height() {
        if (_image.isNull)
            return 0;
        if (_image.hasNinePatch)
            return _image.height - 2;
        return _image.height;
    }

    @property override Rect padding() {
        if (!_image.isNull && _image.hasNinePatch)
            return _image.ninePatch.padding;
        return Rect(0,0,0,0);
    }

    private static void correctFrameBounds(ref int n1, ref int n2, ref int n3, ref int n4) {
        if (n1 > n2) {
            //assert(n2 - n1 == n4 - n3);
            int middledist = (n1 + n2) / 2 - n1;
            n1 = n2 = n1 + middledist;
            n3 = n4 = n3 + middledist;
        }
    }

    override void drawTo(DrawBuf buf, Rect rc, uint state = 0, int tilex0 = 0, int tiley0 = 0) {
        if (_image.isNull)
            return;
        if (_image.hasNinePatch) {
            // draw nine patch
            const NinePatch * p = _image.ninePatch;
            //Log.d("drawing nine patch image with frame ", p.frame, " padding ", p.padding);
            int w = width;
            int h = height;
            Rect srcrect = Rect(1, 1, w + 1, h + 1);
            if (true) { //buf.applyClipping(dstrect, srcrect)) {
                int x0 = srcrect.left;
                int x1 = srcrect.left + p.frame.left;
                int x2 = srcrect.right - p.frame.right;
                int x3 = srcrect.right;
                int y0 = srcrect.top;
                int y1 = srcrect.top + p.frame.top;
                int y2 = srcrect.bottom - p.frame.bottom;
                int y3 = srcrect.bottom;
                int dstx0 = rc.left;
                int dstx1 = rc.left + p.frame.left;
                int dstx2 = rc.right - p.frame.right;
                int dstx3 = rc.right;
                int dsty0 = rc.top;
                int dsty1 = rc.top + p.frame.top;
                int dsty2 = rc.bottom - p.frame.bottom;
                int dsty3 = rc.bottom;
                //Log.d("x bounds: ", x0, ", ", x1, ", ", x2, ", ", x3, " dst ", dstx0, ", ", dstx1, ", ", dstx2, ", ", dstx3);
                //Log.d("y bounds: ", y0, ", ", y1, ", ", y2, ", ", y3, " dst ", dsty0, ", ", dsty1, ", ", dsty2, ", ", dsty3);

                correctFrameBounds(x1, x2, dstx1, dstx2);
                correctFrameBounds(y1, y2, dsty1, dsty2);

                //correctFrameBounds(x1, x2);
                //correctFrameBounds(y1, y2);
                //correctFrameBounds(dstx1, dstx2);
                //correctFrameBounds(dsty1, dsty2);
                if (y0 < y1 && dsty0 < dsty1) {
                    // top row
                    if (x0 < x1 && dstx0 < dstx1)
                        buf.drawFragment(dstx0, dsty0, _image.get, Rect(x0, y0, x1, y1)); // top left
                    if (x1 < x2 && dstx1 < dstx2)
                        buf.drawRescaled(Rect(dstx1, dsty0, dstx2, dsty1), _image.get, Rect(x1, y0, x2, y1)); // top center
                    if (x2 < x3 && dstx2 < dstx3)
                        buf.drawFragment(dstx2, dsty0, _image.get, Rect(x2, y0, x3, y1)); // top right
                }
                if (y1 < y2 && dsty1 < dsty2) {
                    // middle row
                    if (x0 < x1 && dstx0 < dstx1)
                        buf.drawRescaled(Rect(dstx0, dsty1, dstx1, dsty2), _image.get, Rect(x0, y1, x1, y2)); // middle center
                    if (x1 < x2 && dstx1 < dstx2)
                        buf.drawRescaled(Rect(dstx1, dsty1, dstx2, dsty2), _image.get, Rect(x1, y1, x2, y2)); // center
                    if (x2 < x3 && dstx2 < dstx3)
                        buf.drawRescaled(Rect(dstx2, dsty1, dstx3, dsty2), _image.get, Rect(x2, y1, x3, y2)); // middle center
                }
                if (y2 < y3 && dsty2 < dsty3) {
                    // bottom row
                    if (x0 < x1 && dstx0 < dstx1)
                        buf.drawFragment(dstx0, dsty2, _image.get, Rect(x0, y2, x1, y3)); // bottom left
                    if (x1 < x2 && dstx1 < dstx2)
                        buf.drawRescaled(Rect(dstx1, dsty2, dstx2, dsty3), _image.get, Rect(x1, y2, x2, y3)); // bottom center
                    if (x2 < x3 && dstx2 < dstx3)
                        buf.drawFragment(dstx2, dsty2, _image.get, Rect(x2, y2, x3, y3)); // bottom right
                }
            }
        } else if (_tiled) {
            // tiled
            int imgdx = _image.width;
            int imgdy = _image.height;
            tilex0 %= imgdx;
            if (tilex0 < 0)
                tilex0 += imgdx;
            tiley0 %= imgdy;
            if (tiley0 < 0)
                tiley0 += imgdy;
            int xx0 = rc.left;
            int yy0 = rc.top;
            if (tilex0)
                xx0 -= imgdx - tilex0;
            if (tiley0)
                yy0 -= imgdy - tiley0;
            for (int yy = yy0; yy < rc.bottom; yy += imgdy) {
                for (int xx = xx0; xx < rc.right; xx += imgdx) {
                    Rect dst = Rect(xx, yy, xx + imgdx, yy + imgdy);
                    Rect src = Rect(0, 0, imgdx, imgdy);
                    if (dst.intersects(rc)) {
                        Rect sr = src;
                        if (dst.right > rc.right)
                            sr.right -= dst.right - rc.right;
                        if (dst.bottom > rc.bottom)
                            sr.bottom -= dst.bottom - rc.bottom;
                        if (!sr.empty)
                            buf.drawFragment(dst.left, dst.top, _image.get, sr);
                    }
                }
            }
        } else {
            // rescaled or normal
            if (rc.width != _image.width || rc.height != _image.height)
                buf.drawRescaled(rc, _image.get, Rect(0, 0, _image.width, _image.height));
            else
                buf.drawImage(rc.left, rc.top, _image);
        }
    }
}

string attrValue(Element item, string attrname, string attrname2 = null) {
    return attrValue(item.attrs, attrname, attrname2);
}

string attrValue(AttributeSet attr, string attrname, string attrname2 = null) {
    if (attr.get(attrname) !is null) // TODO_GRIM: Add support of in to arsd.dom?
        return attr.get(attrname);
    if (attrname2 !is null && attr.get(attrname2) !is null)
        return attr.get(attrname2);
    return null;
}

void extractStateFlag(ref AttributeSet attr, string attrName, string attrName2, State state, ref uint stateMask, ref uint stateValue) {
    string value = attrValue(attr, attrName, attrName2);
    if (value !is null) {
        if (value.equal("true"))
            stateValue |= state;
        stateMask |= state;
    }
}

/// converts XML attribute name to State (see http://developer.android.com/guide/topics/resources/drawable-resource.html#StateList)
void extractStateFlags(AttributeSet attr, ref uint stateMask, ref uint stateValue) {
    extractStateFlag(attr, "state_pressed", "android:state_pressed", State.Pressed, stateMask, stateValue);
    extractStateFlag(attr, "state_focused", "android:state_focused", State.Focused, stateMask, stateValue);
    extractStateFlag(attr, "state_default", "android:state_default", State.Default, stateMask, stateValue);
    extractStateFlag(attr, "state_hovered", "android:state_hovered", State.Hovered, stateMask, stateValue);
    extractStateFlag(attr, "state_selected", "android:state_selected", State.Selected, stateMask, stateValue);
    extractStateFlag(attr, "state_checkable", "android:state_checkable", State.Checkable, stateMask, stateValue);
    extractStateFlag(attr, "state_checked", "android:state_checked", State.Checked, stateMask, stateValue);
    extractStateFlag(attr, "state_indeterminate", "android:state_indeterminate", State.Indeterminate, stateMask,
            stateValue);
    extractStateFlag(attr, "state_enabled", "android:state_enabled", State.Enabled, stateMask, stateValue);
    extractStateFlag(attr, "state_activated", "android:state_activated", State.Activated, stateMask, stateValue);
    extractStateFlag(attr, "state_window_focused", "android:state_window_focused", State.WindowFocused, stateMask, stateValue);
}

/*
sample:
(prefix android: is optional)

<?xml version="1.0" encoding="utf-8"?>
<selector xmlns:android="http://schemas.android.com/apk/res/android"
android:constantSize=["true" | "false"]
android:dither=["true" | "false"]
android:variablePadding=["true" | "false"] >
<item
android:drawable="@[package:]drawable/drawable_resource"
android:state_pressed=["true" | "false"]
android:state_focused=["true" | "false"]
android:state_hovered=["true" | "false"]
android:state_selected=["true" | "false"]
android:state_checkable=["true" | "false"]
android:state_checked=["true" | "false"]
android:state_indeterminate=["true" | "false"]
android:state_enabled=["true" | "false"]
android:state_activated=["true" | "false"]
android:state_window_focused=["true" | "false"] />
</selector>
*/

/// Drawable which is drawn depending on state (see http://developer.android.com/guide/topics/resources/drawable-resource.html#StateList)
class StateDrawable : Drawable {

    static class StateItem {
        uint stateMask;
        uint stateValue;
        ColorTransform transform;
        DrawableRef drawable;
        @property bool matchState(uint state) {
            return (stateMask & state) == stateValue;
        }
    }
    // list of states
    protected StateItem[] _stateList;
    // max paddings for all states
    protected Rect _paddings;
    // max drawable size for all states
    protected Point _size;

    ~this() {
        if (inGCFinalizer()) return; // finalized by the GC: a leak, touch nothing (#975)
        foreach(ref item; _stateList)
            destroy(item);
        _stateList = null;
    }

    void addState(uint stateMask, uint stateValue, string resourceId, ref ColorTransform transform) {
        StateItem item = new StateItem();
        item.stateMask = stateMask;
        item.stateValue = stateValue;
        item.drawable = drawableCache.get(resourceId, transform);
        itemAdded(item);
    }

    void addState(uint stateMask, uint stateValue, DrawableRef drawable) {
        StateItem item = new StateItem();
        item.stateMask = stateMask;
        item.stateValue = stateValue;
        item.drawable = drawable;
        itemAdded(item);
    }

    private void itemAdded(StateItem item) {
        _stateList ~= item;
        if (!item.drawable.isNull) {
            if (_size.x < item.drawable.width)
                _size.x = item.drawable.width;
            if (_size.y < item.drawable.height)
                _size.y = item.drawable.height;
            _paddings.setMax(item.drawable.padding);
        }
    }

    /// parse 4 comma delimited integers
    static bool parseList4(T)(string value, ref T[4] items) {
        int index = 0;
        int p = 0;
        int start = 0;
        for (;p < value.length && index < 4; p++) {
            while (p < value.length && value[p] != ',')
                p++;
            if (p > start) {
                int end = p;
                string s = value[start .. end];
                items[index++] = to!T(s);
                start = p + 1;
            }
        }
        return index == 4;
    }
    private static uint colorTransformFromStringAdd(string value) {
        if (value is null)
            return COLOR_TRANSFORM_OFFSET_NONE;
        int [4]n;
        if (!parseList4(value, n))
            return COLOR_TRANSFORM_OFFSET_NONE;
        foreach (ref item; n) {
            item = item / 2 + 0x80;
            if (item < 0)
                item = 0;
            if (item > 0xFF)
                item = 0xFF;
        }
        return (n[0] << 24) | (n[1] << 16) | (n[2] << 8) | (n[3] << 0);
    }
    private static uint colorTransformFromStringMult(string value) {
        if (value is null)
            return COLOR_TRANSFORM_MULTIPLY_NONE;
        float[4] n;
        uint[4] nn;
        if (!parseList4!float(value, n))
            return COLOR_TRANSFORM_MULTIPLY_NONE;
        foreach(i; 0 .. 4) {
            int res = cast(int)(n[i] * 0x40);
            if (res < 0)
                res = 0;
            if (res > 0xFF)
                res = 0xFF;
            nn[i] = res;
        }
        return (nn[0] << 24) | (nn[1] << 16) | (nn[2] << 8) | (nn[3] << 0);
    }

    bool load(XmlDocument document) {
        foreach(item; document.root.children) {
            if (item.tagName.equal("item")) {
                string drawableId = attrValue(item, "drawable", "android:drawable");
                if (drawableId.startsWith("@drawable/"))
                    drawableId = drawableId[10 .. $];
                ColorTransform transform;
                transform.addBefore = colorTransformFromStringAdd(attrValue(item, "color_transform_add1", "android:transform_color_add1"));
                transform.multiply = colorTransformFromStringMult(attrValue(item, "color_transform_mul", "android:transform_color_mul"));
                transform.addAfter = colorTransformFromStringAdd(attrValue(item, "color_transform_add2", "android:transform_color_add2"));
                if (drawableId !is null) {
                    uint stateMask, stateValue;
                    extractStateFlags(item.attrs, stateMask, stateValue);
                    if (drawableId !is null) {
                        addState(stateMask, stateValue, drawableId, transform);
                    }
                }
            }
        }
        return _stateList.length > 0;
    }

    /// load from XML file
    bool load(string filename) {
        try {
            string s = cast(string)loadResourceBytes(filename);
            if (!s) {
                Log.e("Cannot read drawable resource from file ", filename);
                return false;
            }

            // Check for well-formedness
            //check(s);

            // Make a DOM tree
            auto doc = new XmlDocument(s);

            return load(doc);
        } catch (Exception e) {
            Log.e("Invalid XML file ", filename);
            return false;
        }
    }

    override void drawTo(DrawBuf buf, Rect rc, uint state = 0, int tilex0 = 0, int tiley0 = 0) {
        foreach(ref item; _stateList)
            if (item.matchState(state)) {
                if (!item.drawable.isNull) {
                    item.drawable.drawTo(buf, rc, state, tilex0, tiley0);
                }
                return;
            }
    }

    @property override int width() {
        return _size.x;
    }
    @property override int height() {
        return _size.y;
    }
    @property override Rect padding() {
        return _paddings;
    }
}

/// Drawable which allows to combine together background image, gradient, borders, box shadows, etc.
class CombinedDrawable : Drawable {

    DrawableRef boxShadow;
    DrawableRef background;
    DrawableRef border;

    this(uint backgroundColor, string backgroundImageId, string borderDescription, string boxShadowDescription) {
        boxShadow = boxShadowDescription !is null ? drawableCache.get("#box-shadow," ~ boxShadowDescription) : new EmptyDrawable;
        background =
            (backgroundImageId !is null) ? drawableCache.get(backgroundImageId) :
            (!backgroundColor.isFullyTransparentColor) ? new SolidFillDrawable(backgroundColor) : null;
        if (background is null)
            background = new EmptyDrawable;
        border = borderDescription !is null ? drawableCache.get("#border," ~ borderDescription) : new EmptyDrawable;
    }

    override void drawTo(DrawBuf buf, Rect rc, uint state = 0, int tilex0 = 0, int tiley0 = 0) {
        boxShadow.drawTo(buf, rc, state, tilex0, tiley0);
        // make background image smaller to fit borders
        Rect backrc = rc;
        backrc.left += border.padding.left;
        backrc.top += border.padding.top;
        backrc.right -= border.padding.right;
        backrc.bottom -= border.padding.bottom;
        background.drawTo(buf, backrc, state, tilex0, tiley0);
        border.drawTo(buf, rc, state, tilex0, tiley0);
    }

    @property override int width() { return background.width + border.padding.left + border.padding.right; }
    @property override int height() { return background.height + border.padding.top + border.padding.bottom; }
    @property override Rect padding() {
        return Rect(background.padding.left + border.padding.left, background.padding.top + border.padding.top,
            background.padding.right + border.padding.right, background.padding.bottom + border.padding.bottom);
    }
}


alias DrawableRef = Ref!Drawable;

/// corner of a drawable where OverlayDrawable places an overlay (emblem)
enum OverlayCorner : ubyte {
    TopLeft,
    TopRight,
    BottomLeft,
    BottomRight,
}

/**
 * Draws a base drawable, then small overlays (emblems) in its corners, e.g. marks on file icons.
 *
 * Size and padding are those of the base drawable. Overlays are drawn at their own size (images are not
 * rescaled, so provide them in the wanted size, e.g. 9 px for 16 px icons, and hdpi variants);
 * an overlay bigger than half of the base is scaled down to half.
 */
class OverlayDrawable : Drawable {
    protected DrawableRef _base;
    protected DrawableRef[] _overlays;
    protected OverlayCorner[] _corners;

    this(DrawableRef base) {
        _base = base;
    }

    ~this() {
        if (inGCFinalizer()) return; // finalized by the GC: a leak, touch nothing (#975)
        // destroy() runs the destructors of fields, but not of the Refs in the array: release them here
        _base.clear();
        foreach (ref o; _overlays)
            o.clear();
        _overlays = null;
    }

    /// add an overlay in the given corner (drawn after the ones added before)
    OverlayDrawable add(DrawableRef overlay, OverlayCorner corner) {
        if (!overlay.isNull) {
            _overlays ~= overlay;
            _corners ~= corner;
        }
        return this;
    }

    /// number of overlays
    @property size_t overlayCount() { return _overlays.length; }

    override void drawTo(DrawBuf buf, Rect rc, uint state = 0, int tilex0 = 0, int tiley0 = 0) {
        if (!_base.isNull)
            _base.drawTo(buf, rc, state, tilex0, tiley0);
        foreach (i, ref o; _overlays) {
            int w = o.width;
            int h = o.height;
            int maxw = (rc.width + 1) / 2;
            int maxh = (rc.height + 1) / 2;
            if (w > maxw || h > maxh) {
                // keep aspect ratio
                if (w * maxh > h * maxw) {
                    h = w > 0 ? h * maxw / w : maxh;
                    w = maxw;
                } else {
                    w = h > 0 ? w * maxh / h : maxw;
                    h = maxh;
                }
            }
            int x = (_corners[i] == OverlayCorner.TopLeft || _corners[i] == OverlayCorner.BottomLeft) ? rc.left : rc.right - w;
            int y = (_corners[i] == OverlayCorner.TopLeft || _corners[i] == OverlayCorner.TopRight) ? rc.top : rc.bottom - h;
            o.drawTo(buf, Rect(x, y, x + w, y + h), state);
        }
    }

    override @property int width() { return _base.isNull ? 0 : _base.width; }
    override @property int height() { return _base.isNull ? 0 : _base.height; }
    override @property Rect padding() { return _base.isNull ? Rect(0, 0, 0, 0) : _base.padding; }
}




static if (BACKEND_GUI) {
/// decoded raster images cache (png, jpeg) -- access by filenames
class ImageCache {

    static class ImageCacheItem {
        string _filename;
        DrawBufRef _drawbuf;
        DrawBufRef[ColorTransform] _transformMap;
        // images scaled for SCREEN_DPI (#794), by DPI
        string _loadedFilename; // the variant actually loaded (e.g. hdpi_ for an embedded image)
        DrawBufRef[int] _scaled;
        static struct ScaledTransformKey {
            int dpi;
            ColorTransform transform;
        }
        DrawBufRef[ScaledTransformKey] _scaledTransformMap;
        // SVG images (#843) are rendered from their source for each DPI, with svgCurrentColor
        bool _svg;
        immutable(ubyte)[] _svgData;
        SvgFileName _svgName; // size and nine-patch suffixes of the file name (#847)

        /// the SVG image rendered at scale; a nine-patch SVG with its NinePatch (#847)
        private ColorDrawBuf renderSvgImage(double scale) {
            ColorDrawBuf buf = renderSvg(_svgData, scale, svgCurrentColor, _filename);
            if (buf && _svgName.ninePatch)
                return svgNinePatchImage(buf, _svgName.frame, _svgName.padding, scale);
            return buf;
        }

        bool _error; // flag to avoid loading of file if it has been failed once
        bool _used;

        this(string filename) {
            _filename = filename;
        }

        /// get normal image
        @property ref DrawBufRef get() {
            if (!_drawbuf.isNull || _error) {
                _used = true;
                return _drawbuf;
            }
            _loadedFilename = resolvedImageFilename(_filename);
            immutable ubyte[] data = loadResourceBytes(_filename);
            if (data) {
                _svg = isSvgImage(_filename, data);
                if (_svg) {
                    _svgData = data;
                    parseSvgFileName(_filename, _svgName);
                    _drawbuf = renderSvgImage(1.0);
                } else
                    _drawbuf = loadImage(data, _filename);
                if (_filename.endsWith(".9.png"))
                    _drawbuf.detectNinePatch();
                _used = true;
            }
            if (_drawbuf.isNull)
                _error = true;
            return _drawbuf;
        }
        /// get color transformed image
        @property ref DrawBufRef get(ref ColorTransform transform) {
            if (transform.empty)
                return get();
            if (transform in _transformMap)
                return _transformMap[transform];
            DrawBufRef src = get();
            if (src.isNull)
                _transformMap[transform] = src;
            else {
                DrawBufRef t = src.transformColors(transform);
                _transformMap[transform] = t;
            }
            return _transformMap[transform];
        }

        /// image scaled for the current SCREEN_DPI (#794)
        @property ref DrawBufRef getScaled() {
            get();
            double scale = imageScaleForScreen(_loadedFilename);
            if (_drawbuf.isNull || scale == 1.0)
                return _drawbuf;
            int dpi = SCREEN_DPI;
            if (auto p = dpi in _scaled)
                return *p;
            if (_svg) {
                // vector image: rendered in the wanted size instead of resampled
                ColorDrawBuf buf = renderSvgImage(scale);
                _scaled[dpi] = buf ? DrawBufRef(buf) : _drawbuf;
                return _scaled[dpi];
            }
            ColorDrawBuf src = cast(ColorDrawBuf)_drawbuf.get;
            if (!src)
                return _drawbuf;
            _scaled[dpi] = DrawBufRef(scaleImage(src, scale));
            return _scaled[dpi];
        }
        /// color transformed image scaled for the current SCREEN_DPI (#794)
        @property ref DrawBufRef getScaled(ref ColorTransform transform) {
            if (transform.empty)
                return getScaled();
            get();
            if (imageScaleForScreen(_loadedFilename) == 1.0)
                return get(transform);
            auto key = ScaledTransformKey(SCREEN_DPI, transform);
            if (auto p = key in _scaledTransformMap)
                return *p;
            DrawBufRef src = getScaled();
            _scaledTransformMap[key] = src.isNull ? src : src.transformColors(transform);
            return _scaledTransformMap[key];
        }

        ~this() {
            if (inGCFinalizer()) return; // finalized by the GC: a leak, touch nothing (#975)
            // the Refs in the maps are not released by destroy(): release them here
            compact();
        }

        /// remove from memory, will cause reload on next access
        void compact() {
            if (!_drawbuf.isNull)
                _drawbuf.clear();
            foreach (ref b; _transformMap)
                b.clear();
            _transformMap.destroy();
            foreach (ref b; _scaled)
                b.clear();
            _scaled.destroy();
            foreach (ref b; _scaledTransformMap)
                b.clear();
            _scaledTransformMap.destroy();
        }
        /// mark as not used
        void checkpoint() {
            _used = false;
        }
        /// cleanup if unused since last checkpoint
        void cleanup() {
            if (!_used)
                compact();
        }
    }
    ImageCacheItem[string] _map;

    /// SVG images are rendered with svgCurrentColor (#843): drop them when it changes
    void onSvgCurrentColorChanged() {
        foreach (item; _map)
            if (item._svg)
                item.compact();
    }

    /// get and cache image
    ref DrawBufRef get(string filename) {
        if (filename in _map) {
            return _map[filename].get;
        }
        ImageCacheItem item = new ImageCacheItem(filename);
        _map[filename] = item;
        return item.get;
    }

    /// get and cache image scaled for the current SCREEN_DPI (#794): drawables use it; get() returns the
    /// image in its own size (e.g. for textures)
    ref DrawBufRef getScaled(string filename) {
        if (filename !in _map)
            _map[filename] = new ImageCacheItem(filename);
        return _map[filename].getScaled;
    }

    /// get and cache color transformed image scaled for the current SCREEN_DPI (#794)
    ref DrawBufRef getScaled(string filename, ref ColorTransform transform) {
        if (filename !in _map)
            _map[filename] = new ImageCacheItem(filename);
        return _map[filename].getScaled(transform);
    }

    /// get and cache color transformed image
    ref DrawBufRef get(string filename, ref ColorTransform transform) {
        if (transform.empty)
            return get(filename);
        if (filename in _map) {
            return _map[filename].get(transform);
        }
        ImageCacheItem item = new ImageCacheItem(filename);
        _map[filename] = item;
        return item.get(transform);
    }
    // clear usage flags for all entries
    void checkpoint() {
        foreach (item; _map)
            item.checkpoint();
    }
    // removes entries not used after last call of checkpoint() or cleanup()
    void cleanup() {
        foreach (item; _map)
            item.cleanup();
    }

    this() {
        debug Log.i("Creating ImageCache");
    }
    ~this() {
        if (destroyedByGC(this.classinfo.name)) return; // finalized by the GC: report the leak (#975)
        debug Log.i("Destroying ImageCache");
        foreach (ref item; _map) {
            destroy(item);
            item = null;
        }
        _map.destroy();
    }
}

__gshared ImageCache _imageCache;
/// image cache singleton
@property ImageCache imageCache() { return _imageCache; }
/// image cache singleton
@property void imageCache(ImageCache cache) {
    if (_imageCache !is null)
        destroy(_imageCache);
    _imageCache = cache;
}
}

__gshared DrawableCache _drawableCache;
/// drawable cache singleton
@property DrawableCache drawableCache() { return _drawableCache; }
/// drawable cache singleton
@property void drawableCache(DrawableCache cache) {
    if (_drawableCache !is null)
        destroy(_drawableCache);
    _drawableCache = cache;
}

class DrawableCache {
    static class DrawableCacheItem {
        string _id;
        string _filename;
        bool _tiled;
        DrawableRef _drawable;
        DrawableRef[ColorTransform] _transformed;

        bool _error; // flag to avoid loading of file if it has been failed once
        bool _used;

        this(string id, string filename, bool tiled) {
            _id = id;
            _filename = filename;
            _tiled = tiled;
            _error = filename is null;
            debug ++_instanceCount;
            debug(resalloc) Log.d("Created DrawableCacheItem, count=", _instanceCount);
        }
        debug private static __gshared int _instanceCount;
        debug @property static int instanceCount() { return _instanceCount; }

        ~this() {
            if (inGCFinalizer()) return; // finalized by the GC: a leak, touch nothing (#975)
            _drawable.clear();
            foreach(ref t; _transformed)
                t.clear();
            _transformed.destroy();
            debug --_instanceCount;
            debug(resalloc) Log.d("Destroyed DrawableCacheItem, count=", _instanceCount);
        }
        /// remove from memory, will cause reload on next access
        void compact() {
            if (!_drawable.isNull)
                _drawable.clear();
            // by ref: clearing a copy of a Ref would leave the reference in the map, and the drawable,
            // no longer reachable, would be finalized by the GC later
            foreach(ref t; _transformed)
                t.clear();
            _transformed.destroy();
        }
        /// mark as not used
        void checkpoint() {
            _used = false;
        }
        /// cleanup if unused since last checkpoint
        void cleanup() {
            if (!_used)
                compact();
        }

        /// returns drawable (loads from file if necessary)
        @property ref DrawableRef drawable(in ColorTransform transform = ColorTransform()) {
            _used = true;
            if (!transform.empty && transform in _transformed)
                return _transformed[transform];
            if (!_drawable.isNull || _error)
                return _drawable;

            // not in cache - create it
            Drawable dr = makeDrawableFromId(_filename, _tiled, transform);
            _error = dr is null;
            if (transform.empty) {
                _drawable = dr;
                return _drawable;
            } else {
                _transformed[transform] = dr;
                return _transformed[transform];
            }
        }
    }

    void clear() {
        Log.d("DrawableCache.clear()");
        _idToFileMap.destroy();
        // destroy the items: their destructors release the drawable and the transformed ones. Items just
        // dropped from the map would keep their references, and the GC would finalize them and their
        // drawables later in any order (a drawable's destructor then touches an already freed image)
        foreach(ref DrawableCacheItem item; _idToDrawableMap) {
            destroy(item);
            item = null;
        }
        _idToDrawableMap.destroy();
    }
    /// SVG images are rendered with svgCurrentColor (#843): when it changes, drop all drawables, because
    /// state drawables (.xml) keep the image drawables they use
    void onSvgCurrentColorChanged() {
        foreach (item; _idToDrawableMap)
            item.compact();
    }
    // clear usage flags for all entries
    void checkpoint() {
        foreach (item; _idToDrawableMap)
            item.checkpoint();
    }
    // removes entries not used after last call of checkpoint() or cleanup()
    void cleanup() {
        foreach (item; _idToDrawableMap)
            item.cleanup();
    }

    string[] _resourcePaths;
    string[string] _idToFileMap;
    DrawableCacheItem[string] _idToDrawableMap;
    DrawableRef _nullDrawable;

    ref DrawableRef get(string id, in ColorTransform transform = ColorTransform()) {
        id = id.strip;
        if (id.equal("@null"))
            return _nullDrawable;
        if (id in _idToDrawableMap)
            return _idToDrawableMap[id].drawable(transform);
        // not found - create it
        string resourceId = id;
        bool tiled = false;
        if (id.endsWith(".tiled")) {
            resourceId = id[0..$-6]; // remove .tiled
            tiled = true;
        }
        string filename = findResource(resourceId);
        auto item = new DrawableCacheItem(id, filename, tiled);
        _idToDrawableMap[id] = item;
        return item.drawable(transform);
    }

    @property string[] resourcePaths() {
        return _resourcePaths;
    }
    /// set resource directory paths as variable number of parameters
    void setResourcePaths(string[] paths ...) {
        resourcePaths(paths);
    }
    /// set resource directory paths array (only existing dirs will be added)
    @property void resourcePaths(string[] paths) {
        string[] existingPaths;
        foreach(path; paths) {
            if (exists(path) && isDir(path)) {
                existingPaths ~= path;
                Log.d("DrawableCache: adding path ", path, " to resource dir list.");
            } else {
                Log.d("DrawableCache: path ", path, " does not exist.");
            }
        }
        _resourcePaths = existingPaths;
        clear();
    }

    /// concatenates path with resource id and extension, returns pathname if there is such file, null if file does not exist
    private string checkFileName(string path, string id, string extension) {
        char[] fn = path.dup;
        fn ~= id;
        fn ~= extension;
        if (exists(fn) && isFile(fn))
            return fn.dup;
        return null;
    }

    /// find an SVG file with a size or nine-patch suffix (#843, #847), path ~ id ~ ".WxH.svg" etc.; null if there is none
    private string findSizedSvg(string path, string id) {
        string full = path ~ id;
        string dir = dirName(full);
        string name = baseName(full);
        if (!exists(dir) || !isDir(dir))
            return null;
        try {
            foreach (DirEntry e; dirEntries(dir, name ~ ".*.svg", SpanMode.shallow)) {
                if (e.isFile && svgSuffixedResourceId(e.name) == name)
                    return e.name;
            }
        } catch (Exception e) {
            // unreadable directory
        }
        return null;
    }

    /// get resource file full pathname by resource id, null if not found
    string findResource(string id) {
        if (id.startsWith("#") || id.startsWith("{"))
            return id; // it's not a file name
        if (id in _idToFileMap)
            return _idToFileMap[id];
        EmbeddedResource * embedded = embeddedResourceList.findAutoExtension(id);
        if (embedded) {
            string fn = EMBEDDED_RESOURCE_PREFIX ~ embedded.name;
            _idToFileMap[id] = fn;
            return fn;
        }
        foreach(string path; _resourcePaths) {
            string fn;
            fn = checkFileName(path, id, ".xml");
            if (fn is null && WIDGET_STYLE_CONSOLE)
                fn = checkFileName(path, id, ".tim");
            if (fn is null)
                fn = checkFileName(path, id, ".png");
            if (fn is null)
                fn = checkFileName(path, id, ".9.png");
            if (fn is null)
                fn = checkFileName(path, id, ".jpg");
            if (fn is null)
                fn = checkFileName(path, id, ".jpeg");
            if (fn is null)
                fn = checkFileName(path, id, ".bmp");
            if (fn is null)
                fn = checkFileName(path, id, ".ico");
            if (fn is null)
                fn = checkFileName(path, id, ".svg");
            if (fn is null)
                fn = findSizedSvg(path, id);
            if (fn is null)
                fn = checkFileName(path, id, ".gif"); // found to report that GIF is not supported
            if (fn !is null) {
                _idToFileMap[id] = fn;
                return fn;
            }
        }
        Log.w("resource ", id, " is not found");
        return null;
    }
    static if (BACKEND_GUI) {
        /// get image (DrawBuf) from imageCache by resource id
        DrawBufRef getImage(string id) {
            DrawBufRef res;
            string fname = findResource(id);
            if (fname.endsWith(".png") || fname.endsWith(".jpg") || fname.endsWith(".jpeg")
                    || fname.endsWith(".bmp") || fname.endsWith(".ico") || isSvgFilename(fname))
                return imageCache.getScaled(fname);
            return res;
        }
    }
    this() {
        debug Log.i("Creating DrawableCache");
    }
    ~this() {
        if (destroyedByGC(this.classinfo.name)) return; // finalized by the GC: report the leak (#975)
        debug(resalloc) Log.e("Drawable instace count before destroying of DrawableCache: ", ImageDrawable.instanceCount);

        //Log.i("Destroying DrawableCache _idToDrawableMap.length=", _idToDrawableMap.length);
        Log.i("Destroying DrawableCache");
        foreach (ref item; _idToDrawableMap) {
            destroy(item);
            item = null;
        }
        _idToDrawableMap.destroy();
        debug if(ImageDrawable.instanceCount) Log.e("Drawable instace count after destroying of DrawableCache: ", ImageDrawable.instanceCount);
    }
}


/// This function takes an id and creates a drawable
/// id may be a name of file, #directive, color or json
private Drawable makeDrawableFromId(in string id, in bool tiled, ColorTransform transform = ColorTransform()) {
    if (id !is null) {
        if (id.endsWith(".xml") || id.endsWith(".XML")) {
            // XML drawables support
            auto d = new StateDrawable;
            if (!d.load(id)) {
                Log.e("failed to load .xml drawable from ", id);
                destroy(d);
                return null;
            } else {
                Log.d("loaded .xml drawable from ", id);
                return d;
            }
        } else if (id.endsWith(".tim") || id.endsWith(".TIM")) {
            static if (WIDGET_STYLE_CONSOLE) {
                try {
                    // .tim (text image) drawables support
                    string s = cast(string)loadResourceBytes(id);
                    if (s.length) {
                        auto d = new TextDrawable(s);
                        if (d.width && d.height) {
                            return d;
                        }
                        destroy(d); // empty: not returned (#1027)
                    }
                } catch (Exception e) {
                    // cannot find drawable file
                }
            }
        } else if (id.startsWith("#")) {
            // color reference #AARRGGBB, e.g. #5599AA, a gradient, border description, etc.
            return createColorDrawable(id);
        } else if (id.startsWith("{")) {
            // json in {} with text drawable description
            static if (WIDGET_STYLE_CONSOLE) {
               return createTextDrawable(id);
            }
        } else {
            static if (BACKEND_GUI) {
                // PNG/JPEG/BMP/ICO/SVG drawables support
                DrawBufRef image = transform.empty ? imageCache.getScaled(id) : imageCache.getScaled(id, transform);
                if (!image.isNull) {
                    bool ninePatch = id.endsWith(".9.png") ||  id.endsWith(".9.PNG");
                    return new ImageDrawable(image, tiled, ninePatch);
                } else
                    Log.e("Failed to load image from ", id);
            }
        }
    }
    return null;
}


/// load text resource
string loadTextResource(string resourceId) {
    string filename = drawableCache.findResource(resourceId);
    if (!filename) {
        Log.e("Object resource file not found for resourceId ", resourceId);
        assert(false);
    }
    string s = cast(string)loadResourceBytes(filename);
    if (!s) {
        Log.e("Cannot read text resource ", resourceId, " from file ", filename);
        assert(false);
    }
    return s;
}
