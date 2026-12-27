// Written in the D programming language.

/**
This module contains declaration of themes and styles implementation.

Style - style container
Theme - parent for all styles


Synopsis:

----
import dlangui.widgets.styles;
----

Recent changes:
     Dimensions like fontSize, padding, margins, min/max width and height can be specified in points, e.g. minWidth = "3pt" margins="1pt,2pt,1pt,2pt"
     % for font size, based on parent font size, e.g. fontSize="120.5%" means parentStyle.fontSize * 120.5 / 100.0;

Copyright: Vadim Lopatin, 2014
License:   Boost License 1.0
Authors:   Vadim Lopatin, coolreader.org@gmail.com
*/
module dlangui.widgets.styles;

import dlangui.core.config;

import arsd.dom;
import std.string : strip; // arsd.dom (since 12.0) has its own `strip`
import std.string;
import std.algorithm;

import dlangui.core.types;
import dlangui.graphics.colors;
import dlangui.graphics.fonts;
import dlangui.graphics.drawbuf;
import dlangui.graphics.resources;

// Standard style constants
// Themes should define all of these styles in order to support all controls
/// standard style id for TextWidget
immutable string STYLE_TEXT = "TEXT";
/// standard style id for MultilineTextWidget
immutable string STYLE_MULTILINE_TEXT = "MULTILINE_TEXT";
/// standard style id for Button
immutable string STYLE_BUTTON = "BUTTON";
/// standard style id for Button label
immutable string STYLE_BUTTON_LABEL = "BUTTON_LABEL";
/// standard style id for Button image
immutable string STYLE_BUTTON_IMAGE = "BUTTON_IMAGE";
/// style id for transparent Button
immutable string STYLE_BUTTON_TRANSPARENT = "BUTTON_TRANSPARENT";
/// smaller button: the button images with less padding inside the frame (`btn_background_small`), smaller margins
/// (#728). The older `btn_default_small*` drawables are a different look; their "default" is the legacy Android name of
/// the standard button, not the default button state `State.Default`.
immutable string STYLE_BUTTON_SMALL = "BUTTON_SMALL";
/// smaller transparent button (`btn_background_small_transparent`) (#728)
immutable string STYLE_BUTTON_SMALL_TRANSPARENT = "BUTTON_SMALL_TRANSPARENT";
/// style id for Button w/o margins
immutable string STYLE_BUTTON_NOMARGINS = "BUTTON_NOMARGINS";
/// standard style id for Switch
immutable string STYLE_SWITCH = "SWITCH";
/// standard style id for CheckBox
immutable string STYLE_CHECKBOX = "CHECKBOX";
/// standard style id for CheckBox image
immutable string STYLE_CHECKBOX_IMAGE = "CHECKBOX_IMAGE";
/// standard style id for CheckBox label
immutable string STYLE_CHECKBOX_LABEL = "CHECKBOX_LABEL";
/// standard style id for RadioButton
immutable string STYLE_RADIOBUTTON = "RADIOBUTTON";
/// standard style id for RadioButton image
immutable string STYLE_RADIOBUTTON_IMAGE = "RADIOBUTTON_IMAGE";
/// standard style id for RadioButton label
immutable string STYLE_RADIOBUTTON_LABEL = "RADIOBUTTON_LABEL";
/// standard style id for HSpacer
immutable string STYLE_HSPACER = "HSPACER";
/// standard style id for VSpacer
immutable string STYLE_VSPACER = "VSPACER";
/// standard style id for ScrollBar
immutable string STYLE_SCROLLBAR = "SCROLLBAR";
/// standard style id for SliderWidget
immutable string STYLE_SLIDER = "SLIDER";
/// standard style id for ScrollBar button
immutable string STYLE_SCROLLBAR_BUTTON = "SCROLLBAR_BUTTON";
/// standard style id for ScrollBar button
immutable string STYLE_SCROLLBAR_BUTTON_TRANSPARENT = "SCROLLBAR_BUTTON_TRANSPARENT";
/// standard style id for ScrollBar page control
immutable string STYLE_PAGE_SCROLL = "PAGE_SCROLL";
/// standard style id for SliderWidget page control: a background image is drawn over the whole track, clipped to the page area
immutable string STYLE_SLIDER_PAGE_SCROLL = "SLIDER_PAGE_SCROLL";
/// standard style id for TabWidget
immutable string STYLE_TAB_WIDGET = "TAB_WIDGET";
/// standard style id for Tab with Up alignment
immutable string STYLE_TAB_UP = "TAB_UP";
/// standard style id for button of Tab with Up alignment
immutable string STYLE_TAB_UP_BUTTON = "TAB_UP_BUTTON";
/// standard style id for tab control when tabs are located below the content
immutable string STYLE_TAB_DOWN = "TAB_DOWN";
/// standard style id for button of tab control when tabs are located below the content
immutable string STYLE_TAB_DOWN_BUTTON = "TAB_DOWN_BUTTON";
/// standard style id for button of Tab with Up alignment
immutable string STYLE_TAB_UP_BUTTON_TEXT = "TAB_UP_BUTTON_TEXT";
/// standard style id for TabHost
immutable string STYLE_TAB_HOST = "TAB_HOST";
/// standard style id for PopupMenu
immutable string STYLE_POPUP_MENU = "POPUP_MENU";
/// standard style id for menu item
immutable string STYLE_MENU_ITEM = "MENU_ITEM";
/// menu separator item (#1018)
immutable string STYLE_MENU_SEPARATOR = "MENU_SEPARATOR";
/// standard style id for menu item label
immutable string STYLE_MENU_LABEL = "MENU_LABEL";
/// standard style id for menu item icon
immutable string STYLE_MENU_ICON = "MENU_ICON";
/// standard style id for menu item accelerators label
immutable string STYLE_MENU_ACCEL = "MENU_ACCEL";
/// standard style id for main menu item
immutable string STYLE_MAIN_MENU_ITEM = "MAIN_MENU_ITEM";
/// standard style id for main menu item label
immutable string STYLE_MAIN_MENU_LABEL = "MAIN_MENU_LABEL";
/// standard style id for main menu
immutable string STYLE_MAIN_MENU = "MAIN_MENU";
/// standard style id for list items
immutable string STYLE_LIST_ITEM = "LIST_ITEM";
/// standard style id for EditLine
immutable string STYLE_EDIT_LINE = "EDIT_LINE";
/// standard style id for EditBox
immutable string STYLE_EDIT_BOX = "EDIT_BOX";
/// standard style id for LogWidget
immutable string STYLE_LOG_WIDGET = "LOG_WIDGET";
/// standard style id for lists
immutable string STYLE_LIST_BOX = "LIST_BOX";
/// standard style id for StringGrid
immutable string STYLE_STRING_GRID = "STRING_GRID";
/// standard style id for FileDialog StringGrid
immutable string STYLE_FILE_DIALOG_GRID = "FILE_DIALOG_GRID";
/// standard style id for background similar to transparent button
immutable string STYLE_TRANSPARENT_BUTTON_BACKGROUND = "TRANSPARENT_BUTTON_BACKGROUND";
/// standard style id for GroupBox
immutable string STYLE_GROUP_BOX = "GROUP_BOX";
/// standard style id for GroupBox caption
immutable string STYLE_GROUP_BOX_CAPTION = "GROUP_BOX_CAPTION";
/// standard style id for ProgressBarWidget caption
immutable string STYLE_PROGRESS_BAR = "PROGRESS_BAR";

/// standard style id for tree item
immutable string STYLE_TREE_ITEM = "TREE_ITEM";
/// standard style id for tree item body (icon + label)
immutable string STYLE_TREE_ITEM_BODY = "TREE_ITEM_BODY";
/// standard style id for tree item label
immutable string STYLE_TREE_ITEM_LABEL = "TREE_ITEM_LABEL";
/// standard style id for tree item icon
immutable string STYLE_TREE_ITEM_ICON = "TREE_ITEM_ICON";
/// standard style id for tree item expand icon
immutable string STYLE_TREE_ITEM_EXPAND_ICON = "TREE_ITEM_EXPAND_ICON";
/// standard style id for combo box
immutable string STYLE_COMBO_BOX = "COMBO_BOX";
/// standard style id for combo box button
immutable string STYLE_COMBO_BOX_BUTTON = "COMBO_BOX_BUTTON";
/// standard style id for combo box body (current item)
immutable string STYLE_COMBO_BOX_BODY = "COMBO_BOX_BODY";
/// standard style id for app frame status line
immutable string STYLE_STATUS_LINE = "STATUS_LINE";

/// standard style id for dock host
immutable string STYLE_DOCK_HOST = "DOCK_HOST";
/// standard style id for dock host body
immutable string STYLE_DOCK_HOST_BODY = "DOCK_HOST_BODY";
/// standard style id for dock window caption
immutable string STYLE_DOCK_WINDOW_CAPTION = "DOCK_WINDOW_CAPTION";
/// standard style id for dock window
immutable string STYLE_DOCK_WINDOW = "DOCK_WINDOW";
/// standard style id for dock window caption label
immutable string STYLE_DOCK_WINDOW_CAPTION_LABEL = "DOCK_WINDOW_CAPTION_LABEL";
/// standard style id for dock window body
immutable string STYLE_DOCK_WINDOW_BODY = "DOCK_WINDOW_BODY";
/// standard style id for toolbar separator
immutable string STYLE_FLOATING_WINDOW = "FLOATING_WINDOW";

/// standard style id for tab control in dock frame
immutable string STYLE_TAB_UP_DARK = "TAB_UP_DARK";
/// standard style id for tab control tab button in dock frame
immutable string STYLE_TAB_UP_BUTTON_DARK = "TAB_UP_BUTTON_DARK";
/// standard style id for tab control tab button text in dock frame
immutable string STYLE_TAB_UP_BUTTON_DARK_TEXT = "TAB_UP_BUTTON_DARK_TEXT";
/// standard style id for tab control in dock frame
immutable string STYLE_TAB_DOWN_DARK = "TAB_DOWN_DARK";
/// standard style id for tab control tab button in dock frame
immutable string STYLE_TAB_DOWN_BUTTON_DARK = "TAB_DOWN_BUTTON_DARK";
/// standard style id for tab control tab button text in dock frame
immutable string STYLE_TAB_DOWN_BUTTON_DARK_TEXT = "TAB_DOWN_BUTTON_DARK_TEXT";

/// standard style id for tooltip popup
immutable string STYLE_TOOLTIP = "TOOLTIP";
/// SimpleBarChart, with custom colors chart_background_color, chart_axis_color, chart_segment_tag_color (#1018)
immutable string STYLE_SIMPLE_BAR_CHART = "SIMPLE_BAR_CHART";
/// standard style id for EditBox message bars (EditorMessageBar), one per message kind
immutable string STYLE_EDIT_MESSAGE_BAR_INFO = "EDIT_MESSAGE_BAR_INFO";
/// ditto
immutable string STYLE_EDIT_MESSAGE_BAR_WARNING = "EDIT_MESSAGE_BAR_WARNING";
/// ditto
immutable string STYLE_EDIT_MESSAGE_BAR_ERROR = "EDIT_MESSAGE_BAR_ERROR";
/// standard style id for the icon of EditorMessageBar
immutable string STYLE_EDIT_MESSAGE_BAR_ICON = "EDIT_MESSAGE_BAR_ICON";
/// standard style id for the text of EditorMessageBar
immutable string STYLE_EDIT_MESSAGE_BAR_TEXT = "EDIT_MESSAGE_BAR_TEXT";
/// standard style id for the buttons of EditorMessageBar
immutable string STYLE_EDIT_MESSAGE_BAR_BUTTON = "EDIT_MESSAGE_BAR_BUTTON";


/// standard style id for toolbars layout
immutable string STYLE_TOOLBAR_HOST = "TOOLBAR_HOST";
/// standard style id for toolbars
immutable string STYLE_TOOLBAR = "TOOLBAR";
/// standard style id for toolbar button
immutable string STYLE_TOOLBAR_BUTTON = "TOOLBAR_BUTTON";
/// standard style id for toolbar control, e.g. combobox
immutable string STYLE_TOOLBAR_CONTROL = "TOOLBAR_CONTROL";
/// standard style id for the text of a combobox in a toolbar (no vertical padding: lower toolbars)
immutable string STYLE_TOOLBAR_COMBO_BOX_BODY = "TOOLBAR_COMBO_BOX_BODY";
/// standard style id for toolbar separator
immutable string STYLE_TOOLBAR_SEPARATOR = "TOOLBAR_SEPARATOR";

/// standard style id for settings dialog tree
immutable string STYLE_SETTINGS_TREE = "SETTINGS_TREE";
/// standard style id for settings dialog content pages frame
immutable string STYLE_SETTINGS_PAGES = "SETTINGS_PAGES";
/// standard style id for settings dialog page title
immutable string STYLE_SETTINGS_PAGE_TITLE = "SETTINGS_PAGE_TITLE";

/// window background color resource id
immutable string STYLE_COLOR_WINDOW_BACKGROUND = "window_background";
/// dialog background color resource id
immutable string STYLE_COLOR_DIALOG_BACKGROUND = "dialog_background";

/// window background color for a theme without STYLE_COLOR_WINDOW_BACKGROUND: as in the standard theme (#1138)
enum uint DEFAULT_WINDOW_BACKGROUND_COLOR = WIDGET_STYLE_CONSOLE ? 0x000000 : 0xFFFFFF;
/// dialog background color for a theme without STYLE_COLOR_DIALOG_BACKGROUND: as in the standard theme (#1138)
enum uint DEFAULT_DIALOG_BACKGROUND_COLOR = WIDGET_STYLE_CONSOLE ? 0x000000 : 0xEEEEEE;



// Other style constants

/// unspecified align - to take parent's value instead
enum ubyte ALIGN_UNSPECIFIED = 0;
/// unspecified font size constant - to take parent style property value
enum ushort FONT_SIZE_UNSPECIFIED = 0xFFFF;
/// unspecified font weight constant - to take parent style property value
enum ushort FONT_WEIGHT_UNSPECIFIED = 0x0000;
/// unspecified font style constant - to take parent style property value
enum ubyte FONT_STYLE_UNSPECIFIED = 0xFF;
/// normal font style constant
enum ubyte FONT_STYLE_NORMAL = 0x00;
/// italic font style constant
enum ubyte FONT_STYLE_ITALIC = 0x01;
/// use text flags from parent style
enum uint TEXT_FLAGS_UNSPECIFIED = uint.max;
/// use text flags from parent widget
enum uint TEXT_FLAGS_USE_PARENT = uint.max - 1;
/// ellipsize is not set in style, use parent's
enum ubyte ELLIPSIZE_UNSPECIFIED = 0xFF;
/// to take layout weight from parent
enum int WEIGHT_UNSPECIFIED = -1;

/// Align option bit constants
enum Align : ubyte {
    /// alignment is not specified
    Unspecified = ALIGN_UNSPECIFIED,
    /// horizontally align to the left of box
    Left = 1,
    /// horizontally align to the right of box
    Right = 2,
    /// horizontally align to the center of box
    HCenter = 1 | 2,
    /// vertically align to the top of box
    Top = 4,
    /// vertically align to the bottom of box
    Bottom = 8,
    /// vertically align to the center of box
    VCenter = 4 | 8,
    /// align to the center of box (VCenter | HCenter)
    Center = VCenter | HCenter,
    /// align to the top left corner of box (Left | Top)
    TopLeft = Left | Top,
}

