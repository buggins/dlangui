// Written in the D programming language.

/**
This module contains implementation of source code editor widget.

SourceEdit - base class for source code editors, with line numbering, syntax highlight, etc.

Synopsis:

----
import dlangui.widgets.srcedit;

----

Copyright: Vadim Lopatin, 2014
License:   Boost License 1.0
Authors:   Vadim Lopatin, coolreader.org@gmail.com
*/
module dlangui.widgets.srcedit;

import dlangui.graphics.fonts;
import dlangui.widgets.editors;
import dlangui.widgets.styles;

enum DEFAULT_SOURCE_EDIT_FONT_FACES = "Menlo,Consolas,DejaVuSansMono,DejaVu Sans Mono,Liberation Mono,Lucida Sans Typewriter,Courier New,Lucida Console";

class SourceEdit : EditBox {
    this(string ID) {
        super(ID);
        _extendRightScrollBound = true;
        fontFace = DEFAULT_SOURCE_EDIT_FONT_FACES;
        //fontFace = "Consolas,Lucida Console,Courier New";
        fontFamily = FontFamily.MonoSpace;
        fontSize = makePointSize(10);
        layoutWidth(FILL_PARENT).layoutHeight(FILL_PARENT);
        minFontSize(9).maxFontSize(75); // allow font zoom with Ctrl + MouseWheel
        showModificationMarks = true;

        _showLineNumbers = true;

    }
    this() {
        this("SRCEDIT");
    }
    protected string _filename;
    @property string filename() {
        return _filename;
    }
    /// load from file
    bool load(string fn) {
        if (content.load(fn)) {
            _filename = fn;
            requestLayout();
            return true;
        }
        // failed
        _filename = null;
        return false;
    }

    /// Save and Overwrite of the external change message (#1280) save through save(), which subclasses may override
    override protected bool saveAfterExternalChange() {
        return save(_filename.length ? _filename : content.filename);
    }

    /// save to file fn (null: the content's file); the editor's file name becomes fn only if saving succeeds (a
    /// failure keeps it, #1291)
    bool save(string fn) {
        bool res = content.save(fn);
        if (res && fn.length)
            _filename = fn;
        requestLayout();
        if (window)
            window.update();
        return res;
    }

}

// a source editor is measured, laid out and drawn (#1007)
unittest {
    import dlangui.graphics.drawbuf : ColorDrawBuf;
    import dlangui.widgets.testenv : useTestEnvironment;
    auto _ = useTestEnvironment();
    auto editor = new SourceEdit("source");
    scope(exit) destroy(editor);
    editor.text = "int a;\nint b;"d;
    editor.measure(300, 200);
    editor.layout(Rect(0, 0, 300, 200));
    assert(editor.width == 300 && editor.height == 200 && !editor.needLayout);
    auto buf = new ColorDrawBuf(300, 200);
    scope(exit) destroy(buf);
    editor.onDraw(buf);
}
