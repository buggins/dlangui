// Written in the D programming language.

/**
This module contains definition for main widget for usual application - with menu and status bar.

When you need MainMenu, StatusBar, Toolbars in your app, reuse this class.

Synopsis:

----
import dlangui.widgets.appframe;

----

Copyright: Vadim Lopatin, 2015
License:   Boost License 1.0
Authors:   Vadim Lopatin, coolreader.org@gmail.com
*/
module dlangui.widgets.appframe;

import dlangui.widgets.widget;
import dlangui.widgets.menu;
import dlangui.widgets.layouts;
import dlangui.widgets.statusline;
import dlangui.widgets.toolbars;
import dlangui.core.files;
import dlangui.core.settings;
import std.path;

/// to update status for background operation in AppFrame
class BackgroundOperationWatcher {

    protected AppFrame _frame;
    protected bool _cancelRequested;
    protected bool _finished;

    this(AppFrame frame) {
        _frame = frame;
    }

    /// returns cancel status
    @property bool cancelRequested() { return _cancelRequested; }
    /// returns description of background operation to show in status line
    @property dstring description() { return null; }
    /// returns icon of background operation to show in status line
    @property string icon() { return null; }
    /// returns desired update interval
    @property long updateInterval() { return 100; }
    /// update background operation status
    void update() {
        // do some work here
        // when task is done or cancelled, finished should return true
        // either simple update of status or some real work can be done here
        if (_frame.statusLine)
            _frame.statusLine.setBackgroundOperationStatus(icon, description);
    }
    /// request cancel - once cancelled, finished should return true
    void cancel() {
        _cancelRequested = true;
    }
    /// return true when task is done - to remove it from AppFrame
    @property bool finished() {
        return _finished;
    }
    /// will be called by app frame when BackgroundOperationWatcher is to be removed
    void removing() {
        // in this handler, you can post new background operation to AppFrame
        if (_frame.statusLine)
            _frame.statusLine.setBackgroundOperationStatus(null, null);
    }
}

/// base class for application frame with main menu, status line, toolbars
class AppFrame : VerticalLayout, MenuItemClickHandler, MenuItemActionHandler {
    protected MainMenu _mainMenu;
    protected StatusLine _statusLine;
    protected ToolBarHost _toolbarHost;
    protected Widget _body;
    protected BackgroundOperationWatcher _currentBackgroundOperation;
    protected ulong _currentBackgroundOperationTimer;


    this() {
        super("APP_FRAME");
        layoutWidth = FILL_PARENT;
        layoutHeight = FILL_PARENT;
        _appName = "dlangui";
        initialize();
    }

    protected string _appName;
    /// override to return some identifier for app, e.g. to use as settings directory name
    @property string appCodeName() {
        return _appName;
    }
    /// override to return some identifier for app, e.g. to use as settings directory name
    @property AppFrame appCodeName(string name) {
        _appName = name;
        return this;
    }

    protected string _settingsDir;
    /// Application settings directory; by default, returns .appcodename directory in user's home directory (e.g. /home/user/.appcodename, C:\Users\User\AppData\Roaming\.appcodename); override to change it
    @property string settingsDir() {
        if (!_settingsDir)
            _settingsDir = appDataPath("." ~ appCodeName);
        return _settingsDir;
    }

    protected SettingsFile _shortcutSettings;
    /// returns shortcuts settings object
    @property SettingsFile shortcutSettings() {
        if (!_shortcutSettings) {
            _shortcutSettings = new SettingsFile(buildNormalizedPath(settingsDir, "shortcuts.json"));
        }
        return _shortcutSettings;
    }

    /// Sets the shortcuts of the actions in the settings. Can be called again after changes: actions that aren't in the
    /// settings any more keep theirs unless `resetActionAccelerators()` or `clearActionAcceleratorsMap()` is called before
    bool applyShortcutsSettings() {
        if (shortcutSettings.loaded) {
            foreach(key, value; _shortcutSettings.setting.map) {
                int actionId = actionNameToId(key);
                if (actionId == 0) {
                    Log.e("applyShortcutsSettings: Unknown action name: ", key);
                } else {
                    Accelerator[] accelerators;
                    if (readShortcutSetting(key, value, accelerators))
                        setActionAccelerators(actionId, accelerators);
                }
            }
            return true;
        }
        return false;
    }

