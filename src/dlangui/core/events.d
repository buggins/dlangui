// Written in the D programming language.

/**

This module contains dlangui event types declarations.

Event types: MouseEvent, KeyEvent, ScrollEvent.

Action and Accelerator.


Copyright: Vadim Lopatin, 2014
License:   Boost License 1.0
Authors:   Vadim Lopatin, coolreader.org@gmail.com
*/
module dlangui.core.events;

import dlangui.core.i18n;
import dlangui.core.collections;

//static if (DLANGUI_GUI) {
//}
private import dlangui.widgets.widget;

private import std.string;
private import std.conv;
private import std.utf : toUTF32;


/// Define when action need state update - optimization for high frequently uses actions
enum ActionStateUpdateFlag : uint {
    /// action never change state so there is no need to search for dispatch action state request
    never = 0,
    /// dispatch action state change if action added to widget
    inWidget = 1,
    /// dispatch action state change if run from accelerator (keyboard)
    inAccelerator = 2,
    /// always dispatch action state change
    always = inWidget | inAccelerator
}


/// Keyboard accelerator (key + modifiers), with one step, `Ctrl+C`, or two: `Ctrl+K Ctrl+C` (#1486)
struct Accelerator {
    /// Key code, usually one of KeyCode enum items
    uint keyCode;
    /// Key flags bit set, usually one of KeyFlag enum items
    uint keyFlags;
    /// Key code of the second step, 0 if there is only one
    uint secondKeyCode;
    /// Key flags of the second step
    uint secondKeyFlags;

    /// true if two keys are pressed one after the other
    @property bool hasSecondStep() const {
        return secondKeyCode != 0;
    }
    /// true if both steps match the pressed keys; if `pressed` has only one step, it is compared with the first one.
    /// False if this one has only one step.
    bool matchesSteps(const Accelerator pressed) const {
        return hasSecondStep && keyCode == pressed.keyCode && matchKeyFlags(pressed.keyFlags, keyFlags)
            && (!pressed.hasSecondStep || (secondKeyCode == pressed.secondKeyCode
                && matchKeyFlags(pressed.secondKeyFlags, secondKeyFlags)));
    }

    /// Returns accelerator text description
    @property dstring label() const {
        dstring res = stepLabel(keyCode, keyFlags);
        return hasSecondStep ? res ~ " "d ~ stepLabel(secondKeyCode, secondKeyFlags) : res;
    }
    private static dstring stepLabel(uint keyCode, uint keyFlags) {
        dstring buf;
        version (OSX) {
            static if (true) {
                if (keyFlags & KeyFlag.Control)
                    buf ~= "⌃ "; //"Ctrl+";
                if (keyFlags & KeyFlag.Shift)
                    buf ~= "⇧ "; //"Shift+";
                if (keyFlags & KeyFlag.Option)
                    buf ~= "⌥ "; //"Opt+";
                if (keyFlags & KeyFlag.Command)
                    buf ~= "⌘ "; //"Cmd+";
            } else {
                if (keyFlags & KeyFlag.Control)
                    buf ~= "⌃";
                if (keyFlags & KeyFlag.Shift)
                    buf ~= "⇧";
                if (keyFlags & KeyFlag.Option)
                    buf ~= "⌥";
                if (keyFlags & KeyFlag.Command)
                    buf ~= "⌘";
            }
            buf ~= toUTF32(keyName(keyCode));
        } else {
            if ((keyFlags & KeyFlag.LControl) == KeyFlag.LControl && (keyFlags & KeyFlag.RControl) == KeyFlag.RControl)
                buf ~= "LCtrl+RCtrl+";
            else if ((keyFlags & KeyFlag.LControl) == KeyFlag.LControl)
                buf ~= "LCtrl+";
            else if ((keyFlags & KeyFlag.RControl) == KeyFlag.RControl)
                buf ~= "RCtrl+";
            else if (keyFlags & KeyFlag.Control)
                buf ~= "Ctrl+";
            if ((keyFlags & KeyFlag.LAlt) == KeyFlag.LAlt && (keyFlags & KeyFlag.RAlt) == KeyFlag.RAlt)
                buf ~= "LAlt+RAlt+";
            else if ((keyFlags & KeyFlag.LAlt) == KeyFlag.LAlt)
                buf ~= "LAlt+";
            else if ((keyFlags & KeyFlag.RAlt) == KeyFlag.RAlt)
                buf ~= "RAlt+";
            else if (keyFlags & KeyFlag.Alt)
                buf ~= "Alt+";
            if ((keyFlags & KeyFlag.LShift) == KeyFlag.LShift && (keyFlags & KeyFlag.RShift) == KeyFlag.RShift)
                buf ~= "LShift+RShift+";
            else if ((keyFlags & KeyFlag.LShift) == KeyFlag.LShift)
                buf ~= "LShift+";
            else if ((keyFlags & KeyFlag.RShift) == KeyFlag.RShift)
                buf ~= "RShift+";
            else if (keyFlags & KeyFlag.Shift)
                buf ~= "Shift+";
            if ((keyFlags & KeyFlag.LMenu) == KeyFlag.LMenu && (keyFlags & KeyFlag.RMenu) == KeyFlag.RMenu)
                buf ~= "LMenu+RMenu+";
            else if ((keyFlags & KeyFlag.LMenu) == KeyFlag.LMenu)
                buf ~= "LMenu+";
            else if ((keyFlags & KeyFlag.RMenu) == KeyFlag.RMenu)
                buf ~= "RMenu+";
            else if (keyFlags & KeyFlag.Menu)
                buf ~= "Menu+";
            buf ~= toUTF32(keyName(keyCode));
        }
        return cast(dstring)buf;
    }

    /// Serializes accelerator text description
    @property string toString() const {
        string res = stepText(keyCode, keyFlags);
        return hasSecondStep ? res ~ " " ~ stepText(secondKeyCode, secondKeyFlags) : res;
    }
    private static string stepText(uint keyCode, uint keyFlags) {
        char[] buf;
        // ctrl
        if ((keyFlags & KeyFlag.LControl) == KeyFlag.LControl && (keyFlags & KeyFlag.RControl) == KeyFlag.RControl)
            buf ~= "LCtrl+RCtrl+";
        else if ((keyFlags & KeyFlag.LControl) == KeyFlag.LControl)
            buf ~= "LCtrl+";
        else if ((keyFlags & KeyFlag.RControl) == KeyFlag.RControl)
            buf ~= "RCtrl+";
        else if (keyFlags & KeyFlag.Control)
            buf ~= "Ctrl+";
        // alt
        if ((keyFlags & KeyFlag.LAlt) == KeyFlag.LAlt && (keyFlags & KeyFlag.RAlt) == KeyFlag.RAlt)
            buf ~= "LAlt+RAlt+";
        else if ((keyFlags & KeyFlag.LAlt) == KeyFlag.LAlt)
            buf ~= "LAlt+";
        else if ((keyFlags & KeyFlag.RAlt) == KeyFlag.RAlt)
            buf ~= "RAlt+";
        else if (keyFlags & KeyFlag.Alt)
            buf ~= "Alt+";
        // shift
        if ((keyFlags & KeyFlag.LShift) == KeyFlag.LShift && (keyFlags & KeyFlag.RShift) == KeyFlag.RShift)
            buf ~= "LShift+RShift+";
        else if ((keyFlags & KeyFlag.LShift) == KeyFlag.LShift)
            buf ~= "LShift+";
        else if ((keyFlags & KeyFlag.RShift) == KeyFlag.RShift)
            buf ~= "RShift+";
        else if (keyFlags & KeyFlag.Shift)
            buf ~= "Shift+";
        // menu
        if ((keyFlags & KeyFlag.LMenu) == KeyFlag.LMenu && (keyFlags & KeyFlag.RMenu) == KeyFlag.RMenu)
            buf ~= "LMenu+RMenu+";
        else if ((keyFlags & KeyFlag.LMenu) == KeyFlag.LMenu)
            buf ~= "LMenu+";
        else if ((keyFlags & KeyFlag.RMenu) == KeyFlag.RMenu)
            buf ~= "RMenu+";
        else if (keyFlags & KeyFlag.Menu)
            buf ~= "Menu+";
        buf ~= keyName(keyCode);
        return cast(string)buf;
    }
    /// Parses the text form of an accelerator, as written by `toString()`: `Ctrl+Shift+A` or `Ctrl+K Ctrl+C`; false if
    /// it isn't one
    bool parse(string s) {
        this = Accelerator.init;
        s = s.strip;
        Accelerator res;
        if (!parseStep(s, res.keyCode, res.keyFlags))
            return false;
        if (s.length && (!parseStep(s, res.secondKeyCode, res.secondKeyFlags) || s.length))
            return false;
        this = res;
        return true;
    }
    /// parses one key with its modifiers and removes it from the start of `s`, with the spaces behind it
    private static bool parseStep(ref string s, out uint keyCode, out uint keyFlags) {
        static struct Modifier {
            string prefix;
            uint flag;
        }
        static immutable Modifier[] modifiers = [
            Modifier("Ctrl+", KeyFlag.Control), Modifier("LCtrl+", KeyFlag.LControl), Modifier("RCtrl+", KeyFlag.RControl),
            Modifier("Alt+", KeyFlag.Alt), Modifier("LAlt+", KeyFlag.LAlt), Modifier("RAlt+", KeyFlag.RAlt),
            Modifier("Shift+", KeyFlag.Shift), Modifier("LShift+", KeyFlag.LShift), Modifier("RShift+", KeyFlag.RShift),
            Modifier("Menu+", KeyFlag.Menu), Modifier("LMenu+", KeyFlag.LMenu), Modifier("RMenu+", KeyFlag.RMenu),
        ];
        for (bool found = true; found;) {
            found = false;
            foreach (ref m; modifiers) {
                if (s.startsWith(m.prefix)) {
                    keyFlags |= m.flag;
                    s = s[m.prefix.length .. $].strip;
                    found = true;
                }
            }
        }
        size_t end; // names have no spaces
        while (end < s.length && s[end] != ' ' && s[end] != '\t')
            end++;
        keyCode = parseKeyName(s[0 .. end]);
        s = s[end .. $].strip;
        return keyCode != 0;
    }
}

