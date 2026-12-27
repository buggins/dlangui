// Written in the D programming language.

/**


This module contains simple controls widgets implementation.


TextWidget - static text

ImageWidget - image

Button - button with only text

ImageButton - button with only image

ImageTextButton - button with text and image

SwitchButton - switch widget

RadioButton - radio button

CheckBox - button with check mark

UrlImageTextButton - URL link button

CanvasWidget - for drawing arbitrary graphics


Note: ScrollBar and SliderWidget are moved to dlangui.widgets.scrollbar

Synopsis:

----
import dlangui.widgets.controls;

----

Copyright: Vadim Lopatin, 2014
License:   Boost License 1.0
Authors:   Vadim Lopatin, coolreader.org@gmail.com
*/
module dlangui.widgets.controls;

import dlangui.widgets.widget;
import dlangui.widgets.layouts;
import dlangui.core.stdaction;

private import std.algorithm;
private import std.conv : to;
private import std.utf : toUTF32;

/// vertical spacer to fill empty space in vertical layouts
class VSpacer : Widget {
    this() {
        styleId = STYLE_VSPACER;
    }
    //override void measure(int parentWidth, int parentHeight) {
    //    measuredContent(parentWidth, parentHeight, 8, 8);
    //}
}

/// horizontal spacer to fill empty space in horizontal layouts
class HSpacer : Widget {
    this() {
        styleId = STYLE_HSPACER;
    }
    //override void measure(int parentWidth, int parentHeight) {
    //    measuredContent(parentWidth, parentHeight, 8, 8);
    //}
}

/// static text widget
class TextWidget : Widget {
    this(string ID = null, string textResourceId = null)
    {
        super(ID);
        styleId = STYLE_TEXT;
        _text.id = textResourceId;
        trackHover = true;
    }

    this(string ID, dstring rawText)
    {
        super(ID);
        styleId = STYLE_TEXT;
        _text.value = rawText;
        trackHover = true;
    }

    this(string ID, UIString uitext)
    {
        super(ID);
        styleId = STYLE_TEXT;
        _text = uitext;
        trackHover = true;
    }

    /// max lines to show
    @property int maxLines() { return style.maxLines; }
    /// set max lines to show
    @property TextWidget maxLines(int n) { ownStyle.maxLines = n; return this; }

    protected UIString _text;
    /// get widget text
    override @property dstring text() const { return _text; }
    /// set text to show
    override @property Widget text(dstring s) {
        _text = s;
        requestLayout();
        return this;
    }
    /// set text to show
    override @property Widget text(UIString s) {
        _text = s;
        requestLayout();
        return this;
    }
    /// set text resource ID to show
    @property Widget textResource(string s) {
        _text = s;
        requestLayout();
        return this;
    }

    private CalcSaver!(Font, dstring, uint, uint, int, TextEllipsis) _measureSaver;

    protected EllipsisOptions _ellipsisOptions;
    /**
     * Options for text truncation (separators, share of the end part, custom rule).
     *
     * The mode is taken from the ellipsize style property; setting options also sets ellipsize to options.mode.
     * E.g. `label.ellipsisOptions = EllipsisOptions.path();` for file paths.
     */
    @property EllipsisOptions ellipsisOptions() {
        EllipsisOptions res = _ellipsisOptions;
        res.mode = ellipsize;
        return res;
    }
    /// ditto
    @property TextWidget ellipsisOptions(EllipsisOptions opts) {
        _ellipsisOptions = opts;
        _ellipsisCacheText = null;
        ellipsize = opts.mode;
        return this;
    }

    protected bool _fullTextTooltip;
    /// when true, a truncated (ellipsized or clipped) text is shown in full as a tooltip
    @property bool fullTextTooltip() { return _fullTextTooltip; }
    /// ditto
    @property TextWidget fullTextTooltip(bool flag) { _fullTextTooltip = flag; return this; }

    /// true if the text didn't fit when last drawn (ellipsized, cut by maxLines, or clipped)
    @property bool isTextTruncated() { return _textTruncated; }
    protected bool _textTruncated;

    override @property bool hasTooltip() {
        return super.hasTooltip || (_fullTextTooltip && _textTruncated && text.length);
    }

