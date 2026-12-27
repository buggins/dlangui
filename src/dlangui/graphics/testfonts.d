// Written in the D programming language.

/**
Fonts for unittests (#1007): their metrics and glyphs depend only on the size, so that texts have the same sizes on every
computer. Unittests of widgets get them from dlangui.widgets.testenv.

Copyright: DlangUI contributors, 2026
License:   Boost License 1.0
Authors:   DlangUI contributors
*/
module dlangui.graphics.testfonts;

version (unittest):

import dlangui.core.logger : inGCFinalizer;
import dlangui.core.types;
import dlangui.graphics.fonts;

/// A font of any size: a line is 7/6 of it high (14 pixels at 12), a character half of it wide (6 pixels at 12); double
/// width characters (isWideChar) take two, `i`, `l` and `.` half a character in fonts that aren't fixed pitch. The glyphs
/// are filled boxes. A base class for fonts of tests, too
class TestFont : Font {
    private string _face;
    private int _size;
    private int _weight;
    private bool _italic;
    private FontFamily _family;
    private Glyph*[dchar] _glyphs;

    this(string face = "Test Sans", int size = 12, int weight = 400, bool italic = false,
            FontFamily family = FontFamily.SansSerif) {
        _face = face;
        _size = size;
        _weight = weight;
        _italic = italic;
        _family = family;
    }

    override @property int size() { return _size; }
    override @property int height() { return _size + _size / 6; }
    override @property int weight() { return _weight; }
    override @property int baseline() { return _size; }
    override @property bool italic() { return _italic; }
    override @property string face() { return _face; }
    override @property FontFamily family() { return _family; }
    override @property bool isNull() { return false; }

    /// the width of a character in pixels
    int glyphWidth(dchar ch) {
        import std.algorithm : max;
        immutable int width = max(1, _size / 2);
        if (isWideChar(ch))
            return 2 * width;
        immutable bool narrow = _family != FontFamily.MonoSpace && (ch == 'i' || ch == 'l' || ch == '.');
        return narrow ? max(1, width / 2) : width;
    }

    override protected Glyph * getOwnCharGlyph(dchar ch, bool withImage) {
        if (auto known = ch in _glyphs)
            return *known;
        immutable int width = glyphWidth(ch);
        Glyph * g = new Glyph;
        if (ch != ' ') { // a pixel of space at the right, capitals and digits 3/4 of the size high, others half of it
            immutable bool high = (ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9');
            g.blackBoxX = cast(ushort)(width > 1 ? width - 1 : 1);
            g.blackBoxY = cast(ubyte)(high ? _size * 3 / 4 : _size / 2);
            g.originY = cast(byte)g.blackBoxY;
            g.glyph = new ubyte[g.blackBoxX * g.blackBoxY];
            g.glyph[] = 255;
        }
        g.widthPixels = cast(ubyte)width;
        g.widthScaled = cast(ushort)(width << 6);
        _glyphs[ch] = g;
        return g;
    }

    override protected CodepointPresence loadCodepointPresence(dchar ch) { return CodepointPresence.present; }
    override void checkpoint() {}
    override void cleanup() {}
    override void clearGlyphCache() {}
}

/// Creates TestFonts: the faces "Test Sans", "Test Serif" and "Test Mono", in any size, weight and style. Other faces are
/// replaced by that of the font family. A test's own fonts: override createFont()
class TestFontManager : FontManager {
    /// the fonts created so far
    FontList _fonts;

    ~this() {
        if (inGCFinalizer()) return; // finalized by the GC: a leak, touch nothing (#975)
        releaseFallbackFonts();
        _fonts.clear();
    }

    /// a new font; `face`: one of getFaces()
    protected Font createFont(int size, int weight, bool italic, FontFamily family, string face) {
        return new TestFont(face, size, weight, italic, family);
    }

    override ref FontRef getFont(int size, int weight, bool italic, FontFamily family, string face) {
        FontFaceProps[] faces = getFaces();
        FontFaceProps found = faces[0];
        string installed = findInstalledFace(face);
        foreach_reverse (f; faces)
            if (installed.length ? f.face == installed : f.family == family)
                found = f;
        immutable int index = _fonts.find(size, weight, italic, found.family, found.face);
        if (index >= 0)
            return _fonts.get(index);
        return _fonts.add(createFont(size, weight, italic, found.family, found.face));
    }

    override FontFaceProps[] getFaces() {
        return [FontFaceProps("Test Sans", FontFamily.SansSerif), FontFaceProps("Test Serif", FontFamily.Serif),
            FontFaceProps("Test Mono", FontFamily.MonoSpace)];
    }

    override void checkpoint() {}
    override protected void forEachFontList(scope void delegate(ref FontList list) callback) { callback(_fonts); }
}

unittest {
    auto manager = new TestFontManager;
    scope(exit) destroy(manager);
    FontRef sans = manager.getFont(12, 400, false, FontFamily.SansSerif, "Arial");
    assert(sans.face == "Test Sans" && sans.height == 14 && sans.baseline == 12);
    assert(sans.textSize("ab"d) == Point(12, 14));
    assert(sans.textSize("i\u4E2D"d) == Point(3 + 12, 14));
    // the same font again, and others
    assert(manager.getFont(12, 400, false, FontFamily.SansSerif, "Test Sans").get is sans.get);
    FontRef mono = manager.getFont(24, 700, true, FontFamily.MonoSpace, null);
    assert(mono.face == "Test Mono" && mono.weight == 700 && mono.italic && mono.textSize("il"d) == Point(24, 28));
    assert(manager.getFont(12, 400, false, FontFamily.SansSerif, "Test Serif").family == FontFamily.Serif);
    // a glyph's image is as large as it says
    Glyph * g = sans.getCharGlyph('A');
    assert(g.blackBoxX == 5 && g.blackBoxY == 9 && g.glyph.length == 5 * 9);
}