/// use to for requesting of action state (to enable/disable, hide, get check status, etc)
struct ActionState {
    enum StateFlag {
        enabled = 1,
        visible = 2,
        checked = 4
    }
    protected ubyte _flags;
    /// when false, control showing this action should be disabled
    @property bool enabled() const { return (_flags & StateFlag.enabled) != 0; }
    @property void enabled(bool f) { _flags = f ? (_flags | StateFlag.enabled) : (_flags & ~StateFlag.enabled); }
    /// when false, control showing this action should be hidden
    @property bool visible() const { return (_flags & StateFlag.visible) != 0; }
    @property void visible(bool f) { _flags = f ? (_flags | StateFlag.visible) : (_flags & ~StateFlag.visible); }
    /// when true, for checkbox/radiobutton-like controls state should shown as checked
    @property bool checked() const { return (_flags & StateFlag.checked) != 0; }
    @property void checked(bool f) { _flags = f ? (_flags | StateFlag.checked) : (_flags & ~StateFlag.checked); }
    this(bool en, bool vis, bool check) {
        _flags = (en ? StateFlag.enabled : 0)
            | (vis ? StateFlag.visible : 0)
            | (check ? StateFlag.checked : 0);
    }
    string toString() const {
        return (enabled ? "enabled" : "disabled") ~ (visible ? "_visible" : "_invisible") ~ (checked ? "_checked" : "");
    }
}

const ACTION_STATE_ENABLED = ActionState(true, true, false);
const ACTION_STATE_DISABLE = ActionState(false, true, false);
const ACTION_STATE_INVISIBLE = ActionState(false, false, false);
const ACTION_STATE_CHECKED = ActionState(true, true, true);

/// Match key flags
static bool matchKeyFlags(uint eventFlags, uint requestedFlags) {
    if (eventFlags == requestedFlags)
        return true;
    // basic modifiers must match exactly: Ctrl+S must not fire for Ctrl+Shift+S, Tab not for Alt+Tab
    enum basicModifiers = KeyFlag.Control | KeyFlag.Shift | KeyFlag.Alt | KeyFlag.Menu;
    if ((eventFlags & basicModifiers) != (requestedFlags & basicModifiers))
        return false;
    if ((requestedFlags & KeyFlag.RControl) == KeyFlag.RControl && (eventFlags & KeyFlag.RControl) != KeyFlag.RControl)
        return false;
    if ((requestedFlags & KeyFlag.LControl) == KeyFlag.LControl && (eventFlags & KeyFlag.LControl) != KeyFlag.LControl)
        return false;
    if ((requestedFlags & KeyFlag.RShift) == KeyFlag.RShift && (eventFlags & KeyFlag.RShift) != KeyFlag.RShift)
        return false;
    if ((requestedFlags & KeyFlag.LShift) == KeyFlag.LShift && (eventFlags & KeyFlag.LShift) != KeyFlag.LShift)
        return false;
    if ((requestedFlags & KeyFlag.RAlt) == KeyFlag.RAlt && (eventFlags & KeyFlag.RAlt) != KeyFlag.RAlt)
        return false;
    if ((requestedFlags & KeyFlag.LAlt) == KeyFlag.LAlt && (eventFlags & KeyFlag.LAlt) != KeyFlag.LAlt)
        return false;
    if ((requestedFlags & KeyFlag.RMenu) == KeyFlag.RMenu && (eventFlags & KeyFlag.RMenu) != KeyFlag.RMenu)
        return false;
    if ((requestedFlags & KeyFlag.LMenu) == KeyFlag.LMenu && (eventFlags & KeyFlag.LMenu) != KeyFlag.LMenu)
        return false;
    if ((requestedFlags & KeyFlag.Control) == KeyFlag.Control && (eventFlags & KeyFlag.Control) != KeyFlag.Control)
        return false;
    if ((requestedFlags & KeyFlag.Shift) == KeyFlag.Shift && (eventFlags & KeyFlag.Shift) != KeyFlag.Shift)
        return false;
    if ((requestedFlags & KeyFlag.Alt) == KeyFlag.Alt && (eventFlags & KeyFlag.Alt) != KeyFlag.Alt)
        return false;
    if ((requestedFlags & KeyFlag.Menu) == KeyFlag.Menu && (eventFlags & KeyFlag.Menu) != KeyFlag.Menu)
        return false;
    return true;
}

unittest {
    // exact match
    assert(matchKeyFlags(KeyFlag.Control, KeyFlag.Control));
    assert(matchKeyFlags(0, 0));
    // left/right specific event flags match a generic request
    assert(matchKeyFlags(KeyFlag.LControl, KeyFlag.Control));
    assert(matchKeyFlags(KeyFlag.RControl | KeyFlag.LShift, KeyFlag.Control | KeyFlag.Shift));
    // a specific request needs that side
    assert(!matchKeyFlags(KeyFlag.RControl, KeyFlag.LControl));
    // extra modifiers don't match
    assert(!matchKeyFlags(KeyFlag.Control | KeyFlag.Shift, KeyFlag.Control));
    assert(!matchKeyFlags(KeyFlag.LControl | KeyFlag.LShift, KeyFlag.Control));
    assert(!matchKeyFlags(KeyFlag.Alt, 0));
    assert(!matchKeyFlags(KeyFlag.Control | KeyFlag.Alt, KeyFlag.Control));
    // missing modifiers don't match
    assert(!matchKeyFlags(KeyFlag.Control, KeyFlag.Control | KeyFlag.Shift));
    assert(!matchKeyFlags(0, KeyFlag.Control));
}

/**
    UI action

    For using in menus, toolbars, etc.

 */
class Action {
    /// numerical id
    protected int _id;
    /// label to show in UI
    protected UIString _label;
    /// icon resource id
    protected string _iconId;
    /// accelerator list
    protected Accelerator[] _accelerators;
    /// optional string parameter
    protected string _stringParam;
    /// optional long parameter
    protected long _longParam = long.min;
    /// optional object parameter
    protected Object _objectParam;

    protected ActionState _state = ACTION_STATE_ENABLED;

    protected ActionState _defaultState = ACTION_STATE_ENABLED;

    protected uint _stateUpdateFlag = ActionStateUpdateFlag.always;

    /// set default state to disabled, visible, not-checked
    Action disableByDefault() { _defaultState = ACTION_STATE_DISABLE; return this; }
    /// set default state to disabled, invisible, not-checked
    Action hideByDefault() { _defaultState = ACTION_STATE_INVISIBLE; return this; }
    /// default state for action if action state lookup failed
    @property const(ActionState) defaultState() const { return _defaultState; }
    /// default state for action if action state lookup failed
    @property Action defaultState(ActionState s) { _defaultState = s; return this; }
    /// action state (can be used to enable/disable, show/hide, check/uncheck control)
    @property const(ActionState) state() const { return _state; }
    /// update action state (for non-const action)
    @property Action state(const ActionState s) { _state = s; return this; }
    /// update action state (can be changed even for const objects)
    @property const(Action) state(const ActionState s) const {
        if (_state != s) {
            // hack
            Action nonConstThis = cast(Action) this;
            nonConstThis._state = s;
        }
        return this;
    }
    @property const(Action) checked(bool newValue) const {
        state = ActionState(_state.enabled, _state.visible, newValue);
        return this;
    }

    /// return action state update flag (see ActionStateUpdateFlag for details)
    @property uint stateUpdateFlag() const { return _stateUpdateFlag; }

    /// sets action state update flag (see ActionStateUpdateFlag for details)
    @property Action stateUpdateFlag(uint newStateUpdateFlag) {
        _stateUpdateFlag = newStateUpdateFlag;
        return this;
    }

    /// returns optional string parameter
    @property string stringParam() const {
        return _stringParam;
    }
    /// sets optional string parameter
    @property Action stringParam(string v) {
        _stringParam = v;
        return this;
    }
    /// sets optional long parameter
    @property long longParam() const {
        return _longParam;
    }
    /// returns optional long parameter
    @property Action longParam(long v) {
        _longParam = v;
        return this;
    }
    /// returns additional custom (Object) parameter
    @property Object objectParam() {
        return _objectParam;
    }
    /// returns additional custom (Object) parameter
    @property const(Object) objectParam() const {
        return _objectParam;
    }
    /// sets additional custom (Object) parameter
    @property Action objectParam(Object v) {
        _objectParam = v;
        return this;
    }