    override Widget createTooltip(int mouseX, int mouseY, ref uint alignment, ref int x, ref int y) {
        if (super.hasTooltip)
            return super.createTooltip(mouseX, mouseY, alignment, x, y);
        if (_fullTextTooltip && _textTruncated && text.length) {
            Widget res = new TextWidget("tooltip", text);
            res.styleId = STYLE_TOOLTIP;
            if (textFlags & (TextFlag.HotKeys | TextFlag.UnderlineHotKeys | TextFlag.UnderlineHotKeysWhenAltPressed))
                res.textFlags = TextFlag.HotKeys; // hide '&' of hot keys, without underline
            return res;
        }
        return null;
    }

    // last single line ellipsis result, to avoid recalculation on each redraw
    protected dstring _ellipsisCacheText;
    protected int _ellipsisCacheWidth;
    protected Font _ellipsisCacheFont;
    protected uint _ellipsisCacheFlags;
    protected TextEllipsis _ellipsisCacheMode;
    protected dstring _ellipsisCacheResult;
    protected int _ellipsisCacheResultWidth;

    /// returns text truncated to fit width (single line), using ellipsize mode and ellipsisOptions
    protected dstring ellipsizedText(Font font, int width, uint flags, out int resultWidth) {
        dstring txt = text;
        TextEllipsis mode = ellipsize;
        if (_ellipsisCacheText == txt && _ellipsisCacheWidth == width && _ellipsisCacheFont is font
                && _ellipsisCacheFlags == flags && _ellipsisCacheMode == mode && txt !is null) {
            resultWidth = _ellipsisCacheResultWidth;
            return _ellipsisCacheResult;
        }
        _ellipsisCacheResult = font.ellipsize(txt, width, ellipsisOptions, 4, flags, false, &_ellipsisCacheResultWidth);
        _ellipsisCacheText = txt;
        _ellipsisCacheWidth = width;
        _ellipsisCacheFont = font;
        _ellipsisCacheFlags = flags;
        _ellipsisCacheMode = mode;
        resultWidth = _ellipsisCacheResultWidth;
        return _ellipsisCacheResult;
    }

    override void measure(int parentWidth, int parentHeight) {
        FontRef font = font();

        uint w;
        if (maxLines == 1)
            w = MAX_WIDTH_UNSPECIFIED;
        else {
            w = parentWidth - margins.left - margins.right - padding.left - padding.right;
            // maxWidth includes the margins, as in measuredContent() (#1461)
            immutable int maxTextWidth = maxWidth - margins.left - margins.right - padding.left - padding.right;
            if (maxWidth > 0 && maxTextWidth > 0 && maxTextWidth < w)
                w = maxTextWidth;
        }
        uint flags = textFlags;

        // optimization: do not measure if nothing changed
        TextEllipsis ell = ellipsize;
        if (_measureSaver.check(font.get, text, w, flags, maxLines, ell) || _needLayout) {
            Point sz;
            if (maxLines == 1) {
                // preferred size is the whole text; it's truncated when drawn into a narrower rectangle
                sz = font.textSize(text, w, 4, 0, flags);
            } else {
                SimpleTextFormatter fmt;
                sz = fmt.format(text, font, maxLines, w, 4, 0, flags, ell);
                // drawn in the measured width, a line can break at another place (before a word longer than a line),
                // which can need one line more: then take the whole width
                if (fmt._lines.length > 1 && sz.x < w && fmt.format(text, font, maxLines, sz.x, 4, 0, flags, ell).y != sz.y)
                    sz.x = w;
            }
            // it's not very correct, but in such simple widget it doesn't make issues
            measuredContent(SIZE_UNSPECIFIED, SIZE_UNSPECIFIED, sz.x, sz.y);
            _needLayout = false;
        }
    }