/// text drawing flag bits
enum TextFlag : uint {
    /// text contains hot key prefixed with & char (e.g. "&File")
    HotKeys = 1,
    /// underline hot key when drawing
    UnderlineHotKeys = 2,
    /// underline hot key when drawing
    UnderlineHotKeysWhenAltPressed = 4,
    /// underline text when drawing
    Underline = 8,
    /// strikethrough text when drawing
    StrikeThrough = 16 // TODO:
}

struct DrawableAttributeList {
    DrawableAttribute[string] _customDrawables;
    ~this() {
        if (inGCFinalizer()) return; // finalized by the GC: a leak, touch nothing (#975)
        clear();
    }
    void clear() {
        foreach(key, ref value; _customDrawables) {
            if (value) {
                destroy(value);
                value = null;
            }
        }
        destroy(_customDrawables);
        _customDrawables = null;
    }
    bool hasKey(string key) const {
        return (key in _customDrawables) !is null;
    }
    ref DrawableRef drawable(string id) const {
        return _customDrawables[id].drawable;
    }
    /// get custom drawable attribute
    string drawableId(string id) const {
        return _customDrawables[id].drawableId;
    }
    void set(string id, string resourceId) {
        if (id in _customDrawables) {
            _customDrawables[id].drawableId = resourceId;
        } else {
            _customDrawables[id] = new DrawableAttribute(id, resourceId);
        }
    }
    void copyFrom(ref DrawableAttributeList v) {
        clear();
        foreach(key, value; v._customDrawables) {
            set(key, value.drawableId);
        }
    }
    void onThemeChanged() {
        foreach(key, ref value; _customDrawables) {
            if (value) {
                value.onThemeChanged();
            }
        }
    }
}

/// style properties
class Style {
protected:
    string _id;
    Theme _theme;
    Style _parentStyle;
    string _parentId;
    uint _stateMask;
    uint _stateValue;
    ubyte _align = Align.TopLeft;
    ubyte _fontStyle = FONT_STYLE_UNSPECIFIED;
    FontFamily _fontFamily = FontFamily.Unspecified;
    ushort _fontWeight = FONT_WEIGHT_UNSPECIFIED;
    int _fontSize = FONT_SIZE_UNSPECIFIED;
    uint _backgroundColor = COLOR_UNSPECIFIED;
    uint _textColor = COLOR_UNSPECIFIED;
    uint _textFlags = 0;
    uint _alpha;
    string _fontFace;
    string _backgroundImageId;
    string _boxShadow;
    string _border;
    Rect _padding;
    Rect _margins;
    int _minWidth = SIZE_UNSPECIFIED;
    int _maxWidth = SIZE_UNSPECIFIED;
    int _minHeight = SIZE_UNSPECIFIED;
    int _maxHeight = SIZE_UNSPECIFIED;
    int _layoutWidth = SIZE_UNSPECIFIED;
    int _layoutHeight = SIZE_UNSPECIFIED;
    int _layoutWeight = WEIGHT_UNSPECIFIED;
    int _maxLines = SIZE_UNSPECIFIED;
    ubyte _ellipsize = ELLIPSIZE_UNSPECIFIED;

    uint[] _focusRectColors;

    Style[] _substates;
    Style[] _children;
    // state styles forState() chooses from: own state substyles merged over the parent's (#848)
    Style[] _mergedStates;
    // value of _statesRevision when _mergedStates was built
    size_t _mergedRevision;
    // changed when a state substyle, or the parent of a style, may have changed: merged states are built again
    static __gshared size_t _statesRevision = 1;

    DrawableAttributeList _customDrawables;
    uint[string] _customColors;
    uint[string] _customLength;

    FontRef _font;
    DrawableRef _backgroundDrawable;
    // value of _backgroundRevision when _backgroundDrawable was built
    size_t _backgroundDrawableRevision;
    // changed when a background property of a theme style changed: backgrounds cached by the styles that inherit
    // it (derived styles, widget own styles, their state styles) are built again (#1003)
    static __gshared size_t _backgroundRevision = 1;

public:
    void onThemeChanged() {
        _font.clear();
        _backgroundDrawable.clear();
        foreach(s; _substates)
            s.onThemeChanged();
        foreach(s; _mergedStates)
            s.onThemeChanged();
        foreach(s; _children)
            s.onThemeChanged();
        _customDrawables.onThemeChanged();
    }

    @property const(Theme) theme() const {
        if (_theme !is null)
            return _theme;
        return currentTheme;
    }

    @property Theme theme() {
        if (_theme !is null)
            return _theme;
        return currentTheme;
    }

    @property string id() const { return _id; }
    @property Style id(string id) {
        this._id = id;
        return this;
    }

    /// access to parent style for this style
    @property const(Style) parentStyle() const {
        if (_parentStyle !is null)
            return _parentStyle;
        if (_parentId !is null && currentTheme !is null)
            return currentTheme.get(_parentId);
        return currentTheme;
    }

    /// access to parent style for this style
    @property Style parentStyle() {
        if (_parentStyle !is null)
            return _parentStyle;
        if (_parentId !is null && currentTheme !is null)
            return currentTheme.get(_parentId);
        return currentTheme;
    }

    @property string parentStyleId() {
        return _parentId;
    }

    @property Style parentStyleId(string id) {
        if (_parentId != id) {
            // merged states of this style change; nothing derives from a style without id (a widget's own style),
            // other styles and own styles may derive from a theme style
            if (_id is null && !_children.length)
                _mergedRevision = 0;
            else
                _statesRevision++;
        }
        _parentId = id;
        if (_parentStyle)
            if (currentTheme) {
                _parentStyle = currentTheme.get(_parentId);
            }
        return this;
    }

    @property ref DrawableRef backgroundDrawable() const {
        Style self = cast(Style)this;
        if (!self._backgroundDrawable.isNull && self._backgroundDrawableRevision == _backgroundRevision)
            return self._backgroundDrawable;
        self._backgroundDrawable.clear();
        self._backgroundDrawableRevision = _backgroundRevision;
        string image = backgroundImageId;
        uint color = backgroundColor;
        string borders = border;
        string shadows = boxShadow;
        if (borders !is null || shadows !is null) {
            (cast(Style)this)._backgroundDrawable = new CombinedDrawable(color, image, borders, shadows);
        } else if (image !is null) {
            (cast(Style)this)._backgroundDrawable = drawableCache.get(image);
        } else {
            (cast(Style)this)._backgroundDrawable = isFullyTransparentColor(color) ? new EmptyDrawable() : new SolidFillDrawable(color);
        }
        return (cast(Style)this)._backgroundDrawable;
    }

    /// get custom drawable attribute
    ref DrawableRef customDrawable(string id) const {
        if (_customDrawables.hasKey(id))
            return _customDrawables.drawable(id);
        return parentStyle ? parentStyle.customDrawable(id) : currentTheme.customDrawable(id);
    }

    /// get custom drawable attribute
    string customDrawableId(string id) const {
        if (_customDrawables.hasKey(id))
            return _customDrawables.drawableId(id);
        return parentStyle ? parentStyle.customDrawableId(id) : currentTheme.customDrawableId(id);
    }

    /// sets custom drawable attribute for style
    Style setCustomDrawable(string id, string resourceId) {
        _customDrawables.set(id, resourceId);
        stateChanged();
        return this;
    }

    /// get custom color attribute
    uint customColor(string id, uint defColor = COLOR_TRANSPARENT) const {
        if (id in _customColors)
            return _customColors[id];
        return parentStyle ? parentStyle.customColor(id, defColor) : currentTheme.customColor(id, defColor);
    }

    /// sets custom color attribute for style
    Style setCustomColor(string id, uint color) {
        _customColors[id] = color;
        stateChanged();
        return this;
    }

    /// get custom length attribute
    uint customLength(string id, uint defLength = 0) const {
        if (id in _customLength)
            return toPixels(_customLength[id]); // the value may be in points (#795)
        return parentStyle ? parentStyle.customLength(id, defLength) : currentTheme.customLength(id, defLength);
    }

    /// sets custom length attribute for style
    Style setCustomLength(string id, uint value) {
        _customLength[id] = value;
        stateChanged();
        return this;
    }

    void clearCachedObjects() {
        onThemeChanged();
    }

    //===================================================
    // font properties

    @property ref FontRef font() const {
        if (!(cast(Style)this)._font.isNull)
            return (cast(Style)this)._font;
        string face = fontFace;
        int size = fontSize;
        ushort weight = fontWeight;
        bool italic = fontItalic;
        FontFamily family = fontFamily;
        (cast(Style)this)._font = FontManager.instance.getFont(size, weight, italic, family, face);
        return (cast(Style)this)._font;
    }

    /// font size
    @property FontFamily fontFamily() const {
        if (_fontFamily != FontFamily.Unspecified)
            return _fontFamily;
        else
            return parentStyle.fontFamily;
    }

    /// font size
    @property string fontFace() const {
        if (_fontFace !is null)
            return _fontFace;
        else
            return parentStyle.fontFace;
    }

    /// font style - italic
    @property bool fontItalic() const {
        if (_fontStyle != FONT_STYLE_UNSPECIFIED)
            return _fontStyle == FONT_STYLE_ITALIC;
        else
            return parentStyle.fontItalic;
    }

    /// font weight
    @property ushort fontWeight() const {
        if (_fontWeight != FONT_WEIGHT_UNSPECIFIED)
            return _fontWeight;
        else
            return parentStyle.fontWeight;
    }

    /// font size
    @property int fontSize() const {
        if (_fontSize != FONT_SIZE_UNSPECIFIED) {
            if (_fontSize & SIZE_IN_PERCENTS_FLAG)
                return parentStyle.fontSize * (_fontSize ^ SIZE_IN_PERCENTS_FLAG) / 10000;
            return fontSizeToPixels(_fontSize); // points rounded like Windows applications do (#869)
        } else
            return parentStyle.fontSize;
    }

    /// box shadow
    @property string boxShadow() const {
        if (_boxShadow !is null)
            return _boxShadow;
        else {
            return parentStyle.boxShadow;
        }
    }

    /// border
    @property string border() const {
        if (_border !is null)
            return _border;
        else {
            return parentStyle.border;
        }
    }

    //===================================================
    // layout parameters: margins / padding

    /// padding
    @property const(Rect) padding() const {
        if (_stateMask || _padding.left == SIZE_UNSPECIFIED)
            return parentStyle.padding;
        return toPixels(_padding);
    }

    /// margins
    @property const(Rect) margins() const {
        if (_stateMask || _margins.left == SIZE_UNSPECIFIED)
            return parentStyle.margins;
        return toPixels(_margins);
    }

    /// alpha (0=opaque .. 255=transparent)
    @property uint alpha() const {
        if (_alpha != COLOR_UNSPECIFIED)
            return _alpha;
        else
            return parentStyle.alpha;
    }

    /// text color
    @property uint textColor() const {
        if (_textColor != COLOR_UNSPECIFIED)
            return _textColor;
        else
            return parentStyle.textColor;
    }

    /// text color
    @property int maxLines() const {
        if (_maxLines != SIZE_UNSPECIFIED)
            return _maxLines;
        else
            return parentStyle.maxLines;
    }

    /// where to truncate text which doesn't fit, with an ellipsis
    @property TextEllipsis ellipsize() const {
        if (_ellipsize != ELLIPSIZE_UNSPECIFIED)
            return cast(TextEllipsis)_ellipsize;
        else
            return parentStyle.ellipsize;
    }

    /// text flags
    @property uint textFlags() const {
        if (_textFlags != TEXT_FLAGS_UNSPECIFIED)
            return _textFlags;
        else
            return parentStyle.textFlags;
    }

    //===================================================
    // background

    /// background color
    @property uint backgroundColor() const {
        if (_backgroundColor != COLOR_UNSPECIFIED)
            return _backgroundColor;
        else
            return parentStyle.backgroundColor;
    }

    /// background image id
    @property string backgroundImageId() const {
        if (_backgroundImageId == COLOR_DRAWABLE)
            return null;
        else if (_backgroundImageId !is null)
            return _backgroundImageId;
        else
            return parentStyle.backgroundImageId;
    }

    //===================================================
    // size restrictions

    /// minimal width constraint, 0 if limit is not set
    @property uint minWidth() const {
        if (_minWidth != SIZE_UNSPECIFIED)
            return toPixels(_minWidth);
        else
            return parentStyle.minWidth;
    }
    /// max width constraint, returns SIZE_UNSPECIFIED if limit is not set
    @property uint maxWidth() const {
        if (_maxWidth != SIZE_UNSPECIFIED)
            return toPixels(_maxWidth);
        else
            return parentStyle.maxWidth;
    }
    /// minimal height constraint, 0 if limit is not set
    @property uint minHeight() const {
        if (_minHeight != SIZE_UNSPECIFIED)
            return toPixels(_minHeight);
        else
            return parentStyle.minHeight;
    }
    /// max height constraint, SIZE_UNSPECIFIED if limit is not set
    @property uint maxHeight() const {
        if (_maxHeight != SIZE_UNSPECIFIED)
            return toPixels(_maxHeight);
        else
            return parentStyle.maxHeight;
    }
    /// set min width constraint
    @property Style minWidth(int value) {
        _minWidth = value;
        stateChanged();
        return this;
    }
    /// set max width constraint
    @property Style maxWidth(int value) {
        _maxWidth = value;
        stateChanged();
        return this;
    }
    /// set min height constraint
    @property Style minHeight(int value) {
        _minHeight = value;
        stateChanged();
        return this;
    }
    /// set max height constraint
    @property Style maxHeight(int value) {
        _maxHeight = value;
        stateChanged();
        return this;
    }


    /// layout width parameter
    @property uint layoutWidth() const {
        if (_layoutWidth != SIZE_UNSPECIFIED)
            return _layoutWidth;
        else
            return parentStyle.layoutWidth;
    }

    /// layout height parameter
    @property uint layoutHeight() const {
        if (_layoutHeight != SIZE_UNSPECIFIED)
            return _layoutHeight;
        else
            return parentStyle.layoutHeight;
    }

    /// layout weight parameter
    @property uint layoutWeight() const {
        if (_layoutWeight != WEIGHT_UNSPECIFIED)
            return _layoutWeight;
        else
            return parentStyle.layoutWeight;
    }

    /// set layout height
    @property Style layoutHeight(int value) {
        _layoutHeight = value;
        stateChanged();
        return this;
    }
    /// set layout width
    @property Style layoutWidth(int value) {
        _layoutWidth = value;
        stateChanged();
        return this;
    }
    /// set layout weight
    @property Style layoutWeight(int value) {
        _layoutWeight = value;
        stateChanged();
        return this;
    }

    //===================================================
    // alignment

    /// get full alignment (both vertical and horizontal)
    @property ubyte alignment() const {
        if (_align != Align.Unspecified)
            return _align;
        else
            return parentStyle.alignment;
    }
    /// vertical alignment: Top / VCenter / Bottom
    @property ubyte valign() const { return alignment & Align.VCenter; }
    /// horizontal alignment: Left / HCenter / Right
    @property ubyte halign() const { return alignment & Align.HCenter; }