    /// deep copy constructor
    this(immutable Action a) {
        _id = a._id;
        _label = a._label;
        _iconId = a._iconId;
        _state = a._state;
        _defaultState = a._defaultState;
        _accelerators = a._accelerators.dup;
        _stringParam = a._stringParam;
        _longParam = a._longParam;
        _stateUpdateFlag = a._stateUpdateFlag;
        if (a._objectParam)
            _objectParam = cast(Object)a._objectParam;
    }
    /// deep copy
    @property Action clone() immutable { return new Action(this); }
    /// deep copy
    @property Action clone() const { return new Action(cast(immutable)this); }
    /// deep copy
    @property Action clone() { return new Action(cast(immutable)this); }
    /// create action only with ID
    this(int id) {
        _id = id;
    }
    /// create action with id, labelResourceId, and optional icon and key accelerator.
    this(int id, string labelResourceId, string iconResourceId = null, uint keyCode = 0, uint keyFlags = 0, 
                uint stateUpdateFlag = ActionStateUpdateFlag.always ) {
        _id = id;
        _label.id = labelResourceId;
        _iconId = iconResourceId;
        if (keyCode) {
            version (OSX) {
                if (keyFlags & KeyFlag.Control) {
                    _accelerators ~= Accelerator(keyCode, (keyFlags & ~KeyFlag.Control) | KeyFlag.Command);
                }
            }
            _accelerators ~= Accelerator(keyCode, keyFlags);
        }
        _stateUpdateFlag = stateUpdateFlag;
    }
    /// action with accelerator, w/o label
    this(int id, uint keyCode, uint keyFlags = 0, uint stateUpdateFlag = ActionStateUpdateFlag.always) {
        _id = id;
        version (OSX) {
            if (keyFlags & KeyFlag.Control) {
                _accelerators ~= Accelerator(keyCode, (keyFlags & ~KeyFlag.Control) | KeyFlag.Command);
            }
        }
        _accelerators ~= Accelerator(keyCode, keyFlags);
        _stateUpdateFlag = stateUpdateFlag;
    }
    /// action with label, icon, and accelerator
    this(int id, dstring label, string iconResourceId = null, uint keyCode = 0, uint keyFlags = 0, 
                uint stateUpdateFlag = ActionStateUpdateFlag.always) {
        _id = id;
        _label.value = label;
        _iconId = iconResourceId;
        if (keyCode) {
            version (OSX) {
                if (keyFlags & KeyFlag.Control) {
                    _accelerators ~= Accelerator(keyCode, (keyFlags & ~KeyFlag.Control) | KeyFlag.Command);
                }
            }
            _accelerators ~= Accelerator(keyCode, keyFlags);
        }
        _stateUpdateFlag = stateUpdateFlag;
    }
    /// returns the accelerators: those set with `setActionAccelerators()` for the action's id (maybe none), else its own
    @property Accelerator[] accelerators() {
        if (auto found = _id in actionAcceleratorsMap)
            return *found;
        return _accelerators;
    }
    /// ditto
    @property const(Accelerator)[] accelerators() const {
        if (auto found = _id in actionAcceleratorsMap)
            return *found;
        return _accelerators;
    }
    /// returns the action's own accelerators, also if others are set with `setActionAccelerators()`
    @property const(Accelerator)[] defaultAccelerators() const {
        return _accelerators;
    }
    /// returns text description for first accelerator of action; null if no accelerators
    @property dstring acceleratorText() {
        Accelerator[] acc = accelerators;
        if (acc.length < 1)
            return null;
        return acc[0].label;
    }
    /// returns tooltip text for action
    @property dstring tooltipText() {
        dchar[] buf;
        // strip out & characters
        foreach(ch; label) {
            if (ch != '&')
                buf ~= ch;
        }
        dstring accel = acceleratorText;
        if (accel.length > 0) {
            buf ~= " ("d;
            buf ~= accel;
            buf ~= ")"d;
        }
        return cast(dstring)buf;
    }
    /// adds one more accelerator
    Action addAccelerator(uint keyCode, uint keyFlags = 0) {
        _accelerators ~= Accelerator(keyCode, keyFlags);
        return this;
    }
    /// adds one more accelerator, maybe with two steps
    Action addAccelerator(Accelerator accelerator) {
        _accelerators ~= accelerator;
        return this;
    }
    /// adds one more accelerator only if platform is OSX
    Action addMacAccelerator(uint keyCode, uint keyFlags = 0) {
        version (OSX) {
            _accelerators ~= Accelerator(keyCode, keyFlags);
        }
        return this;
    }
    /// adds one more accelerator only if platform is not OSX
    Action addNonMacAccelerator(uint keyCode, uint keyFlags = 0) {
        version (OSX) {
        } else {
            _accelerators ~= Accelerator(keyCode, keyFlags);
        }
        return this;
    }
    /// returns true if accelerator matches provided key code and flags; those with two steps don't
    bool checkAccelerator(uint keyCode, uint keyFlags) const {
        foreach(a; accelerators) {
            if (!a.hasSecondStep && a.keyCode == keyCode && matchKeyFlags(keyFlags, a.keyFlags))
                return true;
        }
        return false;
    }
    /// returns true if an accelerator with two steps matches the pressed keys, see `Accelerator.matchesSteps()`
    bool checkSteps(const Accelerator pressed) const {
        foreach(a; accelerators) {
            if (a.matchesSteps(pressed))
                return true;
        }
        return false;
    }
    /// returns action id
    @property int id() const {
        return _id;
    }
    /// sets action id
    @property Action id(int newId) {
        _id = newId;
        return this;
    }
    /// compares id of this action with another action id
    bool opEquals(int anotherActionId) const {
        return _id == anotherActionId;
    }
    /// compares id of this action with another action id
    bool opEquals(const Action action) const {
        return _id == action._id;
    }
    /// identity hash, as in Object: hash tables compare class keys with Object.opEquals (identity);
    /// opEquals(const Action) is an overload that compares ids, and the id can change
    override size_t toHash() @trusted nothrow {
        return super.toHash();
    }
    /// sets label string resource id
    @property Action label(string resourceId) {
        _label = resourceId;
        return this;
    }
    /// sets label unicode string
    @property Action label(dstring text) {
        _label = text;
        return this;
    }
    /// returns label unicode string (translates if resource id is set)
    @property dstring label() const {
        return _label.value;
    }
    /// access to label UIString
    @property ref const (UIString) labelValue() const {
        return _label;
    }
    /// returns icon resource id
    @property string iconId() const {
        return _iconId;
    }
    /// sets icon resource id
    @property Action iconId(string id) {
        _iconId = id;
        return this;
    }
    /// returns true if it's dummy action to specify separator
    @property bool isSeparator() const {
        return _id == SEPARATOR_ACTION_ID;
    }

    override string toString() const {
        return "Action(" ~ to!string(_id) ~ ")";
    }
}

/// use this ID for menu and toolbar separators
const int SEPARATOR_ACTION_ID = -1;
__gshared Action ACTION_SEPARATOR = new Action(SEPARATOR_ACTION_ID);


/// Map of Accelerator to Action. If several actions have the same accelerator, the last one added gets it.
/// Follows later changes by `setActionAccelerators()`, `resetActionAccelerators()` and `clearActionAcceleratorsMap()`.
struct ActionMap {
    protected Action[Accelerator] _map;
    /// those of the actions in `_map` that have an accelerator with two steps
    private Action[] _twoStepActions;
    /// all actions, in the order they were added
    private Action[] _actions;
    /// value of `actionAcceleratorsRevision` the map was built with
    private uint _revision;

    /// Add all actions from list
    void add(ActionList items) {
        foreach(a; items)
            add(a);
    }
    /// Add array of actions
    void add(Action[] items) {
        foreach(a; items)
            add(a);
    }
    /// Add array of actions
    void add(const Action[] items) {
        foreach(a; items)
            add(a.clone);
    }
    /// Add action
    void add(Action a) {
        update();
        _actions ~= a;
        addToMap(a);
    }

    private void addToMap(Action a) {
        foreach (acc; a.accelerators) {
            if (auto other = acc in _map) {
                if (other.id != a.id && (other.id in actionAcceleratorsMap || a.id in actionAcceleratorsMap))
                    Log.d("Shortcut ", acc.toString, " of action ", actionIdToName(other.id), " is used for ", actionIdToName(a.id));
            }
            _map[acc] = a;
            if (acc.hasSecondStep && (!_twoStepActions.length || _twoStepActions[$ - 1] !is a))
                _twoStepActions ~= a;
        }
    }

    /// builds the map again if accelerators were changed
    private void update() {
        if (_revision == actionAcceleratorsRevision)
            return;
        _revision = actionAcceleratorsRevision;
        _map = null;
        _twoStepActions = null;
        foreach (a; _actions)
            addToMap(a);
    }

    private static __gshared immutable uint[] flagMasks = [
        KeyFlag.LRControl | KeyFlag.LRAlt | KeyFlag.LRShift | KeyFlag.LRMenu,

        KeyFlag.LRControl | KeyFlag.LRAlt | KeyFlag.LRShift | KeyFlag.LRMenu,
        KeyFlag.LRControl | KeyFlag.Alt | KeyFlag.LRShift | KeyFlag.LRMenu,
        KeyFlag.LRControl | KeyFlag.LRAlt | KeyFlag.Shift | KeyFlag.LRMenu,
        KeyFlag.LRControl | KeyFlag.LRAlt | KeyFlag.LRShift | KeyFlag.Menu,

        KeyFlag.Control | KeyFlag.Alt | KeyFlag.LRShift | KeyFlag.LRMenu,
        KeyFlag.Control | KeyFlag.LRAlt | KeyFlag.Shift | KeyFlag.LRMenu,
        KeyFlag.Control | KeyFlag.LRAlt | KeyFlag.LRShift | KeyFlag.Menu,
        KeyFlag.LRControl | KeyFlag.Alt | KeyFlag.Shift | KeyFlag.LRMenu,
        KeyFlag.LRControl | KeyFlag.Alt | KeyFlag.LRShift | KeyFlag.Menu,
        KeyFlag.LRControl | KeyFlag.LRAlt | KeyFlag.Shift | KeyFlag.Menu,

        KeyFlag.Control | KeyFlag.Alt | KeyFlag.Shift | KeyFlag.LRMenu,
        KeyFlag.Control | KeyFlag.Alt | KeyFlag.LRShift | KeyFlag.Menu,
        KeyFlag.Control | KeyFlag.LRAlt | KeyFlag.Shift | KeyFlag.Menu,
        KeyFlag.LRControl | KeyFlag.Alt | KeyFlag.Shift | KeyFlag.Menu,

        KeyFlag.Control | KeyFlag.Alt | KeyFlag.Shift | KeyFlag.Menu
    ];
    /// Aind action by key, return null if not found
    Action findByKey(uint keyCode, uint flags) {
        update();
        Accelerator acc;
        acc.keyCode = keyCode;
        foreach(mask; flagMasks) {
            acc.keyFlags = flags & mask;
            if (auto p = acc in _map) {
                if (p.checkAccelerator(keyCode, flags))
                    return *p;
            }
        }
        return null;
    }

    /// Finds an action by the keys of an accelerator with two steps, or by only the first one, see
    /// `Accelerator.matchesSteps()`; null if not found (#1486)
    Action findBySteps(const Accelerator pressed) {
        update();
        foreach_reverse (a; _twoStepActions) {
            if (a.checkSteps(pressed))
                return a;
        }
        return null;
    }

    int opApply(int delegate(ref Action) op) {
        update();
        int result = 0;
        auto map = _map; // `op` can change accelerators: then _map is another one
        foreach (ref Action a; map) {
            result = op(a);

            if (result)
                break;
        }
        return result;
    }

}

/// List of Actions, for looking up Action by key
struct ActionList {
    private Collection!Action _actions;
    alias _actions this;

    /// Add several actions from array
    void add(Action[] items) {
        foreach(a; items)
            _actions ~= a;
    }

    /// Add all items from another list
    void add(ref ActionList items) {
        foreach(a; items)
            _actions ~= a;
    }

    /// Find action by key, return null if not found
    Action findByKey(uint keyCode, uint flags) {
        foreach(a; _actions)
            if (a.checkAccelerator(keyCode, flags))
                return a;
        return null;
    }
}

/// Mouse action codes for MouseEvent
enum MouseAction : ubyte {
    /// button down handling is cancelled
    Cancel,
    /// button is down
    ButtonDown,
    /// button is up
    ButtonUp,
    /// mouse pointer is moving
    Move,
    /// pointer is back inside widget while button is down after FocusOut
    FocusIn,
    /// pointer moved outside of widget while button was down (if handler returns true, Move events will be sent even while pointer is outside widget)
    FocusOut,
    /// scroll wheel movement
    Wheel,
    //Hover,    // pointer entered widget which while button was not down (return true to track Hover state)
    /// pointer left widget which has before processed Move message, while button was not down
    Leave
}

/// Mouse flag bits (mouse buttons and keyboard modifiers) for MouseEvent
enum MouseFlag : ushort {
    // mouse buttons
    /// Left mouse button is down
    LButton = 0x0001,
    /// Middle mouse button is down
    MButton = 0x0010,
    /// Right mouse button is down
    RButton = 0x0002,
    /// X1 mouse button is down
    XButton1= 0x0020,
    /// X2 mouse button is down
    XButton2= 0x0040,

    // keyboard modifiers
    /// Ctrl key is down
    Control = 0x0008,
    /// Shift key is down
    Shift   = 0x0004,
    /// Alt key is down
    Alt     = 0x0080,

    /// Mask for mouse button flags
    ButtonsMask = LButton | MButton | RButton | XButton1 | XButton2,
    /// Mask for keyboard flags
    KeyMask = Control|Shift|Alt,
}