    override void onDraw(DrawBuf buf) {
        if (visibility != Visibility.Visible)
            return;
        super.onDraw(buf);
        Rect rc = _pos;
        applyMargins(rc);
        auto _ = ClipRectSaver(buf, rc, alpha);
        applyPadding(rc);

        FontRef font = font();
        uint flags = textFlags;
        if (maxLines == 1) {
            dstring txt = text;
            Point sz = font.textSize(txt, MAX_WIDTH_UNSPECIFIED, 4, 0, flags);
            _textTruncated = sz.x > rc.width;
            if (_textTruncated && ellipsize != TextEllipsis.None) {
                int w;
                txt = ellipsizedText(font.get, rc.width, flags, w);
                sz.x = w;
            }
            applyTextAlign(rc, sz, font.get);
            font.drawText(buf, rc.left, rc.top, txt, textColor, 4, 0, flags);
        } else {
            SimpleTextFormatter fmt;
            Point sz = fmt.format(text, font, maxLines, rc.width, 4, 0, flags, ellipsize);
            _textTruncated = fmt._truncated || sz.x > rc.width;
            applyTextAlign(rc, sz, font.get);
            // TODO: apply align to alignment lines
            fmt.draw(buf, rc.left, rc.top, font, textColor);
        }
    }
}

/// static text widget with multiline text
class MultilineTextWidget : TextWidget {
    this(string ID = null, string textResourceId = null) {
        super(ID, textResourceId);
        styleId = STYLE_MULTILINE_TEXT;
    }
    this(string ID, dstring rawText) {
        super(ID, rawText);
        styleId = STYLE_MULTILINE_TEXT;
    }
    this(string ID, UIString uitext) {
        super(ID, uitext);
        styleId = STYLE_MULTILINE_TEXT;
    }
}

/// Switch (on/off) widget
class SwitchButton : Widget {
    this(string ID = null) {
        super(ID);
        styleId = STYLE_SWITCH;
        clickable = true;
        focusable = true;
        trackHover = true;
    }
    // called to process click and notify listeners
    override protected bool handleClick() {
        checked = !checked;
        return super.handleClick();
    }
    override void measure(int parentWidth, int parentHeight) {
        DrawableRef img = backgroundDrawable;
        int w = 0;
        int h = 0;
        if (!img.isNull) {
            w = img.width;
            h = img.height;
        }
        measuredContent(parentWidth, parentHeight, w, h);
    }

    override void onDraw(DrawBuf buf) {
        if (visibility != Visibility.Visible)
            return;
        Rect rc = _pos;
        applyMargins(rc);
        auto _ = ClipRectSaver(buf, rc, alpha);
        DrawableRef img = backgroundDrawable;
        if (!img.isNull) {
            Point sz;
            sz.x = img.width;
            sz.y = img.height;
            applyAlign(rc, sz);
            uint st = state;
            img.drawTo(buf, rc, st);
        }
        _needDraw = false;
    }
}

/// static image widget
class ImageWidget : Widget {

    protected string _drawableId;
    protected DrawableRef _drawable;

    this(string ID = null, string drawableId = null) {
        super(ID);
        _drawableId = drawableId;
    }

    ~this() {
        if (inGCFinalizer()) return; // finalized by the GC: a leak, touch nothing (#975)
        _drawable.clear();
    }

    /// get drawable image id
    @property string drawableId() { return _drawableId; }
    /// set drawable image id
    @property ImageWidget drawableId(string id) {
        _drawableId = id;
        _drawable.clear();
        requestLayout();
        return this;
    }
    /// get drawable
    @property ref DrawableRef drawable() {
        if (!_drawable.isNull)
            return _drawable;
        if (_drawableId !is null)
            _drawable = drawableCache.get(overrideCustomDrawableId(_drawableId));
        return _drawable;
    }
    /// set custom drawable (not one from resources)
    @property ImageWidget drawable(DrawableRef img) {
        _drawable = img;
        _drawableId = null;
        return this;
    }
    /// set custom drawable (not one from resources)
    @property ImageWidget drawable(string drawableId) {
        if (_drawableId.equal(drawableId))
            return this;
        _drawableId = drawableId;
        _drawable.clear();
        requestLayout();
        return this;
    }

    /// set string property value, for ML loaders
    mixin(generatePropertySettersMethodOverride("setStringProperty", "string",
          "drawableId"));

    /// handle theme change: e.g. reload some themed resources
    override void onThemeChanged() {
        super.onThemeChanged();
        if (_drawableId !is null)
            _drawable.clear(); // remove cached drawable
    }