    /// set shortcut settings from actions and save to file - useful for initial settings file version creation
    bool saveShortcutsSettings(const(Action)[] actions) {
        shortcutSettings.setting.clear();
        foreach(a; actions)
            writeShortcutSetting(shortcutSettings.setting, a);
        return shortcutSettings.save();
    }

    /// timer handler
    override bool onTimer(ulong timerId) {
        if (timerId == _currentBackgroundOperationTimer) {
            if (_currentBackgroundOperation) {
                _currentBackgroundOperation.update();
                if (_currentBackgroundOperation.finished) {
                    _currentBackgroundOperation.removing();
                    destroy(_currentBackgroundOperation);
                    _currentBackgroundOperation = null;
                    _currentBackgroundOperationTimer = 0;
                    requestActionsUpdate();
                    return false;
                }
                return true;
            } else {
                _currentBackgroundOperationTimer = 0;
            }
        }
        return false; // stop timer
    }

    /// set background operation to show in status
    void setBackgroundOperation(BackgroundOperationWatcher op) {
        if (_currentBackgroundOperation) {
            _currentBackgroundOperation.removing();
            destroy(_currentBackgroundOperation);
            _currentBackgroundOperation = null;
        }
        _currentBackgroundOperation = op;
        if (op)
            _currentBackgroundOperationTimer = setTimer(op.updateInterval);
        requestActionsUpdate();
    }

    /// main menu widget
    @property MainMenu mainMenu() { return _mainMenu; }
    /// status line widget
    @property StatusLine statusLine() { return _statusLine; }
    /// tool bar host
    @property ToolBarHost toolbars() { return _toolbarHost; }
    /// body widget
    @property Widget frameBody() { return _body; }

    /// map key to action
    override Action findKeyAction(uint keyCode, uint flags) {
        if (_mainMenu) {
            Action action = _mainMenu.findKeyAction(keyCode, flags);
            if (action)
                return action;
        }
        return super.findKeyAction(keyCode, flags);
    }

    /// ditto, for shortcuts with two steps
    override Action findStepsAction(const Accelerator pressed) {
        Action action = _mainMenu ? _mainMenu.findStepsAction(pressed) : null;
        return action ? action : super.findStepsAction(pressed);
    }

    protected void initialize() {
        _mainMenu = createMainMenu();
        _toolbarHost = createToolbars();
        _statusLine = createStatusLine();
        _body = createBody();
        _body.focusGroup = true;
        if (_mainMenu) {
            _mainMenu.menuItemClick = &onMenuItemClick;
            addChild(_mainMenu);
        }
        if (_toolbarHost)
            addChild(_toolbarHost);
        addChild(_body);
        if (_statusLine)
            addChild(_statusLine);
        updateShortcuts();
    }

    /// override it
    protected void updateShortcuts() {
    }

    /// override to handle main menu commands
    override bool onMenuItemClick(MenuItem item) {
        // default handling: call Action handler
        return onMenuItemAction(item.action);
    }

    /// override to handle main menu actions
    override bool onMenuItemAction(const Action action) {
        // default handling: dispatch action using window (first offered to focused control, then to main widget)
        return window.dispatchAction(action);
    }

    /// create main menu
    protected MainMenu createMainMenu() {
        return new MainMenu(new MenuItem());
    }


    /// create app toolbars
    protected ToolBarHost createToolbars() {
        ToolBarHost res = new ToolBarHost();
        return res;
    }


    /// create app status line widget
    protected StatusLine createStatusLine() {
        return new StatusLine();
    }

    /// create app body widget
    protected Widget createBody() {
        Widget res = new Widget("APP_FRAME_BODY");
        res.layoutWidth(FILL_PARENT).layoutHeight(FILL_PARENT);
        return res;
    }

    /// override to handle specific actions
    override bool handleAction(const Action a) {
        return false;
    }

}

/// In the shortcut settings (`shortcuts.json`): the action has no shortcut, not even its own one from the code.
/// Example: `"EditorActions.SelectAll": "none"`
enum string NO_SHORTCUT = "none";