    /// set alignment
    @property Style alignment(ubyte value) {
        _align = value;
        stateChanged();
        return this;
    }

    @property Style fontFace(string face) {
        if (_fontFace != face)
            clearCachedObjects();
        _fontFace = face;
        stateChanged();
        return this;
    }

    @property Style fontFamily(FontFamily family) {
        if (_fontFamily != family)
            clearCachedObjects();
        _fontFamily = family;
        stateChanged();
        return this;
    }

    @property Style fontStyle(ubyte style) {
        if (_fontStyle != style)
            clearCachedObjects();
        _fontStyle = style;
        stateChanged();
        return this;
    }

    @property Style fontWeight(ushort weight) {
        if (_fontWeight != weight)
            clearCachedObjects();
        _fontWeight = weight;
        stateChanged();
        return this;
    }

    @property Style fontSize(int size) {
        if (_fontSize != size)
            clearCachedObjects();
        _fontSize = size;
        stateChanged();
        return this;
    }

    @property Style textColor(uint color) {
        _textColor = color;
        stateChanged();
        return this;
    }

    @property Style maxLines(int lines) {
        _maxLines = lines;
        stateChanged();
        return this;
    }

    @property Style ellipsize(TextEllipsis mode) {
        _ellipsize = mode;
        stateChanged();
        return this;
    }

    @property Style alpha(uint alpha) {
        _alpha = alpha;
        stateChanged();
        return this;
    }

    @property Style textFlags(uint flags) {
        _textFlags = flags;
        stateChanged();
        return this;
    }

    @property Style backgroundColor(uint color) {
        _backgroundColor = color;
        _backgroundImageId = COLOR_DRAWABLE;
        clearBackgroundDrawables();
        stateChanged();
        return this;
    }

    @property Style backgroundImageId(string image) {
        _backgroundImageId = image;
        clearBackgroundDrawables();
        stateChanged();
        return this;
    }

    @property Style boxShadow(string s) {
        _boxShadow = s;
        clearBackgroundDrawables();
        stateChanged();
        return this;
    }

    @property Style border(string s) {
        _border = s;
        clearBackgroundDrawables();
        stateChanged();
        return this;
    }

    @property Style margins(Rect rc) {
        _margins = rc;
        stateChanged();
        return this;
    }

    Style setMargins(int left, int top, int right, int bottom) {
        _margins.left = left;
        _margins.top = top;
        _margins.right = right;
        _margins.bottom = bottom;
        stateChanged();
        return this;
    }

    @property Style padding(Rect rc) {
        _padding = rc;
        stateChanged();
        return this;
    }

    /// returns colors to draw focus rectangle (one for solid, two for vertical gradient) or null if no focus rect should be drawn for style
    @property const(uint[]) focusRectColors() const {
        if (_focusRectColors) {
            if (_focusRectColors.length == 1 && _focusRectColors[0] == COLOR_UNSPECIFIED)
                return null;
            return cast(const)_focusRectColors;
        }
        return parentStyle.focusRectColors;
    }

    /// sets colors to draw focus rectangle or null if no focus rect should be drawn for style
    @property Style focusRectColors(uint[] colors) {
        _focusRectColors = colors;
        stateChanged();
        return this;
    }

    Style setPadding(int left, int top, int right, int bottom) {
        _padding.left = left;
        _padding.top = top;
        _padding.right = right;
        _padding.bottom = bottom;
        stateChanged();
        return this;
    }

    debug private static __gshared int _instanceCount;
    debug @property static int instanceCount() { return _instanceCount; }

    this(Theme theme, string id) {
        _theme = theme;
        _parentStyle = theme;
        _id = id;
        debug _instanceCount++;
        //Log.d("Created style ", _id, ", count=", ++_instanceCount);
    }


    ~this() {
        if (destroyedByGC(this.classinfo.name)) return; // finalized by the GC: report the leak (#975)
        foreach(ref Style item; _substates) {
            //Log.d("Destroying substate");
            destroy(item);
            item = null;
        }
        _substates.destroy();
        foreach(ref Style item; _mergedStates) {
            destroy(item);
            item = null;
        }
        _mergedStates.destroy();
        foreach(ref Style item; _children) {
            destroy(item);
            item = null;
        }
        _children.destroy();
        _backgroundDrawable.clear();
        _font.clear();
        destroy(_customDrawables);
        debug _instanceCount--;
        //Log.d("Destroyed style ", _id, ", parentId=", _parentId, ", state=", _stateMask, ", count=", --_instanceCount);
    }

    /// create named substyle of this style
    Style createSubstyle(string id) {
        Style child = (_theme !is null ? _theme : currentTheme).createSubstyle(id);
        child._parentStyle = this;
        _children ~= child;
        _statesRevision++; // an existing style may get a new parent (derived theme)
        return child;
    }

    /// create state substyle for this style
    Style createState(uint stateMask = 0, uint stateValue = 0) {
        assert(stateMask != 0);
        debug(styles) Log.d("Creating substate ", stateMask);
        Style child = newStateStyle(stateMask, stateValue);
        _substates ~= child;
        _statesRevision++;
        return child;
    }

    /// state style of this style with nothing set: everything comes from this style
    private Style newStateStyle(uint stateMask, uint stateValue) {
        // a widget's own style has no theme: neither have its states, which outlive a theme switch
        // (and are built without a current theme)
        Style child = new Style(_theme, null);
        child._parentStyle = this;
        child._stateMask = stateMask;
        child._stateValue = stateValue;
        child.resetProperties();
        return child;
    }

    /// set no property: all come from the parent style; clears cached objects
    private void resetProperties() {
        _align = Align.Unspecified;
        _fontStyle = FONT_STYLE_UNSPECIFIED;
        _fontFamily = FontFamily.Unspecified;
        _fontWeight = FONT_WEIGHT_UNSPECIFIED;
        _fontSize = FONT_SIZE_UNSPECIFIED;
        _backgroundColor = COLOR_UNSPECIFIED;
        _textColor = COLOR_UNSPECIFIED;
        _textFlags = TEXT_FLAGS_UNSPECIFIED;
        _alpha = COLOR_UNSPECIFIED;
        _fontFace = null;
        _backgroundImageId = null;
        _boxShadow = null;
        _border = null;
        _padding = Rect(SIZE_UNSPECIFIED, 0, 0, 0);
        _margins = Rect(SIZE_UNSPECIFIED, 0, 0, 0);
        _minWidth = SIZE_UNSPECIFIED;
        _maxWidth = SIZE_UNSPECIFIED;
        _minHeight = SIZE_UNSPECIFIED;
        _maxHeight = SIZE_UNSPECIFIED;
        _layoutWidth = SIZE_UNSPECIFIED;
        _layoutHeight = SIZE_UNSPECIFIED;
        _layoutWeight = WEIGHT_UNSPECIFIED;
        _maxLines = SIZE_UNSPECIFIED;
        _ellipsize = ELLIPSIZE_UNSPECIFIED;
        _focusRectColors = null;
        _customDrawables.clear();
        _customColors = null;
        _customLength = null;
        _font.clear();
        _backgroundDrawable.clear();
    }

    /// a background property changed: background drawables cached by this style and its state styles are invalid,
    /// and, for a style others may inherit from (a theme style), those of all styles (#1003)
    private void clearBackgroundDrawables() {
        _backgroundDrawable.clear();
        foreach (item; _substates)
            item._backgroundDrawable.clear();
        foreach (item; _mergedStates)
            item._backgroundDrawable.clear();
        // a widget's own style (no id, no derived styles) is inherited only by its state styles, cleared above
        if (_id !is null || _children.length)
            _backgroundRevision++;
    }

    Style clone() {
        Style res = new Style(_theme, null);
        res._stateMask = _stateMask;
        res._stateValue = _stateValue;
        res._align = _align;
        res._fontStyle = _fontStyle;
        res._fontFamily = _fontFamily;
        res._fontWeight = _fontWeight;
        res._fontSize = _fontSize;
        res._backgroundColor = _backgroundColor;
        res._textColor = _textColor;
        res._textFlags = _textFlags;
        res._alpha = _alpha;
        res._fontFace = _fontFace;
        res._backgroundImageId = _backgroundImageId;
        res._boxShadow = _boxShadow;
        res._border = _border;
        res._padding = _padding;
        res._margins = _margins;
        res._minWidth = _minWidth;
        res._maxWidth = _maxWidth;
        res._minHeight = _minHeight;
        res._maxHeight = _maxHeight;
        res._layoutWidth = _layoutWidth;
        res._layoutHeight = _layoutHeight;
        res._layoutWeight = _layoutWeight;
        res._maxLines = _maxLines;
        res._ellipsize = _ellipsize;

        res._focusRectColors = _focusRectColors.dup;

        res._customDrawables.copyFrom(_customDrawables);
        res._customColors = _customColors.dup;
        res._customLength = _customLength.dup;
        return res;
    }

    /// find exact existing state style or create new if no matched styles found
    Style getOrCreateState(uint stateMask = 0, uint stateValue = 0) {
        if (stateValue == State.Normal)
            return this;
        foreach(item; _substates) {
            if ((item._stateMask == stateMask) && (item._stateValue == stateValue))
                return item;
        }
        return createState(stateMask, stateValue);
    }

    /**
        Obsolete: state styles are merged with the parent's when they are used (#848), also after a theme switch
        or a parent style id change. Kept for compatibility: only makes the merged states be built again; the
        argument has no effect (the states come from parentStyle).
    */
    void updateStatesFromParent(Style parent = null) {
        _statesRevision++;
    }

    // a state substyle changed: merged states are built again (#848)
    private void stateChanged() {
        if (_stateMask)
            _statesRevision++;
    }

    /// copy the properties set in s (state values: no caches, no ids, no state flags)
    private void mergeFrom(const Style s) {
        if (s._align != Align.Unspecified)
            _align = s._align;
        if (s._fontStyle != FONT_STYLE_UNSPECIFIED)
            _fontStyle = s._fontStyle;
        if (s._fontFamily != FontFamily.Unspecified)
            _fontFamily = s._fontFamily;
        if (s._fontWeight != FONT_WEIGHT_UNSPECIFIED)
            _fontWeight = s._fontWeight;
        if (s._fontSize != FONT_SIZE_UNSPECIFIED)
            _fontSize = s._fontSize;
        if (s._backgroundColor != COLOR_UNSPECIFIED)
            _backgroundColor = s._backgroundColor;
        if (s._textColor != COLOR_UNSPECIFIED)
            _textColor = s._textColor;
        if (s._textFlags != TEXT_FLAGS_UNSPECIFIED)
            _textFlags = s._textFlags;
        if (s._alpha != COLOR_UNSPECIFIED)
            _alpha = s._alpha;
        if (s._fontFace !is null)
            _fontFace = s._fontFace;
        if (s._backgroundImageId !is null)
            _backgroundImageId = s._backgroundImageId;
        if (s._boxShadow !is null)
            _boxShadow = s._boxShadow;
        if (s._border !is null)
            _border = s._border;
        if (s._padding.left != SIZE_UNSPECIFIED)
            _padding = s._padding;
        if (s._margins.left != SIZE_UNSPECIFIED)
            _margins = s._margins;
        if (s._minWidth != SIZE_UNSPECIFIED)
            _minWidth = s._minWidth;
        if (s._maxWidth != SIZE_UNSPECIFIED)
            _maxWidth = s._maxWidth;
        if (s._minHeight != SIZE_UNSPECIFIED)
            _minHeight = s._minHeight;
        if (s._maxHeight != SIZE_UNSPECIFIED)
            _maxHeight = s._maxHeight;
        if (s._layoutWidth != SIZE_UNSPECIFIED)
            _layoutWidth = s._layoutWidth;
        if (s._layoutHeight != SIZE_UNSPECIFIED)
            _layoutHeight = s._layoutHeight;
        if (s._layoutWeight != WEIGHT_UNSPECIFIED)
            _layoutWeight = s._layoutWeight;
        if (s._maxLines != SIZE_UNSPECIFIED)
            _maxLines = s._maxLines;
        if (s._ellipsize != ELLIPSIZE_UNSPECIFIED)
            _ellipsize = s._ellipsize;
        if (s._focusRectColors !is null)
            _focusRectColors = s._focusRectColors.dup;
        foreach (key, value; s._customColors)
            _customColors[key] = value;
        foreach (key, value; s._customLength)
            _customLength[key] = value;
        foreach (key, value; s._customDrawables._customDrawables)
            _customDrawables.set(key, value.drawableId);
    }

    /++
        State styles forState() chooses from, built on first use and again after a change (#848):
        - first the state substyles of this style whose state mask and value the parent's merged states don't
          have, in their order;
        - then the parent's merged states, in their order, each with this style's state substyles of the same
          mask and value merged over it: properties set in this style's state win.
        A property not set in a merged state comes from this style (normal state). So a state value of a parent
        style wins over a value this style sets for the normal state, and a style can redefine a parent's state
        partially without changing its priority. State substyles with the same mask and value give one merged
        state. A rebuild updates the merged state objects in place; they are destroyed with the style, or when
        their state is gone.
    +/
    protected Style[] mergedStates() {
        if (_mergedRevision == _statesRevision)
            return _mergedStates;
        Style[] parentStates;
        Style parent = parentStyle;
        if (parent !is null && parent !is this)
            parentStates = parent.mergedStates();
        static bool sameState(const Style a, const Style b) {
            return a._stateMask == b._stateMask && a._stateValue == b._stateValue;
        }
        Style[] old = _mergedStates;
        // merged state object for the state of s: an old one of the same state, emptied, or a new one
        Style take(const Style s) {
            foreach (ref item; old) {
                if (item !is null && sameState(item, s)) {
                    Style res = item;
                    item = null;
                    res.resetProperties();
                    return res;
                }
            }
            return newStateStyle(s._stateMask, s._stateValue);
        }
        Style[] merged;
        // own states the parent doesn't have
        foreach (own; _substates) {
            bool inParent = false;
            foreach (p; parentStates)
                inParent = inParent || sameState(p, own);
            if (inParent)
                continue;
            Style item = null;
            foreach (m; merged)
                if (sameState(m, own))
                    item = m;
            if (item is null) {
                item = take(own);
                merged ~= item;
            }
            item.mergeFrom(own);
        }
        // the parent's states, own states of the same state merged over them
        foreach (p; parentStates) {
            Style item = take(p);
            item.mergeFrom(p);
            foreach (own; _substates)
                if (sameState(own, p))
                    item.mergeFrom(own);
            merged ~= item;
        }
        foreach (item; old)
            if (item !is null)
                destroy(item);
        _mergedStates = merged;
        _mergedRevision = _statesRevision;
        return _mergedStates;
    }

    /// find substyle based on widget state (e.g. focused, pressed, ...): the first merged state (see
    /// mergedStates()) that matches. It is built from the state substyles: change those (createState(),
    /// getOrCreateState()), changes to the returned style are lost at the next rebuild
    Style forState(uint state) {
        if (state == State.Normal)
            return this;
        foreach(item; mergedStates()) {
            if ((item._stateMask & state) == item._stateValue)
                return item;
        }
        return this; // fallback to current style
    }

    /// find substyle based on widget state (e.g. focused, pressed, ...)
    const(Style) forState(uint state) const {
        // builds the merged states on first use: a cache, styles are never immutable
        return (cast(Style)this).forState(state);
    }

}

/// font faces of a theme which doesn't set fontFace (#796): Segoe UI is the Windows UI font since Vista
version (Windows)
    immutable string DEFAULT_THEME_FONT_FACE = "Segoe UI,Arial";
else
    immutable string DEFAULT_THEME_FONT_FACE = "Arial";

/// Theme - root for style hierarhy.
class Theme : Style {
    protected Style[string] _byId;