    override void measure(int parentWidth, int parentHeight) {
        DrawableRef img = drawable;
        int w = 0;
        int h = 0;
        if (!img.isNull) {
            w = img.width;
            h = img.height;
        }
        measuredContent(parentWidth, parentHeight, w, h);
    }

    override void onDraw(DrawBuf buf) {
        if (visibility != Visibility.Visible)
            return;
        super.onDraw(buf);
        Rect rc = _pos;
        applyMargins(rc);
        auto _ = ClipRectSaver(buf, rc, alpha);
        applyPadding(rc);
        DrawableRef img = drawable;
        if (!img.isNull) {
            Point sz;
            sz.x = img.width;
            sz.y = img.height;
            applyAlign(rc, sz);
            uint st = state;
            img.drawTo(buf, rc, st);
        }
    }
}

/// button with image only
class ImageButton : ImageWidget {
    /// constructor by id and icon resource id
    this(string ID = null, string drawableId = null) {
        super(ID, drawableId);
        styleId = STYLE_BUTTON;
        _drawableId = drawableId;
        clickable = true;
        focusable = true;
        trackHover = true;
    }
    /// constructor from action
    this(const Action a) {
        this("imagebutton-action" ~ to!string(a.id), a.iconId);
        action = a;
    }
}

/// button with image working as trigger: check / uncheck occurs when pressing
class ImageCheckButton : ImageButton {
    /// constructor by id and icon resource id
    this(string ID = null, string drawableId = null) {
        super(ID, drawableId);
        styleId = "BUTTON_CHECK_TRANSPARENT";
    }
    /// constructor from action
    this(const Action a) {
        super(a);
        styleId = "BUTTON_CHECK_TRANSPARENT";
    }

    // called to process click and notify listeners
    override protected bool handleClick() {
        checked = !checked;
        return super.handleClick();
    }
}

/// button with image and text
class ImageTextButton : HorizontalLayout {
    protected ImageWidget _icon;
    protected TextWidget _label;

    /// Get label text
    override @property dstring text() const { return _label.text; }
    /// Set label plain unicode string
    override @property Widget text(dstring s) { _label.text = s; requestLayout(); return this; }
    /// Set label string resource Id
    override @property Widget text(UIString s) { _label.text = s; requestLayout(); return this; }
    /// get text color (ARGB 32 bit value)
    override @property uint textColor() const { return _label.textColor; }
    /// set text color for widget - from string like "#5599CC" or "white"
    override @property Widget textColor(string colorString) { _label.textColor(colorString); return this; }
    /// set text color (ARGB 32 bit value)
    override @property Widget textColor(uint value) { _label.textColor(value); return this; }
    /// get text flags (bit set of TextFlag enum values)
    override @property uint textFlags() { return _label.textFlags(); }
    /// set text flags (bit set of TextFlag enum values)
    override @property Widget textFlags(uint value) { _label.textFlags(value); return this; }
    /// where to truncate the label text which doesn't fit, with an ellipsis
    override @property TextEllipsis ellipsize() const { return _label.ellipsize; }
    /// ditto
    override @property Widget ellipsize(TextEllipsis mode) { _label.ellipsize(mode); return this; }
    /// label widget (e.g. to set ellipsisOptions or fullTextTooltip)
    @property TextWidget label() { return _label; }
    /// returns font face
    override @property string fontFace() const { return _label.fontFace(); }
    /// set font face for widget - override one from style
    override @property Widget fontFace(string face) { _label.fontFace(face); return this; }
    /// returns font style (italic/normal)
    override @property bool fontItalic() const { return _label.fontItalic; }
    /// set font style (italic/normal) for widget - override one from style
    override @property Widget fontItalic(bool italic) { _label.fontItalic(italic); return this; }
    /// returns font weight
    override @property ushort fontWeight() const { return _label.fontWeight; }
    /// set font weight for widget - override one from style
    override @property Widget fontWeight(int weight) { _label.fontWeight(weight); return this; }
    /// returns font size in pixels
    override @property int fontSize() const { return _label.fontSize; }
    /// Set label font size
    override @property Widget fontSize(int size) { _label.fontSize(size); return this; }
    /// returns font family
    override @property FontFamily fontFamily() const { return _label.fontFamily; }
    /// set font family for widget - override one from style
    override @property Widget fontFamily(FontFamily family) { _label.fontFamily(family); return this; }
    /// returns font set for widget using style or set manually
    override @property FontRef font() const { return _label.font; }