/// Mouse button codes for MouseEvent
enum MouseButton : ubyte {
    /// no button
    None,
    /// left mouse button
    Left = MouseFlag.LButton,
    /// right mouse button
    Right = MouseFlag.RButton,
    /// right mouse button
    Middle = MouseFlag.MButton,
    /// additional mouse button 1
    XButton1 = MouseFlag.XButton1, // additional button 1
    /// additional mouse button 2
    XButton2 = MouseFlag.XButton2, // additional button 2
}

/// converts MouseButton to MouseFlag
ushort mouseButtonToFlag(MouseButton btn) {
    switch(btn) with (MouseButton) {
        case Left: return MouseFlag.LButton;
        case Right: return MouseFlag.RButton;
        case Middle: return MouseFlag.MButton;
        case XButton1: return MouseFlag.XButton1;
        case XButton2: return MouseFlag.XButton2;
        default: return 0;
    }
}

/// double click max interval, milliseconds; may be changed by platform
__gshared long DOUBLE_CLICK_THRESHOLD_MS = 400;
/// max distance in pixels (horizontally and vertically) between presses of a double or triple click (#633)
__gshared int DOUBLE_CLICK_DISTANCE = 5;

/// Mouse button state details for MouseEvent
struct ButtonDetails {
    /// Clock.currStdTime() for down event of this button (0 if button is up) set after double click to time when first click occured.
    protected long  _prevDownTs;
    /// Clock.currStdTime() for down event of this button (0 if button is up).
    protected long  _downTs;
    /// Clock.currStdTime() for up event of this button (0 if button is still down).
    protected long  _upTs;
    /// x coordinates of down event
    protected short _downX;
    /// y coordinates of down event
    protected short _downY;
    /// mouse button flags when down event occured
    protected ushort _downFlags;
    /// true if button is made down shortly after up - valid if button is down
    protected bool _doubleClick;
    /// true if button is made down twice shortly after up - valid if button is down
    protected bool _tripleClick;

    /// Returns true if button is made down shortly after up
    @property bool doubleClick() {
        return _doubleClick;
    }

    /// Returns true if button is made down twice shortly after up
    @property bool tripleClick() {
        return _tripleClick;
    }



    void reset() {
        _downTs = _upTs = 0;
        _downFlags = 0;
        _downX = _downY = 0;
    }

    /// update for button down
    void down(short x, short y, ushort flags) {
        static import std.datetime;
        //Log.d("Button down ", x, ",", y, " _downTs=", _downTs, " _upTs=", _upTs);
        long oldDownTs = _downTs;
        // presses far from the previous one start a new click sequence (#633)
        bool near = (x - _downX <= DOUBLE_CLICK_DISTANCE && _downX - x <= DOUBLE_CLICK_DISTANCE
                     && y - _downY <= DOUBLE_CLICK_DISTANCE && _downY - y <= DOUBLE_CLICK_DISTANCE);
        _downX = x;
        _downY = y;
        _downFlags = flags;
        _upTs = 0;
        _downTs = std.datetime.Clock.currStdTime;
        long downIntervalMs = (_downTs - oldDownTs) / 10000;
        long prevDownIntervalMs = (_downTs - _prevDownTs) / 10000;
        //Log.d("Button down ", x, ",", y, " _downTs=", _downTs, " _upTs=", _upTs, " downInterval=", downIntervalMs);
        _tripleClick = near && (prevDownIntervalMs && prevDownIntervalMs < DOUBLE_CLICK_THRESHOLD_MS * 2);
        _doubleClick = !_tripleClick && near && (oldDownTs && downIntervalMs < DOUBLE_CLICK_THRESHOLD_MS);
        _prevDownTs = _doubleClick ? oldDownTs : 0;
    }
    /// update for button up
    void up(short x, short y, ushort flags) {
        static import std.datetime;
        //Log.d("Button up ", x, ",", y, " _downTs=", _downTs, " _upTs=", _upTs);
        _doubleClick = false;
        _tripleClick = false;
        _upTs = std.datetime.Clock.currStdTime;
    }
    /// returns true if button is currently pressed
    @property bool isDown() { return _downTs != 0 && _upTs == 0; }
    /// returns button down state duration in hnsecs (1/10000 of second).
    @property int downDuration() {
        static import std.datetime;
        if (_downTs == 0)
            return 0;
        if (_downTs != 0 && _upTs != 0)
            return cast(int)(_upTs - _downTs);
        long ts = std.datetime.Clock.currStdTime;
        return cast(int)(ts - _downTs);
    }
    /// X coordinate of point where button was pressed Down last time
    @property short downX() { return _downX; }
    /// Y coordinate of point where button was pressed Down last time
    @property short downY() { return _downY; }
    /// bit set of mouse flags saved on button down
    @property ushort downFlags() { return _downFlags; }
}

unittest {
    import core.thread : Thread;
    import core.time : msecs;
    // presses a few ms apart, like real clicks (the triple click check needs a non-zero interval)
    void press(ref ButtonDetails bd, short x, short y) {
        Thread.sleep(2.msecs);
        bd.down(x, y, 0);
    }
    // double click: second press soon after the first one, at (nearly) the same position
    ButtonDetails b;
    press(b, 10, 10); b.up(10, 10, 0);
    assert(!b.doubleClick && !b.tripleClick);
    press(b, 12, 9);
    assert(b.doubleClick && !b.tripleClick);
    b.up(12, 9, 0);
    press(b, 11, 11);
    assert(b.tripleClick && !b.doubleClick);

    // second press far from the first one is a new single click (#633)
    ButtonDetails far;
    press(far, 10, 10); far.up(10, 10, 0);
    press(far, 60, 10);
    assert(!far.doubleClick && !far.tripleClick);
    far.up(60, 10, 0);
    press(far, 61, 11);   // ...and can start a new double click there
    assert(far.doubleClick);

    // third press far away is neither a triple nor a double click
    ButtonDetails t;
    press(t, 10, 10); t.up(10, 10, 0);
    press(t, 10, 10); t.up(10, 10, 0);
    press(t, 10, 40);
    assert(!t.tripleClick && !t.doubleClick);
}

/**
    Mouse event
 */
class MouseEvent {
    /// timestamp of event
    protected long _eventTimestamp;
    /// mouse action code
    protected MouseAction _action;
    /// mouse button code for ButtonUp/ButtonDown
    protected MouseButton _button;
    /// x coordinate of pointer
    protected short _x;
    /// y coordinate of pointer
    protected short _y;
    /// flags bit set - usually from MouseFlag enum
    protected ushort _flags;
    /// wheel delta
    protected short _wheelDelta;
    /// widget which currently tracks mouse events
    protected Widget _trackingWidget;
    /// left button state details
    protected ButtonDetails _lbutton;
    /// middle button state details
    protected ButtonDetails _mbutton;
    /// right button state details
    protected ButtonDetails _rbutton;
    /// when true, no tracking of mouse on ButtonDown is necessary
    protected bool _doNotTrackButtonDown;
    /// left button state details
    @property ref ButtonDetails lbutton() { return _lbutton; }
    /// right button state details
    @property ref ButtonDetails rbutton() { return _rbutton; }
    /// middle button state details
    @property ref ButtonDetails mbutton() { return _mbutton; }
    /// button state details for event's button
    @property ref ButtonDetails buttonDetails() {
        if (_button == MouseButton.Right)
            return _rbutton;
        if (_button == MouseButton.Middle)
            return _mbutton;
        return _lbutton;
    }
    /// button which caused ButtonUp or ButtonDown action
    @property MouseButton button() { return _button; }
    /// action
    @property MouseAction action() { return _action; }
    /// override action code (for usage from platform code)
    void changeAction(MouseAction a) { _action = a; }
    /// returns flags (buttons and keys state)
    @property ushort flags() { return _flags; }
    /// returns mouse button flags only
    @property ushort buttonFlags() { return _flags & MouseFlag.ButtonsMask; }
    /// returns keyboard modifier flags only
    @property ushort keyFlags() { return _flags & MouseFlag.KeyMask; }
    /// returns delta for Wheel event
    @property short wheelDelta() { return _wheelDelta; }
    /// x coordinate of mouse pointer (relative to window client area)
    @property short x() { return _x; }
    /// y coordinate of mouse pointer (relative to window client area)
    @property short y() { return _y; }

    /// returns point for mouse cursor position
    @property Point pos() { return Point(_x, _y); }

    /// returns true if no modifier flags are set
    @property bool noModifiers() { return (_flags & (MouseFlag.Control | MouseFlag.Alt | MouseFlag.Shift)) == 0; }
    /// returns true if any modifier flag is set
    @property bool hasModifiers() { return !noModifiers; }


    /// Returns true for ButtonDown event when button is pressed second time in short interval after pressing first time
    @property bool doubleClick() {
        if (_action != MouseAction.ButtonDown)
            return false;
        return buttonDetails.doubleClick;
    }

    /// Returns true for ButtonDown event when button is pressed third time in short interval after pressing first time
    @property bool tripleClick() {
        if (_action != MouseAction.ButtonDown)
            return false;
        return buttonDetails.tripleClick;
    }

    /// get event tracking widget to override
    @property Widget trackingWidget() { return _trackingWidget; }
    /// returns mouse button tracking flag
    @property bool doNotTrackButtonDown() { return _doNotTrackButtonDown; }
    /// sets mouse button tracking flag
    @property void doNotTrackButtonDown(bool flg) { _doNotTrackButtonDown = flg; }
    /// override mouse tracking widget
    void track(Widget w) {
        _trackingWidget = w;
    }
    /// copy constructor
    this (MouseEvent e) {
        _eventTimestamp = e._eventTimestamp;
        _action = e._action;
        _button = e._button;
        _flags = e._flags;
        _x = e._x;
        _y = e._y;
        _lbutton = e._lbutton;
        _rbutton = e._rbutton;
        _mbutton = e._mbutton;
        _wheelDelta = e._wheelDelta;
    }
    /// construct mouse event from data
    this (MouseAction a, MouseButton b, ushort f, short x, short y, short wheelDelta = 0) {
        static import std.datetime;
        _eventTimestamp = std.datetime.Clock.currStdTime;
        _action = a;
        _button = b;
        _flags = f;
        _x = x;
        _y = y;
        _wheelDelta = wheelDelta;
    }

	override @property string toString() {
		import std.conv;
		return "MouseEvent(" ~ to!string(_action) ~ ", " ~ to!string(cast(MouseButton)_button) ~ ", " ~ "%04x".format(_flags) ~ ", (" ~ to!string(_x) ~ "," ~ to!string(y) ~ "))";
	}

}

/**
    Turns raw wheel deltas into whole wheel steps, keeping the remainder for the next message (#1313). Win32 sends
    120 (WHEEL_DELTA) per notch, and smaller deltas from high-resolution wheels and touchpads: a step is returned when
    they add up to 120. The remainder is dropped when the direction or the context (e.g. the modifier keys, which
    choose the scroll axis) changes, and after a pause, so that an old remainder doesn't complete a later step. One
    accumulator per window and axis: a remainder left over the cursor moving to another widget within the pause
    completes a step there (at most one notch).
 */
