// Written in the D programming language.

/**
Environment for unittests of widgets (#1007): theme, fonts, images and drawables, so that widgets can be measured, laid
out and drawn (into a ColorDrawBuf) without a platform.

----
unittest {
    import dlangui.widgets.testenv : useTestEnvironment;
    auto _ = useTestEnvironment();
    auto editor = new EditBox("editor");
    scope(exit) destroy(editor);
    editor.measure(300, 200);
    editor.layout(Rect(0, 0, 300, 200));
}
----

Copyright: DlangUI contributors, 2026
License:   Boost License 1.0
Authors:   DlangUI contributors
*/
module dlangui.widgets.testenv;

version (unittest):

import dlangui.core.config;
import dlangui.graphics.fonts : FontManager;
import dlangui.graphics.resources;
import dlangui.graphics.testfonts : TestFontManager;
import dlangui.widgets.styles : TestThemeGuard, useTestTheme;

/// The environment, as long as it exists; see useTestEnvironment
@(imported!"core.attribute".mustuse) struct TestEnvironment {
    private TestThemeGuard _theme;
    private FontManager _createdFonts;
    private DrawableCache _createdDrawables;
    static if (BACKEND_GUI)
        private ImageCache _createdImages;
    private bool _resourcesAdded;

    @disable this(this);

    ~this() {
        // the theme first: its styles have fonts and drawables; the drawables have images
        destroy(_theme);
        if (_createdDrawables !is null && _drawableCache is _createdDrawables)
            drawableCache = null;
        static if (BACKEND_GUI) {
            if (_createdImages !is null && _imageCache is _createdImages)
                imageCache = null;
        }
        if (_resourcesAdded)
            embeddedResourceList = EmbeddedResourceList.init;
        if (_createdFonts !is null && FontManager.instance is _createdFonts)
            FontManager.instance = null;
    }
}

/// Sets what a widget needs in a unittest and isn't set yet, and removes it at the end of the scope: the default theme
/// (useTestTheme), `fonts` or else a TestFontManager, the standard resources, an image and a drawable cache.
/// `fonts` belongs to the environment; there must be no other font manager then
TestEnvironment useTestEnvironment(FontManager fonts = null) {
    import std.algorithm.mutation : move;
    TestEnvironment res;
    assert(fonts is null || FontManager.instance is null, "there is another font manager");
    if (FontManager.instance is null) {
        res._createdFonts = fonts ? fonts : new TestFontManager;
        FontManager.instance = res._createdFonts;
    }
    if (embeddedResourceList is EmbeddedResourceList.init) {
        embedStandardDlangUIResources();
        res._resourcesAdded = true;
    }
    static if (BACKEND_GUI) {
        if (_imageCache is null) {
            res._createdImages = new ImageCache;
            imageCache = res._createdImages;
        }
    }
    if (_drawableCache is null) {
        res._createdDrawables = new DrawableCache;
        drawableCache = res._createdDrawables;
    }
    TestThemeGuard theme = useTestTheme();
    move(theme, res._theme); // it can't be copied
    return res;
}

unittest {
    import dlangui.core.types : Rect;
    import dlangui.graphics.drawbuf : ColorDrawBuf;
    import dlangui.widgets.editors : EditBox;
    import dlangui.widgets.styles : currentTheme;
    assert(FontManager.instance is null && drawableCache is null && currentTheme is null);
    {
        auto _ = useTestEnvironment();
        FontManager fonts = FontManager.instance;
        assert(fonts !is null && drawableCache !is null && currentTheme !is null);
        static void nested() { auto _ = useTestEnvironment(); }
        nested(); // all is set: it changes nothing
        assert(FontManager.instance is fonts && drawableCache !is null && currentTheme !is null);
        // an editor with its scrollbars: measured, laid out and drawn
        auto editor = new EditBox("editor", "some text"d);
        scope(exit) destroy(editor);
        editor.measure(300, 200);
        editor.layout(Rect(0, 0, 300, 200));
        assert(editor.measuredHeight > 0);
        auto buf = new ColorDrawBuf(300, 200);
        scope(exit) destroy(buf);
        editor.onDraw(buf);
    }
    assert(FontManager.instance is null && drawableCache is null && currentTheme is null);
    static if (BACKEND_GUI)
        assert(imageCache is null);
    assert(embeddedResourceList is EmbeddedResourceList.init);
    // a test's own fonts
    static class OtherFonts : TestFontManager {}
    auto own = new OtherFonts;
    auto _ = useTestEnvironment(own);
    assert(FontManager.instance is own);
}