    this(string id) {
        super(this, id);
        _parentStyle = null;
        _backgroundColor = COLOR_TRANSPARENT; // transparent
        _textColor = 0x000000; // black
        _maxLines = 1;
        _ellipsize = TextEllipsis.None;
        _align = Align.TopLeft;
        _fontSize = 9 | SIZE_IN_POINTS_FLAG; // TODO: from settings or screen properties / DPI
        _fontStyle = FONT_STYLE_NORMAL;
        _fontWeight = 400;
        _fontFace = DEFAULT_THEME_FONT_FACE; // TODO: the system UI font (#796)
        _fontFamily = FontFamily.SansSerif;
        _minHeight = 0;
        _minWidth = 0;
        _layoutWidth = WRAP_CONTENT;
        _layoutHeight = WRAP_CONTENT;
        _layoutWeight = 1;
    }

    ~this() {
        if (inGCFinalizer()) return; // finalized by the GC: a leak, touch nothing (#975)
        //Log.d("Theme destructor");
        if (unknownStyleIds.length > 0) {
            Log.e("Unknown style statistics: ", unknownStyleIds);
        }
        foreach(ref Style item; _byId) {
            destroy(item);
            item = null;
        }
        _byId.destroy();
    }

    override void onThemeChanged() {
        super.onThemeChanged();
        foreach(key, value; _byId) {
            value.onThemeChanged();
        }
    }

    /// create wrapper style which will have currentTheme.get(id) as parent instead of fixed parent - to modify some base style properties in widget
    Style modifyStyle(string id) {
        Style style = new Style(null, null);
        style._parentId = id;
        style._align = Align.Unspecified; // inherit
        style._padding.left = SIZE_UNSPECIFIED; // inherit
        style._margins.left = SIZE_UNSPECIFIED; // inherit
        style._textColor = COLOR_UNSPECIFIED; // inherit
        style._textFlags = TEXT_FLAGS_UNSPECIFIED; // inherit
        style._alpha = COLOR_UNSPECIFIED; // inherit
        return style;
    }

    // ================================================
    // override to avoid infinite recursion
    /// font size
    @property override string backgroundImageId() const {
        return _backgroundImageId;
    }
    /// box shadow
    @property override string boxShadow() const {
        return _boxShadow;
    }
    /// border
    @property override string border() const {
        return _border;
    }
    /// minimal width constraint, 0 if limit is not set
    @property override uint minWidth() const {
        return _minWidth;
    }
    /// max width constraint, returns SIZE_UNSPECIFIED if limit is not set
    @property override uint maxWidth() const {
        return _maxWidth;
    }
    /// minimal height constraint, 0 if limit is not set
    @property override uint minHeight() const {
        return _minHeight;
    }
    /// max height constraint, SIZE_UNSPECIFIED if limit is not set
    @property override uint maxHeight() const {
        return _maxHeight;
    }

    private DrawableRef _emptyDrawable;
    override ref DrawableRef customDrawable(string id) const {
        if (_customDrawables.hasKey(id))
            return _customDrawables.drawable(id);
        return (cast(Theme)this)._emptyDrawable;
    }

    override string customDrawableId(string id) const {
        if (_customDrawables.hasKey(id))
            return _customDrawables.drawableId(id);
        return null;
    }

    /// get custom color attribute - transparent by default
    override uint customColor(string id, uint defColor = COLOR_TRANSPARENT) const {
        if (id in _customColors)
            return _customColors[id];
        return defColor;
    }

    /// get custom color attribute - transparent by default
    override uint customLength(string id, uint defValue = 0) const {
        if (id in _customLength)
            return _customLength[id];
        return defValue;
    }

    /// returns colors to draw focus rectangle or null if no focus rect should be drawn for style
    @property override const(uint[]) focusRectColors() const {
        if (_focusRectColors)
            return _focusRectColors;
        return null;
    }

    /// create new named style or get existing
    override Style createSubstyle(string id) {
        if (id !is null && id in _byId)
            return _byId[id]; // already exists
        Style style = new Style(this, id);
        if (id !is null)
            _byId[id] = style;
        style._parentStyle = this; // as initial value, use theme as parent
        // properties not set in the new style are taken from its parent style (#814);
        // the theme itself is the root, with concrete default values
        style._align = Align.Unspecified;
        style._padding.left = SIZE_UNSPECIFIED;
        style._margins.left = SIZE_UNSPECIFIED;
        style._textFlags = TEXT_FLAGS_UNSPECIFIED;
        style._alpha = COLOR_UNSPECIFIED;
        return style;
    }

    /// to track unknown styles refernced from code
    int[string] unknownStyleIds;
    /// find style by id, returns theme if not style with specified ID is not found
    @property Style get(string id) {
        if (id is null)
            return this;
        if (id in _byId)
            return _byId[id];
        // track unknown style ID references
        if (id in unknownStyleIds)
            unknownStyleIds[id] = unknownStyleIds[id] + 1;
        else {
            Log.e("Unknown style ID requested: ", id);
            unknownStyleIds[id] = 1;
        }
        return this;
    }

    /// find substyle based on widget state (e.g. focused, pressed, ...)
    override const(Style) forState(uint state) const {
        return this;
    }

    /// the theme is the root style: its styles don't inherit states from it
    override protected Style[] mergedStates() {
        return null;
    }

    /// find substyle based on widget state (e.g. focused, pressed, ...)
    override Style forState(uint state) {
        return this;
    }