struct WheelDeltaAccumulator {
    /// raw delta of one wheel notch (Win32 WHEEL_DELTA)
    enum int notchDelta = 120;
    /// a pause longer than this between two deltas (in milliseconds) drops the remainder
    enum int resetPauseMs = 1000;

    private int _remainder;
    private uint _lastTime;
    private uint _context;

    /**
        Adds raw delta, received at timeMs (a millisecond clock that may wrap, e.g. Win32 GetMessageTime()) in
        context; returns the whole steps it completes, with the sign of the raw delta (the caller maps it to the
        direction of MouseEvent.wheelDelta), or 0 if none. A time earlier than the previous one (a stale message
        time) isn't a pause.
     */
    short add(int delta, uint timeMs, uint context = 0, int unit = notchDelta) pure nothrow @safe @nogc {
        // signed: the clock wraps, and an earlier time gives a negative difference
        immutable int sinceLast = cast(int)(timeMs - _lastTime);
        if (_remainder != 0 && ((delta > 0 && _remainder < 0) || (delta < 0 && _remainder > 0)
                || context != _context || sinceLast > resetPauseMs))
            _remainder = 0;
        if (_remainder == 0 || sinceLast > 0)
            _lastTime = timeMs; // the latest time; without a remainder any time, there is nothing to drop
        _context = context;
        int total = _remainder + delta;
        int steps = total / unit; // toward zero: the remainder keeps the sign of the direction
        _remainder = total - steps * unit;
        if (steps > short.max)
            steps = short.max;
        if (steps < -short.max)
            steps = -short.max;
        return cast(short)steps;
    }
}

unittest {
    WheelDeltaAccumulator acc;
    uint time = uint.max - 500; // the clock wraps during the test
    // each raw delta, 10 ms after the previous one, and the steps it completes
    void check(int[2][] deltasAndSteps, uint context = 0) {
        foreach (ds; deltasAndSteps) {
            time += 10;
            assert(acc.add(ds[0], time, context) == ds[1]);
        }
    }
    // whole notches
    check([[120, 1], [-240, -2]]);
    // small deltas add up to a step, the remainder stays for the next one
    check([[40, 0], [40, 0], [40, 1]]);
    check([[100, 0], [100, 1], [40, 1]]);
    // a change of direction drops the remainder: 60 up, then 120 down is one step down
    check([[60, 0], [-30, 0], [-30, 0], [-60, -1]]);
    check([[-150, -1], [-90, -1]]);
    check([[0, 0], [120, 1]]);
    // a change of context drops the remainder (e.g. Shift pressed: another axis), the same context keeps it
    check([[90, 0]]);
    check([[30, 0], [30, 0], [60, 1]], 4);
    check([[60, 0]], 4);
    check([[60, 1]], 4);
    // a pause drops the remainder, a pause of exactly resetPauseMs doesn't
    check([[90, 0]]);
    time += WheelDeltaAccumulator.resetPauseMs;
    check([[30, 0], [90, 1]]);
    check([[90, 0]]);
    time += WheelDeltaAccumulator.resetPauseMs - 10;
    check([[30, 1]]);
    // an earlier time (a stale message time) isn't a pause
    check([[90, 0]]);
    time -= 50;
    check([[10, 0]]);
    time += 30;
    check([[20, 1]]);
}

/// the most mouse wheel steps a widget acts on for one event: SDL may report large accelerated values (#1314)
enum int MAX_WHEEL_STEPS_PER_EVENT = 10;

/// the number of steps (lines, zoom steps) a widget acts on for a mouse wheel delta: its absolute value, at most
/// MAX_WHEEL_STEPS_PER_EVENT (#1314)
int wheelStepCount(int wheelDelta) pure nothrow @safe @nogc {
    int steps = wheelDelta < 0 ? -wheelDelta : wheelDelta;
    return steps > MAX_WHEEL_STEPS_PER_EVENT || steps < 0 ? MAX_WHEEL_STEPS_PER_EVENT : steps; // < 0: -int.min
}

unittest {
    assert(wheelStepCount(0) == 0);
    assert(wheelStepCount(1) == 1 && wheelStepCount(-1) == 1);
    assert(wheelStepCount(3) == 3 && wheelStepCount(-3) == 3);
    assert(wheelStepCount(MAX_WHEEL_STEPS_PER_EVENT) == MAX_WHEEL_STEPS_PER_EVENT);
    assert(wheelStepCount(40) == MAX_WHEEL_STEPS_PER_EVENT && wheelStepCount(-40) == MAX_WHEEL_STEPS_PER_EVENT);
    assert(wheelStepCount(int.min) == MAX_WHEEL_STEPS_PER_EVENT);
}

/// Keyboard actions for KeyEvent
enum KeyAction : uint {
    /// key is pressed
    KeyDown,
    /// key is released
    KeyUp,
    /// text is entered
    Text,
    /// repeated key down
    Repeat,
}

/// Keyboard flags for KeyEvent
enum KeyFlag : uint {
    /// Ctrl key is down
    Control = 0x0001,
    /// Shift key is down
    Shift   = 0x0002,
    /// Alt key is down
    Alt     = 0x0004,
    Option  = Alt,
    /// Menu key
    Menu    = 0x0008,
    Command = Menu,
    // Flags not counting left or right difference
    MainFlags = 0xFF,
    /// Right Ctrl key is down
    RControl = 0x0101,
    /// Right Shift key is down
    RShift   = 0x0202,
    /// Right Alt key is down
    RAlt     = 0x0404,
    /// Right Menu/Win key is down
    RMenu    = 0x0808,
    /// Left Ctrl key is down
    LControl = 0x1001,
    /// Left Shift key is down
    LShift   = 0x2002,
    /// Left Alt key is down
    LAlt     = 0x4004,
    /// Left Menu/Win key is down
    LMenu    = 0x8008,

    LRControl = LControl | RControl, // both left and right
    LRAlt = LAlt | RAlt, // both left and right
    LRShift = LShift | RShift, // both left and right
    LRMenu = LMenu | RMenu, // both left and right
}

/// Key code constants for KeyEvent
enum KeyCode : uint {
    NONE = 0,
    /// backspace
    BACK = 8,
    /// tab
    TAB = 9,
    /// return / enter key
    RETURN = 0x0D,
    /// shift
    SHIFT = 0x10,
    /// ctrl
    CONTROL = 0x11,
    /// alt
    ALT = 0x12, // VK_MENU
    /// pause
    PAUSE = 0x13,
    /// caps lock
    CAPS = 0x14, // VK_CAPITAL, caps lock
    /// esc
    ESCAPE = 0x1B, // esc
    /// space
    SPACE = 0x20,
    /// page up
    PAGEUP = 0x21, // VK_PRIOR
    /// page down
    PAGEDOWN = 0x22, // VK_NEXT
    /// end
    END = 0x23, // VK_END
    /// home
    HOME = 0x24, // VK_HOME
    /// left arrow
    LEFT = 0x25,
    /// up arrow
    UP = 0x26,
    /// right arrow
    RIGHT = 0x27,
    /// down arrow
    DOWN = 0x28,
    /// ins
    INS = 0x2D,
    /// delete
    DEL = 0x2E,
    /// 0
    KEY_0 = 0x30,
    /// 1
    KEY_1 = 0x31,
    /// 2
    KEY_2 = 0x32,
    /// 3
    KEY_3 = 0x33,
    /// 4
    KEY_4 = 0x34,
    /// 5
    KEY_5 = 0x35,
    /// 6
    KEY_6 = 0x36,
    /// 7
    KEY_7 = 0x37,
    /// 8
    KEY_8 = 0x38,
    /// 9
    KEY_9 = 0x39,
    /// A
    KEY_A = 0x41,
    /// B
    KEY_B = 0x42,
    /// C
    KEY_C = 0x43,
    /// D
    KEY_D = 0x44,
    /// E
    KEY_E = 0x45,
    /// F
    KEY_F = 0x46,
    /// G
    KEY_G = 0x47,
    /// H
    KEY_H = 0x48,
    /// I
    KEY_I = 0x49,
    /// J
    KEY_J = 0x4a,
    /// K
    KEY_K = 0x4b,
    /// L
    KEY_L = 0x4c,
    /// M
    KEY_M = 0x4d,
    /// N
    KEY_N = 0x4e,
    /// O
    KEY_O = 0x4f,
    /// P
    KEY_P = 0x50,
    /// Q
    KEY_Q = 0x51,
    /// R
    KEY_R = 0x52,
    /// S
    KEY_S = 0x53,
    /// T
    KEY_T = 0x54,
    /// U
    KEY_U = 0x55,
    /// V
    KEY_V = 0x56,
    /// W
    KEY_W = 0x57,
    /// X
    KEY_X = 0x58,
    /// Y
    KEY_Y = 0x59,
    /// Z
    KEY_Z = 0x5a,
    /// [
    KEY_BRACKETOPEN = 0xDB,
    /// ]
    KEY_BRACKETCLOSE = 0xDD,
    /// key /
    KEY_DIVIDE = 0x6F,
    /// key +
    KEY_ADD = 0x6B,
    /// key *
    KEY_MULTIPLY = 0x6A,
    /// key ,
    KEY_COMMA = 0xBC,
    /// key .
    KEY_PERIOD = 0xBE,
    /// key -
    KEY_SUBTRACT = 0x6D,
    /// left win key
    LWIN = 0x5b,
    /// right win key
    RWIN = 0x5c,
    /// numpad 0
    NUM_0 = 0x60,
    /// numpad 1
    NUM_1 = 0x61,
    /// numpad 2
    NUM_2 = 0x62,
    /// numpad 3
    NUM_3 = 0x63,
    /// numpad 4
    NUM_4 = 0x64,
    /// numpad 5
    NUM_5 = 0x65,
    /// numpad 6
    NUM_6 = 0x66,
    /// numpad 7
    NUM_7 = 0x67,
    /// numpad 8
    NUM_8 = 0x68,
    /// numpad 9
    NUM_9 = 0x69,
    /// numpad *
    MUL = 0x6A,
    /// numpad +
    ADD = 0x6B,
    /// numpad /
    DIV = 0x6F,
    /// numpad -
    SUB = 0x6D,
    /// numpad .
    DECIMAL = 0x6E,
    /// F1
    F1 = 0x70,
    /// F2
    F2 = 0x71,
    /// F3
    F3 = 0x72,
    /// F4
    F4 = 0x73,
    /// F5
    F5 = 0x74,
    /// F6
    F6 = 0x75,
    /// F7
    F7 = 0x76,
    /// F8
    F8 = 0x77,
    /// F9
    F9 = 0x78,
    /// F10
    F10 = 0x79,
    /// F11
    F11 = 0x7a,
    /// F12
    F12 = 0x7b,
    /// F13
    F13 = 0x7c,
    /// F14
    F14 = 0x7d,
    /// F15
    F15 = 0x7e,
    /// F16
    F16 = 0x7f,
    /// F17
    F17 = 0x80,
    /// F18
    F18 = 0x81,
    /// F19
    F19 = 0x82,
    /// F20
    F20 = 0x83,
    /// F21
    F21 = 0x84,
    /// F22
    F22 = 0x85,
    /// F23
    F23 = 0x86,
    /// F24
    F24 = 0x87,
    /// num lock
    NUMLOCK = 0x90,
    /// scroll lock
    SCROLL = 0x91, // scroll lock
    /// left shift
    LSHIFT = 0xA0,
    /// right shift
    RSHIFT = 0xA1,
    /// left ctrl
    LCONTROL = 0xA2,
    /// right ctrl
    RCONTROL = 0xA3,
    /// left alt
    LALT = 0xA4,
    /// right alt
    RALT = 0xA5,
    //LMENU = 0xA4, //VK_LMENU
    //RMENU = 0xA5,
    /// ;
    SEMICOLON = 0x201,
    /// ~
    TILDE = 0x202,
    /// '
    QUOTE = 0x203,
    /// /
    SLASH = 0x204,
    /// \
    BACKSLASH = 0x205,
    /// =
    EQUAL = 0x206,
}