/// Reads the shortcuts of an action from the settings: a text, or an array of texts; `NO_SHORTCUT`, an empty array or an
/// empty text: none. False if nothing in it can be parsed: the action keeps the shortcuts it has
private bool readShortcutSetting(string name, Setting value, out Accelerator[] accelerators) {
    import std.string : strip;
    import std.uni : sicmp;
    string[] texts;
    if (value.isArray) {
        foreach (i; 0 .. value.length)
            texts ~= value[cast(int)i].str;
    } else if (!value.isString) {
        Log.e("applyShortcutsSettings: neither a text nor an array: ", name);
        return false;
    } else if (value.str.length) {
        texts = [value.str];
    }
    bool none = !texts.length;
    foreach (text; texts) {
        Accelerator a;
        if (a.parse(text))
            accelerators ~= a;
        else if (sicmp(text.strip, NO_SHORTCUT) == 0)
            none = true;
        else
            Log.e("applyShortcutsSettings: cannot parse accelerator: ", text, " of ", name);
    }
    return accelerators.length || none;
}

/// Writes the shortcuts of an action to the settings; without shortcuts: `NO_SHORTCUT` if its own ones were removed, else
/// nothing
private void writeShortcutSetting(Setting settings, const Action a) {
    string name = actionIdToName(a.id);
    const(Accelerator)[] acc = a.accelerators;
    if (!name || (!acc.length && !hasActionAccelerators(a.id)))
        return;
    if (!acc.length) {
        settings[name] = NO_SHORTCUT;
    } else if (acc.length == 1) {
        settings[name] = acc[0].toString;
    } else {
        string[] texts;
        foreach (accel; acc)
            texts ~= accel.toString;
        settings[name] = texts;
    }
}

/// Shortcuts in the settings: one, several, none (#1485)
unittest {
    enum FrameTestActions : int { None, One = 1_485_101, Several, Removed, NoShortcut }
    registerActionEnum!FrameTestActions();
    scope (exit) {
        foreach (id; FrameTestActions.One .. FrameTestActions.max + 1)
            resetActionAccelerators(id);
    }
    auto several = new Action(FrameTestActions.Several, KeyCode.F3, 0).addAccelerator(KeyCode.F4, KeyFlag.Shift);
    auto actions = [new Action(FrameTestActions.One, KeyCode.F2, 0), several, new Action(FrameTestActions.Removed, KeyCode.F5, 0),
            new Action(FrameTestActions.NoShortcut)];
    setActionAccelerators(FrameTestActions.Removed, null);
    auto settings = new Setting();
    foreach (a; actions)
        writeShortcutSetting(settings, a);
    // as in the file
    string json = settings.toJSON(true);
    settings = new Setting();
    settings.parseJSON(json);
    assert(settings["FrameTestActions.One"].str == "F2");
    assert(settings["FrameTestActions.Several"].strArray == ["F3", "Shift+F4"]);
    assert(settings["FrameTestActions.Removed"].str == "none");
    assert(settings["FrameTestActions.NoShortcut"] is null);
    foreach (a; actions) {
        Setting value = settings[actionIdToName(a.id)];
        if (!value)
            continue;
        Accelerator[] acc;
        assert(readShortcutSetting("", value, acc) && acc == a.accelerators);
    }
    // what can't be parsed isn't taken for "no shortcut"
    Accelerator[] acc;
    settings["wrong"] = "Ctrl+NoSuchKey";
    settings["half"] = ["Ctrl+NoSuchKey", "F2"];
    settings["empty"] = "";
    assert(!readShortcutSetting("wrong", settings["wrong"], acc));
    assert(readShortcutSetting("half", settings["half"], acc) && acc == [Accelerator(KeyCode.F2, 0)]);
    assert(readShortcutSetting("empty", settings["empty"], acc) && !acc.length);
    // "none", an empty array; a shortcut next to "none" counts
    settings = new Setting();
    settings.parseJSON(`{"a": "none", "b": " None", "c": ["none"], "d": [], "e": ["none", "F2"]}`);
    foreach (name; ["a", "b", "c", "d"])
        assert(readShortcutSetting(name, settings[name], acc) && !acc.length, name);
    assert(readShortcutSetting("e", settings["e"], acc) && acc == [Accelerator(KeyCode.F2, 0)]);
    // nor is a value of another type
    settings = new Setting();
    settings.parseJSON(`{"null": null, "object": {}, "number": 5, "nulls": [null]}`);
    foreach (name; ["null", "object", "number", "nulls"])
        assert(!readShortcutSetting(name, settings[name], acc), name);
}