    /// get icon drawable id
    @property string drawableId() { return _icon.drawableId; }
    /**
        Set icon drawable id (also `drawableId` in DML). Setting null or "" hides the icon, for a text-only button.
        (A button constructed with a null drawable id keeps its empty icon: CheckBox and RadioButton draw their
        box with it.)
    */
    @property ImageTextButton drawableId(string id) {
        if (!id.length)
            id = null;
        if (_icon.drawableId != id)
            _icon.drawableId = id;
        _icon.visibility = id ? Visibility.Visible : Visibility.Gone;
        return this;
    }

    /// set string property value, for ML loaders
    mixin(generatePropertySettersMethodOverride("setStringProperty", "string",
          "drawableId"));

    /// Returns orientation: Vertical - image top, Horizontal - image left"
    override @property Orientation orientation() const {
        return super.orientation();
    }

    /// Sets orientation: Vertical - image top, Horizontal - image left"
    override @property LinearLayout orientation(Orientation value) {
        if (!_icon || !_label)
            return super.orientation(value);
        if (value != orientation) {
            super.orientation(value);
            if (value == Orientation.Horizontal) {
                _icon.alignment = Align.Left | Align.VCenter;
                _label.alignment = Align.Right | Align.VCenter;
            } else {
                _icon.alignment = Align.Top | Align.HCenter;
                _label.alignment = Align.Bottom | Align.HCenter;
            }
        }
        return this;
    }

    protected void initialize(string drawableId, UIString caption) {
        styleId = STYLE_BUTTON;
        _icon = new ImageWidget("icon", drawableId);
        _icon.styleId = STYLE_BUTTON_IMAGE;
        _label = new TextWidget("label", caption);
        _label.styleId = STYLE_BUTTON_LABEL;
        _icon.state = State.Parent;
        _label.state = State.Parent;
        addChild(_icon);
        addChild(_label);
        clickable = true;
        focusable = true;
        trackHover = true;
    }

    this(string ID = null, string drawableId = null, string textResourceId = null) {
        super(ID);
        initialize(drawableId, UIString.fromId(textResourceId));
    }

    this(string ID, string drawableId, dstring rawText) {
        super(ID);
        initialize(drawableId, UIString.fromRaw(rawText));
    }

    /// constructor from action
    this(const Action a) {
        super("imagetextbutton-action" ~ to!string(a.id));
        initialize(a.iconId, a.labelValue);
        action = a;
    }

}

/**
    Button looking like URL link: dispatches ACTION_OPEN_URL with url as action.stringParam when clicked.

    If the action is not handled by the application, the window opens url in external browser
    (Platform.openURL). To handle it differently (e.g. to check URL first), handle StandardAction.OpenUrl
    in handleAction() / onAction of the button or one of its parents, or assign a click handler.
*/
class UrlImageTextButton : ImageTextButton {
    this(string ID, dstring labelText, string url, string icon = "applications-internet") {
        super(ID, icon, labelText);
        Action a = ACTION_OPEN_URL.clone();
        a.label = labelText;
        a.stringParam = url;
        _action = a;
        styleId = null;
        //_icon.styleId = STYLE_BUTTON_IMAGE;
        //_label.styleId = STYLE_BUTTON_LABEL;
        //_label.textFlags(TextFlag.Underline);
        _label.styleId = "BUTTON_LABEL_LINK";
        static if (BACKEND_GUI) padding(makePointSize(Rect(3, 3, 3, 3))); // 4 px at 100%: 3 px is no point size (#840)
    }
}

/// button looking like URL, executing specified action
class LinkButton : ImageTextButton {
    this(Action a) {
        super(a);
        styleId = null;
        _label.styleId = "BUTTON_LABEL_LINK";
        static if (BACKEND_GUI) padding(makePointSize(Rect(3, 3, 3, 3))); // 4 px at 100%: 3 px is no point size (#840)
    }
}