/// The key code of a punctuation character on a key, 0 for other characters; for backends that get the character of the
/// pressed key. `/`, `*`, `+` and `-` have the codes of the number pad's keys (#1489)
uint keyCodeOfChar(dchar ch) @safe pure nothrow @nogc {
    switch (ch) {
        case '/': return KeyCode.KEY_DIVIDE;
        case '*': return KeyCode.KEY_MULTIPLY;
        case '+': return KeyCode.KEY_ADD;
        case '-': return KeyCode.KEY_SUBTRACT;
        case ',': return KeyCode.KEY_COMMA;
        case '.': return KeyCode.KEY_PERIOD;
        case '[': return KeyCode.KEY_BRACKETOPEN;
        case ']': return KeyCode.KEY_BRACKETCLOSE;
        case ';': return KeyCode.SEMICOLON;
        case '\'': return KeyCode.QUOTE;
        case '\\': return KeyCode.BACKSLASH;
        case '=': return KeyCode.EQUAL;
        case '`': return KeyCode.TILDE;
        default: return 0;
    }
}

/// The key code of a Windows virtual key code: the same but for punctuation keys, which are named by their characters in
/// the US layout (as letters are named by their Latin ones in the Russian layout) (#1489)
uint keyCodeOfVirtualKey(uint vk) @safe pure nothrow @nogc {
    switch (vk) {
        case 0xBA: return KeyCode.SEMICOLON;    // VK_OEM_1
        case 0xBB: return KeyCode.EQUAL;        // VK_OEM_PLUS
        case 0xBD: return KeyCode.KEY_SUBTRACT; // VK_OEM_MINUS
        case 0xBF: return KeyCode.KEY_DIVIDE;   // VK_OEM_2
        case 0xC0: return KeyCode.TILDE;        // VK_OEM_3
        case 0xDC: return KeyCode.BACKSLASH;    // VK_OEM_5
        case 0xDE: return KeyCode.QUOTE;        // VK_OEM_7
        default: return vk; // VK_OEM_COMMA, VK_OEM_PERIOD, VK_OEM_4 and VK_OEM_6 are KeyCode values
    }
}

@safe unittest {
    // the punctuation keys of the US layout have the same codes from both functions
    static immutable uint[] keys = [0xBA, 0xBB, 0xBC, 0xBD, 0xBE, 0xBF, 0xC0, 0xDB, 0xDC, 0xDD, 0xDE];
    foreach (i, ch; ";=,-./`[\\]'")
        assert(keyCodeOfChar(ch) && keyCodeOfChar(ch) == keyCodeOfVirtualKey(keys[i]));
    assert(keyCodeOfChar('+') == KeyCode.ADD && keyCodeOfChar('*') == KeyCode.MUL);
    foreach (ch; "a5 #\u0436\0"d)
        assert(!keyCodeOfChar(ch));
    foreach (uint keyCode; [KeyCode.KEY_A, KeyCode.F1, KeyCode.SUB, KeyCode.ESCAPE])
        assert(keyCodeOfVirtualKey(keyCode) == keyCode);
}

/// Keyboard event
class KeyEvent {
    /// action
    protected KeyAction _action;
    /// key code, usually from KeyCode enum
    protected uint _keyCode;
    /// key flags bit set, usually combined from KeyFlag enum
    protected uint _flags;
    /// entered text
    protected dstring _text;
    /// key action (KeyDown, KeyUp, Text, Repeat)
    @property KeyAction action() { return _action; }
    /// key code (usually from KeyCode enum)
    @property uint keyCode() { return _keyCode; }
    /// flags (shift, ctrl, alt...) - KeyFlag enum
    @property uint flags() { return _flags; }
    /// entered text, for Text action. A KeyDown may carry the character the key types in the current keyboard layout,
    /// where the key code doesn't tell it: Win32 gives it for Alt + a letter key whose letter isn't Latin (#1245)
    @property dstring text() { return _text; }

    /// returns true if no modifier flags are set
    @property bool noModifiers() { return modifiers == 0; }
    /// returns true if any modifier flag is set
    @property bool hasModifiers() { return !noModifiers; }
    /// returns modifier flags filtered for KeyFlag.Control | KeyFlag.Alt | KeyFlag.Menu | KeyFlag.Shift only
    @property uint modifiers() { return (_flags & (KeyFlag.Control | KeyFlag.Alt | KeyFlag.Menu | KeyFlag.Shift)); }
    /// returns true if Ctrl, Alt or the Menu/Win/Cmd key is pressed: then e.g. Enter is a shortcut, not the key of a list (#1521)
    @property bool hasCommandModifier() { return (_flags & (KeyFlag.Control | KeyFlag.Alt | KeyFlag.Menu)) != 0; }

    /// create key event
    this(KeyAction action, uint keyCode, uint flags, dstring text = null) {
        _action = action;
        _keyCode = keyCode;
        _flags = flags;
        _text = text;
    }
	override @property string toString() {
		import std.conv;
		return "KeyEvent(" ~ to!string(_action) ~ ", " ~ to!string(cast(KeyCode)_keyCode) ~ ", " ~ "%04x".format(_flags) ~ ", \"" ~ toUTF8(_text) ~ "\")";
	}
}

/// Scroll bar / slider action codes for ScrollEvent.
enum ScrollAction : ubyte {
    /// space above indicator pressed
    PageUp,
    /// space below indicator pressed
    PageDown,
    /// up/left button pressed
    LineUp,
    /// down/right button pressed
    LineDown,
    /// slider pressed
    SliderPressed,
    /// dragging in progress
    SliderMoved,
    /// dragging finished
    SliderReleased
}

/// Slider/scrollbar event
class ScrollEvent {
    private ScrollAction _action;
    private int _minValue;
    private int _maxValue;
    private int _pageSize;
    private int _position;
    private bool _positionChanged;
    /// action
    @property ScrollAction action() { return _action; }
    /// min value
    @property int minValue() { return _minValue; }
    /// max value
    @property int maxValue() { return _maxValue; }
    /// visible part size
    @property int pageSize() { return _pageSize; }
    /// current position
    @property int position() { return _position; }
    /// returns true if position has been changed using position property setter
    @property bool positionChanged() { return _positionChanged; }
    /// change position in event handler to update slider position
    @property void position(int newPosition) { _position = newPosition; _positionChanged = true; }
    /// create scroll event
    this(ScrollAction action, int minValue, int maxValue, int pageSize, int position) {
        _action = action;
        _minValue = minValue;
        _maxValue = maxValue;
        _pageSize = pageSize;
        _position = position;
    }
    /// default update position for actions like PageUp/PageDown, LineUp/LineDown
    int defaultUpdatePosition() {
        int delta = 0;
        switch (_action) with(ScrollAction)
        {
            case LineUp:
                delta = _pageSize / 20;
                if (delta < 1)
                    delta = 1;
                delta = -delta;
                break;
            case LineDown:
                delta = _pageSize / 20;
                if (delta < 1)
                    delta = 1;
                break;
            case PageUp:
                delta = _pageSize * 3 / 4;
                if (delta < 1)
                    delta = 1;
                delta = -delta;
                break;
            case PageDown:
                delta = _pageSize * 3 / 4;
                if (delta < 1)
                    delta = 1;
                break;
            default:
                return position;
        }
        int newPosition = _position + delta;
        if (newPosition > _maxValue - _pageSize)
            newPosition = _maxValue - _pageSize;
        if (newPosition < _minValue)
            newPosition = _minValue;
        if (_position != newPosition)
            position = newPosition;
        return position;
    }
}

/// name of a key, for `keyName()` and `parseKeyName()`
private struct KeyName {
    uint keyCode;
    string name;
}

