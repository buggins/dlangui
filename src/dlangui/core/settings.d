// Written in the D programming language.

/**

This module contains implementation of settings container.

Similar to JSON, can be written/read to/from JSON.

Difference from usual JSON implementations: map (object) is ordered - will be written in the same order as read (or created).

Has a lot of methods for convenient storing/accessing of settings.


Synopsis:

----
import dlangui.core.settings;

Setting s = new Setting();

----

Copyright: Vadim Lopatin, 2014
License:   Boost License 1.0
Authors:   Vadim Lopatin, coolreader.org@gmail.com
*/
module dlangui.core.settings;

import dlangui.core.logger;
import dlangui.core.types : parseHexDigit;
public import dlangui.core.parseutils;
import std.range;
//import std.algorithm : clamp, equal;
import std.algorithm : equal;
import std.conv : to;
import std.utf : encode;
import std.file;
import std.path;
import std.datetime : SysTime;

/// setting types - same as in std.json
enum SettingType {
    STRING,
    INTEGER,
    UINTEGER,
    FLOAT,
    OBJECT,
    ARRAY,
    TRUE,
    FALSE,
    NULL
}

/// settings file format
enum SettingsFileFormat {
    JSON,
    SDL,
}

/// Settings object whith file information
class SettingsFile {
    protected Setting _setting;
    protected string _filename;
    protected SysTime _lastModificationTime;
    protected bool _loaded;
    /// the file that the last load() couldn't read or parse: save() backs it up before replacing it (#1414)
    private string _failedFilename;
    protected SettingsFileFormat _format = SettingsFileFormat.JSON;

    @property Setting setting() { return _setting; }
    @property Setting copySettings() {
        return _setting.clone();
    }
    /// replace setting object
    void replaceSetting(Setting s) {
        _setting = s;
    }
    @property void applySettings(Setting settings) {
        // TODO copy only changed settings
        _setting = settings;
        //_setting.apply(settings);
    }

    /// create settings file object; if filename is provided, attempts to load settings from file
    this(string filename = null) {
        _setting = new Setting();
        _filename = filename;
        if (_filename)
            load();
    }

    static int limitInt(long value, int minvalue, int maxvalue) {
        if (value < minvalue)
            return minvalue;
        if (value > maxvalue)
            return maxvalue;
        return cast(int)value;
        // remove clamp to support older compilers
        //return clamp(cast(int)value, minvalue, maxvalue);
    }

    static string limitString(string value, const string[] values)
    in { assert(values.length > 0); }
    do {
        foreach(v; values)
            if (v.equal(value))
                return value;
        return values[0];
    }


    @property bool loaded() {
        return _loaded;
    }

    /// filename
    @property string filename() { return _filename; }
    /// filename
    @property void filename(string fn) { _filename = fn; }