/// checkbox
class CheckBox : ImageTextButton {
    this(string ID = null, string textResourceId = null) {
        super(ID, "btn_check", textResourceId);
    }
    this(string ID, dstring labelText) {
        super(ID, "btn_check", labelText);
    }
    this(string ID, UIString label) {
        super(ID, "btn_check", label);
    }
    override protected void initialize(string drawableId, UIString caption) {
        super.initialize(drawableId, caption);
        styleId = STYLE_CHECKBOX;
        if (_icon)
            _icon.styleId = STYLE_CHECKBOX_IMAGE;
        if (_label)
            _label.styleId = STYLE_CHECKBOX_LABEL;
        checkable = true;
    }

    /**
        The third, "partly checked" state, drawn as a dash: e.g. for a box that checks a group of items of which only
        some are checked. Set by the app, or by a click with tristate. The three states exclude each other: setting it
        unchecks the box, and setting checked clears it; a click on an indeterminate box checks it (#254).
     */
    @property bool indeterminate() {
        return (state & State.Indeterminate) != 0;
    }
    /// ditto
    @property CheckBox indeterminate(bool flg) {
        // both at once: listeners of either change see the final state
        state = flg ? (state & ~State.Checked) | State.Indeterminate : state & ~State.Indeterminate;
        return this;
    }

    /// checked; setting it clears indeterminate
    override @property bool checked() {
        return super.checked;
    }
    /// ditto
    override @property Widget checked(bool flg) {
        // both at once: listeners of either change see the final state
        state = (state & ~(State.Checked | State.Indeterminate)) | (flg ? State.Checked : 0);
        return this;
    }

    protected bool _tristate;
    /// clicks cycle through unchecked, indeterminate and checked; without it, an indeterminate box can only be set by
    /// the app (#254)
    @property bool tristate() const {
        return _tristate;
    }
    /// ditto
    @property CheckBox tristate(bool flg) {
        _tristate = flg;
        return this;
    }

    /// indeterminate changed (#254); checkChange tells about checked
    Signal!OnCheckHandler indeterminateChange;

    override protected void handleIndeterminateChange(bool indeterminate) {
        super.handleIndeterminateChange(indeterminate);
        indeterminateChange(this, indeterminate);
    }

    /// set bool property value, for ML loaders
    mixin(generatePropertySettersMethodOverride("setBoolProperty", "bool",
          "indeterminate", "tristate"));

    // called to process click and notify listeners: unchecked -> (indeterminate with tristate) -> checked -> unchecked
    override protected bool handleClick() {
        if (!indeterminate && !checked && _tristate)
            indeterminate = true;
        else
            checked = !checked || indeterminate;
        return super.handleClick();
    }
}

// the indeterminate state of a check box: set by the app or by a click with tristate, cleared by a click and by
// setting checked; listeners see the final state (#254)
unittest {
    import dlangui.widgets.styles : useTestTheme;
    auto _ = useTestTheme();
    auto box = new CheckBox("box", "Box"d);
    scope(exit) destroy(box);
    string[] events;
    box.checkChange = delegate(Widget w, bool checked) {
        import std.format : format;
        events ~= format("checked=%s ind=%s", checked, (cast(CheckBox)w).indeterminate);
        return true;
    };
    box.indeterminateChange = delegate(Widget w, bool indeterminate) {
        import std.format : format;
        events ~= format("ind=%s checked=%s", indeterminate, w.checked);
        return true;
    };
    assert(!box.indeterminate && !box.checked && !box.tristate);
    box.indeterminate = true;
    assert(box.indeterminate && (box.state & State.Indeterminate) && !box.checked);
    assert(events == ["ind=true checked=false"]);
    // a click checks it
    events = null;
    box.handleClick();
    assert(box.checked && !box.indeterminate);
    assert(events == ["checked=true ind=false", "ind=false checked=true"]);
    // without tristate, clicks only toggle checked
    events = null;
    box.handleClick();
    box.handleClick();
    assert(box.checked && !box.indeterminate && events == ["checked=false ind=false", "checked=true ind=false"]);
    // setting indeterminate unchecks the box, setting checked clears indeterminate
    events = null;
    box.indeterminate = true;
    assert(!box.checked && box.indeterminate && events == ["checked=false ind=true", "ind=true checked=false"]);
    events = null;
    box.checked = true;
    assert(box.checked && !box.indeterminate && events == ["checked=true ind=false", "ind=false checked=true"]);
    // tristate: unchecked -> indeterminate -> checked -> unchecked
    assert(box.setBoolProperty("tristate", true) && box.tristate);
    box.checked = false;
    bool[2][] seen;
    foreach (i; 0 .. 4) {
        box.handleClick();
        seen ~= [box.indeterminate, box.checked];
    }
    assert(seen == [[true, false], [false, true], [false, false], [true, false]]);
    // DML
    assert(box.setBoolProperty("indeterminate", false) && !box.indeterminate);
    // a check change listener that sets indeterminate again: the last indeterminate change reported is the final one
    box.indeterminate = true;
    box.checkChange = delegate(Widget w, bool checked) {
        if (checked)
            (cast(CheckBox)w).indeterminate = true;
        return true;
    };
    bool[] reported;
    box.indeterminateChange = delegate(Widget w, bool indeterminate) {
        reported ~= indeterminate;
        return true;
    };
    box.handleClick();
    assert(box.indeterminate && !box.checked && reported == [true]);
    // ... and back: each change reported once
    bool once;
    box.checkChange = delegate(Widget w, bool checked) {
        auto b = cast(CheckBox)w;
        if (checked && !once) {
            once = true;
            b.indeterminate = true;
            b.checked = true;
        }
        return true;
    };
    reported = null;
    box.handleClick();
    assert(box.checked && !box.indeterminate && reported == [true, false]);
}

