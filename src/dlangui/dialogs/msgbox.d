// Written in the D programming language.

/**
This module contains common Dialog implementation.


Synopsis:

----
import dlangui.dialogs.msgbox;

// show message box with single Ok button
window.showMessageBox(UIString("Dialog title"d), UIString("Some message"d));

// show message box with OK and CANCEL buttons, cancel by default, and handle its result
window.showMessageBox(UIString("Dialog title"d), UIString("Some message"d), [ACTION_OK, ACTION_CANCEL], 1, delegate bool(const Action a) {
    if (a.id == StandardAction.Ok)
        Log.d("OK pressed");
    else if (a.id == StandardAction.Cancel)
        Log.d("CANCEL pressed");
    return true;
});

----

Copyright: Vadim Lopatin, 2014
License:   Boost License 1.0
Authors:   Vadim Lopatin, coolreader.org@gmail.com
*/
module dlangui.dialogs.msgbox;

import dlangui.core.i18n;
import dlangui.core.signals;
import dlangui.core.stdaction;
import dlangui.widgets.layouts;
import dlangui.widgets.controls;
import dlangui.platforms.common.platform;
import dlangui.dialogs.dialog;

/// Message box
class MessageBox : Dialog {
    protected UIString _message;
    protected const(Action)[] _actions;
    this(UIString caption, UIString message, Window parentWindow = null, const(Action) [] buttons = [ACTION_OK], int defaultButtonIndex = 0, bool delegate(const Action result) handler = null) {
        super(caption, parentWindow, DialogFlag.Modal | (Platform.instance.uiDialogDisplayMode & DialogDisplayMode.messageBoxInPopup ? DialogFlag.Popup : 0));
        _message = message;
        _actions = buttons;
        _defaultButtonIndex = defaultButtonIndex;
        // always set: without a dialogResult handler, a dialog window passes the pressed button's action to the
        // parent window, where e.g. a dialog with the same button closes (#1109); a message box only calls handler
        dialogResult = delegate (Dialog dlg, const Action action) {
            if (handler)
                handler(action);
        };
    }
    /// override to implement creation of dialog controls
    override void initialize() {
        TextWidget msg = new MultilineTextWidget("msg", _message);
        _messageWidget = msg;
        // 8 pt: 10 px at 100% scaling, follows the screen DPI (#840)
        padding(WIDGET_STYLE_CONSOLE ? Rect(10, 10, 10, 10) : makePointSize(Rect(8, 8, 8, 8)));
        msg.padding(WIDGET_STYLE_CONSOLE ? Rect(10, 10, 10, 10) : makePointSize(Rect(8, 8, 8, 8)));
        _initialParentWidth = _parentWindow ? _parentWindow.width : 0;
        _initialDpi = SCREEN_DPI;
        addChild(msg);
        addChild(createButtonsPanel(_actions, _defaultButtonIndex, 0));
    }

    private TextWidget _messageWidget;
    private int _initialParentWidth;
    private int _initialDpi;

    /// long lines wrap (#1461); the limit is set here because it follows the screen DPI
    override void measure(int parentWidth, int parentHeight) {
        if (_messageWidget) {
            immutable bool popup = (_flags & DialogFlag.Popup) != 0;
            // a popup follows its window's width; a dialog window keeps its size when the parent window's changes
            immutable int width = popup && _parentWindow ? _parentWindow.width
                : _initialParentWidth * SCREEN_DPI / _initialDpi;
            immutable int limit = maxBoxWidth(width, popup) - padding.left - padding.right;
            if (_messageWidget.maxWidth != limit)
                _messageWidget.maxWidth = limit;
        }
        super.measure(parentWidth, parentHeight);
    }

    /**
        The largest width of a message box (#1461): 4/5 of the parent window's (0: no parent window), but at least 480
        pixels at 100% scaling, for small windows; in popup mode, it is never wider than the window. Console: the whole
        window.
    */
    protected static int maxBoxWidth(int parentWidth, bool popup) {
        import std.algorithm : max, min;
        static if (WIDGET_STYLE_CONSOLE)
            return parentWidth > 0 ? parentWidth : 80;
        else {
            immutable int smallest = scaledPixels(480);
            if (parentWidth <= 0)
                return scaledPixels(800);
            return max(parentWidth * 4 / 5, popup ? min(smallest, parentWidth) : smallest);
        }
    }
}

// the largest width of a message box (#1461)
static if (!WIDGET_STYLE_CONSOLE) unittest {
    immutable int smallest = scaledPixels(480);
    assert(MessageBox.maxBoxWidth(smallest * 5, true) == smallest * 4);
    assert(MessageBox.maxBoxWidth(smallest * 5, false) == smallest * 4);
    // small windows: a popup isn't wider than its window, a dialog window can be
    assert(MessageBox.maxBoxWidth(smallest, true) == smallest);
    assert(MessageBox.maxBoxWidth(smallest / 2, true) == smallest / 2);
    assert(MessageBox.maxBoxWidth(smallest / 2, false) == smallest);
    assert(MessageBox.maxBoxWidth(0, false) > smallest);
}