    protected bool updateModificationTime() {
        if (_filename is null)
            return false;
        try {
            if (!_filename.exists || !_filename.isFile)
                return false;
            SysTime accTime;
            getTimes(_filename, accTime, _lastModificationTime);
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    /// load settings from file; a file that exists but can't be loaded is backed up by the next save() to it
    bool load(string filename = null) {
        if (filename !is null)
            _filename = filename;
        assert(_filename !is null);
        _failedFilename = null;
        if (updateModificationTime()) {
            bool res = _setting.load(_filename);
            if (res)
                _loaded = true;
            else
                _failedFilename = _filename;
            afterLoad();
            return res;
        }
        return false;
    }

    /// save settings to file; a file that load() couldn't load is first copied to <name>.bak (.bak1, ... if that is
    /// taken), and is left alone if it can't be copied (#1414: one typo in it lost all settings); returns false if the
    /// file wasn't written
    bool save(string filename = null, bool pretty = true) {
        if (filename !is null)
            _filename = filename;
        assert(_filename);
        string dir = dirName(_filename);
        if (!dir.exists) {
            try {
                mkdirRecurse(dir);
            } catch (Exception e) {
                return false;
            }
        } else if (!dir.isDir) {
            Log.d("", dir, " is file");
            return false;
        }
        if (_failedFilename !is null && _failedFilename == _filename) {
            if (!backupFile(_filename))
                return false;
            _failedFilename = null;
        }
        bool res = _setting.save(_filename, pretty);
        updateModificationTime();
        afterSave();
        return res;
    }

    /// copy the file to <name>.bak, or <name>.bak1, ... if that exists with another content; returns false if it
    /// can't be copied (a missing or empty file needs no copy)
    private static bool backupFile(string filename) {
        try {
            if (!filename.exists || getSize(filename) == 0)
                return true;
            const data = cast(const(ubyte)[])read(filename);
            string backup = filename ~ ".bak";
            for (int i = 1; backup.exists; i++) {
                if (hasContent(backup, data))
                    return true; // e.g. the same broken file again, restored from this backup
                backup = filename ~ ".bak" ~ to!string(i);
            }
            writeBackup(backup, data, filename);
            Log.w("The settings file ", filename, " could not be loaded and is replaced; its copy is ", backup);
            return true;
        } catch (Exception e) {
            Log.e("The settings file ", filename, " could not be loaded, and is not replaced, as it can't be copied: ",
                e.msg);
            return false;
        }
    }

    /// true if the file can be read and has this content
    private static bool hasContent(string filename, const(ubyte)[] data) {
        try {
            return filename.isFile && cast(const(ubyte)[])read(filename) == data;
        } catch (Exception e) {
            return false; // e.g. a backup made by another user: it is kept, and another name is used
        }
    }

    /// write a new backup of the file `original`, whose content is `data`
    private static void writeBackup(string backup, const(ubyte)[] data, string original) {
        version (Posix) {
            import core.sys.posix.fcntl : open, O_CREAT, O_EXCL, O_WRONLY;
            import core.sys.posix.unistd : close;
            import std.conv : octal;
            import std.exception : errnoEnforce;
            import std.string : toStringz;
            // readable only by its owner from the start: the settings may be private
            int fd = open(backup.toStringz, O_CREAT | O_EXCL | O_WRONLY, octal!600);
            errnoEnforce(fd >= 0, "cannot create " ~ backup);
            close(fd);
        }
        scope(failure) {
            try {
                remove(backup);
            } catch (Exception e) {
                // an incomplete backup is left
            }
        }
        write(backup, data);
        version (Posix) {
            try {
                setAttributes(backup, getAttributes(original));
            } catch (Exception e) {
                // not every file system has permissions; the copy is complete
            }
        }
    }

    /// override to add default values if missing
    void updateDefaults() {
    }

    /// override to do something after loading - e.g. set defaults
    void afterLoad() {
    }

    /// override to do something after saving
    void afterSave() {
    }

    bool merge(string json) {
        try {
            Setting setting = new Setting();
            setting.parseJSON(json);
            _setting.apply(setting);
        } catch (Exception e) {
            Log.e("SettingsFile.merge - failed to parse json", e);
            return false;
        }
        return true;
    }
}

/// The text of a settings file in UTF-8: UTF-16 and UTF-32 are detected by their byte order marks (#1415; the mark
/// stays in the text), anything else must be UTF-8. Throws if the text isn't valid: with replacement characters, as
/// LineStream reads it, a damaged file would be loaded and then saved.
private string settingsText(const(ubyte)[] data) @safe {
    import std.algorithm : startsWith;
    import std.utf : validate;
    static immutable ubyte[] utf32be = [0x00, 0x00, 0xFE, 0xFF];
    static immutable ubyte[] utf32le = [0xFF, 0xFE, 0x00, 0x00];
    static immutable ubyte[] utf16be = [0xFE, 0xFF];
    static immutable ubyte[] utf16le = [0xFF, 0xFE];
    if (data.startsWith(utf32be))
        return decodeSettingsText!dchar(data, true);
    if (data.startsWith(utf32le)) // before UTF-16, whose mark it starts with; U+0000 can't start UTF-16 settings
        return decodeSettingsText!dchar(data, false);
    if (data.startsWith(utf16be))
        return decodeSettingsText!wchar(data, true);
    if (data.startsWith(utf16le))
        return decodeSettingsText!wchar(data, false);
    string res = (cast(const(char)[])data).idup;
    validate(res);
    return res;
}

/// UTF-16 (C = wchar) or UTF-32 (C = dchar) bytes to UTF-8; throws if they aren't valid
private string decodeSettingsText(C)(const(ubyte)[] data, bool bigEndian) @safe {
    import std.exception : enforce;
    import std.utf : toUTF8, validate;
    enforce(data.length % C.sizeof == 0, "incomplete character at the end of the file");
    auto chars = new C[data.length / C.sizeof];
    foreach (i, ref ch; chars) {
        uint code = 0;
        foreach (k; 0 .. C.sizeof)
            code |= uint(data[i * C.sizeof + k]) << (8 * (bigEndian ? C.sizeof - 1 - k : k));
        ch = cast(C)code;
    }
    validate(chars); // toUTF8() would replace invalid characters
    return toUTF8(chars);
}

/// the fewest digits that textToDouble() reads as the same number, 15 to 17 (#1426: to!string keeps only 6);
/// for finite numbers; whole numbers end in .0, to be loaded as FLOAT, not as INTEGER
private string doubleToText(double v) @safe {
    import std.format : format;
    import std.string : indexOfAny;
    string res = to!string(v); // if no text with more digits can be read
    foreach (digits; 15 .. 18) {
        string s = format("%.*g", digits, v);
        if (s.indexOfAny(".e") < 0)
            s ~= ".0";
        double d;
        try
            d = textToDouble(s);
        catch (Exception e) // may be out of range after rounding
            continue;
        res = s;
        if (d == v)
            break;
    }
    return res;
}

/// converts a JSON number to double; throws if it's out of range
private double textToDouble(string s) @safe {
    // Up to 2^53 and 10^22 the number and the power of ten are exact as double, so that the result of one operation is
    // rounded correctly. to!double calculates in real, and where real is no wider than double (macOS on ARM,
    // LDC on Windows) it reads 0.3 as 0.30000000000000004.
    static immutable double[23] powersOfTen = [1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12,
            1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22];
    enum ulong maxExact = 1UL << double.mant_dig;
    ulong n;
    int exponent;
    bool afterPoint;
    foreach (i, ch; s) {
        if (ch == '-' && i == 0)
            continue;
        if (ch == '.') {
            afterPoint = true;
        } else if (ch == 'e' || ch == 'E') {
            exponent += to!int(s[i + 1 .. $]);
            break;
        } else {
            n = n * 10 + (ch - '0');
            if (n > maxExact)
                return to!double(s);
            if (afterPoint)
                exponent--;
        }
    }
    if (exponent < -22 || exponent > 22)
        return to!double(s);
    double v = n;
    v = exponent < 0 ? v / powersOfTen[-exponent] : v * powersOfTen[exponent];
    return s[0] == '-' ? -v : v;
}

/// setting object
final class Setting {
@safe:
    // The value for _type. Only the numbers share memory: members with pointers can't overlap other members
    // in @safe code (#912); clear() resets the member of the old type when the type changes.
    struct Store {
        union {
            long integer;
            ulong uinteger;
            double floating;
        }
        string str;
        SettingArray array;
        SettingMap * map;
    }
    // Throwable.toString is @system (virtual), so logging an exception isn't @safe; the exceptions logged here come
    // from std.file and the parser (Exception, FileException, UTFException), which use druntime's toString
    private static void logError(string message, Exception e) @trusted {
        Log.e(message, e);
    }

    private Setting _parent;
    private Store _store;
    private bool _changed;
    private SettingType _type = SettingType.NULL;

    this() {
        // NULL setting
    }
    this(long v) {
        integer = v;
    }
    this(ulong v) {
        uinteger = v;
    }
    this(string v) {
        str = v;
    }
    this(double v) {
        floating = v;
    }
    this(bool v) {
        boolean = v;
    }
    this(Setting[] v) {
        clear(SettingType.ARRAY);
        _store.array.list = v;
    }

    this(string[] v) {
        clear(SettingType.ARRAY);
        this.strArray = v;
    }

    this(string[string] v) {
        clear(SettingType.ARRAY);
        this.strMap = v;
    }

    /// returns true if setting has been changed
    @property bool changed() {
        return _changed;
    }

    /// sets change flag
    @property void changed(bool changed) {
        _changed = changed;
    }

    /// array
    private static struct SettingArray {
        Setting[] list;
        @property bool empty() inout { return list.length == 0; }
        Setting set(int index, Setting value, Setting parent = null) {
            if (index < 0)
                index = cast(int)(list.length);
            if (index >= list.length) {
                int oldlen = cast(int)list.length;
                list.length = index + 1;
                foreach(i; oldlen .. index)
                    list[i] = new Setting(); // insert NULL items in holes
            }
            list[index] = value;
            value.parent = parent;
            return value;
        }
        /// get item by index, returns null if index out of bounds
        Setting get(int index) {
            if (index < 0 || index >= list.length)
                return null;
            return list[index];
        }
        /// remove by index, returns removed value
        Setting remove(int index) {
            Setting res = get(index);
            if (!res)
                return null;
            foreach(i; index .. list.length - 1)
                list[i] = list[i + 1];
            list[$ - 1] = null;
            list.length--;
            return res;
        }
        @property int length() {
            return cast(int)list.length;
        }
        /// deep copy
        void copyFrom(ref SettingArray v) {
            list.length = v.list.length;
            foreach(i; 0 .. v.list.length) {
                list[i] = v.list[i].clone();
            }
        }
    }

    /// ordered map
    private static struct SettingMap {
        Setting[] list;
        int[string] map;
        @property bool empty() inout { return list.length == 0; }
        /// get item by index, returns null if index out of bounds
        Setting get(int index) {
            if (index < 0 || index >= list.length)
                return null;
            return list[index];
        }
        /// get item by key, returns null if key is not found
        Setting get(string key) {
            auto p = (key in map);
            if (!p)
                return null;
            return list[*p];
        }
        Setting set(string key, Setting value, Setting parent) {
            value.parent = parent;
            auto p = (key in map);
            if (p) {
                // key is found
                list[*p] = value;
            } else {
                // new value
                list ~= value;
                map[key] = cast(int)list.length - 1;
            }
            return value;
        }

        /// remove by index, returns removed value
        Setting remove(int index) {
            Setting res = get(index);
            if (!res)
                return null;
            foreach(i; index .. list.length - 1)
                list[i] = list[i + 1];
            list[$ - 1] = null;
            list.length--;
            string key;
            foreach(k, ref v; map) {
                if (v == index) {
                    key = k;
                } else if (v > index) {
                    v--;
                }
            }
            if (key)
                map.remove(key);
            return res;
        }
        /// returns key for index
        string keyByIndex(int index) {
            foreach(k, ref v; map) {
                if (v == index) {
                    return k;
                }
            }
            return null;
        }
        /// remove by key, returns removed value
        Setting remove(string key) {
            auto p = (key in map);
            if (!p)
                return null;
            return remove(*p);
        }
        @property int length() {
            return cast(int)list.length;
        }
        /// deep copy
        void copyFrom(SettingMap * v) {
            list.length = v.list.length;
            foreach(i; 0 .. v.list.length) {
                list[i] = v.list[i].clone();
            }
            destroy(map);
            foreach(key, value; v.map)
                map[key] = value;
        }
    }


    /// get parent
    @property inout(Setting) parent() inout { return _parent; }
    /// set parent
    @property Setting parent(Setting v) {
        _parent = v;
        return v;
    }

    /// returns SettingType of setting
    @property SettingType type() const { return _type; }

    @property bool isString() { return _type == SettingType.STRING; }
    @property bool isInteger() { return _type == SettingType.INTEGER; }
    @property bool isUinteger() { return _type == SettingType.UINTEGER; }
    @property bool isFloating() { return _type == SettingType.FLOAT; }
    @property bool isObject() { return _type == SettingType.OBJECT; }
    @property bool isArray() { return _type == SettingType.ARRAY; }
    @property bool isBoolean() { return _type == SettingType.TRUE || _type == SettingType.FALSE; }
    @property bool isNull() { return _type == SettingType.NULL; }

    /// clear value and set new type
    void clear(SettingType newType) {
        if (newType != _type) {
            clear();
            _type = newType;
        }
        clear();
    }
    /// clear value
    void clear() {
        final switch(_type) with(SettingType) {
            case STRING:
                _store.str = null;
                break;
            case ARRAY:
                _store.array = _store.array.init;
                break;
            case OBJECT:
                _store.map = _store.map.init;
                break;
            case INTEGER:
                _store.integer = _store.integer.init;
                break;
            case UINTEGER:
                _store.uinteger = _store.uinteger.init;
                break;
            case FLOAT:
                _store.floating = _store.floating.init;
                break;
            case TRUE:
            case FALSE:
            case NULL:
                break;
        }
    }

    void apply(Setting settings) {
        if (settings.isObject) {
            foreach(key, value; settings.map) {
                this[key] = value;
            }
        }
    }

    /// deep copy of settings
    Setting clone() {
        Setting res = new Setting();
        res.clear(_type);
        final switch(_type) with(SettingType) {
            case STRING:
                res._store.str = _store.str;
                break;
            case ARRAY:
                res._store.array.copyFrom(_store.array);
                break;
            case OBJECT:
                if (_store.map) {
                    res._store.map = new SettingMap();
                    res._store.map.copyFrom(_store.map);
                }
                break;
            case INTEGER:
                res._store.integer = _store.integer;
                break;
            case UINTEGER:
                res._store.uinteger = _store.uinteger;
                break;
            case FLOAT:
                res._store.floating = _store.floating;
                break;
            case TRUE:
            case FALSE:
            case NULL:
                break;
        }
        res._changed = false;
        return res;
    }


    /// read as string value
    @property string str() {
        final switch(_type) with(SettingType) {
            case STRING:
                return _store.str;
            case INTEGER:
                return to!string(_store.integer);
            case UINTEGER:
                return to!string(_store.uinteger);
            case FLOAT:
                return to!string(cast(double)_store.floating);
            case TRUE:
                return "true";
            case FALSE:
                return "false";
            case NULL:
            case ARRAY:
            case OBJECT:
                return null;
        }
    }
    /// read as string value
    inout (string) strDef(inout (string) defValue) {
        final switch(_type) with(SettingType) {
            case STRING:
                return _store.str;
            case INTEGER:
                return to!string(_store.integer);
            case UINTEGER:
                return to!string(_store.uinteger);
            case FLOAT:
                return to!string(cast(double)_store.floating);
            case TRUE:
                return "true";
            case FALSE:
                return "false";
            case NULL:
            case ARRAY:
            case OBJECT:
                return defValue;
        }
    }
    /// set string value for object
    @property string str(string v) {
        if (_type != SettingType.STRING)
            clear(SettingType.STRING);
        _store.str = v;
        return v;
    }

    /// returns items as string array
    @property string[] strArray() {
        final switch(_type) with(SettingType) {
            case STRING:
                return [_store.str];
            case INTEGER:
                return [to!string(_store.integer)];
            case UINTEGER:
                return [to!string(_store.uinteger)];
            case FLOAT:
                return [to!string(_store.floating)];
            case TRUE:
                return ["true"];
            case FALSE:
                return ["false"];
            case NULL:
                return null;
            case ARRAY:
            case OBJECT:
                string[] res;
                foreach(i; 0 .. length)
                    res ~= this[i].str;
                return res;
        }
    }
    /// sets string array
    @property string[] strArray(string[] list) {
        clear(SettingType.ARRAY);
        foreach(s; list) {
            this[length] = new Setting(s);
        }
        return list;
    }

    /// returns items as int array
    @property int[] intArray() {
        final switch(_type) with(SettingType) {
            case STRING:
            case INTEGER:
            case UINTEGER:
            case FLOAT:
            case TRUE:
            case FALSE:
                return [cast(int)integer];
            case NULL:
                return null;
            case ARRAY:
            case OBJECT:
                int[] res;
                foreach(i; 0 .. length)
                    res ~= cast(int)this[i].integer;
                return res;
        }
    }
    /// sets int array
    @property int[] intArray(int[] list) {
        clear(SettingType.ARRAY);
        foreach(s; list) {
            this[length] = new Setting(cast(long)s);
        }
        return list;
    }

    /// returns items as Setting array
    @property Setting[] array() {
        final switch(_type) with(SettingType) {
            case STRING:
            case INTEGER:
            case UINTEGER:
            case FLOAT:
            case TRUE:
            case FALSE:
                return [this];
            case NULL:
                return null;
            case ARRAY:
            case OBJECT:
                Setting[] res;
                foreach(i; 0 .. length)
                    res ~= this[i];
                return res;
        }
    }
    /// sets Setting array
    @property Setting[] array(Setting[] list) {
        clear(SettingType.ARRAY);
        foreach(s; list) {
            this[length] = s;
        }
        return list;
    }

    /// returns items as string[string] map
    @property string[string] strMap() {
        final switch(_type) with(SettingType) {
            case STRING:
            case INTEGER:
            case UINTEGER:
            case FLOAT:
            case TRUE:
            case FALSE:
            case NULL:
            case ARRAY:
                return null;
            case OBJECT:
                string[string] res;
                if (_store.map) {
                    foreach(key, value; _store.map.map)  {
                        Setting v = _store.map.get(value);
                        res[key] = v ? v.str : null;
                    }
                }
                return res;
        }
    }
    /// sets string[string] map
    @property string[string] strMap(string[string] list) {
        clear(SettingType.OBJECT);
        foreach(key, value; list) {
            this[key] = new Setting(value);
        }
        return list;
    }

    /// returns items as int[string] map
    @property int[string] intMap() {
        final switch(_type) with(SettingType) {
            case STRING:
            case INTEGER:
            case UINTEGER:
            case FLOAT:
            case TRUE:
            case FALSE:
            case NULL:
            case ARRAY:
                return null;
            case OBJECT:
                int[string] res;
                if (_store.map) // no map: an empty object (#1446)
                    foreach(key, value; _store.map.map)
                        res[key] = cast(int)this[value].integer;
                return res;
        }
    }
    /// sets int[string] map
    @property int[string] intMap(int[string] list) {
        clear(SettingType.OBJECT);
        foreach(key, value; list) {
            this[key] = new Setting(cast(long)value);
        }
        return list;
    }

    /// returns items as Setting[string] map
    @property Setting[string] map() {
        final switch(_type) with(SettingType) {
            case STRING:
            case INTEGER:
            case UINTEGER:
            case FLOAT:
            case TRUE:
            case FALSE:
            case NULL:
            case ARRAY:
                return null;
            case OBJECT:
                Setting[string] res;
                if (_store.map) // no map: an empty object (#1446)
                    foreach(key, value; _store.map.map)
                        res[key] = this[value];
                return res;
        }
    }
    /// sets Setting[string] map
    @property Setting[string] map(Setting[string] list) {
        clear(SettingType.OBJECT);
        foreach(key, value; list) {
            this[key] = value;
        }
        return list;
    }

    // opApply/opApplyReverse call the foreach body through a delegate type without attributes: @system
    // an object gets its map with its first item: none for an empty one (#1446)

    /// to iterate using foreach
    int opApply(int delegate(ref Setting)dg) @system {
        int result = 0;
        if (_type == SettingType.ARRAY) {
            for(int i = 0; i < _store.array.list.length; i++) {
                result = dg(_store.array.list[i]);
                if (result)
                    break;
            }
        } else if (_type == SettingType.OBJECT && _store.map) {
            for(int i = 0; i < _store.map.list.length; i++) {
                result = dg(_store.map.list[i]);
                if (result)
                    break;
            }
        }
        return result;
    }

    /// to iterate over OBJECT using foreach(key, value; map)
    int opApply(int delegate(ref string, ref Setting)dg) @system {
        int result = 0;
        if (_type == SettingType.OBJECT && _store.map) {
            for(int i = 0; i < _store.map.list.length; i++) {
                string key = _store.map.keyByIndex(i);
                result = dg(key, _store.map.list[i]);
                if (result)
                    break;
            }
        }
        return result;
    }

    /// to iterate using foreach_reverse
    int opApplyReverse(int delegate(ref Setting)dg) @system {
        int result = 0;
        if (_type == SettingType.ARRAY) {
            for(int i = cast(int)_store.array.list.length - 1; i >= 0; i--) {
                result = dg(_store.array.list[i]);
                if (result)
                    break;
            }
        } else if (_type == SettingType.OBJECT && _store.map) {
            for(int i = cast(int)_store.map.list.length - 1; i >= 0; i--) {
                result = dg(_store.map.list[i]);
                if (result)
                    break;
            }
        }
        return result;
    }

    /// read as long value
    @property inout(long) integer() inout {
        final switch(_type) with(SettingType) {
            case STRING:
                return parseLong(_store.str);
            case INTEGER:
                return _store.integer;
            case UINTEGER:
                return cast(long)_store.uinteger;
            case FLOAT:
                return cast(long)_store.floating;
            case TRUE:
                return 1;
            case FALSE:
            case NULL:
            case ARRAY:
            case OBJECT:
                return 0;
        }
    }

    /// read as long value
    inout(long) integerDef(long defValue) inout {
        final switch(_type) with(SettingType) {
            case STRING:
                return parseLong(_store.str, defValue);
            case INTEGER:
                return _store.integer;
            case UINTEGER:
                return cast(long)_store.uinteger;
            case FLOAT:
                return cast(long)_store.floating;
            case TRUE:
                return 1;
            case FALSE:
                return 0;
            case NULL:
            case ARRAY:
            case OBJECT:
                return defValue;
        }
    }
    /// set long value for object
    @property long integer(long v) {
        if (_type != SettingType.INTEGER)
            clear(SettingType.INTEGER);
        _store.integer = v;
        return v;
    }

    /// read as ulong value
    @property inout(long) uinteger() inout {
        final switch(_type) with(SettingType) {
            case STRING:
                return parseULong(_store.str);
            case INTEGER:
                return cast(ulong)_store.integer;
            case UINTEGER:
                return _store.uinteger;
            case FLOAT:
                return cast(ulong)_store.floating;
            case TRUE:
                return 1;
            case FALSE:
            case NULL:
            case ARRAY:
            case OBJECT:
                return 0;
        }
    }
    /// read as ulong value
    inout(long) uintegerDef(ulong defValue) inout {
        final switch(_type) with(SettingType) {
            case STRING:
                return parseULong(_store.str, defValue);
            case INTEGER:
                return cast(ulong)_store.integer;
            case UINTEGER:
                return _store.uinteger;
            case FLOAT:
                return cast(ulong)_store.floating;
            case TRUE:
                return 1;
            case FALSE:
                return 0;
            case NULL:
            case ARRAY:
            case OBJECT:
                return defValue;
        }
    }
    /// set ulong value for object
    @property ulong uinteger(ulong v) {
        if (_type != SettingType.UINTEGER)
            clear(SettingType.UINTEGER);
        _store.uinteger = v;
        return v;
    }

    /// read as double value
    @property inout(double) floating() inout {
        final switch(_type) with(SettingType) {
            case STRING:
                return 0; //parseULong(_store.str);
            case INTEGER:
                return cast(double)_store.integer;
            case UINTEGER:
                return cast(double)_store.uinteger;
            case FLOAT:
                return _store.floating;
            case TRUE:
                return 1;
            case FALSE:
            case NULL:
            case ARRAY:
            case OBJECT:
                return 0;
        }
    }
    /// read as double value with default
    inout(double) floatingDef(double defValue) inout {
        final switch(_type) with(SettingType) {
            case STRING:
                return defValue; //parseULong(_store.str);
            case INTEGER:
                return cast(double)_store.integer;
            case UINTEGER:
                return cast(double)_store.uinteger;
            case FLOAT:
                return _store.floating;
            case TRUE:
                return 1;
            case FALSE:
                return 0;
            case NULL:
            case ARRAY:
            case OBJECT:
                return defValue;
        }
    }
    /// set ulong value for object
    @property double floating(double v) {
        if (_type != SettingType.FLOAT)
            clear(SettingType.FLOAT);
        _store.floating = v;
        return v;
    }

    /// parse string as boolean; supports 1, 0, y, n, yes, no, t, f, true, false; returns defValue if cannot be parsed
    static bool parseBool(inout string v, bool defValue = false) {
        int len = cast(int)v.length;
        if (len == 0)
            return defValue;
        char ch = v[0];
        if (len == 1) {
            if (ch == '1' || ch == 'y' || ch == 't')
                return true;
            if (ch == '1' || ch == 'y' || ch == 't')
                return false;
            return defValue;
        }
        if (v.equal("yes") || v.equal("true"))
            return true;
        if (v.equal("no") || v.equal("false"))
            return false;
        return defValue;
    }

    /// read as boolean value
    @property inout(bool) boolean() inout {
        final switch(_type) with(SettingType) {
            case STRING:
                return parseBool(_store.str);
            case INTEGER:
                return _store.integer != 0;
            case UINTEGER:
                return _store.uinteger != 0;
            case FLOAT:
                return _store.floating != 0;
            case TRUE:
                return true;
            case FALSE:
            case NULL:
                return false;
            case ARRAY:
                return !_store.array.empty;
            case OBJECT:
                return _store.map && !_store.map.empty;
        }
    }
    /// read as boolean value
    inout(bool) booleanDef(bool defValue) inout {
        final switch(_type) with(SettingType) {
            case STRING:
                return parseBool(_store.str, defValue);
            case INTEGER:
                return _store.integer != 0;
            case UINTEGER:
                return _store.uinteger != 0;
            case FLOAT:
                return _store.floating != 0;
            case TRUE:
                return true;
            case FALSE:
            case NULL:
                return false;
            case ARRAY:
                return defValue;
            case OBJECT:
                return defValue;
        }
    }
    /// set bool value for object
    @property bool boolean(bool v) {
        if (_type == SettingType.TRUE) {
            if (!v) _type = SettingType.FALSE;
        } else if (_type == SettingType.FALSE) {
            if (v) _type = SettingType.TRUE;
        } else {
            clear(v ? SettingType.TRUE : SettingType.FALSE);
        }
        return v;
    }

    /// get number of elements for array or map, returns 0 for other types
    int length() inout {
        if (_type == SettingType.ARRAY) {
            return cast(int)_store.array.list.length;
        } else if (_type == SettingType.OBJECT) {
            return _store.map ? cast(int)_store.map.list.length : 0;
        } else
            return 0;
    }

    /// for array or object returns item by index, null if index is out of bounds or setting is neither array nor object
    Setting opIndex(int index) {
        if (_type == SettingType.ARRAY) {
            return _store.array.get(index);
        } else if (_type == SettingType.OBJECT) {
            if (!_store.map)
                return null;
            return _store.map.get(index);
        } else {
            return null;
        }
    }

    /// for object returns item by key, null if not found or this setting is not an object
    Setting opIndex(string key) {
        if (_type == SettingType.OBJECT) {
            if (!_store.map)
                return null;
            return _store.map.get(key);
        } else {
            return null;
        }
    }

    /// for array or object remove item by index, returns removed item or null if index is out of bounds or setting is neither array nor object
    Setting remove(int index) {
        if (_type == SettingType.ARRAY) {
            return _store.array.remove(index);
        } else if (_type == SettingType.OBJECT) {
            if (!_store.map)
                return null;
            return _store.map.remove(index);
        } else {
            return null;
        }
    }

    /// for object remove item by key, returns removed item or null if is not found or setting is not an object
    Setting remove(string key) {
        if (_type == SettingType.OBJECT) {
            if (!_store.map)
                return null;
            return _store.map.remove(key);
        } else {
            return null;
        }
    }

    // assign long value
    long opAssign(long value) {
        return (integer = value);
    }
    // assign ulong value
    ulong opAssign(ulong value) {
        return (uinteger = value);
    }
    // assign string value
    string opAssign(string value) {
        return (str = value);
    }
    // assign bool value
    bool opAssign(bool value) {
        return (boolean = value);
    }
    // assign double value
    double opAssign(double value) {
        return (floating = value);
    }
    // assign int[] value
    int[] opAssign(int[] value) {
        return (intArray = value);
    }
    // assign string[string] value
    string[string] opAssign(string[string] value) {
        return (strMap = value);
    }
    // assign string[] value
    string[] opAssign(string[] value) {
        return (strArray = value);
    }
    // assign int[string] value
    int[string] opAssign(int[string] value) {
        return (intMap = value);
    }
    // assign Setting[] value
    Setting[] opAssign(Setting[] value) {
        return (array = value);
    }
    // assign Setting[string] value
    Setting[string] opAssign(Setting[string] value) {
        return (map = value);
    }

    // array methods
    /// sets value for array item by integer index
    T opIndexAssign(T)(T value, int index) {
        if (_type != SettingType.ARRAY)
            clear(SettingType.ARRAY);
        static if (is(T: Setting)) {
            _store.array.set(index, value, this);
        } else {
            Setting item = _store.array.get(index);
            if (item) {
                // existing item
                item = value;
            } else {
                // create new item
                _store.array.set(index, new Setting(value), this);
            }
        }
        return value;
    }
    /// sets value for array item by integer index if not already present
    T setDef(T)(T value, int index) {
        if (_type != SettingType.ARRAY)
            clear(SettingType.ARRAY);
        Setting item = _store.array.get(index);
        if (item)
            return value;
        static if (is(value == Setting)) {
            _store.array.set(index, value, this);
        } else {
            // create new item
            _store.array.set(index, new Setting(value), this);
        }
        return value;
    }

    /// returns setting by path like "editors/sourceEditor/tabSize", creates object tree "editors/sourceEditor" and object of specified type if part of path does not exist.
    Setting settingByPath(string path, SettingType type, bool createIfNotExist = true) {
        if (_type != SettingType.OBJECT)
            clear(SettingType.OBJECT);
        string part1, part2;
        if (splitKey(path, part1, part2)) {
            auto s = this[part1];
            if (!s) {
                s = new Setting();
                s.clear(SettingType.OBJECT);
                this[part1] = s;
            }
            return s.settingByPath(part2, type);
        } else {
            auto s = this[path];
            if (!s && createIfNotExist) {
                s = new Setting();
                s.clear(type);
                this[path] = s;
            }
            return s;
        }
    }

    /// get (or optionally create) object (map) by slash delimited path (e.g. key1/subkey2/subkey3)
    Setting objectByPath(string path, bool createIfNotExist = false) {
        if (type != SettingType.OBJECT) {
            if (!createIfNotExist)
                return null;
            // do we need to allow this conversion to object?
            clear(SettingType.OBJECT);
        }
        string part1, part2;
        if (splitKey(path, part1, part2)) {
            auto s = this[part1];
            if (!s) {
                if (!createIfNotExist)
                    return null;
                s = new Setting();
                s.clear(SettingType.OBJECT);
                this[part1] = s;
            }
            return s.objectByPath(part2, createIfNotExist);
        } else {
            auto s = this[path];
            if (!s) {
                if (!createIfNotExist)
                    return null;
                s = new Setting();
                s.clear(SettingType.OBJECT);
                this[path] = s;
            }
            return s;
        }
    }

    private static bool splitKey(string key, ref string part1, ref string part2) {
        int dashPos = -1;
        for (int i = 0; i < key.length; i++) {
            if (key[i] == '/') {
                dashPos = i;
                break;
            }
        }
        if (dashPos >= 0) {
            // path
            part1 = key[0 .. dashPos];
            part2 = key[dashPos + 1 .. $];
            return true;
        }
        return false;
    }

    // map methods
    /// sets value for object item by string key
    T opIndexAssign(T)(T value, string key) {
        if (_type != SettingType.OBJECT)
            clear(SettingType.OBJECT);
        if (!_store.map)
            _store.map = new SettingMap();
        static if (is(T: Setting)) {
            _store.map.set(key, value, this);
        } else {
            Setting item = _store.map.get(key);
            if (item) {
                // existing item
                item = value;
            } else {
                // create new item
                _store.map.set(key, new Setting(value), this);
            }
        }
        return value;
    }
    /// sets value for object item by string key
    T setDef(T)(T value, string key) {
        if (_type != SettingType.OBJECT)
            clear(SettingType.OBJECT);
        if (!_store.map)
            _store.map = new SettingMap();
        Setting item = _store.map.get(key);
        if (item)
            return value;
        static if (is(value == Setting)) {
            _store.map.set(key, value, this);
        } else {
            // create new item
            _store.map.set(key, new Setting(value), this);
        }
        return value;
    }

    /// sets long item by index of array or map
    long setInteger(int index, long value) {
        return opIndexAssign(value, index);
    }
    /// sets ulong item by index of array or map
    ulong setUinteger(int index, ulong value) {
        return opIndexAssign(value, index);
    }
    /// sets bool item by index of array or map
    bool setBoolean(int index, bool value) {
        return opIndexAssign(value, index);
    }
    /// sets double item by index of array or map
    double setFloating(int index, double value) {
        return opIndexAssign(value, index);
    }
    /// sets str item by index of array or map
    string setString(int index, string value) {
        return opIndexAssign(value, index);
    }

    /// sets long item by index of array or map only if it's фдкуфвн present
    long setIntegerDef(int index, long value) {
        return setDef(value, index);
    }
    /// sets ulong item by index of array or map only if it's фдкуфвн present
    ulong setUintegerDef(int index, ulong value) {
        return setDef(value, index);
    }
    /// sets bool item by index of array or map only if it's фдкуфвн present
    bool setBooleanDef(int index, bool value) {
        return setDef(value, index);
    }
    /// sets double item by index of array or map only if it's фдкуфвн present
    double setFloatingDef(int index, double value) {
        return setDef(value, index);
    }
    /// sets str item by index of array or map only if it's фдкуфвн present
    string setStringDef(int index, string value) {
        return setDef(value, index);
    }


    /// returns long item by index of array or map
    long getInteger(int index, long defValue = 0) {
        if (auto item = opIndex(index))
            return item.integerDef(defValue);
        return defValue;
    }
    /// returns ulong item by index of array or map
    ulong getUinteger(int index, ulong defValue = 0) {
        if (auto item = opIndex(index))
            return item.uintegerDef(defValue);
        return defValue;
    }
    /// returns bool item by index of array or map
    bool getBoolean(int index, bool defValue = false) {
        if (auto item = opIndex(index))
            return item.booleanDef(defValue);
        return defValue;
    }
    /// returns double item by index of array or map
    double getFloating(int index, double defValue = 0) {
        if (auto item = opIndex(index))
            return item.floatingDef(defValue);
        return defValue;
    }
    /// returns str item by index of array or map
    string getString(int index, string defValue = null) {
        if (auto item = opIndex(index))
            return item.strDef(defValue);
        return defValue;
    }


    /// sets long item of map
    long setInteger(string key, long value) {
        return opIndexAssign(value, key);
    }
    /// sets ulong item of map
    ulong setUinteger(string key, ulong value) {
        return opIndexAssign(value, key);
    }
    /// sets bool item of map
    bool setBoolean(string key, bool value) {
        return opIndexAssign(value, key);
    }
    /// sets double item of map
    double setFloating(string key, double value) {
        return opIndexAssign(value, key);
    }
    /// sets str item of map
    string setString(string key, string value) {
        return opIndexAssign(value, key);
    }

    /// sets long item of map if key is not yet present in map
    long setIntegerDef(string key, long value) {
        return setDef(value, key);
    }
    /// sets ulong item of map if key is not yet present in map
    ulong setUintegerDef(string key, ulong value) {
        return setDef(value, key);
    }
    /// sets bool item of map if key is not yet present in map
    bool setBooleanDef(string key, bool value) {
        return setDef(value, key);
    }
    /// sets double item of map if key is not yet present in map
    double setFloatingDef(string key, double value) {
        return setDef(value, key);
    }
    /// sets str item of map if key is not yet present in map
    string setStringDef(string key, string value) {
        return setDef(value, key);
    }



    /// returns long item by key from map
    long getInteger(string key, long defValue = 0) {
        if (auto item = opIndex(key))
            return item.integerDef(defValue);
        return defValue;
    }
    /// returns ulong item by key from map
    ulong getUinteger(string key, ulong defValue = 0) {
        if (auto item = opIndex(key))
            return item.uintegerDef(defValue);
        return defValue;
    }
    /// returns bool item by key from map
    bool getBoolean(string key, bool defValue = false) {
        if (auto item = opIndex(key))
            return item.booleanDef(defValue);
        return defValue;
    }
    /// returns double item by key from map
    double getFloating(string key, double defValue = 0) {
        if (auto item = opIndex(key))
            return item.floatingDef(defValue);
        return defValue;
    }
    /// returns str item by key from map
    string getString(string key, string defValue = null) {
        if (auto item = opIndex(key))
            return item.strDef(defValue);
        return defValue;
    }
    /// returns string array item by key from map, returns null if not found
    string[] getStringArray(string key) {
        if (auto item = opIndex(key))
            return item.strArray();
        return null;
    }

    /// serialize to json
    string toJSON(bool pretty = false) {
        Buf buf;
        toJSON(buf, 0, pretty);
        return buf.get();
    }
    private static struct Buf {
        char[] buffer;
        int pos;
        string get() {
            return buffer[0 .. pos].dup;
        }
        void reserve(size_t size) {
            if (pos + size >= buffer.length)
                buffer.length = (pos + size + 4096) * 2; // was 4096 when growing again: shrank the buffer (#928)
        }
        void append(char ch) {
            buffer[pos++] = ch;
        }
        void append(string s) {
            foreach(ch; s)
                buffer[pos++] = ch;
        }
        void appendEOL() {
            append('\n');
        }

        void appendTabs(int level) {
            reserve(level * 4 + 1024);
            foreach(i; 0 .. level) {
                buffer[pos++] = ' ';
                buffer[pos++] = ' ';
                buffer[pos++] = ' ';
                buffer[pos++] = ' ';
            }
        }

        void appendHex(uint ch) {
            buffer[pos++] = '\\';
            buffer[pos++] = 'u';
            for (int i = 3; i >= 0; i--) {
                uint d = (ch >> (4 * i)) & 0x0F;
                buffer[pos++] = "0123456789abcdef"[d];
            }
        }
        void appendJSONString(string s) {
            reserve(s.length * 3 + 8);
            if (s is null) {
                append("null");
            } else {
                append('\"');
                foreach(ch; s) {
                    switch (ch) {
                        case '\\':
                            buffer[pos++] = '\\';
                            buffer[pos++] = '\\';
                            break;
                        case '\"':
                            buffer[pos++] = '\\';
                            buffer[pos++] = '\"';
                            break;
                        case '\r':
                            buffer[pos++] = '\\';
                            buffer[pos++] = 'r';
                            break;
                        case '\n':
                            buffer[pos++] = '\\';
                            buffer[pos++] = 'n';
                            break;
                        case '\b':
                            buffer[pos++] = '\\';
                            buffer[pos++] = 'b';
                            break;
                        case '\t':
                            buffer[pos++] = '\\';
                            buffer[pos++] = 't';
                            break;
                        case '\f':
                            buffer[pos++] = '\\';
                            buffer[pos++] = 'f';
                            break;
                        default:
                            if (ch < ' ') {
                                appendHex(ch);
                            } else {
                                buffer[pos++] = ch;
                            }
                            break;
                    }
                }
                append('\"');
            }
        }
    }

    void toJSON(ref Buf buf, int level, bool pretty) {
        buf.reserve(1024);
        final switch(_type) with(SettingType) {
            case STRING:
                buf.appendJSONString(_store.str);
                break;
            case INTEGER:
                buf.append(to!string(_store.integer));
                break;
            case UINTEGER:
                buf.append(to!string(_store.uinteger));
                break;
            case FLOAT:
                import std.math : isFinite;
                // JSON has no NaN and infinity (#1421: they were written as nan and inf, which can't be loaded)
                buf.append(isFinite(_store.floating) ? doubleToText(_store.floating) : "null");
                break;
            case TRUE:
                buf.append("true");
                break;
            case FALSE:
                buf.append("false");
                break;
            case NULL:
                buf.append("null");
                break;
            case ARRAY:
                buf.append('[');
                if (pretty && _store.array.length > 0)
                    buf.appendEOL();
                foreach(i; 0 .. _store.array.length) {
                    if (pretty)
                        buf.appendTabs(level + 1);
                    _store.array.get(i).toJSON(buf, level + 1, pretty);
                    if (i >= _store.array.length - 1)
                        break;
                    buf.append(',');
                    if (pretty)
                        buf.appendEOL();
                }
                if (pretty) {
                    buf.appendEOL();
                    buf.appendTabs(level);
                }
                buf.append(']');
                break;
            case OBJECT:
                buf.append('{');
                if (_store.map && _store.map.length) {
                    if (pretty)
                        buf.appendEOL();
                    for (int i = 0; ; i++) {
                        string key = _store.map.keyByIndex(i);
                        if (pretty)
                            buf.appendTabs(level + 1);
                        buf.appendJSONString(key);
                        buf.append(':');
                        if (pretty)
                            buf.append(' ');
                        _store.map.get(i).toJSON(buf, level + 1, pretty);
                        if (i >= _store.map.length - 1)
                            break;
                        buf.append(',');
                        if (pretty)
                            buf.appendEOL();
                    }
                }
                if (pretty) {
                    buf.appendEOL();
                    buf.appendTabs(level);
                }
                buf.append('}');
                break;
        }
    }

    /// save to file; written to a temporary file that then replaces it (`writeFileSafely`, #1442), so a write cut off
    /// by a crash, a power loss or a full disk leaves the old file, not a truncated one. An existing file that can't
    /// be written (e.g. read-only) is left alone and false returned (#1418), as a rename could replace it
    bool save(string filename, bool pretty = true) {
        try {
            if (exists(filename) && !isWritableFile(filename)) {
                Log.e("Settings file ", filename, " is not writable: not saved");
                return false;
            }
            return writeSettingsFile(filename, toJSON(pretty)); // logs why if it fails
        } catch (Exception e) {
            logError("exception while saving settings file: ", e);
            return false;
        }
    }

    // @trusted: writeFileSafely is @system for its OS calls; it only reads `json` within its length and keeps no
    // reference to it or to `filename`
    private static bool writeSettingsFile(string filename, string json) @trusted {
        import dlangui.core.files : writeFileSafely;
        import dlangui.core.filewatch : FileState;
        FileState written;
        return writeFileSafely(filename, cast(const(ubyte)[])json, written);
    }

    /// whether the existing file `filename` may be written: not read-only (POSIX: by its mode, for this user)
    // @trusted: access() gets a NUL-terminated copy of the name (toStringz) and keeps no reference to it
    private static bool isWritableFile(string filename) @trusted {
        version (Posix) {
            import core.sys.posix.unistd : access, W_OK;
            import std.string : toStringz;
            return access(toStringz(filename), W_OK) == 0;
        } else version (Windows) {
            enum uint FILE_ATTRIBUTE_READONLY = 1;
            return (getAttributes(filename) & FILE_ATTRIBUTE_READONLY) == 0;
        } else {
            return true;
        }
    }

    private static struct JsonParser {
        string json;
        int pos;
        bool allowEol; // for SDL parsing where EOLs are meaningful
        void initialize(string s, bool allowEol) {
            json = s;
            pos = 0;
            this.allowEol = allowEol;
        }
        /// returns current char
        @property char peek() {
            return pos < json.length ? json[pos] : 0;
        }
        /// return fragment of text in current position
        @property string currentContext() {
            if (pos >= json.length)
                return "end of file";
            string res = json[pos .. $];
            if (res.length > 100)
                res.length = 100;
            return res;
        }
        /// skips current char, returns next one (or null if eof)
        @property char nextChar() {
            if (pos + 1 < json.length) {
                return json[++pos];
            } else {
                if (pos < json.length)
                    pos++;
            }
            return 0;
        }
        void error(string msg) {
            string context;
            // calculate error position line and column (#929: the column was always 1, and CR LF counted two lines)
            int line = 1;
            int lineStart = 0;
            int end = pos < json.length ? pos : cast(int)json.length;
            int k = 0;
            while (k < end) {
                char ch = json[k++];
                if (ch == '\r' || ch == '\n') {
                    char other = ch == '\r' ? '\n' : '\r';
                    if (k < end && json[k] == other)
                        k++; // CR LF or LF CR: one line end
                    line++;
                    lineStart = k;
                }
            }
            int col = 1; // in characters: count UTF-8 lead bytes
            foreach (c; json[lineStart .. end])
                if ((c & 0xC0) != 0x80)
                    col++;
            int contextStart = pos;
            int contextEnd = pos;
            for (; contextEnd < json.length; contextEnd++) {
                if (json[contextEnd] == '\r' || json[contextEnd] == '\n')
                    break;
            }
            if (contextEnd - contextStart < 3) {
                for (int i = 0; i < 3 && contextStart > 0; contextStart--, i++) {
                    if (json[contextStart - 1] == '\r' || json[contextStart - 1] == '\n')
                        break;
                }
            } else if (contextEnd > contextStart + 10)
                contextEnd = contextStart + 10;
            if (contextEnd > contextStart && contextEnd < json.length)
                context = "near `" ~ json[contextStart .. contextEnd] ~ "` ";
            else if (pos >= json.length)
                context = "at end of file";
            throw new Exception("JSON parsing error in (" ~ to!string(line) ~ ":" ~ to!string(col) ~ ") " ~ context ~ ": " ~ msg);
        }
        /// error if there is anything but spaces and comments up to the end of the text (#1420: it was ignored, and
        /// lost when the settings were saved)
        void expectEnd() {
            skipSpaces();
            if (pos < json.length)
                error("unexpected text after the end of the value");
        }
        static bool isAlpha(char ch) {
            static import std.ascii;
            return std.ascii.isAlpha(ch) || ch == '_';
        }
        static bool isAlNum(char ch) {
            static import std.ascii;
            return std.ascii.isAlphaNum(ch) || ch == '_';
        }
        /// skip spaces and comments, return next available character (0 at the end of the text: pos is its length)
        @property char skipSpaces() {
            static import std.ascii;
            for(;pos < json.length;pos++) {
                char ch = json[pos];
                char nextch = pos + 1 < json.length ? json[pos + 1] : 0;
                if (allowEol && ch == '\n')
                    break;
                if (ch == '#' || (ch == '/' && nextch == '/') || (ch == '-' && nextch == '-')) {
                    // skip one line comment // or # or --
                    pos++;
                    for(;pos < json.length;pos++) {
                        ch = json[pos];
                        if (ch == '\n')
                            break;
                    }
                    if (allowEol && ch == '\n')
                        break;
                    continue;
                } else if (ch == '/' && nextch == '*') {
                    // skip multiline /* */ comment
                    immutable int start = pos;
                    pos += 2;
                    for(;pos < json.length;pos++) {
                        ch = json[pos];
                        nextch = pos + 1 < json.length ? json[pos + 1] : 0;
                        if (ch == '*' && nextch == '/') {
                            pos++; // to the '/', the outer loop moves past it (#1419: it skipped one more character)
                            break;
                        }
                    }
                    if (pos >= json.length) {
                        pos = start;
                        error("the comment is not closed");
                    }
                    continue;
                } else if (ch == '\\' && nextch == '\n') {
                    // continue to next line
                    pos++; // to the '\n', as above
                    continue;
                }
                if (!std.ascii.isWhite(ch))
                    break;
            }
            if (pos > json.length)
                pos = cast(int)json.length; // moved past a comment that ends the text (#1419: error() crashed)
            return peek;
        }

        string parseUnicodeChar() {
            if (pos >= json.length - 3)
                error("unexpected end of file while parsing unicode character entity inside string");
            dchar ch = 0;
            foreach(i; 0 .. 4) {
                uint d = parseHexDigit(nextChar);
                if (d == uint.max)
                    error("error while parsing unicode character entity inside string");
                ch = (ch << 4) | d;
            }
            char[4] buf;
            size_t sz = encode(buf, ch);
            return buf[0..sz].dup;
        }

        @property string parseString() {
            char[] res;
            char ch = peek;
            char quoteChar = ch;
            if (ch != '\"' && ch != '`')
                error("cannot parse string");
            for (;;) {
                ch = nextChar;
                if (!ch)
                    error("unexpected end of file while parsing string");
                if (ch == quoteChar) {
                    nextChar;
                    return (() @trusted => cast(string)res)(); // res is a new array, not referenced elsewhere
                }
                if (ch == '\\' && quoteChar != '`') {
                    // escape sequence
                    ch = nextChar;
                    switch (ch) {
                        case 'n':
                            res ~= '\n';
                            break;
                        case 'r':
                            res ~= '\r';
                            break;
                        case 'b':
                            res ~= '\b';
                            break;
                        case 'f':
                            res ~= '\f';
                            break;
                        case '\\':
                            res ~= '\\';
                            break;
                        case '/':
                            res ~= '/';
                            break;
                        case '\"':
                            res ~= '\"';
                            break;
                        case 'u':
                            res ~= parseUnicodeChar();
                            break;
                        default:
                            error("unexpected escape sequence in string");
                            break;
                    }
                } else {
                    res ~= ch;
                }
            }
        }
        @property string parseIdent() {
            char ch = peek;
            if (ch == '\"' || ch == '`') {
                return parseString;
            }
            char[] res;
            if (isAlpha(ch)) {
                res ~= ch;
                for (;;) {
                    ch = nextChar;
                    if (isAlNum(ch)) {
                        res ~= ch;
                    } else {
                        break;
                    }
                }
            } else
                error("cannot parse ident");
            return (() @trusted => cast(string)res)(); // res is a new array, not referenced elsewhere
        }
        bool parseKeyword(string ident) {
            // returns true if parsed ok
            if (pos + ident.length > json.length)
                return false;
            foreach(i; 0 .. ident.length) {
                if (ident[i] != json[pos + i])
                    return false;
            }
            if (pos + ident.length < json.length) {
                char ch = json[pos + ident.length];
                if (isAlNum(ch))
                    return false;
            }
            pos += ident.length;
            return true;
        }

        // parse long, ulong or double
        void parseNumber(Setting res) {
            import std.ascii : isDigit;
            import std.math : isInfinity;
            immutable int start = pos;
            char ch = peek;
            int sign = 1;
            if (ch == '-') {
                sign = -1;
                ch = nextChar;
            }
            if (!isDigit(ch))
                error("cannot parse number");
            ulong n = 0;
            bool overflow = false; // too big for ulong (#929: it wrapped around)
            while (isDigit(ch)) {
                uint digit = ch - '0';
                if (n > (ulong.max - digit) / 10)
                    overflow = true;
                else
                    n = n * 10 + digit;
                ch = nextChar;
            }
            // the number as double, converted from its text (any number of digits, correct rounding)
            double toDouble() {
                double v;
                try
                    v = textToDouble(json[start .. pos]);
                catch (Exception e)
                    error("number out of range");
                if (isInfinity(v))
                    error("number out of range");
                return v;
            }
            if (ch == '.' || ch == 'e' || ch == 'E') {
                // floating
                if (ch == '.') {
                    ch = nextChar;
                    while(isDigit(ch))
                        ch = nextChar;
                    if (isAlpha(ch) && ch != 'e' && ch != 'E')
                        error("error while parsing number");
                }
                if (ch == 'e' || ch == 'E') {
                    ch = nextChar;
                    if (ch == '-' || ch == '+') // toJSON() writes 1e+06 (#1421)
                        ch = nextChar;
                    if (!isDigit(ch))
                        error("error while parsing number");
                    while(isDigit(ch))
                        ch = nextChar;
                }
                if (isAlpha(ch))
                    error("error while parsing number");
                // (the digits after the period and the exponent overflowed with many digits, #929)
                res.floating = toDouble();
            } else {
                // integer
                if (isAlpha(ch))
                    error("cannot parse number");
                if (overflow || (sign < 0 && n > 0x8000000000000000UL))
                    res.floating = toDouble(); // doesn't fit in long / ulong: FLOAT, as JSON readers do (#929)
                else if (sign < 0 || !(n & 0x8000000000000000L))
                    res.integer = cast(long)(n * sign); // signed
                else
                    res.uinteger = n; // unsigned
            }
        }
    }

    private void parseMap(ref JsonParser parser) {
        clear(SettingType.OBJECT);
        int startPos = parser.pos;
        //Log.v("parseMap at context ", parser.currentContext);
        char ch = parser.peek;
        parser.nextChar; // skip initial {
        if (ch != '{') {
            Log.e("expected { at ", parser.currentContext);
        }
        for(;;) {
            ch = parser.skipSpaces;
            if (ch == '}') {
                parser.nextChar;
                break;
            }
            string key = parser.parseIdent;
            ch = parser.skipSpaces;
            if (ch != ':')
                parser.error("no : char after object field name");
            parser.nextChar;
            this[key] = (new Setting()).parseJSON(parser);
            //Log.v("context before skipSpaces: ", parser.currentContext);
            ch = parser.skipSpaces;
            //Log.v("context after skipSpaces: ", parser.currentContext);
            if (ch == ',') {
                parser.nextChar;
                parser.skipSpaces;
            } else if (ch != '}') {
                parser.error("unexpected character when waiting for , or } while parsing object; { position is "~ to!string(startPos));
            }
        }
    }

    private void parseArray(ref JsonParser parser) {
        clear(SettingType.ARRAY);
        parser.nextChar; // skip initial [
        for(;;) {
            char ch = parser.skipSpaces;
            if (ch == ']') {
                parser.nextChar;
                break;
            }
            Setting value = new Setting();
            value.parseJSON(parser);
            this[_store.array.length] = value;
            ch = parser.skipSpaces;
            if (ch == ',') {
                parser.nextChar;
                parser.skipSpaces;
            } else if (ch != ']') {
                parser.error("unexpected character when waiting for , or ] while parsing array");
            }
        }
    }

    private Setting parseJSON(ref JsonParser parser) {
        static import std.ascii;
        char ch = parser.skipSpaces;
        if (ch == '\"') {
            this = parser.parseString;
        } else if (ch == '[') {
            parseArray(parser);
        } else if (ch == '{') {
            parseMap(parser);
        } else if (parser.parseKeyword("null")) {
            // do nothing - we already have NULL value
        } else if (parser.parseKeyword("true")) {
            this = true;
        } else if (parser.parseKeyword("false")) {
            this = false;
        } else if (ch == '-' || std.ascii.isDigit(ch)) {
            parser.parseNumber(this);
        } else {
            parser.error("cannot parse JSON value");
        }
        return this;
    }

    void parseJSON(string s) {
        clear(SettingType.NULL);
        JsonParser parser;
        parser.initialize(convertEols(s), false);
        parseJSON(parser);
        parser.expectEnd();
    }

    /// SDL identifiers to be converted to JSON array (name should be changed, with 's' suffix)
    private static immutable (string[]) identsToConvertToArrays = [
        "subPackage", // in JSON it's subPackages
        "configuration", // in JSON it's configurations
        "buildType", // in JSON it's buildTypes
    ];

    /// SDL identifiers to be converted to JSON object (name should be changed, with 's' suffix)
    private static immutable (string[]) identsToConvertToObjects = [
        "dependency", // in JSON it's dependencies
        "subConfiguration", // in JSON it's subConfigurations
    ];

    /// SDL identifiers of JSON array w/o name conversion
    private static immutable (string[]) arrayIdents = [
        "authors",
        "x:ddoxFilterArgs",
        "sourcePaths",
        "importPaths",
        "buildOptions",
        "libs",
        "sourceFiles",
        "buildRequirements",
        "excludedSourceFiles",
        "copyFiles",
        "versions",
        "debugVersions",
        "stringImportPaths",
        "preGenerateCommands",
        "postGenerateCommands",
        "preBuildCommands",
        "postBuildCommands",
        "dflags",
        "lflags",
        "platforms",
    ];

    protected bool isArrayItemNameIdent(string ident) {
        foreach(s; identsToConvertToArrays) {
            if (ident == s)
                return true;
        }
        return false;
    }

    protected bool isObjectItemNameIdent(string ident) {
        foreach(s; identsToConvertToObjects) {
            if (ident == s)
                return true;
        }
        return false;
    }

    protected bool isArrayIdent(string ident) {
        foreach(s; arrayIdents) {
            if (ident == s)
                return true;
        }
        return false;
    }

    private void skipEol(ref JsonParser parser) {
        char ch = parser.skipSpaces;
        if (ch == 0)
            return;
        if (ch == '\n') {
            parser.nextChar;
            return;
        }
        parser.error("end of line expected");
    }

    private void parseSDLAttributes(ref JsonParser parser, bool ignorePlatformAttribute = true) {
        string attrName;
        Setting attrValue;
        for (;;) {
            char ch = parser.skipSpaces;
            if (ch == 0)
                return;
            if (ch == '\n') {
                parser.nextChar;
                return;
            }
            if (!JsonParser.isAlpha(ch))
                parser.error("attr=value expected");
            attrName = parser.parseIdent();
            attrValue = new Setting();
            ch = parser.skipSpaces;
            if (ch != '=')
                parser.error("= expected after " ~ attrName);
            ch = parser.nextChar; // skip '='
            ch = parser.skipSpaces;
            if (ch == '\"' || ch == '`') {
                // string value
                string v = parser.parseString;
                attrValue = v;
                if (!ignorePlatformAttribute || attrName != "platform")
                    this[attrName] = attrValue;
                continue;
            }
            if (JsonParser.isAlpha(ch)) {
                string v = parser.parseIdent;
                if (v == "true" || v == "on") {
                    attrValue = true;
                    this[attrName] = attrValue;
                    continue;
                }
                if (v == "false" || v == "off") {
                    attrValue = false;
                    this[attrName] = attrValue;
                    continue;
                }
                parser.error("unexpected attribue value " ~ v);
            }
            parser.error("only string and boolean values supported for SDL attributes now");
        }
    }

    // peek platform="value" from current line
    private string peekSDLPlatformAttribute(ref JsonParser parser) {
        string res = null;
        int oldpos = parser.pos; // save position
        for(;;) {
            char ch = parser.skipSpaces;
            if (ch == 0 || ch == '\n' || ch == '{' || ch == '}')
                break;
            if (parser.isAlpha(ch)) {
                string ident = parser.parseIdent;
                ch = parser.skipSpaces;
                if (ch != '=')
                    continue;
                parser.nextChar;
                ch = parser.skipSpaces;
                string attrvalue;
                if (ch == '\"' || ch == '`')
                    attrvalue = parser.parseString;
                else if (parser.isAlpha(ch))
                    attrvalue = parser.parseIdent;
                if (ident == "platform") {
                    res = attrvalue;
                    break;
                }
            } else if (ch == '\"' || ch == '`') {
                parser.parseString(); // skip the string
            } else if (ch == '=') {
                parser.nextChar;
                continue;
            } else {
                break;
            }
        }
        parser.pos = oldpos; // restore position
        return res;
    }

    private void skipPlatformAttribute(ref JsonParser parser) {
        char ch = parser.skipSpaces;
        int oldpos = parser.pos;
        if (parser.isAlpha(ch)) {
            string attrName = parser.parseIdent;
            if (attrName == "platform") {
                ch = parser.skipSpaces;
                if (ch == '=') {
                    parser.nextChar;
                    ch = parser.skipSpaces;
                    parser.parseString(); // skip the value
                    return; // skipped platform attribute
                }
            }
        }
        // no changes
        parser.pos = oldpos;
    }

    private Setting parseSDL(ref JsonParser parser, bool insideCurly = false) {
        //static import std.ascii;
        for (;;) {
            // looking for ident
            char ch = parser.skipSpaces;
            if (ch == 0)
                break;
            if (ch == '\n') {
                parser.nextChar; // skip
                continue;
            }
            if (ch == '}') {
                if (!insideCurly)
                    parser.error("unexpected }");
                parser.nextChar; // skip
                return this;
            }
            string ident = parser.parseIdent();
            if (!ident.length)
                parser.error("identifier expected");
            ch = parser.skipSpaces;
            string platform = peekSDLPlatformAttribute(parser);
            bool isArrayConvName = isArrayItemNameIdent(ident);
            bool isObjectConvName= isObjectItemNameIdent(ident);
            bool isArrayName = isArrayIdent(ident) || isArrayConvName;
            if (isArrayConvName || isObjectConvName) {
                import std.algorithm : endsWith;
                if (ident.endsWith("y"))
                    ident = ident[0 .. $-1] ~ "ies"; // e.g. dependency->dependencies
                else if (!ident.endsWith("s"))
                    ident = ident ~ "s"; // a.g. author->authors
            }
            if (platform.length)
                ident = ident ~ "-" ~ platform;
            Setting valueObj = this[ident]; // looking for existing object
            if (!valueObj) { // create if not exist
                valueObj = new Setting();
                this[ident] = valueObj;
            }
            if (isArrayName) {
                if (!valueObj.isArray) {
                    // convert to array
                    valueObj.clear(SettingType.ARRAY);
                }
            }
            // now we have identifier
            if (ch == '\"' || ch == '`') {
                string value = parser.parseString;
                skipPlatformAttribute(parser);
                ch = parser.skipSpaces;
                if (ch == '{') {
                    /*
                        ident "name" {
                            //...
                        }
                    */
                    parser.nextChar; // skip {
                    Setting obj = isArrayName ? new Setting() : valueObj;
                    obj["name"] = value;
                    obj.parseSDL(parser, true);
                    if (isArrayName)
                        valueObj.array = valueObj.array ~ obj;
                    continue;
                }
                if (JsonParser.isAlpha(ch)) {
                    // ident=value pairs after "name"
                    Setting obj = (isArrayName || isObjectConvName) ? new Setting() : valueObj;
                    if (!isObjectConvName)
                        obj["name"] = value;
                    obj.parseSDLAttributes(parser);
                    if (isArrayName)
                        valueObj.array = valueObj.array ~ obj;
                    else if (isObjectConvName)
                        valueObj[value] = obj;
                    continue;
                }
                if (isArrayName) {
                    Setting[] values = valueObj.array;
                    Setting svalue = new Setting();
                    svalue = value;
                    values ~= svalue;
                    for (;;) {
                        skipPlatformAttribute(parser);
                        ch = parser.skipSpaces;
                        if (ch == '\n' || ch == 0)
                            break;
                        if (ch == '\"' || ch == '`') {
                            value = parser.parseString;
                            svalue = new Setting();
                            svalue = value;
                            values ~= svalue;
                        } else
                            parser.error("array of strings expected");
                    }
                    valueObj.array = values;
                } else {
                    if (isObjectConvName) {
                        string svalue = parser.parseString;
                        valueObj[value] = svalue;
                    } else {
                        valueObj = value;
                    }
                }
                skipPlatformAttribute(parser);
                skipEol(parser);
                continue;
            } else if (ch == '{') {
                // object
                parser.nextChar; // skip {
                if (isArrayName) {
                    Setting[] values = valueObj.array;
                    Setting item = new Setting();
                    item.clear(SettingType.OBJECT);
                    item.parseSDL(parser, true);
                    values ~= item;
                    valueObj.array = values;
                } else {
                    valueObj.parseSDL(parser, true);
                }
                continue;
            } else {
                parser.error("cannot parse SDL value");
            }
        }
        if (insideCurly)
            parser.error("} expected");
        return this;
    }

    void parseSDL(string s) {
        clear(SettingType.NULL);
        JsonParser parser;
        parser.initialize(convertEols(s), true);
        parseSDL(parser);
        parser.expectEnd(); // it stops at a NUL character, too
    }

    /// convert CR LF, LF CR, LF, CR to '\n' eol format
    static string convertEols(string src) {
        char[] res;
        for (int i = 0; i < src.length; i++) {
            char ch = src[i];
            if (ch == '\r' || ch == '\n') {
                char nextch = i + 1 < src.length ? src[i + 1] : 0;
                if (nextch != ch && (nextch == '\r' || nextch == '\n')) {
                    // pair \r\n or \n\r
                    res ~= '\n';
                    i++;
                } else {
                    // single \r or \n
                    res ~= '\n';
                }
            } else {
                res ~= ch;
            }
        }
        return res.dup;
    }

    /// load from file; autodetect SDL format using ".sdl" and ".SDL" extension mask; returns true if loaded successfully.
    /// The file is UTF-8, or UTF-16 or UTF-32 with a byte order mark (#1415). A byte order mark is skipped (#1397:
    /// editors on Windows write one, and the parser rejected it, so the file was replaced by defaults when the
    /// application saved its settings). save() always writes UTF-8.
    bool load(string filename) {
        try {
            import std.algorithm : endsWith, skipOver;
            string s = settingsText(cast(const(ubyte)[])read(filename));
            s.skipOver("\uFEFF");
            if (filename.endsWith(".sdl") || filename.endsWith(".SDL"))
                parseSDL(s);
            else
                parseJSON(s);
            return true;
        } catch (Exception e) {
            // Failed
            logError("cannot load settings file " ~ filename ~ ": ", e);
            return false;
        }
    }
}

// JSON parsing and serialization, malformed input, type conversions (#912)
@safe unittest {
    Setting s = new Setting();
    s.parseJSON(`{"s": "x\"y", "i": -3, "u": 18446744073709551615, "f": 2.5, "t": true, "fl": false, "n": null,
        "arr": [1, "two", [3]], "obj": {"k": {"z": 1}}, "uni": "\u00C4€"}`);
    assert(s.type == SettingType.OBJECT && s.length == 10);
    assert(s["s"].str == `x"y`);
    assert(s["i"].type == SettingType.INTEGER && s["i"].integer == -3);
    assert(s["u"].uinteger == ulong.max);
    assert(s["f"].type == SettingType.FLOAT && s["f"].floating == 2.5);
    assert(s["t"].boolean && !s["fl"].boolean && s["n"].type == SettingType.NULL);
    assert(s["arr"].length == 3 && s["arr"][0].integer == 1 && s["arr"][1].str == "two" && s["arr"][2][0].integer == 3);
    assert(s.objectByPath("obj/k/z").integer == 1);
    assert(s["uni"].str == "Ä€");
    assert(s["missing"] is null && s["arr"][5] is null);
    // serialize and parse again, compact and pretty
    foreach (pretty; [false, true]) {
        Setting s2 = new Setting();
        s2.parseJSON(s.toJSON(pretty));
        assert(s2.toJSON() == s.toJSON());
    }
    // malformed input throws (the parser is lenient with trailing commas, comments and unquoted keys)
    foreach (bad; ["", "  ", `{"a": "x`, `{"a": 1`, `[1, 2`, `{"a" 1}`, `{"a": 1 "b": 2}`, `{"a": tru}`,
            `{"a": "\q"}`, `{"a": -}`, `{'a': 1}`]) {
        bool thrown;
        try
            (new Setting()).parseJSON(bad);
        catch (Exception e)
            thrown = true;
        assert(thrown, bad);
    }
    // values change type on assignment; the old value is cleared
    Setting v = new Setting();
    v.str = "123";
    assert(v.integer == 123 && v.uinteger == 123);
    v.integer = 5;
    assert(v.type == SettingType.INTEGER && v.str == "5");
    v.floating = 1.5;
    assert(v.type == SettingType.FLOAT && v.integer == 1);
    v.boolean = true;
    assert(v.type == SettingType.TRUE && v.boolean);
    v.strArray = ["a", "b"];
    assert(v.type == SettingType.ARRAY && v.strArray == ["a", "b"]);
    v.strMap = ["k": "x"];
    assert(v.type == SettingType.OBJECT && v.strMap == ["k": "x"]);
    v.str = "back";
    assert(v.type == SettingType.STRING && v.length == 0 && v.str == "back");
    // large output: the buffer grows past 8 KB (#928)
    Setting big = new Setting();
    foreach (i; 0 .. 2000)
        big.setString(i, "value number " ~ i.to!string);
    foreach (pretty; [false, true]) {
        string json = big.toJSON(pretty);
        assert(json.length > 30_000);
        Setting big2 = new Setting();
        big2.parseJSON(json);
        assert(big2.length == 2000 && big2[1999].str == "value number 1999");
    }
    // SDL (the dub.sdl subset: quoted values, attributes, blocks)
    Setting sdl = new Setting();
    sdl.parseSDL("name \"dlangui\"\r\ndependency \"arsd\" version=\"~>12.1\"\nconfiguration \"default\" {\n  targetType \"library\"\n}\n");
    assert(sdl["name"].str == "dlangui");
    assert(sdl.objectByPath("dependencies/arsd/version").str == "~>12.1");
    assert(sdl["configurations"][0]["targetType"].str == "library");
}

// comments and line continuations: at the end of the text, and right before the next character (#1419)
@safe unittest {
    import std.algorithm : canFind;
    static string parse(string json) {
        auto s = new Setting();
        s.parseJSON(json);
        return s.toJSON(false);
    }
    static string errorOf(string json) {
        try {
            parse(json);
        } catch (Exception e)
            return e.msg;
        return null;
    }
    // a comment ends the text where a value is expected: an error (it crashed with a range error)
    foreach (json; [`{"a": 1 //`, `{"a": 1 // x`, `[1, #`, "#", "//", "--", "/* x */", "{\"a\": \\\n"])
        assert(errorOf(json).canFind("at end of file"), json);
    // a comment that isn't closed is an error at its start
    foreach (json; [`{"a": 1, /* x`, `{"a": 1 /* x *`, `{"a":1,/*"b":2}`, `[ 23,   /*`, `[ 23,   /*/`])
        assert(errorOf(json).canFind("comment is not closed"), json);
    assert(errorOf("{\n  /* x").canFind("(2:3)") && errorOf("/*").canFind("comment is not closed"));
    foreach (json; [`{"a":1} // x`, `{"a":1}//`, `{"a":1} /* x */`, `{"a":1}/* x */`, `{"a":1} #`])
        assert(parse(json) == `{"a":1}`, json);
    // the character after the comment was skipped
    assert(parse(`/* c */{"a":1}`) == `{"a":1}` && parse(`{/**/"a"/**/:/**/12/**/}`) == `{"a":12}`);
    assert(parse(`[/*/ 1 */23]`) == parse("[23]") && parse("[\\\n23]") == parse("[23]"));
    // SDL: a line end after the comment, a value after the line continuation
    auto s = new Setting();
    s.parseSDL("a \"1\" /* c */\nb \\\n\"2\"\nc \"3\" // end");
    assert(s.getString("a") == "1" && s.getString("b") == "2" && s.getString("c") == "3");
}

// parse error positions; integers too big for long/ulong, many digits, big exponents (#929)
@safe unittest {
    static string errorOf(string json) {
        try
            (new Setting()).parseJSON(json);
        catch (Exception e)
            return e.msg;
        return null;
    }
    import std.algorithm : canFind;
    // line and column (the column was always 1, CR LF counted as two lines); column in characters
    assert(errorOf("{\n  \"a\": 1,\n  \"b\" 2\n}").canFind("(3:7)"));
    assert(errorOf("{\r\n  \"a\": 1,\r\n  \"b\" 2\r\n}").canFind("(3:7)"));
    assert(errorOf("{\"äöü\": tru}").canFind("(1:9)"));
    assert(errorOf("{\"a\" 1}").canFind("(1:6)"));
    // integers: too big for ulong, or below long.min: FLOAT (it wrapped around); the limits stay integers
    Setting s = new Setting();
    s.parseJSON(`{"big": 99999999999999999999, "neg": -9223372036854775809, "min": -9223372036854775808,
        "max": 18446744073709551615, "frac": 0.12345678901234567890123, "exp": 1.5e-300, "e": 2E3}`);
    assert(s["big"].type == SettingType.FLOAT && s["big"].floating == 1e20);
    assert(s["neg"].type == SettingType.FLOAT && s["neg"].floating == -9223372036854775809.0);
    assert(s["min"].type == SettingType.INTEGER && s["min"].integer == long.min);
    assert(s["max"].type == SettingType.UINTEGER && s["max"].uinteger == ulong.max);
    // (the last bit of to!double depends on the platform's real: compare with a tolerance)
    import std.math : isClose;
    assert(isClose(s["frac"].floating, 0.12345678901234567890123, 1e-15)); // digits after the period overflowed
    assert(isClose(s["exp"].floating, 1.5e-300, 1e-15) && s["e"].floating == 2000);
    // out of the double range: an error (one compiler's to!double throws, another returns infinity)
    assert(errorOf(`{"a": 1e400}`).canFind("number out of range"));
}

// text after the end of the value: an error (#1420)
@safe unittest {
    import std.algorithm : canFind;
    static string errorOf(string text, bool sdl = false) {
        auto s = new Setting();
        try {
            if (sdl)
                s.parseSDL(text);
            else
                s.parseJSON(text);
        } catch (Exception e)
            return e.msg;
        return null;
    }
    foreach (json; [`{"a": {"x": 1}}, "b": {"y": 2}}`, `{"a": 1}}`, `{"a": 1} {"b": 2}`, "[1] 2", `"a" "b"`, "1 2", "null x",
            "{}\0"])
        assert(errorOf(json).canFind("unexpected text after the end of the value"), json);
    foreach (json; ["{\"a\": 1}\r\n\t ", "{} // c\n", "{} /* c */ \n# c\n", "[1]", " 1 ", "null"])
        assert(errorOf(json) is null, json);
    assert(errorOf("a \"1\"\n\0b \"2\"\n", true).canFind("unexpected text after the end of the value"));
    assert(errorOf("a \"1\"\n} b \"2\"\n", true).canFind("unexpected }"));
    assert(errorOf("a \"1\"\nb {\n c \"2\"\n}\n// c\n", true) is null);
}

// an empty object has no map: iterating it finds nothing (#1446)
unittest {
    auto parsed = new Setting();
    parsed.parseJSON(`{"empty": {}}`);
    auto cleared = new Setting();
    cleared.clear(SettingType.OBJECT);
    auto created = new Setting();
    Setting[] empties = [parsed["empty"], cleared, created.objectByPath("a.b", true)];
    foreach (e; empties) {
        assert(e && e.isObject && e.length == 0);
        size_t count;
        foreach (ref Setting v; e)
            count++;
        foreach (string key, ref Setting v; e)
            count++;
        foreach_reverse (ref Setting v; e)
            count++;
        assert(count == 0);
        assert(e.map.length == 0 && e.intMap.length == 0);
    }
    // after its first item it is iterated as before
    cleared["x"] = new Setting(1L);
    size_t count;
    foreach (string key, ref Setting v; cleared)
        count += key == "x" && v.integer == 1;
    assert(count == 1 && cleared.intMap == ["x": 1]);
}

// SettingsFile: save and load through a file
unittest {
    import std.file : tempDir, remove, exists;
    import std.path : buildPath;
    string fn = buildPath(tempDir, "dlangui_settings_unittest.json");
    scope(exit) if (exists(fn)) remove(fn);
    auto f = new SettingsFile(fn);
    f.setting.setString("name", "test");
    f.setting.setInteger("count", 3);
    assert(f.save());
    auto g = new SettingsFile(fn);
    assert(g.load() && g.loaded);
    assert(g.setting.getString("name") == "test" && g.setting.getInteger("count") == 3);
    assert(!(new SettingsFile(fn ~ ".does-not-exist")).load());
}

// SettingsFile: save() returns false if an existing file can't be written (#1418)
unittest {
    import std.file : tempDir, remove, write, readText, getAttributes, setAttributes;
    import std.path : buildPath;
    import std.process : thisProcessID;
    version (Posix) {
        import core.sys.posix.unistd : geteuid;
        if (geteuid() == 0)
            return; // root can write to a read-only file
    }
    string fn = buildPath(tempDir, "dlangui_settings_readonly_unittest" ~ to!string(thisProcessID) ~ ".json");
    write(fn, `{"a": 1}`);
    immutable uint attributes = getAttributes(fn);
    scope(exit) {
        setAttributes(fn, attributes);
        remove(fn);
    }
    version (Windows)
        setAttributes(fn, attributes | 1); // FILE_ATTRIBUTE_READONLY
    else
        setAttributes(fn, attributes & ~0x92); // octal 222
    auto f = new SettingsFile(fn);
    f.setting.setInteger("a", 2);
    assert(f.loaded && !f.save() && readText(fn) == `{"a": 1}`);
    setAttributes(fn, attributes);
    assert(f.save() && (new SettingsFile(fn)).setting.getInteger("a") == 2);
}

// SettingsFile: a write that fails part way leaves the old file, and no temporary file (#1442)
unittest {
    import std.file : tempDir, mkdirRecurse, rmdirRecurse, exists, readText, dirEntries, SpanMode;
    import std.path : buildPath;
    import std.process : thisProcessID;
    import std.array : array;
    import dlangui.core.files : safeWriteTestHook;
    string dir = buildPath(tempDir, "dlangui_settings_safe_unittest" ~ to!string(thisProcessID));
    mkdirRecurse(dir);
    scope(exit) rmdirRecurse(dir);
    string fn = buildPath(dir, "settings.json");
    auto f = new SettingsFile(fn);
    f.setting.setInteger("a", 1);
    assert(f.save());
    immutable string saved = readText(fn);
    f.setting.setInteger("a", 2);
    safeWriteTestHook = (string tmp) { throw new Exception("simulated cut-off write"); };
    scope(exit) safeWriteTestHook = null;
    assert(!f.save());
    safeWriteTestHook = null;
    assert(readText(fn) == saved && (new SettingsFile(fn)).setting.getInteger("a") == 1);
    assert(dirEntries(dir, SpanMode.shallow).array.length == 1);
    assert(f.save() && (new SettingsFile(fn)).setting.getInteger("a") == 2);
}

// SettingsFile: a file that can't be loaded is copied to a backup before save() replaces it (#1414)
unittest {
    import std.file : tempDir, mkdirRecurse, rmdirRecurse, exists, write, readText, dirEntries, SpanMode;
    import std.path : buildPath;
    import std.process : thisProcessID;
    import std.range : walkLength;
    string dir = buildPath(tempDir, "dlangui_settings_backup_unittest" ~ to!string(thisProcessID));
    mkdirRecurse(dir);
    scope(exit) rmdirRecurse(dir);
    size_t files() { return dirEntries(dir, SpanMode.shallow).walkLength; }
    string fn = buildPath(dir, "test.json");
    SettingsFile failed(string content) { // loads a file with a broken content
        write(fn, content);
        auto f = new SettingsFile(fn);
        assert(!f.loaded);
        f.setting.parseJSON(`{"name": "default"}`);
        return f;
    }

    // the first save backs up, later ones don't
    auto f = failed(`{"name": "first"`);
    assert(files == 1); // loading alone makes no copy
    assert(f.save());
    assert(readText(fn ~ ".bak") == `{"name": "first"` && files == 2);
    assert(f.save() && files == 2);
    auto g = new SettingsFile(fn);
    assert(g.loaded && g.setting.getString("name") == "default");
    assert(g.save() && files == 2); // a loaded file needs no backup

    // an older backup is kept; a file that was already backed up isn't copied again
    assert(failed(`{"name": "second"`).save());
    assert(readText(fn ~ ".bak") == `{"name": "first"` && readText(fn ~ ".bak1") == `{"name": "second"`);
    assert(failed(`{"name": "first"`).save() && files == 3);
    assert(failed(`{"name": "second"`).save() && files == 3);

    // no backup: the user repaired the file and it was loaded again; saved to another file; an empty file
    f = failed(`{"name": "third"`);
    write(fn, `{"name": "third"}`);
    assert(f.load() && f.save() && files == 3);
    f = failed(`{"name": "fourth"`);
    string other = buildPath(dir, "other.json");
    assert(f.save(other) && files == 4 && readText(fn) == `{"name": "fourth"`);
    assert(f.save(fn) && files == 5 && readText(fn ~ ".bak2") == `{"name": "fourth"`); // back to the broken file
    assert(failed("").save() && files == 5);

    // an older backup that can't be read is kept
    version (Posix) {
        import std.file : getAttributes, setAttributes;
        import std.conv : octal;
        fn = buildPath(dir, "unreadable.json");
        write(fn ~ ".bak", "x");
        setAttributes(fn ~ ".bak", 0);
        assert(failed(`{"name": "fifth"`).save() && readText(fn ~ ".bak1") == `{"name": "fifth"`);
        assert((getAttributes(fn ~ ".bak") & octal!777) == 0);
    }

    // a file that can't be copied (here: the name of the backup is too long) isn't replaced
    version (Posix) {
        import std.array : replicate;
        fn = buildPath(dir, "x".replicate(250) ~ ".json"); // 255 bytes, the limit
        f = failed(`{"name": "long"`);
        assert(!f.save() && readText(fn) == `{"name": "long"`);
        write(fn, `{"name": "long"}`);
        assert(f.load() && f.save()); // such a file can be saved
        // the backup has the file's permissions, e.g. only the owner can read it
        foreach (i, mode; [octal!600, octal!640]) {
            fn = buildPath(dir, "private" ~ to!string(i) ~ ".json");
            f = failed(`{"password": "x"`);
            setAttributes(fn, mode);
            assert(f.save() && (getAttributes(fn ~ ".bak") & octal!777) == mode);
        }
    }
}

// SettingsFile: a UTF-8 byte order mark at the start of a JSON or SDL file is skipped; elsewhere it is kept (#1397)
unittest {
    import std.file : tempDir, remove, exists, write;
    import std.path : buildPath;
    string fn = buildPath(tempDir, "dlangui_settings_bom_unittest.json");
    string sdl = buildPath(tempDir, "dlangui_settings_bom_unittest.sdl");
    scope(exit) foreach (name; [fn, sdl]) if (exists(name)) remove(name);
    write(fn, "\uFEFF{\"a\": 1, \"b\": \"\uFEFFx\"}");
    auto f = new SettingsFile(fn);
    assert(f.load() && f.loaded);
    assert(f.setting.getInteger("a") == 1 && f.setting.getString("b") == "\uFEFFx");
    write(sdl, "\uFEFFname \"test\"\n");
    auto g = new SettingsFile(sdl);
    assert(g.load() && g.setting.getString("name") == "test");
    write(fn, "\uFEFF\uFEFF{\"a\": 1}"); // only one mark is skipped: a second one is a parse error, as before
    assert(!(new SettingsFile(fn)).load());
}

// SettingsFile: UTF-16 and UTF-32 files with a byte order mark (#1415)
unittest {
    import std.file : tempDir, remove, exists, write, readText;
    import std.path : buildPath;
    import std.process : thisProcessID;
    import std.utf : toUTF16, toUTF32;
    string fn = buildPath(tempDir, "dlangui_settings_utf_unittest" ~ to!string(thisProcessID) ~ ".json");
    scope(exit) if (exists(fn)) remove(fn);
    static ubyte[] bytes(C)(const(C)[] text, bool bigEndian) {
        ubyte[] res;
        foreach (ch; text)
            foreach (k; 0 .. C.sizeof)
                res ~= cast(ubyte)(uint(ch) >> (8 * (bigEndian ? C.sizeof - 1 - k : k)));
        return res;
    }
    // 2-, 3- and 4-byte UTF-8 characters (the last one is a surrogate pair in UTF-16), and a mark inside the value
    immutable string value = "\u00C4\u20AC\U0001F600\uFEFFx";
    immutable string text = "\uFEFF{\r\n\"a\": \"" ~ value ~ "\"}\r\n";
    foreach (bigEndian; [false, true]) {
        foreach (data; [bytes(toUTF16(text), bigEndian), bytes(toUTF32(text), bigEndian)]) {
            write(fn, data);
            auto f = new SettingsFile(fn);
            assert(f.loaded && f.setting.getString("a") == value);
            // saved as UTF-8 without a mark
            assert(f.save() && readText(fn)[0] == '{');
            assert((new SettingsFile(fn)).setting.getString("a") == value);
        }
    }
    // invalid text is an error, not loaded with replacement characters: an incomplete character at the end, a lone
    // surrogate, a code point out of range, UTF-8
    foreach (bad; [bytes("\uFEFF{\"a\": 1}"w, false) ~ ubyte(0x20), bytes("\uFEFF{\"a\": 1}"d, true)[0 .. $ - 1],
            bytes("\uFEFF{\"a\": \""w, false) ~ cast(ubyte[])[0x3D, 0xD8] ~ bytes("\"}"w, false),
            bytes("\uFEFF{\"a\": \""d, false) ~ cast(ubyte[])[0, 0, 0x11, 0] ~ bytes("\"}"d, false),
            bytes("{\"a\": \"", false) ~ ubyte(0xC4) ~ bytes("\"}", false)]) {
        write(fn, bad);
        assert(!(new SettingsFile(fn)).loaded);
    }
}

// floating point numbers: toJSON() writes only what can be loaded (#1421)
@safe unittest {
    import std.math : isClose;
    auto s = new Setting();
    immutable double[] values = [1e30, 1.5e6, -2.5e10, 1e-7, 0.5, -1e300];
    foreach (value; values) {
        s.setFloating("f", value);
        auto loaded = new Setting();
        loaded.parseJSON(s.toJSON());
        assert(loaded["f"].type == SettingType.FLOAT && isClose(loaded["f"].floating, value, 1e-5), s.toJSON());
    }
    s.parseJSON(`{"a": 1e+3, "b": 2.5E+2, "c": 25e-1}`);
    assert(s["a"].floating == 1000 && s["b"].floating == 250 && s["c"].floating == 2.5);
    foreach (bad; ["1e+", "1e+-1", "1e-+1", "1e++1", "1+1e1", "+1"]) {
        bool failed;
        try {
            (new Setting()).parseJSON(`{"a": ` ~ bad ~ `}`);
        } catch (Exception e)
            failed = true;
        assert(failed, bad);
    }
    // no number: null
    foreach (value; [double.nan, -double.nan, double.infinity, -double.infinity]) {
        s = new Setting();
        s.setFloating("f", value);
        assert(s.toJSON(false) == `{"f":null}`);
        auto loaded = new Setting();
        loaded.parseJSON(s.toJSON());
        assert(loaded.getFloating("f", 1.5) == 1.5);
    }
}

// floating point numbers: toJSON() writes enough digits to load the same number (#1426)
@safe unittest {
    import std.math : isClose;
    static string saved(double v) {
        auto s = new Setting();
        s.floating = v;
        return s.toJSON(false);
    }
    static double loaded(string text) {
        auto s = new Setting();
        s.parseJSON(text);
        assert(s.type == SettingType.FLOAT, text);
        return s.floating;
    }
    // as many digits as needed
    assert(saved(0.8) == "0.8" && saved(0.3) == "0.3" && saved(-2.5) == "-2.5");
    assert(saved(100000.5) == "100000.5" && saved(1e30) == "1e+30");
    // whole numbers load as FLOAT
    assert(saved(0) == "0.0" && saved(1) == "1.0" && saved(-1234567) == "-1234567.0");
    assert(saved(0.1234567890123) == "0.1234567890123" && saved(1e-7) == "1e-07");
    // numbers of up to 15 digits are read exactly
    foreach (value; [0.0, 0.1, 0.2, 0.3, 0.6, 0.7, 0.8, 1.2, -0.3, -2.5, 100000.5, 1234567.0, 1e22, 1.5e6, 1e-7,
            0.1234567890123, 123456789.012345, -999999999999999.0]) {
        assert(loaded(saved(value)) == value, saved(value));
    }
    assert(loaded("0.3") == 0.3 && loaded("3e-1") == 0.3 && loaded("-30E-2") == -0.3 && loaded("0.03e+1") == 0.3);
    // more digits: the last one may be wrong if real is no wider than double
    foreach (value; [1.0 / 3, 0.30000000000000004, 9007199254740993.0, 123456789012345678.0, 1e23, 1.2345678901234567e-30,
            -1e300, 1e-300, double.min_normal]) {
        immutable v = loaded(saved(value));
        assert(isClose(v, value, 1e-14), saved(value));
        static if (real.mant_dig > double.mant_dig)
            assert(v == value, saved(value));
    }
    // rounding the largest number can make it too big: what is saved must load
    assert(isClose(loaded(saved(double.max)), double.max, 1e-5) && isClose(loaded(saved(-double.max)), -double.max, 1e-5));
    // out of range
    foreach (bad; ["1e400", "-1e+400", "1e99999999999"]) {
        bool failed;
        try
            loaded(bad);
        catch (Exception e)
            failed = true;
        assert(failed, bad);
    }
}