/// radio button
class RadioButton : ImageTextButton {
    this(string ID = null, string textResourceId = null) {
        super(ID, "btn_radio", textResourceId);
    }
    this(string ID, dstring labelText) {
        super(ID, "btn_radio", labelText);
    }
    override protected void initialize(string drawableId, UIString caption) {
        super.initialize(drawableId, caption);
        styleId = STYLE_RADIOBUTTON;
        if (_icon)
            _icon.styleId = STYLE_RADIOBUTTON_IMAGE;
        if (_label)
            _label.styleId = STYLE_RADIOBUTTON_LABEL;
        checkable = true;
    }

    private bool blockUnchecking = false;

    void uncheckSiblings() {
        Widget p = parent;
        if (!p)
            return;
        for (int i = 0; i < p.childCount; i++) {
            Widget child = p.child(i);
            if (child is this)
                continue;
            RadioButton rb = cast(RadioButton)child;
            if (rb) {
                rb.blockUnchecking = true;
                scope(exit) rb.blockUnchecking = false;
                rb.checked = false;
            }
        }
    }

    // called to process click and notify listeners
    override protected bool handleClick() {
        uncheckSiblings();
        checked = true;

        return super.handleClick();
    }

    override protected void handleCheckChange(bool checked) {
        if (!blockUnchecking)
            uncheckSiblings();
        invalidate();
        checkChange(this, checked);
    }

}

/// Text only button
class Button : Widget {
    protected UIString _text;
    override @property dstring text() const { return _text; }
    override @property Widget text(dstring s) { _text = s; requestLayout(); return this; }
    override @property Widget text(UIString s) { _text = s; requestLayout(); return this; }
    @property Widget textResource(string s) { _text = s; requestLayout(); return this; }
    /// empty parameter list constructor - for usage by factory
    this() {
        super(null);
        initialize(UIString());
    }

    private void initialize(UIString label) {
        styleId = STYLE_BUTTON;
        _text = label;
        clickable = true;
        focusable = true;
        trackHover = true;
    }

    /// create with ID parameter
    this(string ID) {
        super(ID);
        initialize(UIString());
    }
    this(string ID, UIString label) {
        super(ID);
        initialize(label);
    }
    this(string ID, dstring label) {
        super(ID);
        initialize(UIString.fromRaw(label));
    }
    this(string ID, string labelResourceId) {
        super(ID);
        initialize(UIString.fromId(labelResourceId));
    }
    /// constructor from action
    this(const Action a) {
        this("button-action" ~ to!string(a.id), a.labelValue);
        action = a;
    }

    override void measure(int parentWidth, int parentHeight) {
        FontRef font = font();
        Point sz = font.textSize(text);
        measuredContent(parentWidth, parentHeight, sz.x, sz.y);
    }