/// The names of keys; without spaces and all different. Backends send `KEY_DIVIDE` for the `/` of the main keyboard
/// too, and never `KeyCode.SLASH`, which has no name
private immutable KeyName[] KEY_NAMES = [
    KeyName(KeyCode.KEY_A, "A"), KeyName(KeyCode.KEY_B, "B"), KeyName(KeyCode.KEY_C, "C"), KeyName(KeyCode.KEY_D, "D"),
    KeyName(KeyCode.KEY_E, "E"), KeyName(KeyCode.KEY_F, "F"), KeyName(KeyCode.KEY_G, "G"), KeyName(KeyCode.KEY_H, "H"),
    KeyName(KeyCode.KEY_I, "I"), KeyName(KeyCode.KEY_J, "J"), KeyName(KeyCode.KEY_K, "K"), KeyName(KeyCode.KEY_L, "L"),
    KeyName(KeyCode.KEY_M, "M"), KeyName(KeyCode.KEY_N, "N"), KeyName(KeyCode.KEY_O, "O"), KeyName(KeyCode.KEY_P, "P"),
    KeyName(KeyCode.KEY_Q, "Q"), KeyName(KeyCode.KEY_R, "R"), KeyName(KeyCode.KEY_S, "S"), KeyName(KeyCode.KEY_T, "T"),
    KeyName(KeyCode.KEY_U, "U"), KeyName(KeyCode.KEY_V, "V"), KeyName(KeyCode.KEY_W, "W"), KeyName(KeyCode.KEY_X, "X"),
    KeyName(KeyCode.KEY_Y, "Y"), KeyName(KeyCode.KEY_Z, "Z"), KeyName(KeyCode.KEY_0, "0"), KeyName(KeyCode.KEY_1, "1"),
    KeyName(KeyCode.KEY_2, "2"), KeyName(KeyCode.KEY_3, "3"), KeyName(KeyCode.KEY_4, "4"), KeyName(KeyCode.KEY_5, "5"),
    KeyName(KeyCode.KEY_6, "6"), KeyName(KeyCode.KEY_7, "7"), KeyName(KeyCode.KEY_8, "8"), KeyName(KeyCode.KEY_9, "9"),
    KeyName(KeyCode.F1, "F1"), KeyName(KeyCode.F2, "F2"), KeyName(KeyCode.F3, "F3"), KeyName(KeyCode.F4, "F4"),
    KeyName(KeyCode.F5, "F5"), KeyName(KeyCode.F6, "F6"), KeyName(KeyCode.F7, "F7"), KeyName(KeyCode.F8, "F8"),
    KeyName(KeyCode.F9, "F9"), KeyName(KeyCode.F10, "F10"), KeyName(KeyCode.F11, "F11"), KeyName(KeyCode.F12, "F12"),
    KeyName(KeyCode.F13, "F13"), KeyName(KeyCode.F14, "F14"), KeyName(KeyCode.F15, "F15"), KeyName(KeyCode.F16, "F16"),
    KeyName(KeyCode.F17, "F17"), KeyName(KeyCode.F18, "F18"), KeyName(KeyCode.F19, "F19"), KeyName(KeyCode.F20, "F20"),
    KeyName(KeyCode.F21, "F21"), KeyName(KeyCode.F22, "F22"), KeyName(KeyCode.F23, "F23"), KeyName(KeyCode.F24, "F24"),
    KeyName(KeyCode.TAB, "Tab"), KeyName(KeyCode.RETURN, "Enter"), KeyName(KeyCode.SPACE, "Space"), KeyName(KeyCode.BACK, "Backspace"),
    KeyName(KeyCode.ESCAPE, "Esc"), KeyName(KeyCode.INS, "Ins"), KeyName(KeyCode.DEL, "Del"), KeyName(KeyCode.HOME, "Home"), KeyName(KeyCode.END, "End"),
    KeyName(KeyCode.PAGEUP, "PageUp"), KeyName(KeyCode.PAGEDOWN, "PageDown"),
    KeyName(KeyCode.LEFT, "Left"), KeyName(KeyCode.RIGHT, "Right"), KeyName(KeyCode.UP, "Up"), KeyName(KeyCode.DOWN, "Down"),
    KeyName(KeyCode.PAUSE, "Pause"), KeyName(KeyCode.CAPS, "CapsLock"), KeyName(KeyCode.NUMLOCK, "NumLock"), KeyName(KeyCode.SCROLL, "ScrollLock"),
    KeyName(KeyCode.KEY_DIVIDE, "/"), KeyName(KeyCode.KEY_MULTIPLY, "*"), KeyName(KeyCode.KEY_ADD, "+"), KeyName(KeyCode.KEY_SUBTRACT, "-"),
    KeyName(KeyCode.KEY_COMMA, ","), KeyName(KeyCode.KEY_PERIOD, "."), KeyName(KeyCode.SEMICOLON, ";"), KeyName(KeyCode.QUOTE, "'"),
    KeyName(KeyCode.KEY_BRACKETOPEN, "["), KeyName(KeyCode.KEY_BRACKETCLOSE, "]"), KeyName(KeyCode.BACKSLASH, "\\"),
    KeyName(KeyCode.TILDE, "`"), KeyName(KeyCode.EQUAL, "="), KeyName(KeyCode.DECIMAL, "Num."),
    KeyName(KeyCode.NUM_0, "Num0"), KeyName(KeyCode.NUM_1, "Num1"), KeyName(KeyCode.NUM_2, "Num2"), KeyName(KeyCode.NUM_3, "Num3"), KeyName(KeyCode.NUM_4, "Num4"),
    KeyName(KeyCode.NUM_5, "Num5"), KeyName(KeyCode.NUM_6, "Num6"), KeyName(KeyCode.NUM_7, "Num7"), KeyName(KeyCode.NUM_8, "Num8"), KeyName(KeyCode.NUM_9, "Num9"),
];

/// other names `parseKeyName()` knows; `"+"` and `"-"` in quotes were written before
private immutable KeyName[] KEY_NAME_ALIASES = [
    KeyName(KeyCode.ESCAPE, "Escape"), KeyName(KeyCode.TILDE, "~"), KeyName(KeyCode.KEY_DIVIDE, "Slash"),
    KeyName(KeyCode.KEY_ADD, "\"+\""), KeyName(KeyCode.KEY_SUBTRACT, "\"-\""),
];

/**
    Converts a key name, as returned by `keyName()`, to its KeyCode enum value; case doesn't matter

    A number, `0x000000bc`, is the code of a key without a name; codes that Windows, SDL and X11 sent for punctuation
    keys before #1489 give the key's code of today. Returns 0 for an unknown name.
*/
uint parseKeyName(string name) {
    import std.uni : sicmp;
    foreach (names; [KEY_NAMES, KEY_NAME_ALIASES]) {
        foreach (ref k; names) {
            if (sicmp(k.name, name) == 0)
                return k.keyCode;
        }
    }
    if (name.length > 2 && name.length <= 10 && name.startsWith("0x")) {
        uint code;
        foreach (ch; name[2 .. $]) {
            import std.ascii : isHexDigit;
            if (!isHexDigit(ch))
                return 0;
            code = code * 16 + (ch <= '9' ? ch - '0' : (ch | 0x20) - 'a' + 10);
        }
        if ((code & 0xFFFF0000) == 0x10000) { // a character, from SDL and X11
            immutable uint known = keyCodeOfChar(code & 0xFFFF);
            return known ? known : code;
        }
        return keyCodeOfVirtualKey(code);
    }
    return 0;
}

/**
    Converts KeyCode enum value to human readable key name

    For unknown key code, prints its hex value.
*/
string keyName(uint keyCode) {
    foreach (ref k; KEY_NAMES) {
        if (k.keyCode == keyCode)
            return k.name;
    }
    return format("0x%08x", keyCode);
}

/// Each key and each modifier is read from its text as it was written (#1488)
unittest {
    void check(uint keyCode, uint keyFlags) {
        immutable a = Accelerator(keyCode, keyFlags);
        Accelerator b;
        assert(b.parse(a.toString) && b == a, a.toString);
    }
    foreach (member; __traits(allMembers, KeyCode)) {
        enum uint keyCode = __traits(getMember, KeyCode, member);
        static if (keyCode != KeyCode.NONE) {
            foreach (flags; [0, KeyFlag.Control, KeyFlag.Control | KeyFlag.Alt | KeyFlag.Shift | KeyFlag.Menu])
                check(keyCode, flags);
        }
    }
    foreach (flags; [KeyFlag.LControl, KeyFlag.RControl, KeyFlag.LControl | KeyFlag.RControl, KeyFlag.LAlt, KeyFlag.RAlt,
            KeyFlag.LAlt | KeyFlag.RAlt, KeyFlag.LShift, KeyFlag.RShift, KeyFlag.LShift | KeyFlag.RShift, KeyFlag.LMenu,
            KeyFlag.RMenu, KeyFlag.LMenu | KeyFlag.RMenu, KeyFlag.LControl | KeyFlag.RShift])
        check(KeyCode.KEY_1, flags);
    check(0x10021, KeyFlag.Control); // a key without a KeyCode, as the backends send it
    // names are different, and have no spaces
    foreach (i, ref k; KEY_NAMES) {
        assert(k.name.length && k.name.indexOf(' ') < 0);
        foreach (ref other; KEY_NAMES[i + 1 .. $])
            assert(k.name != other.name && k.keyCode != other.keyCode, k.name);
    }
    assert(Accelerator(KeyCode.KEY_COMMA, KeyFlag.Control).toString == "Ctrl+,");
    assert(Accelerator(KeyCode.ADD, KeyFlag.Control).toString == "Ctrl++");
}

/// Texts of shortcuts written before #1488, and other forms
unittest {
    static uint[2] parsed(string s) {
        Accelerator a;
        uint[2] res;
        if (a.parse(s))
            res = [a.keyCode, a.keyFlags];
        return res;
    }
    assert(parsed(`Ctrl+ "+"`) == [KeyCode.ADD, KeyFlag.Control]);
    assert(parsed(`Ctrl+ "-"`) == [KeyCode.SUB, KeyFlag.Control]);
    assert(parsed("Ctrl+0x000000bc") == [KeyCode.KEY_COMMA, KeyFlag.Control]);
    // codes sent before #1489: by Windows, by SDL and X11; the last one is still sent
    assert(parsed("Ctrl+0x000000bb") == [KeyCode.EQUAL, KeyFlag.Control]);
    assert(parsed("Ctrl+0x0001003d") == [KeyCode.EQUAL, KeyFlag.Control]);
    assert(parsed("Ctrl+0x00010021") == [0x10021, KeyFlag.Control]);
    assert(parsed(" Shift+ a") == [KeyCode.KEY_A, KeyFlag.Shift]);
    assert(parsed("Ctrl+Slash") == [KeyCode.KEY_DIVIDE, KeyFlag.Control]);
    assert(parsed("escape") == [KeyCode.ESCAPE, 0]);
    foreach (wrong; ["", "Ctrl+", "Ctrl", "Ctrl+NoSuchKey", "0x", "0xZZ", "0x1234567890", "+Ctrl"])
        assert(parsed(wrong) == [0, 0], wrong);
}

/// base class for custom events
class CustomEvent {
    protected int _id;
    protected uint _uniqueId;

    protected static __gshared uint _uniqueIdGenerator;

    protected Widget _destinationWidget;
    // event id
    @property int id() { return _id; }
    @property uint uniqueId() { return _uniqueId; }
    @property Widget destinationWidget() { return _destinationWidget; }

    protected Object _objectParam;
    @property Object objectParam() {
        return _objectParam;
    }
    @property CustomEvent objectParam(Object value) {
        _objectParam = value;
        return this;
    }

    protected int _intParam;
    @property int intParam() {
        return _intParam;
    }
    @property CustomEvent intParam(int value) {
        _intParam = value;
        return this;
    }

    this(int ID) {
        _id = ID;
        _uniqueId = ++_uniqueIdGenerator;
    }
}

immutable int CUSTOM_RUNNABLE = 1;

/// operation to execute (usually sent from background threads to run some code in UI thread)
class RunnableEvent : CustomEvent {
    protected void delegate() _action;
    this(int ID, Widget destinationWidget, void delegate() action) {
        super(ID);
        _destinationWidget = destinationWidget;
        _action = action;
    }
    void run() {
        _action();
    }
}

/**
Queue destroy event.

This event allows delayed widget destruction and is used internally by
$(LINK2 $(DDOX_ROOT_DIR)dlangui/platforms/common/platform/Window.queueWidgetDestroy.html, Window.queueWidgetDestroy()).
*/
class QueueDestroyEvent : RunnableEvent {
    private Widget _widgetToDestroy;
    this (Widget widgetToDestroy)
    {
        _widgetToDestroy = widgetToDestroy;
        super(1,null, delegate void () {
            if (_widgetToDestroy.parent)
                _widgetToDestroy.parent.removeChild(_widgetToDestroy);
            destroy(_widgetToDestroy);
        });
    }
}