    void dumpStats() {
        Log.d("Theme ", _id, ": children:", _children.length, ", substates:", _substates.length, ", mapsize:", _byId.length);
    }
}

/// to access current theme
private __gshared Theme _currentTheme;
/// current theme accessor
@property Theme currentTheme() { return _currentTheme; }
/// set new current theme
@property void currentTheme(Theme theme) {
    if (_currentTheme !is null) {
        destroy(_currentTheme);
    }
    _currentTheme = theme;
    Style._statesRevision++; // styles with a parent style id find it in the new theme (#848)
    // one-color SVG icons (#843) use the theme's text color
    if (theme !is null) {
        uint color = theme.textColor;
        svgCurrentColor = color == COLOR_UNSPECIFIED ? 0x000000 : color;
    }
}

immutable ATTR_SCROLLBAR_BUTTON_UP = "scrollbar_button_up";
immutable ATTR_SCROLLBAR_BUTTON_DOWN = "scrollbar_button_down";
immutable ATTR_SCROLLBAR_BUTTON_LEFT = "scrollbar_button_left";
immutable ATTR_SCROLLBAR_BUTTON_RIGHT = "scrollbar_button_right";
immutable ATTR_SCROLLBAR_INDICATOR_VERTICAL = "scrollbar_indicator_vertical";
immutable ATTR_SCROLLBAR_INDICATOR_HORIZONTAL = "scrollbar_indicator_horizontal";

Theme createDefaultTheme() {
    Log.d("Creating default theme");
    Theme res = new Theme("default");
    //res.fontSize(14);
    // the custom colors of theme_default.xml and console_theme_default.xml, same ids and values (a unittest below
    // checks it, #1133): some are read with no default, and a missing color is transparent (subpixel text on a
    // transparent window gets colored fringes, editors show no caret or selection)
    static struct CustomColor {
        string id;
        uint color;
    }
    static if (WIDGET_STYLE_CONSOLE) {
        static immutable CustomColor[] themeColors = [
            CustomColor(STYLE_COLOR_WINDOW_BACKGROUND, DEFAULT_WINDOW_BACKGROUND_COLOR),
            CustomColor(STYLE_COLOR_DIALOG_BACKGROUND, DEFAULT_DIALOG_BACKGROUND_COLOR),
            CustomColor("edit_background", 0x000000),
            CustomColor("edit_caret", 0x000000),
            CustomColor("edit_caret_replace", 0x000000),
            CustomColor("editor_matching_bracket_highlight", 0x800000),
            CustomColor("editor_selection_focused", 0x008080),
            CustomColor("editor_selection_normal", 0x800080),
            CustomColor("editor_search_highlight_current", 0x808000),
            CustomColor("editor_search_highlight_other", 0x808080),
            CustomColor("editor_left_pane_background", COLOR_TRANSPARENT),
            CustomColor("editor_left_pane_background2", COLOR_TRANSPARENT),
            CustomColor("editor_left_pane_background3", COLOR_TRANSPARENT),
            CustomColor("editor_left_pane_line_number_text", 0x808080),
            CustomColor("editor_left_pane_line_number_text_edited", 0xFFFF00),
            CustomColor("editor_left_pane_line_number_text_saved", 0x00FF00),
            CustomColor("editor_left_pane_line_number_text_current_line", 0xFFFFFF),
            CustomColor("editor_left_pane_line_number_background", COLOR_TRANSPARENT),
            CustomColor("editor_left_pane_line_number_background_current_line", 0x808080),
            CustomColor("editor_left_pane_line_icon_color_breakpoint", 0xFF0000),
            CustomColor("editor_left_pane_line_icon_color_bookmark", 0x00FF00),
            CustomColor("editor_left_pane_line_icon_color_error", 0x800000),
            CustomColor("grid_selection_color", 0x008000),
            CustomColor("grid_selection_color_row", 0x008000),
            CustomColor("grid_cell_background_fixed", COLOR_TRANSPARENT),
            CustomColor("grid_cell_border_color", 0xC0C0C0C0),
            CustomColor("grid_cell_border_color_header", 0xC0202020),
            CustomColor("grid_cell_text_color_header", 0xFFFFFF),
            CustomColor("grid_cell_background_header", 0x808080),
            CustomColor("grid_cell_background_header_selected", 0x008000),
            CustomColor("grid_cell_text_color_changed", 0xFF0000),
            CustomColor("file_dialog_dir_name_color", 0xFFFF00),
        ];
        static immutable CustomColor[] chartColors = [
            CustomColor("chart_background_color", 0x000000),
            CustomColor("chart_axis_color", 0x808080),
            CustomColor("chart_segment_tag_color", 0xC0C0C0),
        ];
    } else {
        static immutable CustomColor[] themeColors = [
            CustomColor(STYLE_COLOR_WINDOW_BACKGROUND, DEFAULT_WINDOW_BACKGROUND_COLOR),
            CustomColor(STYLE_COLOR_DIALOG_BACKGROUND, DEFAULT_DIALOG_BACKGROUND_COLOR),
            CustomColor("edit_background", 0xFFFFFF),
            CustomColor("edit_caret", 0x000000),
            CustomColor("edit_caret_replace", 0x808080FF),
            CustomColor("editor_matching_bracket_highlight", 0x60FFE0B0),
            CustomColor("editor_selection_focused", 0xB060A0FF),
            CustomColor("editor_selection_normal", 0xD060A0FF),
            CustomColor("editor_search_highlight_current", 0x60A0C0FF),
            CustomColor("editor_search_highlight_other", 0x90F0D080),
            CustomColor("editor_left_pane_background", 0xF4F4F4),
            CustomColor("editor_left_pane_background2", 0xFFFFFF),
            CustomColor("editor_left_pane_background3", 0xF0F0F0),
            CustomColor("editor_left_pane_line_number_text", 0x4060D0),
            CustomColor("editor_left_pane_line_number_background", 0xF8F8F8),
            CustomColor("editor_left_pane_line_number_text_edited", 0x8A5A00),
            CustomColor("editor_left_pane_line_number_text_saved", 0x1A6E1A),
            CustomColor("editor_left_pane_line_number_text_current_line", 0x1A2F80),
            CustomColor("editor_left_pane_line_number_background_current_line", 0xDCE4F8),
            CustomColor("editor_left_pane_mark_changed", 0xFFD040),
            CustomColor("editor_left_pane_mark_saved", 0x20C020),
            CustomColor("editor_left_pane_line_icon_color_breakpoint", 0xFF0000),
            CustomColor("editor_left_pane_line_icon_color_bookmark", 0x0000FF),
            CustomColor("editor_left_pane_line_icon_color_error", 0x80FF0000),
            CustomColor("grid_selection_color", 0x804040FF),
            CustomColor("grid_selection_color_row", 0xC0A0B0FF),
            CustomColor("grid_cell_background_fixed", 0xC0E0E0E0),
            CustomColor("grid_cell_border_color", 0xC0C0C0C0),
            CustomColor("grid_cell_border_color_header", 0xC0202020),
            CustomColor("grid_cell_background_header", 0xC0909090),
            CustomColor("grid_cell_background_header_selected", 0x80FFC040),
            CustomColor("grid_cell_text_color_changed", 0xC00000),
            CustomColor("file_dialog_dir_name_color", 0x000080),
        ];
        static immutable CustomColor[] chartColors = [
            CustomColor("chart_background_color", 0xFFFFFF),
            CustomColor("chart_axis_color", 0xC0C0C0),
            CustomColor("chart_segment_tag_color", 0xC0C0C0),
        ];
    }
    foreach (c; themeColors)
        res.setCustomColor(c.id, c.color);
    // in the style, as in the theme files (only the colors: its padding, margins and size are not copied)
    Style chart = res.createSubstyle(STYLE_SIMPLE_BAR_CHART);
    foreach (c; chartColors)
        chart.setCustomColor(c.id, c.color);
    static if (WIDGET_STYLE_CONSOLE) {
        res.fontSize = 1;
        res.textColor = 0xFFFFFF;
        Style button = res.createSubstyle(STYLE_BUTTON).backgroundColor(0x808080).alignment(Align.Center).setMargins(0, 0, 0, 0).textColor(0x000000);
        //button.createState(State.Selected, State.Selected).backgroundColor(0xFFFFFF);
        button.createState(State.Pressed, State.Pressed).backgroundColor(0xFFFF00);
        button.createState(State.Focused|State.Hovered, State.Focused|State.Hovered).textColor(0x800000).backgroundColor(0xFFFFFF);
        button.createState(State.Focused, State.Focused).backgroundColor(0xFFFFFF).textColor(0x000080);
        button.createState(State.Hovered, State.Hovered).textColor(0x800000);
        res.createSubstyle(STYLE_BUTTON_LABEL).layoutWidth(FILL_PARENT).alignment(Align.Left|Align.VCenter);
        //buttonLabel.createState(State.Hovered, State.Hovered).textColor(0x800000);
        //buttonLabel.createState(State.Focused, State.Focused).textColor(0x000080);
        // drawables of the console styles below are text or color drawables, as in console_theme_default.xml: the
        // image ids of the GUI theme aren't console resources (#1211)
        res.createSubstyle(STYLE_BUTTON_TRANSPARENT).alignment(Align.Center).setMargins(0, 0, 0, 0);
        res.createSubstyle(STYLE_BUTTON_IMAGE).alignment(Align.Center).textColor(0x000000);
        res.createSubstyle(STYLE_TEXT).setMargins(0, 0, 0, 0).setPadding(0, 0, 0, 0);
        res.createSubstyle(STYLE_HSPACER).layoutWidth(FILL_PARENT).minWidth(5).layoutWeight(100);
        res.createSubstyle(STYLE_VSPACER).layoutHeight(FILL_PARENT).minHeight(5).layoutWeight(100);
        res.createSubstyle(STYLE_BUTTON_NOMARGINS).alignment(Align.Center); // .setMargins(5,5,5,5)
        //button.createState(State.Enabled | State.Focused, State.Focused).backgroundImageId("btn_default_small_normal_disable_focused");
        //button.createState(State.Enabled, 0).backgroundImageId("btn_default_small_normal_disable");
        //button.createState(State.Pressed, State.Pressed).backgroundImageId("btn_default_small_pressed");
        //button.createState(State.Focused, State.Focused).backgroundImageId("btn_default_small_selected");
        //button.createState(State.Hovered, State.Hovered).backgroundImageId("btn_default_small_normal_hover");
        res.setCustomDrawable("arrow_right_down_black", "{'▼ ' #008000}"); // expanders of trees
        res.setCustomDrawable("arrow_right_hollow", "{'► ' #008000}");
        res.setCustomDrawable(ATTR_SCROLLBAR_BUTTON_UP, "{'▲' #FFFF00}");
        res.setCustomDrawable(ATTR_SCROLLBAR_BUTTON_DOWN, "{'▼' #FFFF00}");
        res.setCustomDrawable(ATTR_SCROLLBAR_BUTTON_LEFT, "{'◄' #FFFF00}");
        res.setCustomDrawable(ATTR_SCROLLBAR_BUTTON_RIGHT, "{'►' #FFFF00}");
        // no image: the indicator is drawn by the background of its button style (an empty text in the theme file)
        res.setCustomDrawable(ATTR_SCROLLBAR_INDICATOR_VERTICAL, "@null");
        res.setCustomDrawable(ATTR_SCROLLBAR_INDICATOR_HORIZONTAL, "@null");

        res.createSubstyle(STYLE_SCROLLBAR).backgroundImageId("{'░' 0x808000 stretch}").alignment(Align.Center);
        // not a child of BUTTON: no hover and focus colors of buttons
        res.createSubstyle(STYLE_SCROLLBAR_BUTTON).backgroundImageId("{' ' bc 0x808000 stretch}").alignment(Align.Center)
            .createState(State.Pressed, State.Pressed).backgroundImageId("{' ' bc 0xFFFF00 stretch}");
        // the arrow buttons
        res.createSubstyle(STYLE_SCROLLBAR_BUTTON_TRANSPARENT).backgroundImageId("{'░' 0x808000 stretch}").alignment(Align.Center);
        res.createSubstyle(STYLE_SLIDER).backgroundImageId("{'═' 0x808080 stretch}").alignment(Align.Center)
            .setCustomDrawable(ATTR_SCROLLBAR_INDICATOR_VERTICAL, "{'■' #000000 bc #FFFF00}")
            .setCustomDrawable(ATTR_SCROLLBAR_INDICATOR_HORIZONTAL, "{'■' #000000 bc #FFFF00}");
        // page areas draw nothing (the GUI's semi-transparent colors were skipped by the console anyway)
        res.createSubstyle(STYLE_PAGE_SCROLL).backgroundImageId("@null")
            .createSubstyle(STYLE_SLIDER_PAGE_SCROLL);

        // tabs: colors instead of the GUI images, and text colors that go with them
        res.createSubstyle(STYLE_TAB_UP).layoutWidth(FILL_PARENT).setMargins(2,0,2,0);
        Style tabUpButtonText = res.createSubstyle(STYLE_TAB_UP_BUTTON_TEXT);
        tabUpButtonText.textColor(0x808080).alignment(Align.Center).setMargins(1,0,1,0);
        tabUpButtonText.createState(State.Selected, State.Selected).textColor(0xFFFFFF);
        tabUpButtonText.createState(State.Hovered, State.Hovered).textColor(0x808000);
        Style tabUpButton = res.createSubstyle(STYLE_TAB_UP_BUTTON).backgroundColor(0x000000);
        tabUpButton.createState(State.Selected, State.Selected).backgroundColor(0x000080);
        res.createSubstyle(STYLE_TAB_HOST).layoutWidth(FILL_PARENT).layoutHeight(FILL_PARENT).backgroundColor(0x000000);
        res.createSubstyle(STYLE_TAB_WIDGET).backgroundColor(0x000000);

        res.createSubstyle(STYLE_MAIN_MENU).backgroundImageId("{' ' bc 0x808080 stretch}").layoutWidth(FILL_PARENT)
            .layoutWeight(0).textColor(0x000000);
        Style mainMenuItem = res.createSubstyle(STYLE_MAIN_MENU_ITEM).setPadding(0,0,0,0)
            .backgroundImageId("{' ' bc 0x808080 stretch}").textFlags(TEXT_FLAGS_USE_PARENT);
        mainMenuItem.createState(State.Selected, State.Selected).backgroundImageId("{' ' bc 0xFFFFFF stretch}");
        // menu items and labels: margins in cells, black text on gray, as in console_theme_default.xml (the GUI
        // pixel paddings and margins were rows and columns here)
        Style menuItem = res.createSubstyle(STYLE_MENU_ITEM).setPadding(0,0,0,0).textColor(0x000000)
            .backgroundImageId("{' ' bc 0x808080 stretch}");
        menuItem.createState(State.Selected, State.Selected).backgroundImageId("{' ' bc 0xFFFFFF stretch}");
        res.createSubstyle(STYLE_MENU_ICON).setMargins(0,0,0,0).alignment(Align.VCenter|Align.Left).createState(State.Enabled,0).alpha(0xA0);
        res.createSubstyle(STYLE_MENU_LABEL).setMargins(1,0,1,0).alignment(Align.VCenter|Align.Left).textFlags(TextFlag.UnderlineHotKeys)
            .textColor(0x000000).createState(State.Enabled,0).textColor(0xC0C0C0);
        res.createSubstyle(STYLE_MAIN_MENU_LABEL).setMargins(1,0,1,0).alignment(Align.VCenter|Align.Left).textFlags(TEXT_FLAGS_USE_PARENT)
            .textColor(0x000000).createState(State.Enabled,0).textColor(0xC0C0C0);
        res.createSubstyle(STYLE_MENU_ACCEL).setMargins(1,0,1,0).alignment(Align.VCenter|Align.Left)
            .textColor(0x000000).createState(State.Enabled,0).textColor(0xC0C0C0);
        res.createSubstyle(STYLE_MENU_SEPARATOR).backgroundImageId("{'─' tc 0x808080 bc 0xFFFFFFFF stretch}");

        res.createSubstyle(STYLE_TRANSPARENT_BUTTON_BACKGROUND).backgroundImageId("@null").setPadding(0,0,0,0);

        res.createSubstyle(STYLE_POPUP_MENU)
            .backgroundImageId("{'╔═╗' '║ ║' '╚═╝' bc 0x808080 tc 0xC0C0C0 ninepatch 1 1 1 1 padding 1 1 1 1}");

        Style listItem = res.createSubstyle(STYLE_LIST_ITEM);
        listItem.createState(State.Pressed, State.Pressed).backgroundImageId("{'░' 0x808000 stretch}").textColor(0x000000);
        listItem.createState(State.Selected|State.Focused, State.Selected|State.Focused)
            .backgroundImageId("{' ' bc 0xFFFF00 stretch}").textColor(0x000000);
        listItem.createState(State.Selected, State.Selected).backgroundImageId("{' ' bc 0x808080 stretch}").textColor(0x000000);
        listItem.createState(State.Hovered, State.Hovered).textColor(0x800080);

        // the frame of an editor in the given color
        static string editLineFrame(string color) {
            return `{ text: ["╔═╗", "║ ║", "╚═╝"], backgroundColor: [0x000080], textColor: [` ~ color
                ~ `], ninepatch: [1,1,1,1], padding: [1,1,1,1] }`;
        }
        Style editLine = res.createSubstyle(STYLE_EDIT_LINE).backgroundImageId(editLineFrame("0xFF0000"))
            // room for the three-row frame, in the style and the drawable, as in console_theme_default.xml (#1136)
            .setPadding(1,1,1,1).setMargins(0,0,0,0).minWidth(20)
            .fontFace("Arial").fontFamily(FontFamily.SansSerif).fontSize(1);
        // the focused editor: a yellow frame, the focus color of console_theme_default.xml (#1170)
        editLine.createState(State.Focused, State.Focused).backgroundImageId(editLineFrame("0xFFFF00"));
        // a text frame and sizes as in console_theme_default.xml: the GUI's editbox_background isn't a console
        // resource (#1170)
        Style editBox = res.createSubstyle(STYLE_EDIT_BOX)
            .backgroundImageId("{'┌─┐' '│ │' '└─┘' 0x808080 bc 0xFFFFFFFF ninepatch 1 1 1 1 padding 1 1 0 0}")
            .setPadding(1,1,0,0).setMargins(0,0,0,0).minWidth(8).minHeight(3).layoutHeight(FILL_PARENT).layoutWidth(FILL_PARENT)
            .fontFace("Courier New").fontFamily(FontFamily.MonoSpace).fontSize(1);
        editBox.createState(State.Focused, State.Focused)
            .backgroundImageId("{'┌─┐' '│ │' '└─┘' 0xFFFF00 bc 0xFFFFFFFF ninepatch 1 1 1 1 padding 1 1 0 0}");
        // LogWidget and the list of the file dialog, framed as in console_theme_default.xml (#1211)
        editBox.createSubstyle(STYLE_LOG_WIDGET);
        Style listBox = res.createSubstyle(STYLE_LIST_BOX)
            .backgroundImageId("{'┌─┐' '│ │' '└─┘' 0x808080 bc 0xFFFFFFFF ninepatch 1 1 1 1 padding 1 1 0 0}")
            .setPadding(1,1,1,1).setMargins(0,0,0,0).minWidth(8).minHeight(3).layoutWidth(FILL_PARENT).layoutHeight(FILL_PARENT);
        listBox.createState(State.Focused, State.Focused)
            .backgroundImageId("{'┌─┐' '│ │' '└─┘' 0xFFFF00 bc 0xFFFFFFFF ninepatch 1 1 1 1 padding 1 1 0 0}");
        res.createSubstyle(STYLE_EDIT_MESSAGE_BAR_INFO).backgroundColor(0x000080).setPadding(1,0,0,0).layoutWidth(FILL_PARENT);
        res.createSubstyle(STYLE_EDIT_MESSAGE_BAR_WARNING).backgroundColor(0x808000).setPadding(1,0,0,0).layoutWidth(FILL_PARENT);
        res.createSubstyle(STYLE_EDIT_MESSAGE_BAR_ERROR).backgroundColor(0x800000).setPadding(1,0,0,0).layoutWidth(FILL_PARENT);
        res.createSubstyle(STYLE_EDIT_MESSAGE_BAR_TEXT).textColor(0xFFFFFF).alignment(Align.Left | Align.VCenter).setMargins(0,0,1,0);
        res.createSubstyle(STYLE_EDIT_MESSAGE_BAR_BUTTON).backgroundColor(0x808080).textColor(0xFFFFFF).alignment(Align.Center).setPadding(1,0,1,0).setMargins(1,0,0,0);
    } else {
        // sizes in points, the same pixels as before at 100% (BASE_DPI), so they scale with the screen DPI (#840)
        static Rect pt(int left, int top, int right, int bottom) {
            return makePointSize(Rect(left, top, right, bottom));
        }
        res.fontSize = makePointSize(11); // 15 px at 100%
        Style button = res.createSubstyle(STYLE_BUTTON).backgroundImageId("btn_background").alignment(Align.Center).margins(pt(4,4,4,4));
        res.createSubstyle(STYLE_BUTTON_TRANSPARENT).backgroundImageId("btn_background_transparent").alignment(Align.Center);
        res.createSubstyle(STYLE_BUTTON_LABEL).layoutWidth(FILL_PARENT).alignment(Align.Left|Align.VCenter);
        res.createSubstyle(STYLE_BUTTON_IMAGE).alignment(Align.Center);
        res.createSubstyle(STYLE_TEXT).margins(pt(2,2,2,2)).padding(pt(1,1,1,1));
        res.createSubstyle(STYLE_HSPACER).layoutWidth(FILL_PARENT).minWidth(makePointSize(4)).layoutWeight(100);
        res.createSubstyle(STYLE_VSPACER).layoutHeight(FILL_PARENT).minHeight(makePointSize(4)).layoutWeight(100);
        res.createSubstyle(STYLE_BUTTON_NOMARGINS).backgroundImageId("btn_background").alignment(Align.Center); // .setMargins(5,5,5,5)
        //button.createState(State.Enabled | State.Focused, State.Focused).backgroundImageId("btn_default_small_normal_disable_focused");
        //button.createState(State.Enabled, 0).backgroundImageId("btn_default_small_normal_disable");
        //button.createState(State.Pressed, State.Pressed).backgroundImageId("btn_default_small_pressed");
        //button.createState(State.Focused, State.Focused).backgroundImageId("btn_default_small_selected");
        //button.createState(State.Hovered, State.Hovered).backgroundImageId("btn_default_small_normal_hover");
        res.setCustomDrawable(ATTR_SCROLLBAR_BUTTON_UP, "scrollbar_btn_up");
        res.setCustomDrawable(ATTR_SCROLLBAR_BUTTON_DOWN, "scrollbar_btn_down");
        res.setCustomDrawable(ATTR_SCROLLBAR_BUTTON_LEFT, "scrollbar_btn_left");
        res.setCustomDrawable(ATTR_SCROLLBAR_BUTTON_RIGHT, "scrollbar_btn_right");
        res.setCustomDrawable(ATTR_SCROLLBAR_INDICATOR_VERTICAL, "scrollbar_indicator_vertical");
        res.setCustomDrawable(ATTR_SCROLLBAR_INDICATOR_HORIZONTAL, "scrollbar_indicator_horizontal");

        Style scrollbar = res.createSubstyle(STYLE_SCROLLBAR);
        scrollbar.backgroundColor(0xC0808080);
        button.createSubstyle(STYLE_SCROLLBAR_BUTTON);
        res.createSubstyle(STYLE_SLIDER);
        Style scrollbarPage = res.createSubstyle(STYLE_PAGE_SCROLL).backgroundColor(COLOR_TRANSPARENT);
        scrollbarPage.createState(State.Pressed, State.Pressed).backgroundColor(0xC0404080);
        scrollbarPage.createState(State.Hovered, State.Hovered).backgroundColor(0xF0404080);
        Style sliderPage = res.createSubstyle(STYLE_SLIDER_PAGE_SCROLL).backgroundColor(COLOR_TRANSPARENT);
        sliderPage.createState(State.Pressed, State.Pressed).backgroundColor(0xC0404080);
        sliderPage.createState(State.Hovered, State.Hovered).backgroundColor(0xF0404080);

        Style tabUp = res.createSubstyle(STYLE_TAB_UP);
        tabUp.backgroundImageId("tab_up_background");
        tabUp.layoutWidth(FILL_PARENT);
        tabUp.createState(State.Selected, State.Selected).backgroundImageId("tab_up_backgrond_selected");
        Style tabUpButtonText = res.createSubstyle(STYLE_TAB_UP_BUTTON_TEXT);
        tabUpButtonText.textColor(0x000000).fontSize(makePointSize(9)).alignment(Align.Center);
        tabUpButtonText.createState(State.Selected, State.Selected).textColor(0x000000);
        tabUpButtonText.createState(State.Selected|State.Focused, State.Selected|State.Focused).textColor(0x000000);
        tabUpButtonText.createState(State.Focused, State.Focused).textColor(0x000000);
        tabUpButtonText.createState(State.Hovered, State.Hovered).textColor(0xFFE0E0);
        Style tabUpButton = res.createSubstyle(STYLE_TAB_UP_BUTTON);
        tabUpButton.backgroundImageId("tab_btn_up");
        //tabUpButton.backgroundImageId("tab_btn_up_normal");
        //tabUpButton.createState(State.Selected, State.Selected).backgroundImageId("tab_btn_up_selected");
        //tabUpButton.createState(State.Selected|State.Focused, State.Selected|State.Focused).backgroundImageId("tab_btn_up_focused_selected");
        //tabUpButton.createState(State.Focused, State.Focused).backgroundImageId("tab_btn_up_focused");
        //tabUpButton.createState(State.Hovered, State.Hovered).backgroundImageId("tab_btn_up_hover");
        Style tabHost = res.createSubstyle(STYLE_TAB_HOST);
        tabHost.layoutWidth(FILL_PARENT).layoutHeight(FILL_PARENT);
        tabHost.backgroundColor(0xF0F0F0);
        Style tabWidget = res.createSubstyle(STYLE_TAB_WIDGET);
        tabWidget.padding(pt(2,2,2,2)).backgroundColor(0xEEEEEE); // was 3 px: no point size gives 3 px at 100%
        //tabWidget.backgroundImageId("frame_blue");
        //res.dumpStats();

        res.createSubstyle(STYLE_MAIN_MENU).backgroundColor(0xEFEFF2).layoutWidth(FILL_PARENT);
        res.createSubstyle(STYLE_MAIN_MENU_ITEM).padding(pt(3,2,3,2)).backgroundImageId("main_menu_item_background").textFlags(TEXT_FLAGS_USE_PARENT);
        Style menuItem = res.createSubstyle(STYLE_MENU_ITEM).padding(pt(3,2,3,2)); //.backgroundColor(0xE0E080)   ;
        menuItem.createState(State.Focused, State.Focused).backgroundColor(0x40C0C000);
        menuItem.createState(State.Pressed, State.Pressed).backgroundColor(0x4080C000);
        menuItem.createState(State.Selected, State.Selected).backgroundColor(0x00F8F9Fa);
        menuItem.createState(State.Hovered, State.Hovered).backgroundColor(0xC0FFFF00);
        res.createSubstyle(STYLE_MENU_ICON).margins(pt(2,2,2,2)).alignment(Align.VCenter|Align.Left).createState(State.Enabled,0).alpha(0xA0);
        res.createSubstyle(STYLE_MENU_LABEL).margins(pt(3,2,3,2)).alignment(Align.VCenter|Align.Left).textFlags(TextFlag.UnderlineHotKeys).createState(State.Enabled,0).textColor(0x80404040);
        res.createSubstyle(STYLE_MAIN_MENU_LABEL).margins(pt(3,2,3,2)).alignment(Align.VCenter|Align.Left).textFlags(TEXT_FLAGS_USE_PARENT).createState(State.Enabled,0).textColor(0x80404040);
        res.createSubstyle(STYLE_MENU_ACCEL).margins(pt(3,2,3,2)).alignment(Align.VCenter|Align.Left).createState(State.Enabled,0).textColor(0x80404040);

        res.createSubstyle(STYLE_TRANSPARENT_BUTTON_BACKGROUND).backgroundImageId("transparent_button_background").padding(pt(3,2,3,2)); //.backgroundColor(0xE0E080)   ;
        //transparentButtonBackground.createState(State.Focused, State.Focused).backgroundColor(0xC0C0C000);
        //transparentButtonBackground.createState(State.Pressed, State.Pressed).backgroundColor(0x4080C000);
        //transparentButtonBackground.createState(State.Selected, State.Selected).backgroundColor(0x00F8F9Fa);
        //transparentButtonBackground.createState(State.Hovered, State.Hovered).backgroundColor(0xD0FFFF00);

        res.createSubstyle(STYLE_POPUP_MENU).backgroundImageId("popup_menu_background_normal");

        res.createSubstyle(STYLE_LIST_ITEM).backgroundImageId("list_item_background");
        //listItem.createState(State.Selected, State.Selected).backgroundColor(0xC04040FF).textColor(0x000000);
        //listItem.createState(State.Enabled, 0).textColor(0x80000000); // half transparent text for disabled item

        res.createSubstyle(STYLE_EDIT_LINE).backgroundImageId("editbox_background")
            .padding(pt(4,5,4,5)).margins(pt(2,2,2,2)).minWidth(makePointSize(30))
            .fontFamily(FontFamily.SansSerif).fontSize(makePointSize(12)); // the theme's font face
        res.createSubstyle(STYLE_EDIT_BOX).backgroundImageId("editbox_background")
            .padding(pt(4,5,4,5)).margins(pt(2,2,2,2)).minWidth(makePointSize(75)).minHeight(makePointSize(45))
            .layoutHeight(FILL_PARENT).layoutWidth(FILL_PARENT)
            .fontFace("Courier New").fontFamily(FontFamily.MonoSpace).fontSize(makePointSize(12));
        res.createSubstyle(STYLE_EDIT_MESSAGE_BAR_INFO).backgroundImageId("#border,#90CAF9,0,1px,0,1px,#E3F2FD").padding(pt(4,2,2,2)).layoutWidth(FILL_PARENT);
        res.createSubstyle(STYLE_EDIT_MESSAGE_BAR_WARNING).backgroundImageId("#border,#FFD54F,0,1px,0,1px,#FFF8E1").padding(pt(4,2,2,2)).layoutWidth(FILL_PARENT);
        res.createSubstyle(STYLE_EDIT_MESSAGE_BAR_ERROR).backgroundImageId("#border,#EF9A9A,0,1px,0,1px,#FFEBEE").padding(pt(4,2,2,2)).layoutWidth(FILL_PARENT);
        res.createSubstyle(STYLE_EDIT_MESSAGE_BAR_ICON).alignment(Align.Left | Align.VCenter).margins(pt(0,0,4,0));
        res.createSubstyle(STYLE_EDIT_MESSAGE_BAR_TEXT).textColor(0x202020).alignment(Align.Left | Align.VCenter).margins(pt(0,0,4,0));
        res.get(STYLE_BUTTON).createSubstyle(STYLE_EDIT_MESSAGE_BAR_BUTTON).margins(pt(2,1,2,1));
    }

    return res;
}

version (unittest) {
    /// Theme for unittests that create widgets (#987): `auto _ = useTestTheme();` sets the default theme when
    /// there is none, and removes it at the end of the scope. The currentTheme setter destroys the previous
    /// theme, so a theme set by someone else is kept. The SVG current color, which the setter changes, is
    /// restored too. A drawable cache is set the same way, when there is none: styles with text or color drawables
    /// (the console theme) get their background drawables from it (#1211). Image ids still need an image cache.
    @(imported!"core.attribute".mustuse) struct TestThemeGuard {
        private Theme _createdTheme;
        private uint _savedSvgColor;
        private DrawableCache _createdDrawableCache;
        @disable this(this);
        ~this() {
            // only the theme created here, if it is still the current one
            if (_createdTheme !is null && _currentTheme is _createdTheme) {
                currentTheme = null;
                svgCurrentColor = _savedSvgColor;
            }
            // after the theme, which releases the drawables of its styles
            if (_createdDrawableCache !is null && _drawableCache is _createdDrawableCache) {
                destroy(_drawableCache);
                _drawableCache = null;
            }
        }
    }
    /// ditto
    TestThemeGuard useTestTheme() {
        TestThemeGuard res;
        if (currentTheme is null) {
            res._savedSvgColor = svgCurrentColor;
            res._createdTheme = createDefaultTheme();
            currentTheme = res._createdTheme;
        }
        if (_drawableCache is null) {
            res._createdDrawableCache = new DrawableCache();
            _drawableCache = res._createdDrawableCache;
        }
        return res;
    }

    unittest {
        Theme savedTheme = _currentTheme;
        immutable uint savedSvgColor = svgCurrentColor;
        scope(exit) {
            _currentTheme = savedTheme;
            svgCurrentColor = savedSvgColor;
        }
        DrawableCache savedDrawables = _drawableCache;
        scope(exit) _drawableCache = savedDrawables;
        // no theme set: the default theme for the scope, then no theme and the SVG color as before
        _currentTheme = null;
        svgCurrentColor = 0x123456;
        _drawableCache = null;
        {
            auto _ = useTestTheme();
            assert(currentTheme !is null);
            assert(svgCurrentColor != 0x123456); // the default theme's text color
            assert(drawableCache !is null); // and a drawable cache for the scope (#1211)
        }
        assert(currentTheme is null);
        assert(svgCurrentColor == 0x123456);
        assert(drawableCache is null);
        // a theme set by someone else is kept
        Theme theme = new Theme("test");
        scope(exit) destroy(theme);
        _currentTheme = theme;
        {
            auto _ = useTestTheme();
            assert(currentTheme is theme);
        }
        assert(currentTheme is theme);
    }
}

/// decode comma delimited dimension list or single value - and put to Rect
Rect decodeRect(string s) {
    uint[6] values;
    int valueCount = 0;
    int start = 0;
    for (int i = 0; i <= s.length; i++) {
        if (i == s.length || s[i] == ',') {
            if (i > start) {
                string item = s[start .. i];
                values[valueCount++] = decodeDimension(item);
                if (valueCount >= 6)
                    break;
            }
            start = i + 1;
        }
    }
    if (valueCount == 1) // same value for all dimensions
        return Rect(values[0], values[0], values[0], values[0]);
    else if (valueCount == 2) // one value of horizontal, and one for vertical
        return Rect(values[0], values[1], values[0], values[1]);
    else if (valueCount == 4) // separate left, top, right, bottom
        return Rect(values[0], values[1], values[2], values[3]);
    Log.e("Invalid rect attribute value ", s);
    return Rect(0,0,0,0);
}

private import std.array : split;

/// Decode color list attribute, e.g.: "#84A, #99FFFF" -> [0x8844aa, 0x99ffff]
uint[] decodeFocusRectColors(string s) {
    if (s.equal("@null"))
        return [COLOR_UNSPECIFIED];
    string[] colors = split(s, ",");
    if (colors.length < 1)
        return null;
    uint[] res = new uint[colors.length];
    for (int i = 0; i < colors.length; i++) {
        uint cl = decodeHexColor(colors[i], COLOR_UNSPECIFIED);
        if (cl == COLOR_UNSPECIFIED)
            return null;
        res[i] = cl;
    }
    return res;
}

/// decode TextEllipsis value from theme or DML: none, start, middle, end (case insensitive)
TextEllipsis decodeTextEllipsis(string s) {
    switch (s.strip.toLower) {
        case "start": return TextEllipsis.Start;
        case "middle": return TextEllipsis.Middle;
        case "end": return TextEllipsis.End;
        case "none": return TextEllipsis.None;
        default:
            Log.e("Unknown ellipsize value: ", s);
            return TextEllipsis.None;
    }
}

unittest {
    assert(decodeTextEllipsis("end") == TextEllipsis.End);
    assert(decodeTextEllipsis("Middle") == TextEllipsis.Middle);
    assert(decodeTextEllipsis(" START ") == TextEllipsis.Start);
    assert(decodeTextEllipsis("none") == TextEllipsis.None);
}

/// parses string like "Left|VCenter" to bit set of Align flags
ubyte decodeAlignment(string s) {
    ubyte res = 0;
    int start = 0;
    for (int i = 0; i <= s.length; i++) {
        if (i == s.length || s[i] == '|') {
            if (i > start) {
                string item = s[start .. i];
                if (item.equal("Left"))
                    res |= Align.Left;
                else if (item.equal("Right"))
                    res |= Align.Right;
                else if (item.equal("Top"))
                    res |= Align.Top;
                else if (item.equal("Bottom"))
                    res |= Align.Bottom;
                else if (item.equal("HCenter"))
                    res |= Align.HCenter;
                else if (item.equal("VCenter"))
                    res |= Align.VCenter;
                else if (item.equal("Center"))
                    res |= Align.Center;
                else if (item.equal("TopLeft"))
                    res |= Align.TopLeft;
                else
                    Log.e("unknown Align value: ", item);
            }
            start = i + 1;
        }
    }
    return res;
}

/// parses string like "HotKeys|UnderlineHotKeysWhenAltPressed" to bit set of TextFlag flags
uint decodeTextFlags(string s) {
    uint res = 0;
    int start = 0;
    for (int i = 0; i <= s.length; i++) {
        if (i == s.length || s[i] == '|') {
            if (i > start) {
                string item = s[start .. i];
                if (item.equal("HotKeys"))
                    res |= TextFlag.HotKeys;
                else if (item.equal("UnderlineHotKeys"))
                    res |= TextFlag.UnderlineHotKeys;
                else if (item.equal("UnderlineHotKeysWhenAltPressed"))
                    res |= TextFlag.UnderlineHotKeysWhenAltPressed;
                else if (item.equal("Underline"))
                    res |= TextFlag.Underline;
                else if (item.equal("None"))
                    res = 0;
                else if (item.equal("Unspecified"))
                    res = TEXT_FLAGS_UNSPECIFIED;
                else if (item.equal("Parent"))
                    res = TEXT_FLAGS_USE_PARENT;
                else
                    Log.e("unknown text flag value: ", item);
            }
            start = i + 1;
        }
    }
    return res;
}

/// decode FontFamily item name to value
FontFamily decodeFontFamily(string s) {
    if (s.equal("SansSerif"))
        return FontFamily.SansSerif;
    if (s.equal("Serif"))
        return FontFamily.Serif;
    if (s.equal("Cursive"))
        return FontFamily.Cursive;
    if (s.equal("Fantasy"))
        return FontFamily.Fantasy;
    if (s.equal("MonoSpace"))
        return FontFamily.MonoSpace;
    if (s.equal("Unspecified"))
        return FontFamily.Unspecified;
    Log.e("unknown font family ", s);
    return FontFamily.SansSerif;
}

/// decode FontWeight item name to value
FontWeight decodeFontWeight(string s) {
    if (s.equal("bold"))
        return FontWeight.Bold;
    if (s.equal("normal"))
        return FontWeight.Normal;
    Log.e("unknown font weight ", s);
    return FontWeight.Normal;
}

/// decode layout dimension (FILL_PARENT, WRAP_CONTENT, or just size)
int decodeLayoutDimension(string s) {
    if (s.equal("FILL_PARENT") || s.equal("fill"))
        return FILL_PARENT;
    if (s.equal("WRAP_CONTENT") || s.equal("wrap"))
        return WRAP_CONTENT;
    return decodeDimension(s);
}

/// remove superfluous space characters from a border property
string sanitizeBorderProperty(string s) pure {
    string[] parts = s.split(',');
    foreach (ref part; parts)
        part = part.strip();
    string joined = parts.join(',');

    char[] res;
    // replace repeating space characters with one space
    import std.ascii : isWhite;
    bool isSpace;
    foreach (c; joined) {
        if (isWhite(c)) {
            if (!isSpace) {
                res ~= ' ';
                isSpace = true;
            }
        } else {
            res ~= c;
            isSpace = false;
        }
    }

    return cast(string)res;
}

/// remove superfluous space characters from a box shadow property
string sanitizeBoxShadowProperty(string s) pure {
    return sanitizeBorderProperty(s);
}

/// load style attributes from XML element
bool loadStyleAttributes(Style style, Element elem, bool allowStates) {
    //Log.d("Theme: loadStyleAttributes ", style.id, " ", elem.tag.attr);
    if ("backgroundImageId" in elem.attributes)
        style.backgroundImageId = elem.attrs["backgroundImageId"];
    if ("backgroundColor" in elem.attributes)
        style.backgroundColor = decodeHexColor(elem.attrs["backgroundColor"]);
    if ("textColor" in elem.attributes)
        style.textColor = decodeHexColor(elem.attrs["textColor"]);
    if ("margins" in elem.attributes)
        style.margins = decodeRect(elem.attrs["margins"]);
    if ("padding" in elem.attributes)
        style.padding = decodeRect(elem.attrs["padding"]);
    if ("border" in elem.attributes)
        style.border = sanitizeBorderProperty(elem.attrs["border"]);
    if ("boxShadow" in elem.attributes)
        style.boxShadow = sanitizeBoxShadowProperty(elem.attrs["boxShadow"]);
    if ("align" in elem.attributes)
        style.alignment = decodeAlignment(elem.attrs["align"]);
    if ("minWidth" in elem.attributes)
        style.minWidth = decodeDimension(elem.attrs["minWidth"]);
    if ("maxWidth" in elem.attributes)
        style.maxWidth = decodeDimension(elem.attrs["maxWidth"]);
    if ("minHeight" in elem.attributes)
        style.minHeight = decodeDimension(elem.attrs["minHeight"]);
    if ("maxHeight" in elem.attributes)
        style.maxHeight = decodeDimension(elem.attrs["maxHeight"]);
    if ("maxLines" in elem.attributes)
        style.maxLines = decodeDimension(elem.attrs["maxLines"]);
    if ("ellipsize" in elem.attributes)
        style.ellipsize = decodeTextEllipsis(elem.attrs["ellipsize"]);
    if ("fontFace" in elem.attributes)
        style.fontFace = elem.attrs["fontFace"];
    if ("fontFamily" in elem.attributes)
        style.fontFamily = decodeFontFamily(elem.attrs["fontFamily"]);
    if ("fontSize" in elem.attributes)
        style.fontSize = cast(int)decodeDimension(elem.attrs["fontSize"]);
    if ("fontWeight" in elem.attributes)
        style.fontWeight = cast(ushort)decodeFontWeight(elem.attrs["fontWeight"]);
    if ("layoutWidth" in elem.attributes)
        style.layoutWidth = decodeLayoutDimension(elem.attrs["layoutWidth"]);
    if ("layoutHeight" in elem.attributes)
        style.layoutHeight = decodeLayoutDimension(elem.attrs["layoutHeight"]);
    if ("alpha" in elem.attributes)
        style.alpha = decodeDimension(elem.attrs["alpha"]);
    if ("textFlags" in elem.attributes)
        style.textFlags = decodeTextFlags(elem.attrs["textFlags"]);
    if ("focusRectColors" in elem.attributes)
        style.focusRectColors = decodeFocusRectColors(elem.attrs["focusRectColors"]);
    foreach(item; elem.childNodes) {
        if (allowStates && item.tagName.equal("state")) {
            uint stateMask = 0;
            uint stateValue = 0;
            extractStateFlags(item.attrs, stateMask, stateValue);
            if (stateMask) {
                Style state = style.getOrCreateState(stateMask, stateValue);
                Log.d(item.attributes);
                loadStyleAttributes(state, item, false);
            }
        } else if (item.tagName.equal("drawable")) {
            // <drawable id="scrollbar_button_up" value="scrollbar_btn_up"/>
            string drawableid = attrValue(item, "id");
            string drawablevalue = attrValue(item, "value");
            if (drawableid)
                style.setCustomDrawable(drawableid, drawablevalue);
        } else if (item.tagName.equal("color")) {
            // <color id="buttons_panel_color" value="#303080"/>
            string colorid = attrValue(item, "id");
            string colorvalue = attrValue(item, "value");
            uint color = decodeHexColor(colorvalue, COLOR_TRANSPARENT);
            if (colorid)
                style.setCustomColor(colorid, color);
        } else if (item.tagName.equal("length")) {
            // <length id="overlap" value="2"/>
            string lenid = attrValue(item, "id");
            string lenvalue = attrValue(item, "value");
            uint len = decodeDimension(lenvalue);
            if (lenid.length > 0 && len > 0)
                style.setCustomLength(lenid, len);
        }
    }
    return true;
}

/**
 * load theme from XML document
 *
 * Sample:
 * ---
 * <?xml version="1.0" encoding="utf-8"?>
 * <theme id="theme_custom" parent="theme_default">
 *       <style id="BUTTON"
 *             backgroundImageId="btn_background"
 *          >
 *       </style>
 * </theme>
 * ---
 *
 */
bool loadTheme(Theme theme, XmlDocument doc, int level = 0) {
    if (!doc.root.tagName.equal("theme")) {
        Log.e("<theme> element should be main in theme file!");
        return false;
    }
    // <theme>
    string id = attrValue(doc.root, "id");
    string parent = attrValue(doc.root, "parent");
    theme.id = id;
    if (parent.length > 0) {
        // load base theme
        if (level < 3) // to prevent infinite recursion
            loadTheme(theme, parent, level + 1);
    }
    loadStyleAttributes(theme, doc.root, false);
    foreach(styleitem; doc.root.childNodes) {
        if (styleitem.tagName.equal("style")) {
            // load <style>
            string styleid = attrValue(styleitem, "id");
            string styleparent = attrValue(styleitem, "parent");
            if (styleid.length) {
                // create new style
                Style parentStyle = null;
                parentStyle = theme.get(styleparent);
                Style style = parentStyle.createSubstyle(styleid);
                loadStyleAttributes(style, styleitem, true);
            } else {
                Log.e("style without ID in theme file");
            }
        }
    }
    return true;
}

/// load theme from file
bool loadTheme(Theme theme, string resourceId, int level = 0) {

    string filename;
    try {
        filename = drawableCache.findResource(WIDGET_STYLE_CONSOLE ? "console_" ~ resourceId : resourceId);
        if (!filename || !filename.endsWith(".xml"))
            return false;
        string s = cast(string)loadResourceBytes(filename);
        if (!s) {
            Log.e("Cannot read XML resource ", resourceId, " from file ", filename);
            return false;
        }

        Log.d(s);

        // Check for well-formedness
        //check(s);

        // Make a DOM tree
        auto doc = new XmlDocument(s);

        return loadTheme(theme, doc);
    } catch (Exception e) {
        Log.e("Invalid XML resource ", resourceId);
        Log.e(e.msg);
        return false;
    }
}

/// load theme from XML file (null if failed)
Theme loadTheme(string resourceId) {
    Theme res = new Theme(resourceId);
    if (loadTheme(res, resourceId)) {
        res.id = resourceId;
        return res;
    }
    destroy(res);
    return null;
}

/// custom drawable attribute container for styles
class DrawableAttribute {
protected:
    string _id;
    string _drawableId;
    DrawableRef _drawable;
    bool _initialized;

public:
    this(string id, string drawableId) {
        _id = id;
        _drawableId = drawableId;
    }
    ~this() {
        if (inGCFinalizer()) return; // finalized by the GC: a leak, touch nothing (#975)
        clear();
    }
    @property string id() const { return _id; }
    @property string drawableId() const { return _drawableId; }
    @property void drawableId(string newDrawable) { _drawableId = newDrawable; clear(); }
    @property ref DrawableRef drawable() const {
        if (!_drawable.isNull)
            return (cast(DrawableAttribute)this)._drawable;
        (cast(DrawableAttribute)this)._drawable = drawableCache.get(_drawableId);
        (cast(DrawableAttribute)this)._initialized = true;
        return (cast(DrawableAttribute)this)._drawable;
    }
    void clear() {
        _drawable.clear();
        _initialized = false;
    }
    /// drops the cached drawable, which is loaded again on next use: after a theme change, from the cleared drawable
    /// cache (#1172)
    void onThemeChanged() {
        clear();
    }
}

unittest {
    // a custom drawable with a resource id is loaded again after a theme change (#1172)
    import dlangui.graphics.resources : _drawableCache, DrawableCache;
    DrawableCache saved = _drawableCache;
    _drawableCache = new DrawableCache();
    scope (exit) {
        destroy(_drawableCache);
        _drawableCache = saved;
    }
    auto attr = new DrawableAttribute("test1172", "#FF0000");
    scope (exit) destroy(attr);
    DrawableRef before = attr.drawable; // keeps the old object alive for the comparison
    scope (exit) before.clear();
    assert(!before.isNull);
    _drawableCache.clear(); // as Platform.onThemeChanged() does
    attr.onThemeChanged();
    DrawableRef after = attr.drawable;
    scope (exit) after.clear();
    assert(!after.isNull && after.get !is before.get);
}

/// returns custom drawable replacement id for specified id from current theme, or returns passed value if not found or no current theme
string overrideCustomDrawableId(string id) {
    string res = currentTheme ? currentTheme.customDrawableId(id) : id;
    return !res ? id : res;
}

shared static ~this() {
    currentTheme = null;
}




unittest {
    assert(sanitizeBorderProperty("   #aaa, 2  ") == "#aaa,2");
    assert(sanitizeBorderProperty("   #aaa, 2, 2, 2, 4") == "#aaa,2,2,2,4");
    assert(sanitizeBorderProperty("   #a aa  ,  2   4  ") == "#a aa,2 4");
}

/// widget's own style: state substyles follow theme switch and parent style id change (#729)
unittest {
    Theme savedTheme = _currentTheme;
    scope(exit) _currentTheme = savedTheme;

    Theme makeTheme(uint disabledColor, uint hoveredColor) {
        Theme t = new Theme("test");
        Style button = t.createSubstyle("BTN");
        button.textColor = 0x000000;
        button.createState(State.Enabled, 0).textColor = disabledColor;
        button.createState(State.Enabled | State.Hovered, State.Enabled | State.Hovered).textColor = hoveredColor;
        Style text = t.createSubstyle("TXT");
        text.createState(State.Enabled, 0).textColor = 0xA0000000;
        return t;
    }
    enum uint DISABLED = State.WindowFocused;
    enum uint HOVERED = State.Enabled | State.Hovered | State.WindowFocused;
    enum uint PRESSED = State.Enabled | State.Pressed | State.WindowFocused;

    Theme light = makeTheme(0x80000000, 0x006080);
    Theme dark = makeTheme(0x60FFFFFF, 0xE0E080);
    _currentTheme = light;
    Style own = light.modifyStyle("BTN");
    scope(exit) {
        destroy(own);
        destroy(light);
        destroy(dark);
    }
    own.textColor = 0x0000C0;
    own.getOrCreateState(State.Pressed, State.Pressed).textColor = 0x00FF00; // state added by application
    assert(own.forState(DISABLED).textColor == 0x80000000);
    assert(own.forState(HOVERED).textColor == 0x006080);
    assert(own.forState(PRESSED).textColor == 0x00FF00);

    // theme switch: states come from the new theme, own values are kept
    _currentTheme = dark;
    own.updateStatesFromParent(); // done by the currentTheme setter, which would destroy the old theme
    assert(own.textColor == 0x0000C0);
    assert(own.forState(DISABLED).textColor == 0x60FFFFFF);
    assert(own.forState(HOVERED).textColor == 0xE0E080);
    assert(own.forState(PRESSED).textColor == 0x00FF00);

    // parent style id change: states of the new parent
    own.parentStyleId = "TXT";
    assert(own.forState(DISABLED).textColor == 0xA0000000);
    assert(own.forState(HOVERED).textColor == 0x0000C0); // no hovered state in TXT: own normal color
    assert(own.forState(PRESSED).textColor == 0x00FF00);
}

/// state styles: own states merged over the parent's ones with the same mask and value, the parent's other states
/// kept; properties not set in a state come from the style itself (#848)
unittest {
    Theme savedTheme = _currentTheme;
    scope(exit) _currentTheme = savedTheme;
    Theme t = new Theme("test");
    _currentTheme = t;
    scope(exit) destroy(t);
    enum uint NORMAL = State.Enabled;
    enum uint HOVERED = State.Enabled | State.Hovered;
    enum uint DISABLED = 0;

    Style button = t.createSubstyle("BUTTON").textColor(0x000000).fontSize(12).backgroundImageId("btn");
    button.createState(State.Enabled | State.Hovered, State.Enabled | State.Hovered)
        .textColor(0x0000FF).backgroundImageId("btn_hovered");
    button.createState(State.Enabled, 0).textColor(0x808080);

    // no own states: the parent's states, the rest from the style (the issue's example)
    Style child = button.createSubstyle("CHILD").textColor(0xFF0000).fontSize(20).padding(Rect(8, 8, 8, 8));
    assert(child.forState(HOVERED).textColor == 0x0000FF); // the parent's state value wins over own normal value
    assert(child.forState(HOVERED).fontSize == 20);
    assert(child.forState(HOVERED).backgroundImageId == "btn_hovered");
    assert(child.forState(DISABLED).textColor == 0x808080);
    assert(child.forState(NORMAL) is child);

    // a state redefined partially: the properties it sets over the parent's state, one merged state
    Style dark = button.createSubstyle("DARK").textColor(0xFFFFFF).backgroundImageId("btn_dark");
    dark.createState(State.Enabled | State.Hovered, State.Enabled | State.Hovered).backgroundImageId("btn_dark_hovered");
    assert(dark.forState(HOVERED).backgroundImageId == "btn_dark_hovered");
    assert(dark.forState(HOVERED).textColor == 0x0000FF);
    assert(dark.forState(DISABLED).textColor == 0x808080); // a state only the parent has
    assert(dark.forState(DISABLED).backgroundImageId == "btn_dark");
    assert(dark.mergedStates().length == 2);

    // own states come first: an own pressed state wins over the parent's hovered one
    Style pressing = button.createSubstyle("PRESSING");
    pressing.createState(State.Pressed, State.Pressed).textColor(0x00FF00);
    assert(pressing.forState(HOVERED | State.Pressed).textColor == 0x00FF00);
    assert(pressing.forState(HOVERED).textColor == 0x0000FF);

    // the same state defined twice in one style: one merged state, the later values win
    Style twice = t.createSubstyle("TWICE");
    twice.createState(State.Hovered, State.Hovered).textColor(0x111111).fontSize(30);
    twice.createState(State.Hovered, State.Hovered).textColor(0x222222);
    assert(twice.forState(State.Hovered).textColor == 0x222222);
    assert(twice.forState(State.Hovered).fontSize == 30);
    assert(twice.mergedStates().length == 1);

    // through a style without states, from the grandparent
    Style grandChild = child.createSubstyle("GRANDCHILD").fontSize(25);
    assert(grandChild.forState(HOVERED).textColor == 0x0000FF);
    assert(grandChild.forState(HOVERED).fontSize == 25);

    // changes after first use: a parent's state value, a new parent state
    button.forState(HOVERED).textColor; // merged states built
    button.createState(State.Enabled | State.Hovered, State.Enabled | State.Hovered); // same key: merged into one
    button.getOrCreateState(State.Enabled | State.Hovered, State.Enabled | State.Hovered).textColor(0x0000C0);
    assert(grandChild.forState(HOVERED).textColor == 0x0000C0);
    assert(dark.forState(HOVERED).textColor == 0x0000C0);
    button.createState(State.Focused, State.Focused).textColor(0x00C000);
    assert(grandChild.forState(State.Focused | State.Enabled).textColor == 0x00C000);

    // a redefined state keeps the parent's priority; states the parent doesn't have come first
    Style ordered = t.createSubstyle("ORDERED");
    ordered.createState(State.Pressed, State.Pressed).textColor(0x000001);
    ordered.createState(State.Hovered, State.Hovered).textColor(0x000002);
    Style redefining = ordered.createSubstyle("REDEFINING");
    redefining.createState(State.Hovered, State.Hovered).textColor(0x000003);
    redefining.createState(State.Focused, State.Focused).textColor(0x000004);
    assert(redefining.forState(State.Pressed | State.Hovered).textColor == 0x000001);
    assert(redefining.forState(State.Hovered).textColor == 0x000003);
    assert(redefining.forState(State.Focused | State.Pressed).textColor == 0x000004);

    // a rebuild updates the merged states in place
    Style hovered = dark.forState(HOVERED);
    button.getOrCreateState(State.Enabled | State.Hovered, State.Enabled | State.Hovered).textColor(0x0000A0);
    assert(dark.forState(HOVERED) is hovered);
    assert(hovered.textColor == 0x0000A0);

    // a background change of the style clears the background cached by its merged states
    Style colored = t.createSubstyle("COLORED").backgroundColor(0x111111);
    colored.createState(State.Hovered, State.Hovered).textColor(0x222222);
    assert(!colored.forState(State.Hovered).backgroundDrawable.isNull);
    colored.backgroundColor(0x333333);
    assert(colored.forState(State.Hovered)._backgroundDrawable.isNull);
    assert(colored.forState(State.Hovered).backgroundColor == 0x333333);

    // a parent style id change of a style without children rebuilds only its own merged states
    Style own = t.modifyStyle("BUTTON");
    scope(exit) destroy(own);
    assert(own.forState(HOVERED).textColor == 0x0000A0);
    immutable size_t revision = Style._statesRevision;
    own.parentStyleId = "ORDERED";
    assert(Style._statesRevision == revision);
    assert(own.forState(State.Hovered).textColor == 0x000002);
    own.parentStyleId = "ORDERED";
    assert(own.forState(State.Hovered).textColor == 0x000002);

    // a parent change of a theme style reaches the own styles deriving from it
    Style lone = t.createSubstyle("LONE");
    Style ownLone = t.modifyStyle("LONE");
    scope(exit) destroy(ownLone);
    assert(ownLone.forState(HOVERED) is ownLone);
    lone.parentStyleId = "BUTTON";
    assert(ownLone.forState(HOVERED).textColor == 0x0000A0);

    // merged states of an own style are built without a current theme
    Style ownStates = t.modifyStyle("BUTTON");
    scope(exit) destroy(ownStates);
    ownStates.createState(State.Checked, State.Checked).textColor(0x000005);
    {
        _currentTheme = null;
        scope(exit) _currentTheme = t;
        assert(ownStates.forState(State.Checked).textColor == 0x000005);
    }
}

/// theme styles inherit properties not set in them from their parent= style, recursively (#814)
unittest {
    Theme savedTheme = _currentTheme;
    scope(exit) _currentTheme = savedTheme;
    Theme t = new Theme("test");
    _currentTheme = t;
    scope(exit) destroy(t);
    loadTheme(t, new XmlDocument(q{<?xml version="1.0" encoding="utf-8"?>
        <theme id="test">
            <style id="BASE" align="Center" margins="1,2,3,4" padding="5" textFlags="UnderlineHotKeys" alpha="16"/>
            <style id="CHILD" parent="BASE" textColor="#102030"/>
            <style id="GRANDCHILD" parent="CHILD" align="Right|VCenter" textFlags="None"/>
            <style id="PLAIN" margins="7"/>
        </theme>}));
    Style child = t.get("CHILD");
    assert(child.alignment == Align.Center);
    assert(child.margins == Rect(1, 2, 3, 4));
    assert(child.padding == Rect(5, 5, 5, 5));
    assert(child.textFlags == TextFlag.UnderlineHotKeys);
    assert(child.alpha == 16);
    Style grandChild = t.get("GRANDCHILD");
    assert(grandChild.alignment == (Align.Right | Align.VCenter));
    assert(grandChild.margins == Rect(1, 2, 3, 4));
    assert(grandChild.padding == Rect(5, 5, 5, 5));
    assert(grandChild.textFlags == 0);
    assert(grandChild.alpha == 16);
    assert(grandChild.textColor == 0x102030);
    // without parent=, the theme's defaults
    Style plain = t.get("PLAIN");
    assert(plain.alignment == Align.TopLeft);
    assert(plain.margins == Rect(7, 7, 7, 7));
    assert(plain.padding == Rect(0, 0, 0, 0));
    assert(plain.textFlags == 0);
    assert(plain.alpha == 0);
    // a derived theme redefining a style keeps the values it doesn't set
    loadTheme(t, new XmlDocument(q{<?xml version="1.0" encoding="utf-8"?>
        <theme id="test2">
            <style id="PLAIN" textColor="#405060"/>
        </theme>}));
    assert(plain.margins == Rect(7, 7, 7, 7));
    assert(plain.textColor == 0x405060);
    // widget's own style: inherits through the whole chain too
    Style own = t.modifyStyle("GRANDCHILD");
    scope(exit) destroy(own);
    assert(own.margins == Rect(1, 2, 3, 4));
    assert(own.padding == Rect(5, 5, 5, 5));
    assert(own.alpha == 16);
}

/// the style ids of the STYLE_* constants (STYLE_COLOR_*: color ids) exist in the standard themes (#728)
unittest {
    import std.regex : matchAll, regex;
    static bool[string] ids(string xml, string tag) {
        bool[string] res;
        foreach (m; matchAll(xml, regex(`<` ~ tag ~ `\s+id="([^"]+)"`)))
            res[m[1]] = true;
        return res;
    }
    static bool[string] merged(bool[string] a, bool[string] b) {
        bool[string] res = a.dup;
        foreach (k, v; b)
            res[k] = v;
        return res;
    }
    // theme_dark has parent="theme_default"
    immutable string light = import("res/theme_default.xml");
    immutable string dark = import("res/theme_dark.xml");
    immutable string console = import("res/console_theme_default.xml");
    bool[string][string] styles = [
        "theme_default": ids(light, "style"),
        "theme_dark": merged(ids(light, "style"), ids(dark, "style")),
        "console_theme_default": ids(console, "style"),
    ];
    bool[string][string] colors = [
        "theme_default": ids(light, "color"),
        "theme_dark": merged(ids(light, "color"), ids(dark, "color")),
        "console_theme_default": ids(console, "color"),
    ];
    // not needed in console builds: the message bar icon exists only in GUI builds
    bool[string] consoleExceptions = [
        STYLE_EDIT_MESSAGE_BAR_ICON: true,
    ];
    string missing;
    size_t checked;
    static foreach (name; __traits(allMembers, dlangui.widgets.styles)) {
        static if (name.length > 6 && name[0 .. 6] == "STYLE_"
                && is(typeof(__traits(getMember, dlangui.widgets.styles, name)) : const(string))) {{
            string id = __traits(getMember, dlangui.widgets.styles, name);
            checked++;
            foreach (theme, themeIds; name.startsWith("STYLE_COLOR_") ? colors : styles) {
                if (theme == "console_theme_default" && id in consoleExceptions)
                    continue;
                if (id !in themeIds)
                    missing ~= "\n  " ~ theme ~ ": " ~ name ~ " = \"" ~ id ~ "\"";
            }
        }}
    }
    assert(checked > 80, "STYLE_* constants not found");
    assert(!missing.length, "style ids of STYLE_* constants missing in the standard themes:" ~ missing);
}

/// the console fallback theme frames EditLine and EditBox with text drawables, in another color when focused (#1170)
static if (WIDGET_STYLE_CONSOLE) unittest {
    import dlangui.graphics.resources : createTextDrawable;
    import std.algorithm.searching : canFind;
    Theme theme = createDefaultTheme();
    scope(exit) destroy(theme);
    foreach (id; [STYLE_EDIT_LINE, STYLE_EDIT_BOX]) {
        Style normal = theme.get(id);
        Style focused = normal.forState(State.Focused);
        // yellow when focused, as in console_theme_default.xml
        assert(focused.backgroundImageId.canFind("0xFFFF00") && !normal.backgroundImageId.canFind("0xFFFF00"), id);
        foreach (drawableId; [normal.backgroundImageId, focused.backgroundImageId]) {
            Drawable d = createTextDrawable(drawableId);
            assert(d !is null, id ~ ": " ~ drawableId);
            destroy(d);
        }
    }
}

/// every drawable of the console fallback theme is a text drawable, @null or a console resource, and LOG_WIDGET and
/// LIST_BOX are defined (#1211)
static if (WIDGET_STYLE_CONSOLE) unittest {
    import dlangui.graphics.resources : createTextDrawable;
    import std.algorithm.searching : canFind;
    import std.path : baseName, stripExtension;
    import std.string : lineSplitter, strip;
    bool[string] resources; // ids of the embedded console resources
    foreach (line; import("console_standard_resources.list").lineSplitter)
        if (line.strip.length)
            resources[line.strip.baseName.stripExtension] = true;
    Theme theme = createDefaultTheme();
    scope(exit) destroy(theme);
    string bad;
    void check(string where, string drawableId) {
        if (!drawableId.length || drawableId == COLOR_DRAWABLE || drawableId == "@null" || drawableId in resources)
            return;
        if (drawableId[0] == '{') {
            Drawable d = createTextDrawable(drawableId);
            if (d !is null) {
                destroy(d);
                return;
            }
        }
        bad ~= "\n  " ~ where ~ ": " ~ drawableId;
    }
    void checkStyle(string where, Style style) {
        check(where, style._backgroundImageId);
        foreach (key, attr; style._customDrawables._customDrawables)
            check(where ~ " " ~ key, attr.drawableId);
        foreach (state; style._substates)
            checkStyle(where ~ " (state)", state);
    }
    checkStyle("theme", theme);
    foreach (id, style; theme._byId)
        checkStyle(id, style);
    assert(!bad.length, "drawables of the console fallback theme that aren't console drawables:" ~ bad);
    assert(theme._byId.get(STYLE_LOG_WIDGET, null) && theme.get(STYLE_LOG_WIDGET).parentStyle is theme.get(STYLE_EDIT_BOX));
    assert(theme._byId.get(STYLE_LIST_BOX, null) && theme.get(STYLE_LIST_BOX).backgroundImageId.canFind("┌─┐"));
}

/// the fallback theme has the custom colors of the standard theme file: same ids, values and styles (#1133)
unittest {
    import std.algorithm.searching : startsWith;
    import std.format : format;
    static if (WIDGET_STYLE_CONSOLE)
        immutable string xml = import("res/console_theme_default.xml");
    else
        immutable string xml = import("res/theme_default.xml");
    Theme fromFile = new Theme("test1133");
    scope(exit) destroy(fromFile);
    immutable bool loaded = loadTheme(fromFile, new XmlDocument(xml));
    assert(loaded);
    Theme fallback = createDefaultTheme();
    scope(exit) destroy(fallback);
    static string diff(string where, const uint[string] expected, const uint[string] actual) {
        string res;
        foreach (id, color; expected) {
            if (id.startsWith("sample_color_"))
                continue; // examples of the color formats, used by nothing
            if (const(uint)* p = id in actual) {
                if (*p != color)
                    res ~= format("\n  %s%s: %08X, %08X in the file", where, id, *p, color);
            } else {
                res ~= "\n  " ~ where ~ id ~ ": missing";
            }
        }
        foreach (id, color; actual)
            if (id !in expected)
                res ~= "\n  " ~ where ~ id ~ ": not in the file";
        return res;
    }
    string res = diff("", fromFile._customColors, fallback._customColors);
    bool[string] styleIds;
    foreach (id, style; fromFile._byId)
        styleIds[id] = true;
    foreach (id, style; fallback._byId)
        styleIds[id] = true;
    foreach (id, _; styleIds) {
        Style expected = fromFile._byId.get(id, null);
        Style actual = fallback._byId.get(id, null);
        res ~= diff(id ~ " ", expected ? expected._customColors : null, actual ? actual._customColors : null);
    }
    assert(!res.length, "custom colors of the fallback theme differ from " ~ (WIDGET_STYLE_CONSOLE
            ? "console_theme_default.xml" : "theme_default.xml") ~ ":" ~ res);
}

// a background change of a theme style reaches the styles that inherit it: derived styles, widget own styles and
// their states (#1003)
unittest {
    Theme t = new Theme("test1003");
    Theme saved = _currentTheme;
    _currentTheme = t;
    scope(exit) {
        _currentTheme = saved;
        destroy(t);
    }
    Style button = t.createSubstyle("BUTTON").backgroundColor(0xFF0000);
    Style child = button.createSubstyle("CHILD"); // no background of its own
    child.createState(State.Hovered, State.Hovered).textColor(0x00FF00);
    Style own = t.modifyStyle("CHILD"); // a widget's own style
    scope(exit) destroy(own);
    const(Style)[] styles = [child, child.forState(State.Hovered), own, own.forState(State.Hovered)];
    DrawableRef[4] before; // a static array: appending Refs would leave copies to the GC (#900)
    foreach (i, st; styles)
        before[i] = st.backgroundDrawable; // cached
    foreach (i, st; styles)
        assert(st.backgroundDrawable.get is before[i].get); // still cached
    button.backgroundColor(0x0000FF);
    foreach (i, st; styles)
        assert(st.backgroundDrawable.get !is before[i].get); // built again
    foreach (ref d; before)
        d.clear();
    // a widget's own style changing its background doesn't invalidate the caches of other styles
    DrawableRef childBg = child.backgroundDrawable;
    scope(exit) childBg.clear();
    own.backgroundColor(0x00FFFF);
    assert(child.backgroundDrawable.get is childBg.get);
}