    override void onDraw(DrawBuf buf) {
        if (visibility != Visibility.Visible)
            return;
        super.onDraw(buf);
        Rect rc = _pos;
        applyMargins(rc);
        //buf.fillRect(_pos, backgroundColor);
        applyPadding(rc);
        auto _ = ClipRectSaver(buf, rc, alpha);
        FontRef font = font();
        Point sz = font.textSize(text);
        applyTextAlign(rc, sz, font.get);
        font.drawText(buf, rc.left, rc.top, text, textColor, 4, 0, textFlags);
    }

}


/// interface - slot for onClick
interface OnDrawHandler {
    void doDraw(CanvasWidget canvas, DrawBuf buf, Rect rc);
}

/// canvas widget - draw on it either by overriding of doDraw() or by assigning of onDrawListener
class CanvasWidget : Widget {

    Listener!OnDrawHandler onDrawListener;

    this(string ID = null) {
        super(ID);
    }

    override void measure(int parentWidth, int parentHeight) {
        measuredContent(parentWidth, parentHeight, 0, 0);
    }

    void doDraw(DrawBuf buf, Rect rc) {
        if (onDrawListener.assigned)
            onDrawListener(this, buf, rc);
    }

    override void onDraw(DrawBuf buf) {
        if (visibility != Visibility.Visible)
            return;
        super.onDraw(buf);
        Rect rc = _pos;
        applyMargins(rc);
        auto _ = ClipRectSaver(buf, rc, alpha);
        applyPadding(rc);
        doDraw(buf, rc);
    }
}

//import dlangui.widgets.metadata;
//mixin(registerWidgets!(Widget, TextWidget, MultilineTextWidget, Button, ImageWidget, ImageButton, ImageCheckButton, ImageTextButton, RadioButton, CheckBox, ScrollBar, HSpacer, VSpacer, CanvasWidget)());

// a text with maxWidth wraps within it, margins and padding included, as message boxes use it (#1461)
unittest {
    import dlangui.graphics.fonts : FontFamily, FontManager;
    import dlangui.widgets.tree : TreeTestFonts;
    // 10 pixels per character
    static class WideFont : TreeTestFonts.TestFont {
        override int measureText(const dchar[] text, ref int[] widths, int maxWidth = MAX_WIDTH_UNSPECIFIED,
                int tabSize = 4, int tabOffset = 0, uint textFlags = 0) {
            widths.length = text.length;
            foreach (i, ref w; widths)
                w = 10 * (cast(int)i + 1);
            return cast(int)text.length;
        }
    }
    static class WideFontManager : TreeTestFonts.TestFontManager {
        override ref FontRef getFont(int size, int weight, bool italic, FontFamily family, string face) {
            return _fonts.length ? _fonts.get(0) : _fonts.add(new WideFont);
        }
    }
    if (FontManager.instance !is null)
        return; // the test needs its own font manager
    FontManager.instance = new WideFontManager;
    scope(exit) FontManager.instance = null;
    auto _ = useTestTheme();
    static Point measured(dstring text, int maxWidth) {
        auto msg = new MultilineTextWidget("msg", text);
        scope(exit) destroy(msg);
        msg.maxLines(0).margins(Rect(7, 7, 7, 7)).padding(Rect(3, 3, 3, 3)).maxWidth(maxWidth);
        msg.measure(SIZE_UNSPECIFIED, SIZE_UNSPECIFIED);
        return Point(msg.measuredWidth, msg.measuredHeight);
    }
    enum text = "twenty characters ab"d; // 200 pixels, 220 with margins and padding
    assert(measured(text, 220) == Point(220, 14 + 20)); // it fits
    assert(measured(text, 219) == Point(170 + 20, 2 * 14 + 20)); // "twenty characters", "ab"
    assert(measured("twenty\ncharacters"d, 220) == Point(100 + 20, 2 * 14 + 20));
    // two lines of 300 pixels in 309, but three if drawn in 300: the short word stands alone there
    dstring longWord = "shortword xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"d;
    assert(longWord.length == 60);
    assert(measured(longWord, 309 + 20) == Point(309 + 20, 2 * 14 + 20));
}