interface CustomEventTarget {
    /// post event to handle in UI thread (this method can be used from background thread)
    void postEvent(CustomEvent event);

    /// post task to execute in UI thread (this method can be used from background thread)
    void executeInUiThread(void delegate() runnable);
}

private static __gshared string[int] actionIdToNameMap;
private static __gshared int[string] actionNameToIdMap;
private static __gshared Accelerator[][int] actionAcceleratorsMap;
/// changes with each change of `actionAcceleratorsMap`
private static __gshared uint actionAcceleratorsRevision;

/// clear global action accelerators map: all actions get their own accelerators back
void clearActionAcceleratorsMap() {
    actionAcceleratorsMap = null;
    actionAcceleratorsRevision++;
}
/// overrides accelerators for action by id; with an empty list the action has none. Works for existing actions too
void setActionAccelerators(int actionId, Accelerator[] accelerators) {
    actionAcceleratorsMap[actionId] = accelerators;
    actionAcceleratorsRevision++;
}
/// removes the override of `setActionAccelerators()`: the action gets its own accelerators back
void resetActionAccelerators(int actionId) {
    if (actionAcceleratorsMap.remove(actionId))
        actionAcceleratorsRevision++;
}
/// true if accelerators are set for the action with `setActionAccelerators()`, maybe an empty list
bool hasActionAccelerators(int actionId) {
    return (actionId in actionAcceleratorsMap) !is null;
}
/// lookup accelerators override for action by id; null if there is none, see also `hasActionAccelerators()`
Accelerator[] findActionAccelerators(int actionId) {
    if (auto found = actionId in actionAcceleratorsMap) {
        return *found;
    }
    return null;
}
/// lookup accelerators override for action by name (e.g. "EditorActions.ToggleLineComment")
Accelerator[] findActionAccelerators(string actionName) {
    int actionId = actionNameToId(actionName);
    if (actionId == 0)
        return null;
    return findActionAccelerators(actionId);
}

/// converts id to name for actions registered by registerActionEnum, returns null if not found
string actionIdToName(int id) {
    if (auto name = id in actionIdToNameMap) {
        return *name;
    }
    return null;
}

/// converts action name id for for actions registered by registerActionEnum, returns 0 if not found
int actionNameToId(string name) {
    if (auto id = name in actionNameToIdMap) {
        return *id;
    }
    return 0;
}

private string[] enumMemberNames(T)() if (is(T == enum)) {
    import std.traits;
    string[] res;
    foreach(item; __traits(allMembers, T)) {
        res ~= T.stringof ~ "." ~ item;
    }
    return res;
}

private int[] enumMemberValues(T)() if (is(T == enum)) {
    import std.traits;
    int[] res;
    foreach(item; EnumMembers!T) {
        res ~= cast(int)item;
    }
    return res;
}

/// register enum items as action names and ids for lookup by actionIdToName and actionNameToId functions (names will be generated as "EnumName.EnumItemName")
void registerActionEnum(T)() if (is(T == enum)) {
    immutable int[] memberValues = enumMemberValues!T;
    immutable string[] memberNames = enumMemberNames!T;
    //pragma(msg, enumMemberValues!T);
    //pragma(msg, enumMemberNames!T);
    foreach(i; 0 .. memberValues.length) {
        actionIdToNameMap[memberValues[i]] = memberNames[i];
        actionNameToIdMap[memberNames[i]] = memberValues[i];
    }
}

/// Accelerators with two steps: text form and lookup (#1486)
unittest {
    enum K = Accelerator(KeyCode.KEY_K, KeyFlag.Control);
    enum KCtrlC = Accelerator(KeyCode.KEY_K, KeyFlag.Control, KeyCode.KEY_C, KeyFlag.Control);
    enum KC = Accelerator(KeyCode.KEY_K, KeyFlag.Control, KeyCode.KEY_C, 0);
    static Accelerator parsed(string s) {
        Accelerator a = K;
        immutable ok = a.parse(s);
        assert(ok == (a != Accelerator.init), s);
        return a;
    }
    assert(KCtrlC.toString == "Ctrl+K Ctrl+C" && KC.toString == "Ctrl+K C" && K.toString == "Ctrl+K");
    version (OSX) {} else
        assert(KCtrlC.label == "Ctrl+K Ctrl+C"d);
    assert(parsed("Ctrl+K Ctrl+C") == KCtrlC && parsed(" Ctrl+ K   Ctrl+ C ") == KCtrlC && parsed("Ctrl+K c") == KC);
    assert(parsed(`Ctrl+ "+" Ctrl+ "-"`) == Accelerator(KeyCode.ADD, KeyFlag.Control, KeyCode.SUB, KeyFlag.Control));
    assert(parsed("Ctrl+K") == K);
    foreach (wrong; ["Ctrl+K Ctrl+", "Ctrl+K NoSuchKey", "Ctrl+K C C", "NoSuchKey Ctrl+C", "Ctrl+K , ,", "Ctrl + K"])
        assert(parsed(wrong) == Accelerator.init, wrong);

    enum { first = 1_486_001, second }
    ActionMap map;
    map.add(new Action(first, "FIRST").addAccelerator(KCtrlC));
    map.add([new Action(second, "SECOND").addAccelerator(KC).addAccelerator(KeyCode.F2)]);
    int found(Accelerator pressed) {
        Action a = map.findBySteps(pressed);
        return a ? a.id : 0;
    }
    // the backends also tell which Ctrl it is
    enum ctrl = KeyFlag.Control | KeyFlag.LControl;
    assert(found(Accelerator(KeyCode.KEY_K, ctrl)) && !found(Accelerator(KeyCode.KEY_K, 0)));
    assert(!found(Accelerator(KeyCode.F2, 0)) && !found(Accelerator(KeyCode.KEY_C, ctrl)));
    assert(found(Accelerator(KeyCode.KEY_K, ctrl, KeyCode.KEY_C, ctrl)) == first);
    assert(found(Accelerator(KeyCode.KEY_K, ctrl, KeyCode.KEY_C, 0)) == second);
    assert(!found(Accelerator(KeyCode.KEY_K, ctrl, KeyCode.KEY_C, KeyFlag.Shift)));
    assert(!found(Accelerator(KeyCode.KEY_K, ctrl, KeyCode.KEY_X, ctrl)));
    // not one of one step
    assert(map.findByKey(KeyCode.KEY_K, ctrl) is null && map.findByKey(KeyCode.KEY_C, ctrl) is null);
    assert(map.findByKey(KeyCode.F2, 0).id == second);
    scope (exit)
        resetActionAccelerators(first);
    setActionAccelerators(first, null);
    assert(!found(Accelerator(KeyCode.KEY_K, ctrl, KeyCode.KEY_C, ctrl)) && found(Accelerator(KeyCode.KEY_K, ctrl)));
}

/// Overrides of accelerators: another one, none, and back to the default; also for actions already in a map (#1485)
unittest {
    auto oldMap = actionAcceleratorsMap;
    auto oldRevision = actionAcceleratorsRevision;
    actionAcceleratorsMap = null;
    scope (exit) {
        actionAcceleratorsMap = oldMap;
        actionAcceleratorsRevision = oldRevision + 100; // no map is up to date
    }
    enum { first = 1_485_001, second, third }
    const action = new Action(first, KeyCode.F2, 0);
    ActionMap map;
    map.add([action, new Action(second, KeyCode.F3, 0)]);
    map.add(new Action(third, "THIRD"));
    int found(uint keyCode) {
        Action a = map.findByKey(keyCode, 0);
        return a ? a.id : 0;
    }
    assert(found(KeyCode.F2) == first && found(KeyCode.F3) == second && found(KeyCode.F4) == 0);
    assert(!hasActionAccelerators(first) && findActionAccelerators(first) is null);
    // another one
    setActionAccelerators(first, [Accelerator(KeyCode.F4, 0)]);
    assert(action.accelerators == [Accelerator(KeyCode.F4, 0)] && action.defaultAccelerators == [Accelerator(KeyCode.F2, 0)]);
    assert(found(KeyCode.F2) == 0 && found(KeyCode.F4) == first);
    // an action without an accelerator of its own
    setActionAccelerators(third, [Accelerator(KeyCode.F2, 0)]);
    assert(found(KeyCode.F2) == third);
    // none
    setActionAccelerators(first, null);
    assert(hasActionAccelerators(first) && !action.accelerators.length && !action.checkAccelerator(KeyCode.F2, 0));
    assert((cast(Action)action).acceleratorText is null);
    assert(found(KeyCode.F4) == 0 && found(KeyCode.F2) == third);
    int count;
    foreach (Action a; map)
        count++;
    assert(count == 2);
    // the key of another action: the last one added gets it, and the other one when it is free again
    setActionAccelerators(first, [Accelerator(KeyCode.F3, 0)]);
    assert(found(KeyCode.F3) == second);
    setActionAccelerators(second, null);
    assert(found(KeyCode.F3) == first);
    // back to the default
    resetActionAccelerators(first);
    assert(!hasActionAccelerators(first) && found(KeyCode.F3) == 0);
    resetActionAccelerators(third);
    assert(found(KeyCode.F2) == first);
    clearActionAcceleratorsMap();
    assert(found(KeyCode.F2) == first && found(KeyCode.F3) == second);
    // a change while the actions are listed
    count = 0;
    foreach (Action a; map) {
        setActionAccelerators(first, null);
        setActionAccelerators(second, null);
        assert(found(KeyCode.F2) == 0 && found(KeyCode.F3) == 0);
        count++;
    }
    assert(count == 2);
    clearActionAcceleratorsMap();
    // an action added after a change
    setActionAccelerators(first, [Accelerator(KeyCode.F5, 0)]);
    map.add(new Action(1_485_004, KeyCode.F6, 0));
    assert(found(KeyCode.F2) == 0 && found(KeyCode.F5) == first && found(KeyCode.F6) == 1_485_004);
}

/// Overrides by name; no range error for an action without one
unittest {
    enum ShortcutTestActions : int { None, Test = 1_485_010 }
    registerActionEnum!ShortcutTestActions();
    scope (exit)
        resetActionAccelerators(ShortcutTestActions.Test);
    assert(actionNameToId("ShortcutTestActions.Test") == ShortcutTestActions.Test);
    assert(findActionAccelerators("ShortcutTestActions.Test") is null);
    assert(findActionAccelerators("ShortcutTestActions.Other") is null);
    setActionAccelerators(ShortcutTestActions.Test, [Accelerator(KeyCode.F2, 0)]);
    assert(findActionAccelerators("ShortcutTestActions.Test") == [Accelerator(KeyCode.F2, 0)]);
}
