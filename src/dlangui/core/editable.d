// Written in the D programming language.

/**
This module contains implementation of editable text content.


Synopsis:

----
import dlangui.core.editable;

----

Copyright: Vadim Lopatin, 2014
License:   Boost License 1.0
Authors:   Vadim Lopatin, coolreader.org@gmail.com
*/
module dlangui.core.editable;

import dlangui.core.logger;
import dlangui.core.signals;
import dlangui.core.collections;
import dlangui.core.linestream;
import dlangui.core.streams;
public import dlangui.core.filewatch : FileState, FileChangeKind;
static import std.stdio;
import std.algorithm;
import std.conv : to;
static import std.uni;

// uncomment FileFormats debug symbol to dump file formats for loaded/saved files.
//debug = FileFormats;

immutable dchar EOL = '\n';

const ubyte TOKEN_CATEGORY_SHIFT =   4;
const ubyte TOKEN_CATEGORY_MASK =    0xF0; // token category 0..15
const ubyte TOKEN_SUBCATEGORY_MASK = 0x0F; // token subcategory 0..15
const ubyte TOKEN_UNKNOWN = 0;

/*
Bit mask:
7654 3210
cccc ssss
|    |
|    \ ssss = token subcategory
|
\ cccc = token category

*/
/// token category for syntax highlight
enum TokenCategory : ubyte {
    WhiteSpace = (0 << TOKEN_CATEGORY_SHIFT),
    WhiteSpace_Space = (0 << TOKEN_CATEGORY_SHIFT) | 1,
    WhiteSpace_Tab = (0 << TOKEN_CATEGORY_SHIFT) | 2,

    Comment = (1 << TOKEN_CATEGORY_SHIFT),
    Comment_SingleLine = (1 << TOKEN_CATEGORY_SHIFT) | 1,   // single line comment
    Comment_SingleLineDoc = (1 << TOKEN_CATEGORY_SHIFT) | 2,// documentation in single line comment
    Comment_MultyLine = (1 << TOKEN_CATEGORY_SHIFT) | 3,    // multiline coment
    Comment_MultyLineDoc = (1 << TOKEN_CATEGORY_SHIFT) | 4, // documentation in multiline comment
    Comment_Documentation = (1 << TOKEN_CATEGORY_SHIFT) | 5,// documentation comment

    Identifier = (2 << TOKEN_CATEGORY_SHIFT), // identifier (exact subcategory is unknown)
    Identifier_Class = (2 << TOKEN_CATEGORY_SHIFT) | 1, // class name
    Identifier_Struct = (2 << TOKEN_CATEGORY_SHIFT) | 2, // struct name
    Identifier_Local = (2 << TOKEN_CATEGORY_SHIFT) | 3, // local variable
    Identifier_Member = (2 << TOKEN_CATEGORY_SHIFT) | 4, // struct or class member
    Identifier_Deprecated = (2 << TOKEN_CATEGORY_SHIFT) | 15, // usage of this identifier is deprecated
    /// string literal
    String = (3 << TOKEN_CATEGORY_SHIFT),
    /// character literal
    Character = (4 << TOKEN_CATEGORY_SHIFT),
    /// integer literal
    Integer = (5 << TOKEN_CATEGORY_SHIFT),
    /// floating point number literal
    Float = (6 << TOKEN_CATEGORY_SHIFT),
    /// keyword
    Keyword = (7 << TOKEN_CATEGORY_SHIFT),
    /// operator
    Op = (8 << TOKEN_CATEGORY_SHIFT),
    // add more here
    //....
    /// error - unparsed character sequence
    Error = (15 << TOKEN_CATEGORY_SHIFT),
    /// invalid token - generic
    Error_InvalidToken = (15 << TOKEN_CATEGORY_SHIFT) | 1,
    /// invalid number token - error occured while parsing number
    Error_InvalidNumber = (15 << TOKEN_CATEGORY_SHIFT) | 2,
    /// invalid string token - error occured while parsing string
    Error_InvalidString = (15 << TOKEN_CATEGORY_SHIFT) | 3,
    /// invalid identifier token - error occured while parsing identifier
    Error_InvalidIdentifier = (15 << TOKEN_CATEGORY_SHIFT) | 4,
    /// invalid comment token - error occured while parsing comment
    Error_InvalidComment = (15 << TOKEN_CATEGORY_SHIFT) | 7,
    /// invalid comment token - error occured while parsing comment
    Error_InvalidOp = (15 << TOKEN_CATEGORY_SHIFT) | 8,
}

/// extracts token category, clearing subcategory
ubyte tokenCategory(ubyte t) @safe pure nothrow @nogc {
    return t & 0xF0;
}

/// split dstring by delimiters
dstring[] splitDString(dstring source, dchar delimiter = EOL) @safe pure nothrow {
    int start = 0;
    dstring[] res;
    for (int i = 0; i <= source.length; i++) {
        if (i == source.length || source[i] == delimiter) {
            if (i >= start) {
                dchar prevchar = i > 1 && i > start + 1 ? source[i - 1] : 0;
                int end = i;
                if (delimiter == EOL && prevchar == '\r') // windows CR/LF
                    end--;
                dstring line = i > start ? source[start .. end].idup : ""d;
                res ~= line;
            }
            start = i + 1;
        }
    }
    return res;
}

version (Windows) {
    immutable dstring SYSTEM_DEFAULT_EOL = "\r\n";
} else {
    immutable dstring SYSTEM_DEFAULT_EOL = "\n";
}

/// concat strings from array using delimiter
dstring concatDStrings(dstring[] lines, dstring delimiter = SYSTEM_DEFAULT_EOL) @safe pure nothrow {
    dchar[] buf;
    foreach(i, line; lines) {
        if(i > 0)
            buf ~= delimiter;
        buf ~= line;
    }
    return (() @trusted => cast(dstring)buf)(); // buf is a new array, not referenced elsewhere
}

/// replace end of lines with spaces
dstring replaceEolsWithSpaces(dstring source) @safe pure nothrow {
    dchar[] buf;
    dchar lastch;
    foreach(ch; source) {
        if (ch == '\r') {
            buf ~= ' ';
        } else if (ch == '\n') {
            if (lastch != '\r')
                buf ~= ' ';
        } else {
            buf ~= ch;
        }
        lastch = ch;
    }
    return (() @trusted => cast(dstring)buf)(); // buf is a new array, not referenced elsewhere
}

/// text content position
struct TextPosition {
    /// line number, zero based
    int line;
    /// character position in line (0 == before first character)
    int pos;
@safe:
    /// compares two positions
    int opCmp(ref const TextPosition v) const pure nothrow @nogc {
        if (line < v.line)
            return -1;
        if (line > v.line)
            return 1;
        if (pos < v.pos)
            return -1;
        if (pos > v.pos)
            return 1;
        return 0;
    }
    bool opEquals(ref inout TextPosition v) inout pure nothrow @nogc {
        return line == v.line && pos == v.pos;
    }
    /// hash consistent with opEquals
    size_t toHash() const @safe pure nothrow {
        return hashOf(pos, hashOf(line));
    }
    @property string toString() const {
        return to!string(line) ~ ":" ~ to!string(pos);
    }
    /// adds deltaPos to position and returns result
    TextPosition offset(int deltaPos) const pure nothrow @nogc {
        return TextPosition(line, pos + deltaPos);
    }
}

/// text content range
struct TextRange {
    TextPosition start;
    TextPosition end;
@safe:
    bool intersects(const ref TextRange v) const pure nothrow @nogc {
        if (start >= v.end)
            return false;
        if (end <= v.start)
            return false;
        return true;
    }
    /// returns true if position is inside this range
    bool isInside(TextPosition p) const pure nothrow @nogc {
        return start <= p && end > p;
    }
    /// returns true if position is inside this range or right after this range
    bool isInsideOrNext(TextPosition p) const pure nothrow @nogc {
        return start <= p && end >= p;
    }
    /// returns true if range is empty
    @property bool empty() const pure nothrow @nogc {
        return end <= start;
    }
    /// returns true if start and end located at the same line
    @property bool singleLine() const pure nothrow @nogc {
        return end.line == start.line;
    }
    /// returns count of lines in range
    @property int lines() const pure nothrow @nogc {
        return end.line - start.line + 1;
    }
    @property string toString() const {
        return "[" ~ start.toString ~ ":" ~ end.toString ~ "]";
    }
}

/// action performed with editable contents
enum EditAction {
    /// insert content into specified position (range.start)
    //Insert,
    /// delete content in range
    //Delete,
    /// replace range content with new content
    Replace,

    /// replace whole content
    ReplaceContent,
    /// saved content
    SaveContent,
    /// replaced with the file's content on disk (`EditableContent.reload()`, #1279): an undoable edit like Replace,
    /// after which the content is saved; editors keep the caret where it was, clamped to the new text
    Reload,
    /// converted the line endings of the file (`EditableContent.convertLineEndings()`, #1508): an undoable edit that
    /// doesn't change the text itself; its ranges are empty
    ConvertLineEndings,
}

/// values for editable line state
enum EditStateMark : ubyte {
    /// content is unchanged - e.g. after loading from file
    unchanged,
    /// content is changed and not yet saved
    changed,
    /// content is changed, but already saved to file
    saved,
}

/// a line icon an edit, undo or redo removed with its line (#1388), or moved with the end of its line onto the line
/// that text joined (#1390), for the undo or redo that puts it back
private struct RemovedLineIcon {
    LineIcon icon;
    /// its line before the change
    int line;
    /// `LineIcons.clearCount()` of its type then: it isn't put back after the application cleared the type
    uint clearCount;
    /// the line it was moved to, -1 if it was removed
    int joinedLine = -1;
}

/// the line endings of a whole text (#1508)
private struct LineEndingState {
    LineEnding kind;
    /// one per line if `kind` is `MIXED`, else empty
    LineEnding[] lines;
}

/// edit operation details for EditableContent
class EditOperation {
    protected EditAction _action;
    /// action performed
    @property EditAction action() { return _action; }
    protected TextRange _range;

    /// source range to replace with new content
    @property ref TextRange range() { return _range; }
    protected TextRange _newRange;

    /// new range after operation applied
    @property ref TextRange newRange() { return _newRange; }
    @property void newRange(TextRange range) { _newRange = range; }

    /// new content for range (if required for this action)
    protected dstring[] _content;
    @property ref dstring[] content() { return _content; }

    /// line edit marks for old range
    protected EditStateMark[] _oldEditMarks;
    @property ref EditStateMark[] oldEditMarks() { return _oldEditMarks; }
    @property void oldEditMarks(EditStateMark[] marks) { _oldEditMarks = marks; }

    /// old content for range
    protected dstring[] _oldContent;
    @property ref dstring[] oldContent() { return _oldContent; }
    @property void oldContent(dstring[] content) { _oldContent = content; }

    /// line icons (breakpoints, bookmarks) the operation (an edit or a redo) removed with their lines, or moved onto
    /// a joined line: undoing it puts them back (#1388, #1390)
    private RemovedLineIcon[] _removedLineIcons;
    /// line icons undoing the operation removed (on lines it had inserted) or moved onto a joined line: redoing it
    /// puts them back (#1388, #1390)
    private RemovedLineIcon[] _removedByUndoLineIcons;

    /// the line endings between the lines of the old range, if the text had mixed ones (#1508)
    private LineEnding[] _oldLineEndings;
    /// the line endings of the whole text before and after a reload or a conversion (`_changesLineEndings`)
    private LineEndingState _lineEndingsBefore;
    private LineEndingState _lineEndingsAfter; /// ditto
    private bool _changesLineEndings; /// ditto

    this(EditAction action) {
        _action = action;
    }
    this(EditAction action, TextPosition pos, dstring text) {
        this(action, TextRange(pos, pos), text);
    }
    this(EditAction action, TextRange range, dstring text) {
        _action = action;
        _range = range;
        _content.length = 1;
        _content[0] = text.dup;
    }
    this(EditAction action, TextRange range, dstring[] text) {
        _action = action;
        _range = range;
        _content.length = text.length;
        foreach(i; 0 .. text.length)
            _content[i] = text[i].dup;
        //_content = text;
    }
    /// try to merge two operations (simple entering of characters in the same line), return true if succeded
    bool merge(EditOperation op) {
        if (_action != EditAction.Replace || op._action != EditAction.Replace) // e.g. a reload is a step of its own
            return false;
        if (_range.start.line != op._range.start.line) // both ops whould be on the same line
            return false;
        if (_content.length != 1 || op._content.length != 1) // both ops should operate the same line
            return false;
        // appending of single character
        if (_range.empty && op._range.empty && op._content[0].length == 1 && _newRange.end.pos == op._range.start.pos) {
            _content[0] ~= op._content[0];
            _newRange.end.pos++;
            return true;
        }
        // removing single character (both removed texts within one line: a line break isn't a character here, #954)
        if (_newRange.empty && op._newRange.empty && _oldContent.length == 1 && op._oldContent.length == 1
                && op._oldContent[0].length == 1) {
            if (_newRange.end.pos == op.range.end.pos) {
                // removed char before
                _range.start.pos--;
                _newRange.start.pos--;
                _newRange.end.pos--;
                _oldContent[0] = (op._oldContent[0].dup ~ _oldContent[0].dup).dup;
                return true;
            } else if (_newRange.end.pos == op._range.start.pos) {
                // removed char after
                _range.end.pos++;
                _oldContent[0] = (_oldContent[0].dup ~ op._oldContent[0].dup).dup;
                return true;
            }
        }
        return false;
    }

    //void saved() {
    //    for (int i = 0; i < _oldEditMarks.length; i++) {
    //        if (_oldEditMarks[i] == EditStateMark.changed)
    //            _oldEditMarks[i] = EditStateMark.saved;
    //    }
    //}
    void modified(bool all = true) {
        foreach(i; 0 .. _oldEditMarks.length) {
            if (all || _oldEditMarks[i] == EditStateMark.saved)
                _oldEditMarks[i] = EditStateMark.changed;
        }
    }

    /// return true if it's insert new line operation
    @property bool isInsertNewLine() {
        return content.length == 2 && content[0].length == 0 && content[1].length == 0;
    }

    /// if new content is single char, return it, otherwise return 0
    @property dchar singleChar() {
        return content.length == 1 && content[0].length == 1 ? content[0][0] : 0;
    }
}

/// Undo/Redo buffer
class UndoBuffer {
    protected Collection!EditOperation _undoList;
    protected Collection!EditOperation _redoList;

    /// returns true if buffer contains any undo items
    @property bool hasUndo() {
        return !_undoList.empty;
    }

    /// returns true if buffer contains any redo items
    @property bool hasRedo() {
        return !_redoList.empty;
    }

    /// adds undo operation
    void saveForUndo(EditOperation op) {
        _redoList.clear();
        // don't merge into the operation that marks the saved state: modified would stay false (#948)
        if (!_undoList.empty && _undoList.back !is _savedState) {
            if (_undoList.back.merge(op)) {
                //_undoList.back.modified();
                return; // merged - no need to add new operation
            }
        }
        _undoList.pushBack(op);
    }

    /// returns operation to be undone (put it to redo), null if no undo ops available
    EditOperation undo() {
        if (!hasUndo)
            return null; // no undo operations
        EditOperation res = _undoList.popBack();
        _redoList.pushBack(res);
        return res;
    }

    /// returns operation to be redone (put it to undo), null if no undo ops available
    EditOperation redo() {
        if (!hasRedo)
            return null; // no undo operations
        EditOperation res = _redoList.popBack();
        _undoList.pushBack(res);
        return res;
    }

    /// clears both undo and redo buffers
    void clear() {
        _undoList.clear();
        _redoList.clear();
        _savedState = null;
    }

    protected EditOperation _savedState;

    /// current state is saved
    void saved() {
        _savedState = _undoList.peekBack;
        foreach(i; 0 .. _undoList.length) {
            _undoList[i].modified();
        }
        foreach(i; 0 .. _redoList.length) {
            _redoList[i].modified();
        }
    }

    /// returns true if saved state is in redo buffer
    bool savedInRedo() {
        if (!_savedState)
            return false;
        foreach(i; 0 .. _redoList.length) {
            if (_savedState is _redoList[i])
                return true;
        }
        return false;
    }

    /// returns true if content has been changed since last saved() or clear() call
    @property bool modified() {
        return _savedState !is _undoList.peekBack;
    }
}

/// Editable Content change listener
interface EditableContentListener {
    void onContentChange(EditableContent content, EditOperation operation, ref TextRange rangeBefore, ref TextRange rangeAfter, Object source);
}

interface EditableContentMarksChangeListener {
    /// an edit moved or removed line icons; `movedMarks` also has the icons an undo or redo brought back with their
    /// lines (#1388)
    void onMarksChange(EditableContent content, LineIcon[] movedMarks, LineIcon[] removedMarks);
}

/// TokenCategory holder
alias TokenProp = ubyte;
/// TokenCategory string
alias TokenPropString = TokenProp[];

struct LineSpan {
    /// start index of line
    int start;
    /// number of lines it spans
    int len;
    /// the wrapping points
    WrapPoint[] wrapPoints;
    /// the wrapped text
    dstring[] wrappedContent;
    
    enum WrapPointInfo : bool {
        Position,
        Width,
    }
    
    ///Adds up either positions or widths to a wrapLine
    int accumulation(int wrapLine, bool wrapPointInfo) @safe pure nothrow @nogc
    {
        int total;
        for (int i; i < wrapLine; i++)
        {
            if (i < this.wrapPoints.length - 1)
            {
                int curVal;
                curVal = wrapPointInfo ? this.wrapPoints[i].wrapWidth : this.wrapPoints[i].wrapPos;
                total += curVal;
            }
        }
        return total;
    }
}

///Holds info about a word wrapping point
struct WrapPoint {
    ///The relative wrapping position (related to TextPosition.pos)
    int wrapPos;
    ///The associated calculated width of the wrapLine
    int wrapWidth;
}

/// interface for custom syntax highlight, comments toggling, smart indents, and other language dependent features for source code editors
interface SyntaxSupport {

    /// returns editable content
    @property EditableContent content();
    /// set editable content
    @property SyntaxSupport content(EditableContent content);

    /// categorize characters in content by token types
    void updateHighlight(dstring[] lines, TokenPropString[] props, int changeStartLine, int changeEndLine);

    /// return true if toggle line comment is supported for file type
    @property bool supportsToggleLineComment();
    /// return true if can toggle line comments for specified text range
    bool canToggleLineComment(TextRange range);
    /// toggle line comments for specified text range
    void toggleLineComment(TextRange range, Object source);

    /// return true if toggle block comment is supported for file type
    @property bool supportsToggleBlockComment();
    /// return true if can toggle block comments for specified text range
    bool canToggleBlockComment(TextRange range);
    /// toggle block comments for specified text range
    void toggleBlockComment(TextRange range, Object source);

    /// returns paired bracket {} () [] for char at position p, returns paired char position or p if not found or not bracket
    TextPosition findPairedBracket(TextPosition p);

    /// returns true if smart indent is supported
    bool supportsSmartIndents();
    /// apply smart indent after edit operation, if needed
    void applySmartIndent(EditOperation op, Object source);
}

/// measure line text (tabs, spaces, and nonspace positions)
struct TextLineMeasure {
    /// line length
    int len;
    /// first non-space index in line
    int firstNonSpace = -1;
    /// first non-space position according to tab size
    int firstNonSpaceX;
    /// last non-space character index in line
    int lastNonSpace = -1;
    /// last non-space position based on tab size
    int lastNonSpaceX;
    /// true if line has zero length or consists of spaces and tabs only
    @property bool empty() const @safe pure nothrow @nogc { return len == 0 || firstNonSpace < 0; }
}

/// editable plain text (singleline/multiline)
class EditableContent {

    this(bool multiline) {
        _multiline = multiline;
        _lines.length = 1; // initial state: single empty line
        _editMarks.length = 1;
        _tokenProps.length = 1; // as the lines: the syntaxSupport setter updates the token props of all lines (#1333)
        _undoBuffer = new UndoBuffer();
        newRevision();
    }

    @property bool modified() {
        // undo and redo of a reload or a conversion can bring back other line endings than those saved since (#1508)
        return _undoBuffer.modified || _savedLineEndings.kind != _format.lineEnding
            || _savedLineEndings.lines != _lineEndings;
    }

    protected UndoBuffer _undoBuffer;

    protected SyntaxSupport _syntaxSupport;

    @property SyntaxSupport syntaxSupport() {
        return _syntaxSupport;
    }

    @property EditableContent syntaxSupport(SyntaxSupport syntaxSupport) {
        _syntaxSupport = syntaxSupport;
        if (_syntaxSupport)
            _syntaxSupport.content = this;
        updateTokenProps(0, cast(int)_lines.length); // without a syntax support: drops the old token props
        return this;
    }

    @property const(dstring[]) lines() {
        return _lines;
    }

    /// returns true if content has syntax highlight handler set
    @property bool hasSyntaxHighlight() {
        return _syntaxSupport !is null;
    }

    protected bool _readOnly;

    @property bool readOnly() {
        return _readOnly;
    }

    @property void readOnly(bool readOnly) {
        _readOnly = readOnly;
    }

    protected LineIcons _lineIcons;
    @property ref LineIcons lineIcons() { return _lineIcons; }

    protected int _tabSize = 4;
    protected bool _useSpacesForTabs = true;
    /// returns tab size (in number of spaces)
    @property int tabSize() {
        return _tabSize;
    }
    /// sets tab size (in number of spaces)
    @property EditableContent tabSize(int newTabSize) {
        if (newTabSize < 1)
            newTabSize = 1;
        else if (newTabSize > 16)
            newTabSize = 16;
        _tabSize = newTabSize;
        return this;
    }
    /// when true, spaces will be inserted instead of tabs
    @property bool useSpacesForTabs() {
        return _useSpacesForTabs;
    }
    /// set new Tab key behavior flag: when true, spaces will be inserted instead of tabs
    @property EditableContent useSpacesForTabs(bool useSpacesForTabs) {
        _useSpacesForTabs = useSpacesForTabs;
        return this;
    }

    /// true if smart indents are supported
    @property bool supportsSmartIndents() { return _syntaxSupport && _syntaxSupport.supportsSmartIndents; }

    protected bool _smartIndents;
    /// true if smart indents are enabled
    @property bool smartIndents() { return _smartIndents; }
    /// set smart indents enabled flag
    @property EditableContent smartIndents(bool enabled) { _smartIndents = enabled; return this; }

    protected bool _smartIndentsAfterPaste;
    /// true if smart indents are enabled
    @property bool smartIndentsAfterPaste() { return _smartIndentsAfterPaste; }
    /// set smart indents enabled flag
    @property EditableContent smartIndentsAfterPaste(bool enabled) { _smartIndentsAfterPaste = enabled; return this; }

    /// listeners for edit operations
    Signal!EditableContentListener contentChanged;
    /// listeners for mark changes after edit operation
    Signal!EditableContentMarksChangeListener marksChanged;

    protected bool _multiline;
    /// returns true if miltyline content is supported
    @property bool multiline() { return _multiline; }

    /// text content by lines
    protected dstring[] _lines;
    /// token properties by lines - for syntax highlight
    protected TokenPropString[] _tokenProps;

    /// line edit marks
    protected EditStateMark[] _editMarks;
    @property EditStateMark[] editMarks() { return _editMarks; }

    /// returns all lines concatenated delimited by '\n'
    @property dstring text() const {
        if (_lines.length == 0)
            return "";
        if (_lines.length == 1)
            return _lines[0];
        // concat lines
        dchar[] buf;
        foreach(index, item;_lines) {
            if (index)
                buf ~= EOL;
            buf ~= item;
        }
        return cast(dstring)buf;
    }

    /// append one or more lines at end
    void appendLines(dstring[] lines...) {
        TextRange rangeBefore;
        rangeBefore.start = rangeBefore.end = lineEnd(_lines.length ? cast(int)_lines.length - 1 : 0);
        EditOperation op = new EditOperation(EditAction.Replace, rangeBefore, lines);
        performOperation(op, this);
    }

    /// not used by wordBounds() any more, which counts combining marks as parts of words (isWordCharAt, #1168)
    static alias isAlphaForWordSelection = isAlNum;

    /// get word bounds by position
    TextRange wordBounds(TextPosition pos) {
        TextRange res;
        res.start = pos;
        res.end = pos;
        if (pos.line < 0 || pos.line >= _lines.length)
            return res;
        dstring s = line(pos.line);
        int p = pos.pos;
        if (p < 0 || p > s.length || s.length == 0)
            return res;
        // combining marks and ZWNJ/ZWJ are parts of the word they follow (#1168)
        if (isWordCharAt(s, p)) {
            // ok
        } else if (isWordCharAt(s, p - 1)) {
            p--;
        } else if (isWordCharAt(s, p + 1)) {
            p++;
        } else {
            return res;
        }
        int start = p;
        int end = p;
        while (start > 0 && isWordCharAt(s, start - 1))
            start--;
        while (end  + 1 < s.length && isWordCharAt(s, end + 1))
            end++;
        end++;
        res.start.pos = start;
        res.end.pos = end;
        return res;
    }

    /// call listener to say that whole content is replaced e.g. by loading from file; also highlights all lines
    /// (clears and re-computes their token props: the token prop array must have one entry per line; #1340)
    void notifyContentReplaced() {
        clearEditMarks();
        TextRange rangeBefore;
        TextRange rangeAfter;
        // notify about content change
        handleContentChange(new EditOperation(EditAction.ReplaceContent), rangeBefore, rangeAfter, this);
    }

    /// call listener to say that content is saved
    void notifyContentSaved() {
        // mark all changed lines as saved
        foreach(i; 0 .. _editMarks.length) {
            if (_editMarks[i] == EditStateMark.changed)
                _editMarks[i] = EditStateMark.saved;
        }
        TextRange rangeBefore;
        TextRange rangeAfter;
        // notify about content change
        handleContentChange(new EditOperation(EditAction.SaveContent), rangeBefore, rangeAfter, this);
    }

    bool findMatchedBraces(TextPosition p, out TextRange range) {
        if (!_syntaxSupport)
            return false;
        TextPosition p2 = _syntaxSupport.findPairedBracket(p);
        if (p == p2)
            return false;
        if (p < p2) {
            range.start = p;
            range.end = p2;
        } else {
            range.start = p2;
            range.end = p;
        }
        return true;
    }

    protected void updateTokenProps(int startLine, int endLine) {
        clearTokenProps(startLine, endLine);
        if (_syntaxSupport) {
            _syntaxSupport.updateHighlight(_lines, _tokenProps, startLine, endLine);
        }
    }

    protected void markChangedLines(int startLine, int endLine) {
        foreach(i; startLine .. endLine) {
            _editMarks[i] = EditStateMark.changed;
        }
    }

    /// set props arrays size equal to text line sizes, bit fill with unknown token
    protected void clearTokenProps(int startLine, int endLine) {
        foreach(i; startLine .. endLine) {
            if (hasSyntaxHighlight) {
                int len = cast(int)_lines[i].length;
                _tokenProps[i].length = len;
                foreach(j; 0 .. len)
                    _tokenProps[i][j] = TOKEN_UNKNOWN;
            } else {
                _tokenProps[i] = null; // no token props
            }
        }
    }

    void clearEditMarks() {
        _editMarks.length = _lines.length;
        foreach(i; 0 .. _editMarks.length)
            _editMarks[i] = EditStateMark.unchanged;
    }

    /// replace whole text with another content
    @property EditableContent text(dstring newContent) {
        clearUndo();
        _lines.length = 0;
        forgetLineEndings();
        _invalidCharCount = 0;
        _invalidCharPositions = null;
        if (_multiline) {
            _lines = splitDString(newContent);
            _tokenProps.length = _lines.length;
        } else {
            _lines.length = 1;
            _lines[0] = replaceEolsWithSpaces(newContent);
            _tokenProps.length = 1;
        }
        clearEditMarks();
        notifyContentReplaced(); // highlights all lines (once: #1340)
        return this;
    }

    /// clear content
    void clear() {
        newRevision();
        clearUndo();
        _lines.length = 0;
        _tokenProps.length = 0; // per-line arrays follow the lines
        forgetLineEndings();
        clearEditMarks();
        _invalidCharCount = 0;
        _invalidCharPositions = null;
    }

    /// content must have at least one (possibly empty) line, like after `text = ""`
    protected void ensureLineExists() {
        if (_lines.length)
            return;
        _lines.length = 1;
        _tokenProps.length = 1;
        clearTokenProps(0, 1);
        clearEditMarks();
    }


    /// returns line count
    @property int length() { return cast(int)_lines.length; }
    dstring opIndex(int index) {
        return line(index);
    }

    /// returns line text by index, "" if index is out of bounds
    dstring line(int index) {
        return index >= 0 && index < _lines.length ? _lines[index] : ""d;
    }

    /// returns character at position lineIndex, pos
    dchar opIndex(int lineIndex, int pos) {
        dstring s = line(lineIndex);
        if (pos >= 0 && pos < s.length)
            return s[pos];
        return 0;
    }
    /// returns character at position lineIndex, pos
    dchar opIndex(TextPosition p) {
        dstring s = line(p.line);
        if (p.pos >= 0 && p.pos < s.length)
            return s[p.pos];
        return 0;
    }

    /// returns line token properties one item per character (index is 0 based line number)
    TokenPropString lineTokenProps(int index) {
        return index >= 0 && index < _tokenProps.length ? _tokenProps[index] : null;
    }

    /// returns token properties character position
    TokenProp tokenProp(TextPosition p) {
        return p.line >= 0 && p.line < _tokenProps.length && p.pos >= 0 && p.pos < _tokenProps[p.line].length  ? _tokenProps[p.line][p.pos] : 0;
    }

    /// returns position for end of last line; (0, 0) for a content without lines (after `clear()`)
    @property TextPosition endOfFile() {
        if (!_lines.length)
            return TextPosition(0, 0);
        return TextPosition(cast(int)_lines.length - 1, cast(int)_lines[$-1].length);
    }

    /// returns access to line edit mark by line index (0 based)
    ref EditStateMark editMark(int index) {
        assert (index >= 0 && index < _editMarks.length);
        return _editMarks[index];
    }

    /// returns text position for end of line lineIndex
    TextPosition lineEnd(int lineIndex) {
        return TextPosition(lineIndex, lineLength(lineIndex));
    }

    /// returns text position for begin of line lineIndex (if lineIndex > number of lines, returns end of last line)
    TextPosition lineBegin(int lineIndex) {
        if (lineIndex >= _lines.length)
            return lineEnd(lineIndex - 1);
        return TextPosition(lineIndex, 0);
    }

    /// returns previous character position
    TextPosition prevCharPos(TextPosition p) {
        if (p.line < 0)
            return TextPosition(0, 0);
        p.pos--;
        for (;;) {
            if (p.line < 0)
                return TextPosition(0, 0);
            if (p.pos >= 0 && p.pos < lineLength(p.line))
                return p;
            p.line--;
            p.pos = lineLength(p.line) - 1;
        }
    }

    /// returns previous character position
    TextPosition nextCharPos(TextPosition p) {
        TextPosition eof = endOfFile();
        if (p >= eof)
            return eof;
        p.pos++;
        for (;;) {
            if (p >= eof)
                return eof;
            if (p.pos >= 0 && p.pos < lineLength(p.line))
                return p;
            p.line++;
            p.pos = 0;
        }
    }

    /// returns text range for whole line lineIndex
    TextRange lineRange(int lineIndex) {
        return TextRange(TextPosition(lineIndex, 0), lineIndex < cast(int)_lines.length - 1 ? lineBegin(lineIndex + 1) : lineEnd(lineIndex));
    }

    /// find nearest next tab position
    int nextTab(int pos) {
        return (pos + tabSize) / tabSize * tabSize;
    }

    /// to return information about line space positions
    static struct LineWhiteSpace {
        int firstNonSpaceIndex = -1;
        int firstNonSpaceColumn = -1;
        int lastNonSpaceIndex = -1;
        int lastNonSpaceColumn = -1;
        @property bool empty() { return firstNonSpaceColumn < 0; }
    }

    LineWhiteSpace getLineWhiteSpace(int lineIndex) {
        LineWhiteSpace res;
        if (lineIndex < 0 || lineIndex >= _lines.length)
            return res;
        dstring s = _lines[lineIndex];
        int x = 0;
        for (int i = 0; i < s.length; i++) {
            dchar ch = s[i];
            if (ch == '\t') {
                x = (x + _tabSize) / _tabSize * _tabSize;
            } else if (ch == ' ') {
                x++;
            } else {
                if (res.firstNonSpaceIndex < 0) {
                    res.firstNonSpaceIndex = i;
                    res.firstNonSpaceColumn = x;
                }
                res.lastNonSpaceIndex = i;
                res.lastNonSpaceColumn = x;
                x++;
            }
        }
        return res;
    }

    /// returns spaces/tabs for filling from the beginning of line to specified position
    dstring fillSpace(int pos) {
        dchar[] buf;
        int x = 0;
        while (x + tabSize <= pos) {
            if (useSpacesForTabs) {
                foreach(i; 0 .. tabSize)
                    buf ~= ' ';
            } else {
                buf ~= '\t';
            }
            x += tabSize;
        }
        while (x < pos) {
            buf ~= ' ';
            x++;
        }
        return cast(dstring)buf;
    }

    /// measures line non-space start and end positions
    TextLineMeasure measureLine(int lineIndex) {
        TextLineMeasure res;
        if (lineIndex < 0 || lineIndex >= _lines.length) {
            res.firstNonSpaceX = res.lastNonSpaceX = -1; // not an empty line, whose firstNonSpaceX is 0
            return res;
        }
        dstring s = _lines[lineIndex];
        res.len = cast(int)s.length;
        int x = 0;
        for (int i = 0; i < s.length; i++) {
            dchar ch = s[i];
            if (ch == ' ') {
                x++;
            } else if (ch == '\t') {
                x = (x + _tabSize) / _tabSize * _tabSize;
            } else {
                if (res.firstNonSpace < 0) {
                    res.firstNonSpace = i;
                    res.firstNonSpaceX = x;
                }
                res.lastNonSpace = i;
                res.lastNonSpaceX = x;
                x++;
            }
        }
        return res;
    }

    /// return true if line with index lineIndex is empty (has length 0 or consists only of spaces and tabs)
    bool lineIsEmpty(int lineIndex) {
        if (lineIndex < 0 || lineIndex >= _lines.length)
            return true;
        dstring s = _lines[lineIndex];
        foreach(ch; s)
            if (ch != ' ' && ch != '\t')
                return false;
        return true;
    }

    /// corrent range to cover full lines
    TextRange fullLinesRange(TextRange r) {
        r.start.pos = 0;
        if (r.end.pos > 0 || r.start.line == r.end.line)
            r.end = lineBegin(r.end.line + 1);
        return r;
    }

    /// returns position before first non-space character of line, returns 0 position if no non-space chars
    TextPosition firstNonSpace(int lineIndex) {
        dstring s = line(lineIndex);
        for (int i = 0; i < s.length; i++)
            if (s[i] != ' ' && s[i] != '\t')
                return TextPosition(lineIndex, i);
        return TextPosition(lineIndex, 0);
    }

    /// returns position after last non-space character of line, returns 0 position if no non-space chars on line
    TextPosition lastNonSpace(int lineIndex) {
        dstring s = line(lineIndex);
        for (int i = cast(int)s.length - 1; i >= 0; i--)
            if (s[i] != ' ' && s[i] != '\t')
                return TextPosition(lineIndex, i + 1);
        return TextPosition(lineIndex, 0);
    }

    /// returns text position for end of line lineIndex
    int lineLength(int lineIndex) {
        return lineIndex >= 0 && lineIndex < _lines.length ? cast(int)_lines[lineIndex].length : 0;
    }

    /// returns maximum length of line
    int maxLineLength() {
        int m = 0;
        foreach(s; _lines)
            if (m < s.length)
                m = cast(int)s.length;
        return m;
    }

    /// identifies the state of the text: a new value with each change of the text (edits, undo and redo, new
    /// content, clear(); not saving), never the same in two content objects. Positions noted with a value refer to
    /// this text while it stays the same (#1166)
    @property ulong revision() const @safe pure nothrow @nogc { return _revision; }
    private ulong _revision;
    private static ulong _lastRevision; // per thread, as the UI is
    private void newRevision() @safe nothrow @nogc { _revision = ++_lastRevision; }

    void handleContentChange(EditOperation op, ref TextRange rangeBefore, ref TextRange rangeAfter, Object source) {
        immutable undoRedo = _undoRedo; // this change only: not an edit a listener makes
        _undoRedo = UndoRedo.none;
        if (op.action == EditAction.ConvertLineEndings) { // the text, its highlighting and the line icons stay
            if (contentChanged.assigned)
                contentChanged(this, op, rangeBefore, rangeAfter, source);
            return;
        }
        if (op.action != EditAction.SaveContent)
            newRevision();
        // update highlight if necessary: all lines of a new content (load(), the text setter; #1340: only the first
        // line was passed, which a highlighter that uses the range left the rest unhighlighted)
        if (op.action == EditAction.ReplaceContent)
            updateTokenProps(0, cast(int)_lines.length);
        else
            updateTokenProps(rangeAfter.start.line, rangeAfter.end.line + 1);
        LineIcon[] moved;
        LineIcon[] removed;
        LineIcon[] joined;
        // the text after the change on its last line, if any, came from the end line of the range before (#1390)
        bool endTextLeft = rangeAfter.end.line < _lines.length && _lines[rangeAfter.end.line].length > rangeAfter.end.pos;
        bool iconsChanged = _lineIcons.updateLinePositions(rangeBefore, rangeAfter, endTextLeft, moved, removed, joined);
        // the icons removed with their lines, or moved onto a joined line, come back with the undo or redo of the
        // change (#1388, #1390); merged edits are within a line and remove or move none
        auto changedIcons = removedLineIcons(removed, joined, rangeBefore.end.line);
        if (undoRedo == UndoRedo.undo) {
            restoreLineIcons(op._removedLineIcons, moved, iconsChanged);
            op._removedByUndoLineIcons = changedIcons;
        } else {
            if (undoRedo == UndoRedo.redo)
                restoreLineIcons(op._removedByUndoLineIcons, moved, iconsChanged);
            op._removedLineIcons = changedIcons;
        }
        if (iconsChanged && marksChanged.assigned)
            marksChanged(this, moved, removed);
        // call listeners
        if (contentChanged.assigned)
            contentChanged(this, op, rangeBefore, rangeAfter, source);
    }

    /// `removed` (just removed with their lines, their lines still those before the change) and `joined` (moved from
    /// `endLine`, the end line of the change, onto the line its text joined), to keep for an undo or redo (#1388,
    /// #1390)
    private RemovedLineIcon[] removedLineIcons(LineIcon[] removed, LineIcon[] joined, int endLine) {
        RemovedLineIcon[] res;
        foreach (icon; removed)
            res ~= RemovedLineIcon(icon, icon.line, _lineIcons.clearCount(icon.type));
        foreach (icon; joined)
            res ~= RemovedLineIcon(icon, endLine, _lineIcons.clearCount(icon.type), icon.line);
        return res;
    }

    /// puts back line icons a change removed with their lines, at their lines then (#1388): not if the application
    /// cleared their type since, or has them or an icon for the same object in the list (icons set since are on lines
    /// that move with the text, so they can't be on these lines). Icons the change moved onto a joined line go back to
    /// their line if they are still on the joined line (the undo of a join onto the start line leaves them there; other
    /// undos already moved them back; not if the application moved them since) (#1390)
    private void restoreLineIcons(RemovedLineIcon[] icons, ref LineIcon[] moved, ref bool changed) {
        foreach (r; icons) {
            if (_lineIcons.clearCount(r.icon.type) != r.clearCount)
                continue;
            if (r.joinedLine >= 0) {
                if (!_lineIcons.contains(r.icon) || r.icon.line != r.joinedLine)
                    continue;
                _lineIcons.remove(r.icon); // added back below in its place in the list
            } else if (_lineIcons.contains(r.icon)
                    || (r.icon.objectParam && _lineIcons.containsObject(r.icon.objectParam)))
                continue;
            r.icon.line = r.line;
            _lineIcons.add(r.icon);
            moved ~= r.icon;
            changed = true;
        }
    }

    /// return edit marks for specified range
    EditStateMark[] rangeMarks(TextRange range) {
        EditStateMark[] res;
        if (range.empty) {
            res ~= EditStateMark.unchanged;
            return res;
        }
        for (int lineIndex = range.start.line; lineIndex <= range.end.line; lineIndex++) {
            res ~= _editMarks[lineIndex];
        }
        return res;
    }

    /// return text for specified range
    dstring[] rangeText(TextRange range) {
        dstring[] res;
        if (range.empty) {
            res ~= ""d;
            return res;
        }
        for (int lineIndex = range.start.line; lineIndex <= range.end.line; lineIndex++) {
            dstring lineText = line(lineIndex);
            dstring lineFragment = lineText;
            int startchar = (lineIndex == range.start.line) ? range.start.pos : 0;
            int endchar = (lineIndex == range.end.line) ? range.end.pos : cast(int)lineText.length;
            if (endchar > lineText.length)
                endchar = cast(int)lineText.length;
            if (endchar <= startchar)
                lineFragment = ""d;
            else if (startchar != 0 || endchar != lineText.length)
                lineFragment = lineText[startchar .. endchar].dup;
            res ~= lineFragment;
        }
        return res;
    }

    /// when position is out of content bounds, fix it to nearest valid position
    void correctPosition(ref TextPosition position) {
        if (position.line >= length) {
            position.line = length - 1;
            position.pos = lineLength(position.line);
        }
        if (position.line < 0) {
            position.line = 0;
            position.pos = 0;
        }
        int currentLineLength = lineLength(position.line);
        if (position.pos > currentLineLength)
            position.pos = currentLineLength;
        if (position.pos < 0)
            position.pos = 0;
    }

    /// when range positions is out of content bounds, fix it to nearest valid position
    void correctRange(ref TextRange range) {
        correctPosition(range.start);
        correctPosition(range.end);
    }

    /// removes removedCount lines starting from start
    protected void removeLines(int start, int removedCount) {
        int end = start + removedCount;
        assert(removedCount > 0 && start >= 0 && end > 0 && start < _lines.length && end <= _lines.length);
        for (int i = start; i < _lines.length - removedCount; i++) {
            _lines[i] = _lines[i + removedCount];
            _tokenProps[i] = _tokenProps[i + removedCount];
            _editMarks[i] = _editMarks[i + removedCount];
        }
        for (int i = cast(int)_lines.length - removedCount; i < _lines.length; i++) {
            _lines[i] = null; // free unused line references
            _tokenProps[i] = null; // free unused line references
            _editMarks[i] = EditStateMark.unchanged; // free unused line references
        }
        _lines.length -= removedCount;
        _tokenProps.length = _lines.length;
        _editMarks.length = _lines.length;
    }

    /// inserts count empty lines at specified position
    protected void insertLines(int start, int count)
    in { assert(count > 0); }
    do {
        _lines.length += count;
        _tokenProps.length = _lines.length;
        _editMarks.length = _lines.length;
        for (int i = cast(int)_lines.length - 1; i >= start + count; i--) {
            _lines[i] = _lines[i - count];
            _tokenProps[i] = _tokenProps[i - count];
            _editMarks[i] = _editMarks[i - count];
        }
        foreach(i; start .. start + count) {
            _lines[i] = ""d;
            _tokenProps[i] = null;
            _editMarks[i] = EditStateMark.changed;
        }
    }

    /// the line ending of each line of a text with mixed ones (#1508), else empty; only the last line may have none
    /// (`UNKNOWN`)
    private LineEnding[] _lineEndings;

    /// the line ending the text is saved with: `MIXED` if each line keeps its own (`lineEndingAt()`), `UNKNOWN` if the
    /// file had none (saved with the system's)
    @property LineEnding lineEnding() const @safe pure nothrow @nogc {
        return _format.lineEnding;
    }

    /// the text has mixed line endings, which saving keeps (#1508); `convertLineEndings()` makes them the same
    @property bool hasMixedLineEndings() const @safe pure nothrow @nogc {
        return _lineEndings.length > 0;
    }

    /// the line ending a line is saved with; `UNKNOWN` for the last line of a text with mixed ones if it has none
    LineEnding lineEndingAt(int lineIndex) const @safe pure nothrow @nogc {
        if (lineIndex >= 0 && lineIndex < _lineEndings.length)
            return _lineEndings[lineIndex];
        return isLineEndingOfLine(_format.lineEnding) ? _format.lineEnding : SYSTEM_LINE_ENDING;
    }

    private static bool isLineEndingOfLine(LineEnding le) @safe pure nothrow @nogc {
        return le != LineEnding.MIXED && le != LineEnding.UNKNOWN;
    }

    /**
    Gives all lines the same line ending (`LF`, `CRLF` or `CR`) as one undoable edit (`EditAction.ConvertLineEndings`,
    #1508): the text is then modified, and saved with them. The last line gets a line end too, as in every text without
    mixed line endings. Returns false if there is nothing to convert.
    */
    bool convertLineEndings(LineEnding lineEnding, Object source = null)
    in { assert(isLineEndingOfLine(lineEnding)); }
    do {
        if (_readOnly)
            throw new Exception("content is readonly");
        if (_format.lineEnding == lineEnding && !hasMixedLineEndings)
            return false;
        auto op = new EditOperation(EditAction.ConvertLineEndings);
        op._changesLineEndings = true;
        op._lineEndingsBefore = lineEndingState();
        op._lineEndingsAfter = LineEndingState(lineEnding);
        applyLineEndings(op._lineEndingsAfter);
        _undoBuffer.saveForUndo(op);
        TextRange none;
        handleContentChange(op, none, none, source ? source : this);
        return true;
    }

    private LineEndingState lineEndingState() const {
        return LineEndingState(_format.lineEnding, _lineEndings.dup); // edits change the array in place
    }

    private void applyLineEndings(const LineEndingState state) {
        _format.lineEnding = state.kind;
        _lineEndings = state.lines.dup;
        assert(!_lineEndings.length || _lineEndings.length == _lines.length);
    }

    /// the text is replaced: its lines have no line endings of their own any more
    private void forgetLineEndings() {
        _lineEndings = null;
        if (_format.lineEnding == LineEnding.MIXED)
            _format.lineEnding = LineEnding.UNKNOWN;
        _savedLineEndings = lineEndingState();
    }

    /// the line endings of the saved text (`modified`)
    private LineEndingState _savedLineEndings;

    /// the text, with its line endings, is the saved one
    private void setSaved() {
        _undoBuffer.saved();
        _savedLineEndings = lineEndingState();
    }

    private uint _mixedLineEndingsRead;

    /// changes when a file with mixed line endings is loaded, or reloaded with other ones than the text had: a question
    /// about them is asked again (#1508)
    @property uint mixedLineEndingsRead() const @safe pure nothrow @nogc {
        return _mixedLineEndingsRead;
    }

    /// The line endings of a text with mixed ones follow an edit that replaces the lines of `before` with those of
    /// `after`: the last line keeps the line ending it has, the ones before it get `restored` (the undo of an edit that
    /// removed them), else those of the old lines in their order, further lines that of the line before.
    private void replaceLineEndings(const TextRange before, const TextRange after, const(LineEnding)[] restored) {
        import std.array : replaceInPlace;
        if (!_lineEndings.length)
            return;
        immutable size_t start = before.start.line;
        immutable size_t oldBreaks = before.lines - 1;
        immutable size_t newBreaks = after.lines - 1;
        if (restored.length == newBreaks && newBreaks > 0) {
            replaceInPlace(_lineEndings, start, start + oldBreaks, restored);
            return;
        }
        if (newBreaks <= oldBreaks) {
            replaceInPlace(_lineEndings, start + newBreaks, start + oldBreaks, cast(LineEnding[])null);
            return;
        }
        LineEnding inherited = _lineEndings[oldBreaks ? start + oldBreaks - 1 : start];
        if (inherited == LineEnding.UNKNOWN) // the last line, without a line end
            inherited = start > 0 ? _lineEndings[start - 1] : SYSTEM_LINE_ENDING;
        auto added = new LineEnding[newBreaks - oldBreaks];
        added[] = inherited;
        replaceInPlace(_lineEndings, start + oldBreaks, start + oldBreaks, added);
    }

    /// inserts or removes lines, removes text in range
    protected void replaceRange(TextRange before, TextRange after, dstring[] newContent, EditStateMark[] marks = null,
            const(LineEnding)[] lineEndings = null) {
        replaceLineEndings(before, after, lineEndings);
        dstring firstLineBefore = line(before.start.line);
        dstring lastLineBefore = before.singleLine ? firstLineBefore : line(before.end.line);
        dstring firstLineHead = before.start.pos > 0 && before.start.pos <= firstLineBefore.length ? firstLineBefore[0..before.start.pos] : ""d;
        dstring lastLineTail = before.end.pos >= 0 && before.end.pos < lastLineBefore.length ? lastLineBefore[before.end.pos .. $] : ""d;

        int linesBefore = before.lines;
        int linesAfter = after.lines;
        if (linesBefore < linesAfter) {
            // add more lines
            insertLines(before.start.line + 1, linesAfter - linesBefore);
        } else if (linesBefore > linesAfter) {
            // remove extra lines
            removeLines(before.start.line + 1, linesBefore - linesAfter);
        }
        foreach(int i; after.start.line .. after.end.line + 1) {
            if (marks) {
                //if (i - after.start.line < marks.length)
                _editMarks[i] = marks[i - after.start.line];
            }
            dstring newline = newContent[i - after.start.line];
            if (i == after.start.line && i == after.end.line) {
                dchar[] buf;
                buf ~= firstLineHead;
                buf ~= newline;
                buf ~= lastLineTail;
                //Log.d("merging lines ", firstLineHead, " ", newline, " ", lastLineTail);
                _lines[i] = cast(dstring)buf;
                clearTokenProps(i, i + 1);
                if (!marks)
                    markChangedLines(i, i + 1);
                //Log.d("merge result: ", _lines[i]);
            } else if (i == after.start.line) {
                dchar[] buf;
                buf ~= firstLineHead;
                buf ~= newline;
                _lines[i] = cast(dstring)buf;
                clearTokenProps(i, i + 1);
                if (!marks)
                    markChangedLines(i, i + 1);
            } else if (i == after.end.line) {
                dchar[] buf;
                buf ~= newline;
                buf ~= lastLineTail;
                _lines[i] = cast(dstring)buf;
                clearTokenProps(i, i + 1);
                if (!marks)
                    markChangedLines(i, i + 1);
            } else {
                _lines[i] = newline; // no dup needed
                clearTokenProps(i, i + 1);
                if (!marks)
                    markChangedLines(i, i + 1);
            }
        }
    }


    static alias isDigit = std.uni.isNumber;
    static bool isAlpha(dchar ch) pure nothrow {
        static import std.uni;
        return std.uni.isAlpha(ch) || ch == '_';
    }
    static bool isAlNum(dchar ch) pure nothrow {
        static import std.uni;
        return isDigit(ch) || isAlpha(ch);
    }
    /// letters and numbers (std.uni.isAlphaNum, so also e.g. '²', '½', '①') and combining marks of any script, '_',
    /// and ZWNJ/ZWJ (parts of words in Persian and Indic scripts) make up words, without context: for whole-word
    /// search and the highlight of a selected word (EditBox, #1147); word selection and moving by words use
    /// isWordCharAt (#1168)
    static bool isWordChar(dchar ch) @safe pure nothrow @nogc {
        return ch == '_' || isAlphaNum(ch) || isWordJoiner(ch);
    }
    /// a combining mark (std.uni.isMark, also variation selectors) or ZWNJ/ZWJ: part of the cluster before it
    private static bool isWordJoiner(dchar ch) @safe pure nothrow @nogc {
        import std.uni : isMark;
        return ch == '\u200C' || ch == '\u200D' || isMark(ch);
    }
    private static bool isAlphaNum(dchar ch) @safe pure nothrow @nogc {
        static import std.uni;
        return std.uni.isAlphaNum(ch);
    }
    /// the character before the combining marks and ZWNJ/ZWJ at txt[i], or txt[i] itself; 0 outside txt. At most
    /// 30 of them are skipped (the longest cluster of the Unicode stream-safe format), so scanning a line of
    /// thousands of marks stays linear: a longer run counts as no word
    static dchar baseCharAt(const(dchar)[] txt, ptrdiff_t i) @safe pure nothrow @nogc {
        if (i < 0 || i >= txt.length)
            return 0;
        for (int skipped = 0; i > 0 && isWordJoiner(txt[i]) && skipped < 30; skipped++)
            i--;
        return txt[i];
    }
    /// txt[i] is part of a word (false outside txt): a letter, number or '_', or a combining mark or ZWNJ/ZWJ after
    /// one, so the marks of a decomposed letter or an Indic syllable are inside a word, while a joiner in an emoji
    /// sequence or a variation selector after a symbol isn't (#1168)
    static bool isWordCharAt(const(dchar)[] txt, ptrdiff_t i) @safe pure nothrow @nogc {
        if (i < 0 || i >= txt.length)
            return false;
        dchar base = baseCharAt(txt, i);
        return base == '_' || isAlphaNum(base);
    }
    static bool isLowerAlpha(dchar ch) pure nothrow {
        static import std.uni;
        return std.uni.isLower(ch) || ch == '_';
    }
    static alias isUpperAlpha = std.uni.isUpper;
    static bool isPunct(dchar ch) @safe pure nothrow @nogc {
        switch(ch) {
            case '.':
            case ',':
            case ';':
            case '?':
            case '!':
                return true;
            default:
                return false;
        }
    }
    static bool isBracket(dchar ch) @safe pure nothrow @nogc {
        switch(ch) {
            case '(':
            case ')':
            case '[':
            case ']':
            case '{':
            case '}':
                return true;
            default:
                return false;
        }
    }

    /// word bounds without context; moveByWord() uses isWordBoundAt, which counts combining marks as parts of words
    static bool isWordBound(dchar thischar, dchar nextchar) {
        return  (isAlNum(thischar) && !isAlNum(nextchar))
            || (isPunct(thischar) && !isPunct(nextchar))
            || (isBracket(thischar) && !isBracket(nextchar))
            || (thischar != ' ' && nextchar == ' ');
    }

    /// isWordBound for the characters at txt[i] and txt[next] (a space outside the line, tabs as spaces): combining
    /// marks and ZWNJ/ZWJ count as parts of the word they follow (isWordCharAt, #1168)
    static bool isWordBoundAt(const(dchar)[] txt, ptrdiff_t i, ptrdiff_t next) @safe pure nothrow @nogc {
        static dchar charAt(const(dchar)[] txt, ptrdiff_t i) {
            dchar ch = i >= 0 && i < txt.length ? txt[i] : ' ';
            return ch == '\t' ? ' ' : ch;
        }
        // never between a character and a combining mark or joiner after it, also after punctuation
        ptrdiff_t later = i > next ? i : next;
        if (later >= 0 && later < txt.length && isWordJoiner(txt[later]))
            return false;
        dchar thischar = charAt(txt, i);
        dchar nextchar = charAt(txt, next);
        return (isWordCharAt(txt, i) && !isWordCharAt(txt, next))
            || (isPunct(thischar) && !isPunct(nextchar))
            || (isBracket(thischar) && !isBracket(nextchar))
            || (thischar != ' ' && nextchar == ' ');
    }

    /// change text position to nearest word bound (direction < 0 - back, > 0 - forward)
    TextPosition moveByWord(TextPosition p, int direction, bool camelCasePartsAsWords) {
        correctPosition(p);
        TextPosition firstns = firstNonSpace(p.line); // before first non space
        TextPosition lastns = lastNonSpace(p.line); // after last non space
        int linelen = lineLength(p.line); // line length
        if (direction < 0) {
            // back
            if (p.pos <= 0) {
                // beginning of line - move to prev line
                if (p.line > 0)
                    p = lastNonSpace(p.line - 1);
            } else if (p.pos <= firstns.pos) { // before first nonspace
                // to beginning of line
                p.pos = 0;
            } else {
                dstring txt = line(p.line);
                int found = -1;
                for (int i = p.pos - 1; i > 0; i--) {
                    // check if position i + 1 is after word end
                    // camel case: the letter before the marks of a decomposed letter (#1168)
                    if (isWordBoundAt(txt, i, i - 1)
                        || (camelCasePartsAsWords && i < linelen && isUpperAlpha(txt[i])
                            && isLowerAlpha(baseCharAt(txt, i - 1)))) {
                            found = i;
                            break;
                        }
                }
                if (found >= 0)
                    p.pos = found;
                else
                    p.pos = 0;
            }
        } else if (direction > 0) {
            // forward
            if (p.pos >= linelen) {
                // last position of line
                if (p.line < length - 1)
                    p = firstNonSpace(p.line + 1);
            } else if (p.pos >= lastns.pos) { // before first nonspace
                // to beginning of line
                p.pos = linelen;
            } else {
                dstring txt = line(p.line);
                int found = -1;
                for (int i = p.pos; i < linelen; i++) {
                    // check if position i + 1 is after word end
                    // camel case: the letter before the marks of a decomposed letter (#1168)
                    if (isWordBoundAt(txt, i, i + 1)
                        || (camelCasePartsAsWords && i + 1 < linelen && isLowerAlpha(baseCharAt(txt, i))
                            && isUpperAlpha(txt[i + 1]))) {
                            found = i + 1;
                            break;
                        }
                }
                if (found >= 0)
                    p.pos = found;
                else
                    p.pos = linelen;
            }
        }
        return p;
    }

    /// edit content
    bool performOperation(EditOperation op, Object source) {
        if (_readOnly)
            throw new Exception("content is readonly");
        if (op.action == EditAction.Replace) {
            applyReplace(op, source);
            return true;
        }
        return false;
    }

    // replaces op.range with op.content, saves op for undo and notifies listeners; markSaved: the content is saved
    // after op (a reload), already when listeners are notified
    protected void applyReplace(EditOperation op, Object source, bool markSaved = false) {
        {
            TextRange rangeBefore = op.range;
            assert(rangeBefore.start <= rangeBefore.end);
            //correctRange(rangeBefore);
            dstring[] oldcontent = rangeText(rangeBefore);
            EditStateMark[] oldmarks = rangeMarks(rangeBefore);
            dstring[] newcontent = op.content;
            if (newcontent.length == 0)
                newcontent ~= ""d;
            TextRange rangeAfter = op.range;
            rangeAfter.end = rangeAfter.start;
            if (newcontent.length > 1) {
                // different lines
                rangeAfter.end.line = rangeAfter.start.line + cast(int)newcontent.length - 1;
                rangeAfter.end.pos = cast(int)newcontent[$ - 1].length;
            } else {
                // same line
                rangeAfter.end.pos = rangeAfter.start.pos + cast(int)newcontent[0].length;
            }
            assert(rangeAfter.start <= rangeAfter.end);
            op.newRange = rangeAfter;
            op.oldContent = oldcontent;
            op.oldEditMarks = oldmarks;
            if (_lineEndings.length)
                op._oldLineEndings = _lineEndings[rangeBefore.start.line .. rangeBefore.end.line].dup;
            replaceRange(rangeBefore, rangeAfter, newcontent);
            if (op._changesLineEndings)
                applyLineEndings(op._lineEndingsAfter);
            _undoBuffer.saveForUndo(op);
            if (markSaved)
                setSaved();
            handleContentChange(op, rangeBefore, rangeAfter, source);
        }
    }

    /// return true if there is at least one operation in undo buffer
    @property bool hasUndo() {
        return _undoBuffer.hasUndo;
    }
    /// return true if there is at least one operation in redo buffer
    @property bool hasRedo() {
        return _undoBuffer.hasRedo;
    }

    /// the operation `undo()` or `redo()` is notifying the listeners of (the one undone or redone), else null
    private EditOperation _undoRedoOp;
    private enum UndoRedo { none, undo, redo }
    /// set by `undo()` and `redo()` for their `handleContentChange()`: the line icons removed by the other one come
    /// back (#1388)
    private UndoRedo _undoRedo;

    /// Lets the syntax support indent after an edit operation (Enter, a closing brace), if it supports smart indents.
    /// Not for undo and redo: they pass the operation undone or redone, whose ranges don't match the text then
    /// (#1330, buggins/dlangide#195: a range violation after undoing an Enter at the end of the text).
    void applySmartIndent(EditOperation op, Object source) {
        if ((op !is null && op is _undoRedoOp) || !supportsSmartIndents)
            return;
        _syntaxSupport.applySmartIndent(op, source);
    }

    /// undoes last change
    bool undo(Object source) {
        if (!hasUndo)
            return false;
        if (_readOnly)
            throw new Exception("content is readonly");
        EditOperation op = _undoBuffer.undo();
        if (op.action == EditAction.ConvertLineEndings) {
            applyLineEndings(op._lineEndingsBefore);
            TextRange none;
            handleContentChange(op, none, none, source ? source : this);
            return true;
        }
        TextRange rangeBefore = op.newRange;
        dstring[] newcontent = op.oldContent;
        EditStateMark[] newmarks = op.oldEditMarks; //_undoBuffer.savedInUndo() ?  : null;
        TextRange rangeAfter = op.range;
        //Log.d("Undoing op rangeBefore=", rangeBefore, " contentBefore=`", op.content, "` rangeAfter=", rangeAfter, " contentAfter=`", newcontent, "`");
        replaceRange(rangeBefore, rangeAfter, newcontent, newmarks, op._oldLineEndings);
        if (op._changesLineEndings)
            applyLineEndings(op._lineEndingsBefore);
        auto outerUndoRedoOp = _undoRedoOp; // a listener may undo or redo
        _undoRedoOp = op;
        scope(exit) _undoRedoOp = outerUndoRedoOp;
        _undoRedo = UndoRedo.undo; // handleContentChange takes it
        scope(exit) _undoRedo = UndoRedo.none;
        handleContentChange(op, rangeBefore, rangeAfter, source ? source : this);
        return true;
    }

    /// redoes last undone change
    bool redo(Object source) {
        if (!hasRedo)
            return false;
        if (_readOnly)
            throw new Exception("content is readonly");
        EditOperation op = _undoBuffer.redo();
        if (op.action == EditAction.ConvertLineEndings) {
            applyLineEndings(op._lineEndingsAfter);
            TextRange none;
            handleContentChange(op, none, none, source ? source : this);
            return true;
        }
        TextRange rangeBefore = op.range;
        dstring[] newcontent = op.content;
        TextRange rangeAfter = op.newRange;
        //Log.d("Redoing op rangeBefore=", rangeBefore, " contentBefore=`", op.oldContent, "` rangeAfter=", rangeAfter, " contentAfter=`", newcontent, "`");
        // a reload may have changed them since the edit was made (#1508)
        op._oldLineEndings = _lineEndings.length ? _lineEndings[rangeBefore.start.line .. rangeBefore.end.line].dup : null;
        replaceRange(rangeBefore, rangeAfter, newcontent);
        if (op._changesLineEndings)
            applyLineEndings(op._lineEndingsAfter);
        auto outerUndoRedoOp = _undoRedoOp; // a listener may undo or redo
        _undoRedoOp = op;
        scope(exit) _undoRedoOp = outerUndoRedoOp;
        _undoRedo = UndoRedo.redo; // handleContentChange takes it
        scope(exit) _undoRedo = UndoRedo.none;
        handleContentChange(op, rangeBefore, rangeAfter, source ? source : this);
        return true;
    }
    /// clear undo/redp history
    void clearUndo() {
        _undoBuffer.clear();
        _savedLineEndings = lineEndingState();
    }

    protected string _filename;
    protected TextFileFormat _format;
    protected uint _invalidCharCount;

    /// number of invalid characters (byte sequences) replaced by U+FFFD when the content was loaded from a file
    /// (#924): saving writes U+FFFD instead of the original bytes, so an application may warn after loading.
    /// 0 after clear(), setting the text and a successful save (the saved file has no invalid bytes).
    @property uint invalidCharCount() {
        return _invalidCharCount;
    }
    /// line and character (1-based) of the first invalid characters (at most 3) when the content was loaded (#944)
    @property const(LineStream.InvalidCharPosition)[] invalidCharPositions() {
        return _invalidCharPositions;
    }
    protected LineStream.InvalidCharPosition[] _invalidCharPositions;
    /// the warning logged after loading a file with invalid characters: one message, also for millions of them
    static string invalidCharsMessage(string filename, uint count, const(LineStream.InvalidCharPosition)[] positions,
            EncodingType encoding) {
        string res = "File " ~ filename ~ ": " ~ to!string(count) ~ (count == 1 ? " invalid character" : " invalid characters")
            ~ " for " ~ to!string(encoding) ~ " replaced by U+FFFD";
        foreach (i, p; positions)
            res ~= (i ? ", " : count == 1 ? ", at " : ", first at ") ~ to!string(p.line) ~ ":" ~ to!string(p.pos);
        if (positions.length && count > positions.length)
            res ~= " (and " ~ to!string(count - positions.length) ~ " more)";
        return res;
    }

    /// file used to load editor content
    @property string filename() {
        return _filename;
    }

    protected FileState _fileState;
    protected bool _fileStateUncertain;
    protected bool _keepFileContent;
    protected immutable(ubyte)[] _fileContent;

    /**
    The state of the file when the content was loaded from it (#1276): size, time, file id, and the checksum of the
    bytes read unless the file was loaded without a copy in memory (larger than `maxInMemoryLoadSize`). Compare it
    with `FileState.read(filename, true)` to find out whether another program changed the file. A successful save
    to a file makes that file the new baseline; changing the text doesn't change it (it describes the file, not the
    text). `exists` is false when the content didn't come from a file, or loading it failed.
    */
    @property ref const(FileState) fileState() const {
        return _fileState;
    }

    /// true if the file kept changing while it was loaded (another program still writing it): the content was
    /// loaded anyway, and `fileState` may not match it
    @property bool fileStateUncertain() const {
        return _fileStateUncertain;
    }

    /// keep the raw bytes of the loaded file in `fileContent`, for an exact compare with the disk and a diff view
    @property bool keepFileContent() const {
        return _keepFileContent;
    }
    /// ditto
    @property EditableContent keepFileContent(bool keep) {
        _keepFileContent = keep;
        if (!keep)
            _fileContent = null;
        return this;
    }

    /// the bytes of the loaded file, with `keepFileContent` (null otherwise, and for files loaded without a copy)
    @property immutable(ubyte)[] fileContent() const {
        return _fileContent;
    }

    /// files larger than this are decoded while they are read, without a copy in memory: their `fileState` has no
    /// checksum and `fileContent` stays null
    static __gshared ulong maxInMemoryLoadSize = 64 * 1024 * 1024;

    /// how often load(filename) reads a file again when it changes while it is read
    enum LOAD_RETRIES = 3;

    version (unittest) {
        // called after the bytes of a file are read and before its state is read again (attempt 0, 1, ...)
        static void delegate(int attempt) testHookAfterRead;
    }

    /**
    Compares the file on disk with `fileState`, the state of the file when it was loaded or saved (#1278):
    `unchanged`, `modified`, `deleted`, or `created` when a file that was missing at load time has appeared. Content
    that didn't come from a file is always `unchanged`, and so is a file whose state can't be read now.

    Size, time and file id are compared first. The file is read and compared by content when only the time or file
    id differs (a file touched, or replaced by a copy) and the content was loaded with a checksum, and always when
    `fileStateUncertain` is set (the file changed while it was loaded); the checksum of the bytes loaded decides, and
    with `keepFileContent` the bytes themselves. Identical content then becomes the new baseline, so the next check
    doesn't read the file again, and the state is no longer uncertain. Without a checksum (files larger than
    `maxInMemoryLoadSize`) an uncertain state is `modified`.

    Doesn't change the text: the caller reloads (`reload()`, #1279) or keeps it (`acceptExternalState()`).
    */
    FileChangeKind checkExternalChange() {
        if (!_fileState.path.length)
            return FileChangeKind.unchanged;
        FileState current = FileState.read(_fileState.path);
        if (current.unknown)
            return FileChangeKind.unchanged; // can't tell now
        if (_fileState.unknown && !_fileState.hasChecksum) {
            // loading failed because the state couldn't be read: the file appeared once it can be read
            return current.exists ? FileChangeKind.created : FileChangeKind.unchanged;
        }
        FileChangeKind kind = _fileState.compareTo(current);
        if (kind == FileChangeKind.deleted || kind == FileChangeKind.created)
            return kind;
        if (!_fileStateUncertain && (kind == FileChangeKind.unchanged || current.size != _fileState.size))
            return kind;
        // compare the content: same size with another time or file, or not sure the loaded text is the file's
        if (!_fileState.hasChecksum)
            return FileChangeKind.modified;
        ubyte[] data;
        bool stable;
        FileState full = readStateWithContent(_fileState.path, data, stable);
        if (!stable) {
            if (full.unknown)
                return FileChangeKind.unchanged;
            return full.exists ? FileChangeKind.modified : FileChangeKind.deleted; // still being written, or gone
        }
        if (!full.hasChecksum || full.checksum != _fileState.checksum || (_fileContent !is null && _fileContent != data))
            return FileChangeKind.modified; // with kept bytes, exact: a checksum collision is a change
        _fileState = full; // the same content: the new baseline, no read next time
        _fileStateUncertain = false;
        return FileChangeKind.unchanged;
    }

    /**
    Makes the file as it is on disk now the baseline for `checkExternalChange()`, without changing the text: for
    "keep my text" after an external change, or a deleted file the user keeps editing (#1278). The text then counts as
    a change to that file: `fileState` and `fileContent` describe the file on disk, not the text. If the file keeps
    changing while it is read, the new state is uncertain (`fileStateUncertain`).

    Returns false, keeping the old baseline, if the state of the file can't be read now.
    */
    bool acceptExternalState() {
        if (!_fileState.path.length)
            return true;
        ubyte[] data;
        bool stable;
        FileState state = readStateWithContent(_fileState.path, data, stable);
        if (state.unknown)
            return false;
        _fileState = state;
        _fileStateUncertain = !stable;
        if (_keepFileContent && state.hasChecksum) {
            import std.exception : assumeUnique;
            _fileContent = assumeUnique(data); // not used after this
        } else {
            _fileContent = null;
        }
        return true;
    }

    // the name to open a file with: on Windows the \\?\ form of long paths
    private static string osFileName(string filename) {
        version (Windows) {
            import dlangui.core.filewatch : longPathName, normalizedFilePath;
            return longPathName(normalizedFilePath(filename));
        } else {
            return filename;
        }
    }

    // a file of this size is read into memory, with a checksum (#1276); larger ones are decoded while read
    private static bool fitsInMemory(ulong size) {
        return size <= maxInMemoryLoadSize && size < size_t.max / 2;
    }

    // reads all bytes of an open file and its state after reading, again while it changes (up to LOAD_RETRIES
    // times); true if the last read was stable: the bytes belong to `after`
    private static bool readStable(ref std.stdio.File file, string filename, FileState before, out ubyte[] data,
            out FileState after) {
        for (int attempt = 0; ; attempt++) {
            data = readAllBytes(file, before.size);
            version (unittest) {
                if (testHookAfterRead)
                    testHookAfterRead(attempt);
            }
            after = FileState.read(file, filename, data);
            if (isStableRead(before, after, data.length))
                return true;
            if (attempt >= LOAD_RETRIES)
                return false;
            debug(FileFormats) Log.d("file changed while it was read, reading again: ", filename);
            before = after;
        }
    }

    // the bytes of a file and its state from one stable read (readStable), with their checksum; `stable` false if
    // the file kept changing (the last state and bytes read). A missing file, or one too large for memory: its state
    // without a checksum and no data (stable). On an error: the state without a checksum, not stable.
    private static FileState readStateWithContent(string path, out ubyte[] data, out bool stable) {
        FileState state = FileState.read(path);
        if (!state.exists || state.unknown) {
            stable = !state.unknown;
            return state;
        }
        try {
            std.stdio.File file = std.stdio.File(osFileName(path), "rb");
            scope (exit)
                file.close();
            FileState before = FileState.read(file, path);
            if (!before.unknown && !fitsInMemory(before.size)) {
                stable = true;
                return before;
            }
            FileState after;
            stable = readStable(file, path, before, data, after);
            return after;
        } catch (Exception e) {
            data = null;
            stable = false;
            return FileState.read(path);
        }
    }

    // text decoded from a stream, not yet in the content
    protected static struct DecodedText {
        dstring[] lines; // none for an empty file
        LineEnding[] lineEndings; // of each line if they are mixed (#1508), else empty
        TextFileFormat format;
        uint invalidCharCount;
        LineStream.InvalidCharPosition[] invalidCharPositions;
    }

    // decodes all lines of a stream (format detected by LineStream); false, logged, on a read or decoding error
    protected static bool decodeText(InputStream f, string fname, out DecodedText decoded) {
        LineStream lines = LineStream.create(f, fname);
        for (;;) {
            dchar[] s = lines.readLine();
            if (s is null)
                break;
            decoded.lines ~= s.idup;
            decoded.lineEndings ~= lines.lineEnding;
        }
        if (lines.errorCode != 0) {
            Log.e("Error ", lines.errorCode, " ", lines.errorMessage, " -- at line ", lines.errorLine, " position ", lines.errorPos);
            return false;
        }
        decoded.format = lines.textFormat;
        if (decoded.format.lineEnding != LineEnding.MIXED)
            decoded.lineEndings = null;
        decoded.invalidCharCount = lines.invalidCharCount;
        decoded.invalidCharPositions = lines.invalidCharPositions.dup;
        if (decoded.invalidCharCount)
            Log.w(invalidCharsMessage(fname, decoded.invalidCharCount, decoded.invalidCharPositions, decoded.format.encoding));
        return true;
    }

    /**
    The edit that turns `oldLines` into `newLines` by replacing only the lines between their common first and last
    lines (#1279), so line icons and positions in the unchanged lines stay. False if the lines are the same.
    Both have at least one line.
    */
    static bool reloadReplacement(const(dstring)[] oldLines, const(dstring)[] newLines, out TextRange range,
            out dstring[] content) @safe pure {
        size_t common = oldLines.length < newLines.length ? oldLines.length : newLines.length;
        size_t prefix = 0;
        while (prefix < common && oldLines[prefix] == newLines[prefix])
            prefix++;
        if (prefix == oldLines.length && prefix == newLines.length)
            return false;
        size_t suffix = 0;
        while (suffix < common - prefix && oldLines[$ - 1 - suffix] == newLines[$ - 1 - suffix])
            suffix++;
        size_t oldEnd = oldLines.length - suffix; // the first line of the common end, or the line count
        size_t newEnd = newLines.length - suffix;
        if (suffix > 0) {
            // whole lines [prefix, oldEnd) with their line breaks
            range = TextRange(TextPosition(cast(int)prefix, 0), TextPosition(cast(int)oldEnd, 0));
            content = newLines[prefix .. newEnd].dup ~ ""d; // copies the array of slices, not the text
        } else if (prefix > 0) {
            // to the end: from the line break after the last common line
            range = TextRange(TextPosition(cast(int)prefix - 1, cast(int)oldLines[prefix - 1].length),
                    TextPosition(cast(int)oldLines.length - 1, cast(int)oldLines[$ - 1].length));
            content = ""d ~ newLines[prefix .. $].dup;
        } else {
            // everything
            range = TextRange(TextPosition(0, 0),
                    TextPosition(cast(int)oldLines.length - 1, cast(int)oldLines[$ - 1].length));
            content = newLines.dup;
        }
        return true;
    }

    /**
    Reads the file again (#1279), after another program changed it, and replaces the text with its content as one
    undoable edit (`EditAction.Reload`): only the lines between the common first and last lines are replaced, and the
    undo history stays, so undo restores the text from before the reload, and earlier edits before that. The content
    is then saved (not modified), with the new `fileState`, format and invalid characters; undoing the reload makes it
    modified. Works for read-only content too.

    Editors keep the caret where it was, clamped to the new text, and clear the selection. Listeners see the new file
    state and the saved state already in the reload notification.

    The undo history keeps the replaced lines, so reloading a huge file with many changed lines costs memory like
    any large edit.

    Returns false, leaving the content as it was, if the content didn't come from a file, or the file can't be read
    or decoded (e.g. it was deleted).
    */
    bool reload(Object source = null) {
        if (!_fileState.path.length)
            return false;
        string path = _fileState.path;
        string fname = _filename.length ? _filename : path;
        DecodedText decoded;
        FileState state;
        bool stable;
        ubyte[] data;
        try {
            state = readStateWithContent(path, data, stable);
            if (!state.exists || state.unknown) {
                Log.e("Editable.reload: cannot read ", path);
                return false;
            }
            if (fitsInMemory(state.size)) {
                if (!state.hasChecksum) {
                    Log.e("Editable.reload: cannot read ", path);
                    return false; // a read error
                }
                if (!decodeText(new MemoryInputStream(data), fname, decoded))
                    return false;
            } else {
                // too large for memory: decoded while read, as load() does
                std.stdio.File file = std.stdio.File(osFileName(path), "rb");
                scope (exit)
                    file.close();
                FileState before = FileState.read(file, path);
                file.seek(0);
                if (!decodeText(new FileInputStream(file), fname, decoded))
                    return false;
                state = FileState.read(file, path);
                stable = isStableRead(before, state, file.tell);
                data = null;
            }
        } catch (Exception e) {
            Log.e("Editable.reload: exception while reading ", path, " ", e.toString);
            return false;
        }
        if (!stable)
            Log.w("Editable.reload: file ", path, " kept changing while it was read");
        if (!decoded.lines.length)
            decoded.lines ~= ""d;
        // the file's state first: listeners of the reload edit see it
        LineEndingState lineEndingsBefore = lineEndingState();
        auto lineEndingsAfter = LineEndingState(decoded.format.lineEnding, decoded.lineEndings);
        if (decoded.lineEndings.length && decoded.lineEndings != _lineEndings)
            _mixedLineEndingsRead++;
        _format = decoded.format;
        _invalidCharCount = decoded.invalidCharCount;
        _invalidCharPositions = decoded.invalidCharPositions;
        _fileState = state;
        _fileStateUncertain = !stable;
        if (_keepFileContent && data !is null) {
            import std.exception : assumeUnique;
            _fileContent = assumeUnique(data); // not used after this
        } else {
            _fileContent = null;
        }
        TextRange range;
        dstring[] content;
        if (reloadReplacement(_lines, decoded.lines, range, content)) {
            auto op = new EditOperation(EditAction.Reload);
            op._range = range;
            op._content = content; // the decoded lines, not copied again
            op._changesLineEndings = true; // undo restores them with the text (#1508)
            op._lineEndingsBefore = lineEndingsBefore;
            op._lineEndingsAfter = lineEndingsAfter;
            applyReplace(op, source, true);
        } else {
            applyLineEndings(lineEndingsAfter);
            setSaved();
        }
        notifyContentSaved();
        return true;
    }

    /// load content form input stream; the content then has no `fileState` (load(filename) sets it)
    bool load(InputStream f, string fname = null) {
        import dlangui.core.linestream;
        clear();
        _filename = fname;
        _format = TextFileFormat.init;
        _savedLineEndings = lineEndingState(); // clear() took those of the previous file
        _fileState = FileState.init;
        _fileStateUncertain = false;
        _fileContent = null;
        try {
            DecodedText decoded;
            if (!decodeText(f, fname, decoded)) {
                clear();
                ensureLineExists();
                notifyContentReplaced();
                return false;
            }
            _lines = decoded.lines;
            _tokenProps.length = _lines.length; // highlighted by notifyContentReplaced() (#1340)
            // EOF; an empty file has no lines, but content needs at least one
            ensureLineExists();
            _format = decoded.format;
            _lineEndings = decoded.lineEndings;
            if (_lineEndings.length)
                _mixedLineEndingsRead++;
            _invalidCharCount = decoded.invalidCharCount;
            _invalidCharPositions = decoded.invalidCharPositions;
            clearUndo();
            debug(FileFormats)Log.d("loaded file:", filename, " format detected:", _format);
            notifyContentReplaced();
            return true;
        } catch (Exception e) {
            Log.e("Exception while trying to read file ", fname, " ", e.toString);
            clear();
            ensureLineExists();
            notifyContentReplaced();
            return false;
        }
    }
    /**
    Load content from file. The bytes and the file's state (`fileState`) come from the same open file: its state is
    read before and after reading all bytes, and the file is read again (up to LOAD_RETRIES times) if it changed
    meanwhile, e.g. while another program writes it (#1276). The bytes are then decoded from memory; files larger
    than `maxInMemoryLoadSize` are decoded while read.
    */
    bool load(string filename) {
        import std.file : exists, isFile;
        import std.exception : ErrnoException;
        import std.stdio : File;
        clear();
        // nothing of a previous file stays, also if this load fails: the content is the (empty) text of this file
        _filename = filename;
        _format = TextFileFormat.init;
        _savedLineEndings = lineEndingState(); // clear() took those of the previous file
        _fileState = FileState.init;
        _fileStateUncertain = false;
        _fileContent = null;
        string osName = osFileName(filename);
        if (!osName.exists || !osName.isFile) {
            Log.e("Editable.load: File not found ", filename);
            ensureLineExists();
            if (!osName.exists)
                _fileState = FileState.read(filename); // a missing file: a later check can tell it appeared
            notifyContentReplaced(); // listeners drop the layout of the old text (#1282)
            return false;
        }
        try {
            File file = File(osName, "rb");
            scope(exit) file.close();
            FileState before = FileState.read(file, filename);
            // beyond the limit, and on 32-bit systems for sizes that don't fit a buffer: decoded while read
            if (!fitsInMemory(before.size))
                return loadWhileReading(file, filename, before);
            ubyte[] data;
            FileState after;
            bool stable = readStable(file, filename, before, data, after);
            if (!stable)
                Log.w("Editable.load: file ", filename, " kept changing while it was loaded");
            bool res = load(new MemoryInputStream(data), filename);
            if (res) {
                _fileState = after;
                _fileStateUncertain = !stable;
                if (_keepFileContent) {
                    import std.exception : assumeUnique;
                    _fileContent = assumeUnique(data); // the buffer isn't used after this
                }
            }
            return res;
        } catch (ErrnoException e) {
            Log.e("Editable.load: Exception while trying to read file ", filename, " ", e.toString);
            clear();
            ensureLineExists();
            notifyContentReplaced();
            return false;
        } catch (Exception e) {
            Log.e("Editable.load: Exception while trying to read file ", filename, " ", e.toString);
            clear();
            ensureLineExists();
            notifyContentReplaced();
            return false;
        }
    }
    // the file didn't change while `length` bytes were read: its state before and after reading is known and the
    // same, and has that size; a pseudo file reporting size 0 (/proc, sysfs) counts as stable when nothing changed
    private static bool isStableRead(const FileState before, const FileState after, ulong length) {
        if (before.unknown || after.unknown || !before.sameAs(after))
            return false;
        return after.size == length || (after.size == 0 && before.size == 0);
    }

    // all bytes of an open file from its start; expectedSize is a hint for the buffer
    private static ubyte[] readAllBytes(ref std.stdio.File file, ulong expectedSize) {
        file.seek(0);
        ubyte[] data = new ubyte[cast(size_t)expectedSize + 1];
        size_t len = 0;
        for (;;) {
            if (len == data.length)
                data.length = data.length * 2 + 4096;
            size_t n = file.rawRead(data[len .. $]).length;
            if (n == 0)
                break;
            len += n;
        }
        return data[0 .. len];
    }

    // load(filename) for a large file: decoded while it is read, no copy and no checksum
    private bool loadWhileReading(ref std.stdio.File file, string filename, FileState before) {
        file.seek(0);
        bool res = load(new FileInputStream(file), filename);
        if (res) {
            FileState after = FileState.read(file, filename);
            _fileState = after;
            // the decoder read to the end: the position is the number of bytes read
            _fileStateUncertain = !isStableRead(before, after, file.tell);
        }
        return res;
    }

    protected bool _atomicSave = true;
    protected bool _syncOnSave;

    /**
    save(filename) writes a temporary file and replaces the file with it, so a failed save (e.g. a full disk)
    leaves the file as it was (#1277); files whose identity a replace would change (links, other owners) are still
    written in place, see `writeFileSafely`. False: always write the file in place.
    */
    @property bool atomicSave() const {
        return _atomicSave;
    }
    /// ditto
    @property EditableContent atomicSave(bool flag) {
        _atomicSave = flag;
        return this;
    }

    /**
    save(filename) also flushes in-place writes to the disk, and the directory after a replace (POSIX), so that the
    save survives a crash right after it. The data of an atomic save is always flushed before the replace.
    */
    @property bool syncOnSave() const {
        return _syncOnSave;
    }
    /// ditto
    @property EditableContent syncOnSave(bool flag) {
        _syncOnSave = flag;
        return this;
    }

    // the text encoded in format, as save writes it
    protected ubyte[] encodeText(string filename, TextFileFormat format) {
        auto mem = new MemoryOutputStream();
        OutputLineStream writer = new OutputLineStream(mem, filename, format);
        immutable bool mixed = format.lineEnding == LineEnding.MIXED && _lineEndings.length == _lines.length;
        foreach (i, line; _lines) {
            if (mixed)
                writer.writeLine(line, _lineEndings[i]); // each line keeps its own (#1508)
            else
                writer.writeLine(line);
        }
        writer.close();
        return mem.data;
    }

    // after the text was written completely: the content is saved
    protected void markSaved(TextFileFormat format) {
        _format = format;
        if (format.lineEnding != LineEnding.MIXED)
            _lineEndings = null; // saved with one line ending for all lines
        setSaved();
        _invalidCharCount = 0; // the saved file has U+FFFD instead of the invalid bytes
        _invalidCharPositions = null;
        notifyContentSaved();
    }

    /**
    Save to output stream in specified format. The content's file (`filename`, `fileState`) doesn't change: a stream
    isn't a file the content can check or reload.
    */
    bool save(OutputStream stream, string filename, TextFileFormat format) {
        if (!filename)
            filename = _filename;
        try {
            debug(FileFormats)Log.d("creating output stream, file=", filename, " format=", format);
            ubyte[] data = encodeText(filename, format);
            // written and closed before marking the content saved: write errors (e.g. a full disk) show up here (#956)
            {
                scope(exit) stream.close();
                stream.write(data);
            }
            markSaved(format);
            return true;
        } catch (Exception e) {
            Log.e("Exception while trying to write file ", filename, " ", e.toString);
            return false;
        }
    }
    /// save to output stream in current format
    bool save(OutputStream stream, string filename) {
        return save(stream, filename, _format);
    }
    /// save to file in specified format
    /**
    Save to file in specified format: through a temporary file that replaces it (`atomicSave`, #1277), so a failed
    save leaves the file as it was. The whole text is encoded in memory first. The content is marked saved only after the file is completely written, and the
    saved file becomes the new `fileState`, with the checksum of the bytes written (and `fileContent`, with
    `keepFileContent`). A successful save to another file makes it the content's file: `filename` is that name when
    listeners are told the text is saved, and later saves and reloads use it (#1294). A failed save changes neither.
    */
    bool save(string filename, TextFileFormat format) {
        import dlangui.core.files : writeFileSafely;
        import dlangui.core.filewatch : fileChecksum;
        if (!filename)
            filename = _filename;
        try {
            ubyte[] data = encodeText(filename, format);
            FileState written;
            if (!writeFileSafely(filename, data, written, _atomicSave, _syncOnSave))
                return false;
            // the new baseline: the file now under that name, if it is the one written (same identity, size and time
            // as read from the written file's handle); else another program changed it meanwhile
            FileState now = FileState.read(filename);
            bool ours = now.exists && written.exists && !now.unknown && !written.unknown
                && now.size == data.length && now.modified == written.modified
                && (!now.hasFileId || !written.hasFileId || now.fileId == written.fileId);
            if (ours) {
                now.checksum = fileChecksum(data);
                now.hasChecksum = true;
            }
            // file name, state and content change together, before listeners hear that the text is saved
            _filename = filename; // the text is now that file's (later saves, reload, #1294)
            _fileState = now;
            _fileStateUncertain = !ours;
            if (_keepFileContent) {
                import std.exception : assumeUnique;
                _fileContent = assumeUnique(data); // not used after this
            } else {
                _fileContent = null;
            }
            markSaved(format);
            return true;
        } catch (Exception e) {
            Log.e("Exception while trying to save file ", filename, " ", e.toString);
            return false;
        }
    }
    /// save to file in current format
    bool save(string filename = null) {
        return save(filename, _format);
    }
}

/// types of text editor line icon marks (bookmark / breakpoint / error / ...)
enum LineIconType : int {
    /// bookmark
    bookmark,
    /// breakpoint mark
    breakpoint,
    /// error mark
    error,
}

/// text editor line icon
class LineIcon {
    /// mark type
    LineIconType type;
    /// line number
    int line;
    /// arbitrary parameter
    Object objectParam;
    /// empty
    this() @safe pure nothrow @nogc {
    }
    this(LineIconType type, int line, Object obj = null) @safe pure nothrow @nogc {
        this.type = type;
        this.line = line;
        this.objectParam = obj;
    }
}

/// text editor line icon list
struct LineIcons {
    private LineIcon[] _items;
    private int _len;
@safe:

    /// returns count of items
    @property int length() { return _len; }
    /// returns item by index, or null if index out of bounds
    LineIcon opIndex(int index) {
        if (index < 0 || index >= _len)
            return null;
        return _items[index];
    }
    private void insert(LineIcon icon, int index) {
        if (index < 0)
            index = 0;
        if (index > _len)
            index = _len;
        if (_items.length <= index)
            _items.length = index + 16;
        if (index < _len) {
            for (size_t i = _len; i > index; i--)
                _items[i] = _items[i - 1];
        }
        _items[index] = icon;
        _len++;
    }
    private int findSortedIndex(int line, LineIconType type) {
        // TODO: use binary search
        for (int i = 0; i < _len; i++) {
            // sorted by line, then type (#1389: was `line > line || type > type`)
            if (_items[i].line > line || (_items[i].line == line && _items[i].type > type)) {
                return i;
            }
        }
        return _len;
    }
    /// add icon mark
    void add(LineIcon icon) {
        int index = findSortedIndex(icon.line, icon.type);
        insert(icon, index);
    }
    /// add all icons from list
    void addAll(LineIcon[] list) {
        foreach(item; list)
            add(item);
    }
    /// remove icon mark by index
    LineIcon remove(int index) {
        if (index < 0 || index >= _len)
            return null;
        LineIcon res = _items[index];
        for (int i = index; i < _len - 1; i++)
            _items[i] = _items[i + 1];
        _len--;
        _items[_len] = null; // the vacated last slot (it cleared _items[_len], past the last item, #941)
        return res;
    }

    /// remove icon mark
    LineIcon remove(LineIcon icon) {
        // same object
        for (int i = 0; i < _len; i++) {
            if (_items[i] is icon)
                return remove(i);
        }
        // has the same objectParam
        for (int i = 0; i < _len; i++) {
            if (_items[i].objectParam !is null && icon.objectParam !is null && _items[i].objectParam is icon.objectParam)
                return remove(i);
        }
        // has same line and type
        for (int i = 0; i < _len; i++) {
            if (_items[i].line == icon.line && _items[i].type == icon.type)
                return remove(i);
        }
        return null;
    }

    /// how many times `removeByType()` cleared the icons of `type`: icons an edit removed with their lines come back
    /// with its undo only while this is unchanged (#1388)
    uint clearCount(LineIconType type) const {
        return _clearCounts[type];
    }
    private uint[LineIconType.max + 1] _clearCounts;

    /// remove all icon marks of specified type, return true if any of items removed
    bool removeByType(LineIconType type) {
        _clearCounts[type]++; // (#1388)
        bool res = false;
        for (int i = _len - 1; i >= 0; i--) {
            if (_items[i].type == type) {
                remove(i);
                res = true;
            }
        }
        return res;
    }
    /// get array of icons of specified type
    LineIcon[] findByType(LineIconType type) {
        LineIcon[] res;
        for (int i = 0; i < _len; i++) {
            if (_items[i].type == type)
                res ~= _items[i];
        }
        return res;
    }
    /// true if `icon` (this object) is in the list (#1388)
    bool contains(LineIcon icon) {
        foreach (i; 0 .. _len)
            if (_items[i] is icon)
                return true;
        return false;
    }
    /// true if an icon for `obj` (its `objectParam`) is in the list (#1388)
    bool containsObject(Object obj) {
        foreach (i; 0 .. _len)
            if (_items[i].objectParam is obj)
                return true;
        return false;
    }
    /// the first icon of `type` on `line`, null if none
    LineIcon findByLineAndType(int line, LineIconType type) {
        for (int i = 0; i < _len; i++) {
            if (_items[i].type == type && _items[i].line == line)
                return _items[i];
        }
        return null;
    }
    /// update mark position lines after text change, returns true if any of marks were moved or removed. Both ranges
    /// start at the same position, as in the changes of `EditableContent`; text is left on the end line of
    /// `rangeBefore` after it (its icons go with it, also those of a start line the range starts at column 0 of, #1394)
    bool updateLinePositions(TextRange rangeBefore, TextRange rangeAfter, ref LineIcon[] moved, ref LineIcon[] removed) {
        LineIcon[] joined;
        return updateLinePositions(rangeBefore, rangeAfter, true, moved, removed, joined);
    }

    /// ditto; `endTextLeft`: the end line of `rangeBefore` has text after it, which joins the last new line (#1390).
    /// `joined` gets the icons that went with that text (they are in `moved` too): of the end line, also when it is
    /// the start line and the range starts at column 0 (#1394)
    bool updateLinePositions(TextRange rangeBefore, TextRange rangeAfter, bool endTextLeft, ref LineIcon[] moved,
            ref LineIcon[] removed, ref LineIcon[] joined) {
        moved = null;
        removed = null;
        joined = null;
        bool res = false;
        // whole lines replaced, removed or inserted (all positions at column 0, #1279): the line the old range ends at
        // isn't touched and moves with the following lines; replaced lines keep their icons while new lines remain
        if (rangeBefore.start.pos == 0 && rangeBefore.end.pos == 0 && rangeAfter.end.pos == 0
                && (rangeBefore.end.line > rangeBefore.start.line || rangeAfter.end.line > rangeAfter.start.line)) {
            int first = rangeBefore.start.line;
            int deltaLines = rangeAfter.end.line - rangeBefore.end.line;
            int newLines = rangeAfter.end.line - rangeAfter.start.line;
            for (int i = _len - 1; i >= 0; i--) {
                LineIcon item = _items[i];
                if (item.line < first)
                    continue;
                if (item.line >= rangeBefore.end.line) {
                    if (deltaLines) {
                        item.line += deltaLines;
                        moved ~= item;
                        res = true;
                    }
                } else if (item.line - first >= newLines) {
                    removed ~= item;
                    remove(i);
                    res = true;
                }
            }
            return res;
        }
        // other changes: icons go with the text of their line. The start line keeps its icons while its text before the
        // range stays on it; without such text (the range starts at column 0; #1394: they always stayed) they go with
        // the text after a range within the line, are removed when the end line's text takes the place of the start
        // line, and stay on a line of the new text otherwise. Lines inside the range keep theirs while new lines remain,
        // as above (#1392: they moved by the line count change, even before the range); the end line's text after the
        // range joins the last new line, and its icons go with it unless that line has an icon of the same type (#1390:
        // they were removed); without such text they are removed; the following lines move
        int startLine = rangeBefore.start.line;
        int endLine = rangeBefore.end.line;
        int newEndLine = rangeAfter.end.line;
        int deltaLines = newEndLine - endLine;
        if (!deltaLines)
            return false; // within a line, or lines replaced by as many
        bool startTextLeft = rangeBefore.start.pos > 0;
        LineIcon[] endIcons;
        for (int i = _len - 1; i >= 0; i--) {
            LineIcon item = _items[i];
            if (item.line < startLine || (item.line == startLine && (startTextLeft || !endTextLeft)))
                continue;
            if (item.line == startLine) {
                if (startLine == endLine) {
                    endIcons ~= item; // with the text after the range (#1394)
                    remove(i);
                } else if (newEndLine == startLine) {
                    removed ~= item; // the end line's text takes its place (#1394)
                    remove(i);
                } else {
                    continue; // a line of the new text
                }
            } else if (item.line > endLine) {
                item.line += deltaLines;
                moved ~= item;
            } else if (item.line == endLine && endTextLeft) {
                endIcons ~= item;
                remove(i); // added back below in its place in the list
            } else if (item.line == endLine || item.line >= newEndLine) {
                removed ~= item;
                remove(i);
            } else {
                continue;
            }
            res = true;
        }
        // the types the joined line has before the end line's icons come (two of a type from the end line both move)
        bool[LineIconType.max + 1] taken;
        foreach (i; 0 .. _len)
            if (_items[i].line == newEndLine)
                taken[_items[i].type] = true;
        foreach_reverse (item; endIcons) { // in list order
            if (taken[item.type]) {
                removed ~= item; // still on its line, as the other removed icons
            } else {
                item.line = newEndLine;
                add(item);
                moved ~= item;
                joined ~= item;
            }
        }
        return res;
    }

    LineIcon findNext(LineIconType type, int line, int direction) {
        LineIcon firstBefore;
        LineIcon firstAfter;
        if (direction < 0) {
            // backward
            for (int i = _len - 1; i >= 0; i--) {
                LineIcon item = _items[i];
                if (item.type != type)
                    continue;
                if (!firstBefore && item.line >= line)
                    firstBefore = item;
                else if (!firstAfter && item.line < line)
                    firstAfter = item;
            }
        } else {
            // forward
            for (int i = 0; i < _len; i++) {
                LineIcon item = _items[i];
                if (item.type != type)
                    continue;
                if (!firstBefore && item.line <= line)
                    firstBefore = item;
                else if (!firstAfter && item.line > line)
                    firstAfter = item;
            }
        }
        if (firstAfter)
            return firstAfter;
        return firstBefore;
    }

    @property bool hasBookmarks() {
        for (int i = 0; i < _len; i++) {
            if (_items[i].type == LineIconType.bookmark)
                return true;
        }
        return false;
    }

    void toggleBookmark(int line) {
        LineIcon existing = findByLineAndType(line, LineIconType.bookmark);
        if (existing)
            remove(existing);
        else
            add(new LineIcon(LineIconType.bookmark, line));
    }
}

/// loading an empty file gives one empty line, and editing it works (#756)
unittest {
    import std.file : write, remove, tempDir;
    import std.path : buildPath;
    import std.conv : to;
    import std.process : thisProcessID;
    string fn = buildPath(tempDir, "dlangui-empty-file-test-" ~ to!string(thisProcessID) ~ ".txt");
    write(fn, "");
    scope(exit) remove(fn);
    auto content = new EditableContent(true);
    assert(content.load(fn));
    assert(content.length == 1);
    assert(content.text == ""d);
    auto op = new EditOperation(EditAction.Replace, TextRange(TextPosition(0, 0), TextPosition(0, 0)), ["x"d]);
    assert(content.performOperation(op, null));
    assert(content.length == 1);
    assert(content.text == "x"d);
    // failed load also leaves one empty line
    auto content2 = new EditableContent(true);
    assert(!content2.load(fn ~ ".does-not-exist"));
    assert(content2.length == 1);
}

/// load(filename) keeps the state of the file it read, with the checksum of the bytes (#1276)
unittest {
    import std.file : write, remove, tempDir, exists;
    import std.path : buildPath;
    import std.conv : to;
    import std.process : thisProcessID;
    import std.stdio : File;
    import std.array : replicate;
    import dlangui.core.filewatch : FileState, FileChangeKind, fileChecksum;
    string fn = buildPath(tempDir, "dlangui-atomic-load-test-" ~ to!string(thisProcessID) ~ ".txt");
    write(fn, "one\ntwo\n");
    scope(exit) if (exists(fn)) remove(fn);

    // the state and checksum of what was read; no content copy unless asked
    auto content = new EditableContent(true);
    assert(content.load(fn));
    assert(content.text == "one\ntwo"d); // the final line break doesn't make an empty line
    assert(content.fileState.exists && content.fileState.size == 8 && content.fileState.hasChecksum);
    assert(content.fileState.checksum == fileChecksum(cast(const(ubyte)[])"one\ntwo\n"));
    assert(content.fileState.compareTo(FileState.read(fn, true)) == FileChangeKind.unchanged);
    assert(!content.fileStateUncertain && content.fileContent is null);
    content.keepFileContent = true;
    assert(content.load(fn) && content.fileContent == cast(immutable(ubyte)[])"one\ntwo\n");
    content.keepFileContent = false;
    assert(content.fileContent is null);

    // a file changed while it is read (another program writing it) is read again: the state matches the content.
    // The writer shares the file (as fopen does): std.file.write opens it exclusively, which Windows refuses while
    // the file is open for reading
    void rewrite(string text) {
        auto w = File(fn, "wb");
        w.rawWrite(text);
        w.close();
    }
    int changes = 0;
    EditableContent.testHookAfterRead = (int attempt) {
        if (attempt < 2) {
            changes++;
            rewrite("longer and longer " ~ to!string(attempt) ~ "\n" ~ "x".replicate(attempt + 1));
        }
    };
    assert(content.load(fn));
    assert(changes == 2 && !content.fileStateUncertain);
    assert(content.text == "longer and longer 1\nxx"d);
    assert(content.fileState.compareTo(FileState.read(fn, true)) == FileChangeKind.unchanged);

    // ... and loaded anyway, marked uncertain, when it keeps changing
    EditableContent.testHookAfterRead = (int attempt) {
        rewrite("changing " ~ "y".replicate(attempt + 1));
    };
    assert(content.load(fn));
    assert(content.fileStateUncertain);
    EditableContent.testHookAfterRead = null;

    // a large file is decoded while read: a state without a checksum, no content copy
    write(fn, "big file\n");
    ulong oldMax = EditableContent.maxInMemoryLoadSize;
    EditableContent.maxInMemoryLoadSize = 4;
    scope(exit) EditableContent.maxInMemoryLoadSize = oldMax;
    content.keepFileContent = true;
    assert(content.load(fn) && content.text == "big file"d);
    assert(content.fileState.exists && content.fileState.size == 9 && !content.fileState.hasChecksum);
    assert(content.fileContent is null && !content.fileStateUncertain);
    assert(content.fileState.compareTo(FileState.read(fn)) == FileChangeKind.unchanged);
    EditableContent.maxInMemoryLoadSize = oldMax;

    // content from a stream has no file state; a missing file has a missing one
    {
        auto stream = new FileInputStream(File(fn, "rb"));
        assert(content.load(stream, fn));
        stream.close(); // or the file stays open, and Windows doesn't delete an open file
    }
    assert(!content.fileState.exists && content.fileContent is null);
    // a saved file is the new baseline: comparing with the disk after the own save finds no change
    write(fn, "abc");
    content.keepFileContent = true;
    assert(content.load(fn) && content.fileContent !is null);
    auto op = new EditOperation(EditAction.Replace, TextRange(TextPosition(0, 3), TextPosition(0, 3)), ["def"d]);
    assert(content.performOperation(op, null));
    assert(content.save(fn));
    import std.file : getSize;
    assert(content.fileState.size == getSize(fn) && content.fileState.hasChecksum && !content.fileStateUncertain);
    { static import std.file; assert(content.fileContent == cast(immutable(ubyte)[])std.file.read(fn)); } // saved bytes (#1277)
    assert(content.fileState.compareTo(FileState.read(fn, true)) == FileChangeKind.unchanged);
    content.keepFileContent = false;

    // a save that fails while writing leaves the file as it was, and the text modified (#1277)
    {
        import dlangui.core.files : safeWriteTestHook;
        FileState saved = content.fileState;
        auto op2 = new EditOperation(EditAction.Replace, TextRange(TextPosition(0, 0), TextPosition(0, 0)), ["X"d]);
        assert(content.performOperation(op2, null) && content.modified);
        safeWriteTestHook = (string tmp) { throw new Exception("simulated full disk"); };
        scope (exit) safeWriteTestHook = null;
        assert(!content.save(fn));
        assert(content.modified);
        assert(saved.compareTo(FileState.read(fn, true)) == FileChangeKind.unchanged);
        safeWriteTestHook = null;
        assert(content.save(fn) && !content.modified);
    }

    // a failed load leaves nothing of the previous file: a directory isn't loaded, and has no file state
    assert(content.load(fn) && content.fileState.exists);
    assert(!content.load(tempDir));
    assert(!content.fileState.exists && content.fileContent is null && !content.fileStateUncertain);

    // a pseudo file reporting size 0 loads as stable when nothing changed
    version (linux) {
        if (exists("/proc/self/stat")) {
            assert(content.load("/proc/self/stat") && content.length >= 1);
            assert(!content.fileStateUncertain && content.fileState.size == 0);
        }
    }

    remove(fn);
    assert(!content.load(fn));
    assert(!content.fileState.exists && !content.fileState.unknown);
}

/// a failed load(filename) tells the listeners that the content is replaced, as load(InputStream) does (#1282)
unittest {
    import std.file : write, remove, tempDir, exists;
    import std.exception : ErrnoException;
    import std.path : buildPath;
    import std.conv : to;
    import std.process : thisProcessID;
    import dlangui.core.linestream : TextFileFormat, EncodingType, LineEnding;
    string fn = buildPath(tempDir, "dlangui-load-notify-test-" ~ to!string(thisProcessID) ~ ".txt");
    scope(exit) if (exists(fn)) remove(fn);
    write(fn, "one\ntwo\nthree\n");
    auto content = new EditableContent(true);
    int replaced = 0;
    content.contentChanged = delegate(EditableContent c, EditOperation op, ref TextRange before, ref TextRange after,
            Object source) {
        if (op.action == EditAction.ReplaceContent)
            replaced++;
    };
    scope(exit) content.contentChanged.clear();
    // hook: runs while the file is read, in the failing load only
    void expectFailedLoad(string path, void delegate(int attempt) hook = null) {
        assert(content.load(fn) && content.line(0) == "one"d, path);
        assert(content.save(fn, TextFileFormat(EncodingType.UTF16LE, LineEnding.CRLF, true)), path);
        replaced = 0;
        bool loaded;
        {
            EditableContent.testHookAfterRead = hook;
            scope(exit) EditableContent.testHookAfterRead = null;
            loaded = content.load(path);
        }
        assert(!loaded, path);
        assert(replaced == 1 && content.length == 1 && content.line(0).length == 0, path);
        // the content is the empty text of the new file, not the previous file's (name, format)
        assert(content.filename == path && content._format == TextFileFormat.init, path);
    }
    // not found, and not a file
    expectFailedLoad(fn ~ ".missing");
    expectFailedLoad(tempDir);
    // an error while reading: an I/O error, another exception
    expectFailedLoad(fn, (int attempt) { throw new ErrnoException("simulated read error"); });
    expectFailedLoad(fn, (int attempt) { throw new Exception("simulated failure"); });
}

/// a file with invalid bytes for its encoding loads completely, with U+FFFD for them (#924)
unittest {
    import std.file : write, remove, tempDir;
    import std.path : buildPath;
    import std.conv : to;
    import std.process : thisProcessID;
    string fn = buildPath(tempDir, "dlangui-invalid-chars-test-" ~ to!string(thisProcessID) ~ ".txt");
    write(fn, "line one\ncaf\xE9 two\nline three\n");
    scope(exit) remove(fn);
    auto content = new EditableContent(true);
    assert(content.load(fn));
    assert(content.length == 3 && content.line(1) == "caf\uFFFD two"d && content.line(2) == "line three"d);
    assert(content.invalidCharCount == 1);
    write(fn, "valid\n");
    assert(content.load(fn) && content.invalidCharCount == 0);
    // the count belongs to the loaded content: reset by a failed load and by setting the text
    write(fn, "\xFF\n");
    assert(content.load(fn) && content.invalidCharCount == 1);
    assert(!content.load(fn ~ ".does-not-exist") && content.invalidCharCount == 0);
    assert(content.load(fn) && content.invalidCharCount == 1);
    content.text = "new text"d;
    assert(content.invalidCharCount == 0);
    // positions of the first invalid characters, in one warning message (#944)
    write(fn, "ab\xFF\nc\xFEd\n\x80\n\x81\n");
    assert(content.load(fn) && content.invalidCharCount == 4);
    alias P = LineStream.InvalidCharPosition;
    assert(content.invalidCharPositions == [P(1, 3), P(2, 2), P(3, 1)]);
    assert(EditableContent.invalidCharsMessage("f.txt", 4, content.invalidCharPositions, EncodingType.UTF8)
            == "File f.txt: 4 invalid characters for UTF8 replaced by U+FFFD, first at 1:3, 2:2, 3:1 (and 1 more)");
    assert(EditableContent.invalidCharsMessage("f.txt", 1, [P(2, 4)], EncodingType.UTF16LE)
            == "File f.txt: 1 invalid character for UTF16LE replaced by U+FFFD, at 2:4");
    content.text = "x"d;
    assert(content.invalidCharPositions.length == 0);
    write(fn, "\xFF\n"); // the content the following checks expect
    // saving writes U+FFFD (valid UTF-8), so the saved file loads without replacements
    assert(content.load(fn) && content.invalidCharCount == 1);
    assert(content.save(fn) && content.invalidCharCount == 0);
    assert(content.load(fn) && content.invalidCharCount == 0 && content.line(0) == "\uFFFD"d);
}

/// characters above U+FFFF are saved and loaded in every encoding; a lone surrogate in the text is saved as
/// U+FFFD instead of throwing (#923)
unittest {
    import std.file : remove, tempDir, exists;
    import std.path : buildPath;
    import std.conv : to;
    import std.process : thisProcessID;
    import dlangui.core.linestream : TextFileFormat, EncodingType, LineEnding;
    string fn = buildPath(tempDir, "dlangui-surrogates-test-" ~ to!string(thisProcessID) ~ ".txt");
    scope(exit) if (exists(fn)) remove(fn);
    foreach (enc; [EncodingType.UTF8, EncodingType.UTF16LE, EncodingType.UTF16BE, EncodingType.UTF32LE, EncodingType.UTF32BE]) {
        auto content = new EditableContent(true);
        content.text = "a\U0001F600b\nline 2"d;
        assert(content.save(fn, TextFileFormat(enc, LineEnding.LF, true)), to!string(enc));
        auto loaded = new EditableContent(true);
        assert(loaded.load(fn) && loaded.invalidCharCount == 0, to!string(enc));
        assert(loaded.line(0) == "a\U0001F600b"d && loaded.line(1) == "line 2"d, to!string(enc));
        assert(loaded._format.encoding == enc, to!string(enc));
        // a lone surrogate (not from a file: set as text) can't be encoded: saved as U+FFFD
        // built at run time: DMD 2.100 on Windows rejects a string literal with a surrogate ("invalid UCS-32 char")
        dchar surrogate = 0xD800;
        content.text = ("x"d ~ surrogate ~ "y"d).idup;
        assert(content.save(fn, TextFileFormat(enc, LineEnding.LF, true)), to!string(enc));
        assert(loaded.load(fn) && loaded.line(0) == "x\uFFFDy"d, to!string(enc));
    }
}

/// typing or deleting on the same line after saving marks the content modified (#948)
unittest {
    import std.file : remove, tempDir, exists;
    import std.path : buildPath;
    import std.conv : to;
    import std.process : thisProcessID;
    string fn = buildPath(tempDir, "dlangui-modified-test-" ~ to!string(thisProcessID) ~ ".txt");
    scope(exit) if (exists(fn)) remove(fn);
    auto content = new EditableContent(true);
    content.text = "ab"d;
    assert(!content.modified);
    void type(dchar ch) {
        auto pos = TextPosition(0, cast(int)content.line(0).length);
        assert(content.performOperation(new EditOperation(EditAction.Replace, TextRange(pos, pos), [[ch]]), null));
    }
    void backspace() {
        int len = cast(int)content.line(0).length;
        assert(content.performOperation(new EditOperation(EditAction.Replace,
                TextRange(TextPosition(0, len - 1), TextPosition(0, len)), [""d]), null));
    }
    type('c');
    assert(content.modified);
    assert(content.save(fn));
    assert(!content.modified);
    type('d'); // was merged into the saved operation
    assert(content.modified && content.text == "abcd"d);
    type('e'); // merging after the saved state is fine
    assert(content.modified && content.text == "abcde"d);
    assert(content.save(fn));
    backspace();
    assert(content.modified && content.text == "abcd"d);
    // undo back to the saved state: not modified; redo: modified
    assert(content.undo(null) && !content.modified && content.text == "abcde"d);
    assert(content.redo(null) && content.modified && content.text == "abcd"d);
}

/// after a save to another file, the content belongs to that file: save() writes it, not the old one (#1294)
unittest {
    import std.file : readText, remove, tempDir, exists, write;
    import std.path : buildPath;
    import std.conv : to;
    import std.process : thisProcessID;
    string a = buildPath(tempDir, "dlangui-save-as-a-" ~ to!string(thisProcessID) ~ ".txt");
    string b = buildPath(tempDir, "dlangui-save-as-b-" ~ to!string(thisProcessID) ~ ".txt");
    scope(exit) {
        if (exists(a)) remove(a);
        if (exists(b)) remove(b);
    }
    write(a, "one\n");
    auto content = new EditableContent(true);
    assert(content.load(a) && content.filename == a);
    auto pos = TextPosition(0, 3);
    assert(content.performOperation(new EditOperation(EditAction.Replace, TextRange(pos, pos), ["!"d]), null));
    assert(content.save(b));
    assert(content.filename == b);
    assert(content.performOperation(new EditOperation(EditAction.Replace, TextRange(pos, pos), ["?"d]), null));
    assert(content.save());
    assert(readText(b) == "one?!\n" && readText(a) == "one\n");
    assert(content.checkExternalChange() == FileChangeKind.unchanged);
    // a failed save to another name keeps the file name
    assert(!content.save(buildPath(tempDir, "dlangui-no-such-dir-" ~ to!string(thisProcessID), "c.txt")));
    assert(content.filename == b);
}

/// a failed save (here: a full device) doesn't mark the content saved (#956)
version (linux) unittest {
    import std.file : exists;
    if (!exists("/dev/full"))
        return;
    auto content = new EditableContent(true);
    content.text = "some text"d;
    auto pos = TextPosition(0, 9);
    assert(content.performOperation(new EditOperation(EditAction.Replace, TextRange(pos, pos), ["!"d]), null));
    assert(content.modified);
    assert(!content.save("/dev/full"));
    assert(content.modified);
}

/// undo after deleting a character and then a character with the following line break (#954)
unittest {
    auto content = new EditableContent(true);
    content.text = "abcd\nef"d;
    void del(int l1, int p1, int l2, int p2) {
        assert(content.performOperation(new EditOperation(EditAction.Replace,
                TextRange(TextPosition(l1, p1), TextPosition(l2, p2)), [""d]), null));
    }
    del(0, 2, 0, 3); // "c" (Delete key)
    del(0, 2, 1, 0); // "d" and the line break: was merged with the previous delete as one character
    assert(content.text == "abef"d);
    assert(content.undo(null) && content.text == "abd\nef"d);
    assert(content.undo(null) && content.text == "abcd\nef"d);
    assert(!content.undo(null));
    assert(content.redo(null) && content.text == "abd\nef"d);
    assert(content.redo(null) && content.text == "abef"d);
}

/// typing and deleting around a caret, with undo and redo: no range errors, and undoing everything restores the
/// original text (#954; adjacent small deletes are merged into one undo operation)
unittest {
    import std.random : Random, uniform;
    auto rnd = Random(954);
    immutable dstring original = "first line\nsecond\n\nfourth line here"d;
    foreach (round; 0 .. 50) {
        auto content = new EditableContent(true);
        content.text = original;
        TextPosition caret = TextPosition(0, 0);
        // the position n characters after (n > 0) or before (n < 0) p, a line break counting as one character
        TextPosition move(TextPosition p, int n) {
            for (; n > 0; n--) {
                if (p.pos < content.line(p.line).length)
                    p.pos++;
                else if (p.line + 1 < content.length)
                    p = TextPosition(p.line + 1, 0);
            }
            for (; n < 0; n++) {
                if (p.pos > 0)
                    p.pos--;
                else if (p.line > 0)
                    p = TextPosition(p.line - 1, cast(int)content.line(p.line - 1).length);
            }
            return p;
        }
        foreach (step; 0 .. 200) {
            int r = uniform(0, 20, rnd);
            if (r < 2) {
                caret.line = uniform(0, content.length, rnd);
                caret.pos = uniform(0, cast(int)content.line(caret.line).length + 1, rnd);
            } else if (r < 7) {
                dstring[] text = r == 6 ? [""d, ""d] : ["x"d];
                content.performOperation(new EditOperation(EditAction.Replace, TextRange(caret, caret), text), null);
                caret = r == 6 ? TextPosition(caret.line + 1, 0) : TextPosition(caret.line, caret.pos + 1);
            } else if (r < 17) {
                int n = uniform(1, 3, rnd);
                TextPosition other = move(caret, r < 12 ? n : -n);
                TextRange range = r < 12 ? TextRange(caret, other) : TextRange(other, caret);
                content.performOperation(new EditOperation(EditAction.Replace, range, [""d]), null);
                caret = range.start;
            } else {
                if (r < 19)
                    content.undo(null);
                else
                    content.redo(null);
                caret = TextPosition(0, 0);
            }
        }
        while (content.undo(null)) {}
        assert(content.text == original);
    }
}

// text helpers, positions and ranges (#914); LineIcons.remove when the array is full (#941)
@safe unittest {
    assert(splitDString("a\r\nb\nc"d) == ["a"d, "b"d, "c"d]);
    assert(splitDString("a;;b"d, ';') == ["a"d, ""d, "b"d]);
    assert(concatDStrings(["a"d, "b"d], "\n"d) == "a\nb"d);
    assert(replaceEolsWithSpaces("a\r\nb\nc\rd"d) == "a b c d"d);
    TextPosition p1 = TextPosition(1, 5), p2 = TextPosition(2, 0);
    TextPosition p3 = p1.offset(2);
    assert(p1 < p2 && p3.line == 1 && p3.pos == 7 && p1.toString == "1:5");
    TextRange range = TextRange(p1, p2);
    assert(!range.empty && !range.singleLine && range.lines == 2);
    assert(range.isInside(TextPosition(1, 9)) && !range.isInside(p2) && range.isInsideOrNext(p2));
    TextRange after = TextRange(p2, TextPosition(3, 0));
    TextRange overlapping = TextRange(TextPosition(1, 0), TextPosition(1, 6));
    assert(!range.intersects(after) && range.intersects(overlapping));
    // 16 icons fill the array exactly: removing one cleared _items[16], past the end
    LineIcons icons;
    foreach (i; 0 .. 16)
        icons.add(new LineIcon(LineIconType.bookmark, i));
    assert(icons.length == 16 && icons._items.length == 16);
    assert(icons.remove(0).line == 0 && icons.length == 15 && icons[0].line == 1);
    assert(icons._items[15] is null); // the vacated slot keeps no reference
    assert(icons.findByLineAndType(15, LineIconType.bookmark).line == 15 && icons.findByType(LineIconType.bookmark).length == 15);
}

// revision changes with edits, undo, redo, new content and clear(), not with saving, and differs between content
// objects (#1166)
unittest {
    auto content = new EditableContent(true);
    scope (exit) destroy(content);
    auto other = new EditableContent(true);
    scope (exit) destroy(other);
    assert(content.revision != other.revision);
    content.text = "abc"d;
    ulong last = content.revision;
    bool changed() {
        bool res = content.revision != last;
        last = content.revision;
        return res;
    }
    assert(content.performOperation(new EditOperation(EditAction.Replace,
        TextRange(TextPosition(0, 0), TextPosition(0, 1)), ["x"d]), null));
    assert(changed());
    assert(content.undo(null) && changed());
    assert(content.redo(null) && changed());
    content.notifyContentSaved();
    assert(!changed());
    content.text = "new"d;
    assert(changed());
    content.clear();
    assert(changed());
    assert(content.revision != other.revision);
}

/// combining marks and ZWNJ are parts of words for word selection and moving by words (#1168)
unittest {
    auto content = new EditableContent(false);
    // positions on line 0 (TextPosition.opEquals takes a ref)
    bool word(int pos, int start, int end) {
        TextRange r = content.wordBounds(TextPosition(0, pos));
        return r.start.line == 0 && r.start.pos == start && r.end.line == 0 && r.end.pos == end;
    }
    bool move(int pos, int direction, int expected, bool camelCase = false) {
        TextPosition p = content.moveByWord(TextPosition(0, pos), direction, camelCase);
        return p.line == 0 && p.pos == expected;
    }
    // decomposed "café": 'e' and U+0301
    content.text = "x cafe\u0301 y"d;
    assert(word(3, 2, 7));
    assert(word(6, 2, 7));
    assert(move(2, 1, 7));
    assert(move(7, -1, 2));
    // Devanagari: virama U+094D and vowel sign U+0947 inside the word
    content.text = "\u0928\u092E\u0938\u094D\u0924\u0947 x"d;
    assert(word(0, 0, 6));
    assert(move(0, 1, 6));
    // Persian: ZWNJ U+200C inside the word
    content.text = "\u0645\u06CC\u200C\u062E\u0648\u0627\u0647\u0645 x"d;
    assert(word(1, 0, 8));
    assert(move(0, 1, 8));
    // punctuation and spaces still end words
    content.text = "ab.cd ef"d;
    assert(word(0, 0, 2));
    assert(move(0, 1, 2));
    // but not a joiner in an emoji sequence (man ZWJ woman), or a variation selector after a symbol
    content.text = "\U0001F468\u200D\U0001F469 x"d;
    assert(word(0, 0, 0) && word(1, 1, 1));
    assert(move(0, 1, 3));
    content.text = "abc\u2764\uFE0Fdef"d;
    assert(word(6, 5, 8));
    assert(move(8, -1, 5));
    // camel case parts after a decomposed letter: "caféBar"
    content.text = "cafe\u0301Bar"d;
    assert(move(0, 1, 5, true) && move(8, -1, 5, true));
    assert(move(0, 1, 8));
    // a mark after punctuation stays with it
    content.text = "x.\u0301 y"d;
    assert(move(1, 1, 3) && move(3, -1, 1));
    // a long run of marks stays linear: word selection ends after the 30th mark, moving by words doesn't stop
    // before a mark
    dchar[] zalgo = "a"d.dup;
    foreach (k; 0 .. 100_000)
        zalgo ~= '\u0301';
    content.text = cast(dstring)(zalgo ~ " b"d);
    assert(word(0, 0, 31));
    assert(move(0, 1, 100_001) && move(100_001, -1, 0));
}

// checkExternalChange() and acceptExternalState() (#1278)
unittest {
    import std.file : write, remove, tempDir, exists, setTimes, timeLastModified;
    import std.path : buildPath;
    import std.conv : to;
    import std.datetime : Clock, SysTime, seconds;
    string fn = buildPath(tempDir, "dlangui-check-external-" ~ to!string(Clock.currStdTime) ~ ".txt");
    scope (exit)
        if (exists(fn))
            remove(fn);
    // a file write with a later time, also on file systems with a coarse time
    void rewrite(string text) {
        SysTime t = exists(fn) ? timeLastModified(fn) + 10.seconds : Clock.currTime;
        write(fn, text);
        setTimes(fn, t, t);
    }
    void touch() {
        SysTime t = timeLastModified(fn) + 10.seconds;
        setTimes(fn, t, t);
    }
    auto content = new EditableContent(true);
    assert(content.checkExternalChange() == FileChangeKind.unchanged); // not from a file

    write(fn, "one\ntwo\n");
    assert(content.load(fn));
    assert(content.checkExternalChange() == FileChangeKind.unchanged);
    // touched: the content decides, and becomes the new baseline
    touch();
    assert(content.checkExternalChange() == FileChangeKind.unchanged);
    assert(content.fileState.modified == timeLastModified(fn));
    // same size, other content; other size
    rewrite("one\ntwX\n");
    assert(content.checkExternalChange() == FileChangeKind.modified);
    rewrite("one\ntwo\nthree\n");
    assert(content.checkExternalChange() == FileChangeKind.modified);
    assert(content.checkExternalChange() == FileChangeKind.modified); // until it is accepted or reloaded
    // keep mine: the disk is the baseline, the text stays
    content.acceptExternalState();
    assert(content.checkExternalChange() == FileChangeKind.unchanged);
    assert(content.text == "one\ntwo"d && content.fileState.size == 14 && content.fileState.hasChecksum);
    // deleted; kept; created again
    remove(fn);
    assert(content.checkExternalChange() == FileChangeKind.deleted);
    content.acceptExternalState();
    assert(!content.fileState.exists && content.checkExternalChange() == FileChangeKind.unchanged);
    rewrite("new");
    assert(content.checkExternalChange() == FileChangeKind.created);
    // missing when loaded, then created
    remove(fn);
    assert(!content.load(fn) && content.checkExternalChange() == FileChangeKind.unchanged);
    rewrite("appeared");
    assert(content.checkExternalChange() == FileChangeKind.created);

    // with keepFileContent the bytes are compared exactly, not only their checksum; accepting keeps the disk bytes
    content.keepFileContent = true;
    rewrite("same size");
    assert(content.load(fn));
    touch();
    assert(content.checkExternalChange() == FileChangeKind.unchanged);
    content._fileContent = cast(immutable(ubyte)[])"SAME SIZE"; // as if the checksums collided
    touch();
    assert(content.checkExternalChange() == FileChangeKind.modified);
    content.acceptExternalState();
    assert(content.fileContent == cast(immutable(ubyte)[])"same size");
    content.keepFileContent = false;

    // a file loaded without a checksum (large): a touch counts as modified
    ulong savedLimit = EditableContent.maxInMemoryLoadSize;
    EditableContent.maxInMemoryLoadSize = 4;
    scope (exit)
        EditableContent.maxInMemoryLoadSize = savedLimit;
    assert(content.load(fn) && !content.fileState.hasChecksum);
    touch();
    assert(content.checkExternalChange() == FileChangeKind.modified);
    EditableContent.maxInMemoryLoadSize = savedLimit;

    // a saved file is the baseline
    rewrite("x");
    assert(content.load(fn));
    rewrite("from another program");
    assert(content.checkExternalChange() == FileChangeKind.modified);
    assert(content.save(fn));
    assert(content.checkExternalChange() == FileChangeKind.unchanged);

    // writes through a handle that shares the file: Windows refuses std.file.write while the file is open
    void writeShared(const(char)[] text) {
        auto f = std.stdio.File(fn, "wb");
        f.rawWrite(text);
        f.close();
    }
    // a file rewritten while the check reads it: no baseline from bytes and a time that don't belong together
    rewrite("one\ntwo\n");
    assert(content.load(fn));
    touch();
    EditableContent.testHookAfterRead = (int attempt) {
        if (attempt == 0)
            writeShared("one\ntwX\n");
    };
    FileChangeKind kind = content.checkExternalChange();
    EditableContent.testHookAfterRead = null;
    assert(kind == FileChangeKind.modified);
    assert(content.checkExternalChange() == FileChangeKind.modified);

    // a load while the file keeps changing: its state is known, but the text isn't the file's
    {
        import std.array : replicate;
        content.keepFileContent = true;
        rewrite("v");
        int n = 0;
        EditableContent.testHookAfterRead = (int attempt) { writeShared("v" ~ "x".replicate(++n)); };
        bool loaded = content.load(fn);
        EditableContent.testHookAfterRead = null;
        assert(loaded && content.fileStateUncertain);
        assert(content.checkExternalChange() == FileChangeKind.modified);
        // the file gets the loaded bytes again: verified, no longer uncertain
        writeShared(cast(const(char)[])content.fileContent);
        assert(content.checkExternalChange() == FileChangeKind.unchanged && !content.fileStateUncertain);
        content.keepFileContent = false;
    }

    // a state that can't be read: accepting it keeps the old baseline; a load that failed because of it reports
    // the file as created once it can be read
    version (Posix) {
        import std.file : mkdir, rmdirRecurse, setAttributes;
        import std.conv : octal;
        string dir = fn ~ ".dir";
        mkdir(dir);
        scope (exit) {
            setAttributes(dir, octal!755);
            rmdirRecurse(dir);
        }
        string inner = buildPath(dir, "f.txt");
        write(inner, "inner");
        assert(content.load(inner));
        setAttributes(dir, 0);
        if (FileState.read(inner).unknown) { // not when running as root
            assert(!content.acceptExternalState() && content.fileState.exists && !content.fileState.unknown);
            assert(content.checkExternalChange() == FileChangeKind.unchanged);
            assert(!content.load(inner) && content.fileState.unknown);
            assert(content.checkExternalChange() == FileChangeKind.unchanged);
            setAttributes(dir, octal!755);
            assert(content.checkExternalChange() == FileChangeKind.created);
        }
    }

    // a path longer than MAX_PATH: loaded, and compared by content when touched
    version (Windows) {
        import std.array : replicate;
        import std.file : mkdir, rmdir;
        string longDir = fn ~ "." ~ "d".replicate(150);
        string longName = buildPath(longDir, "f".replicate(60) ~ ".txt");
        assert(longName.length > 260);
        mkdir(longDir);
        scope (exit) {
            if (exists(`\\?\` ~ longName))
                remove(`\\?\` ~ longName);
            rmdir(longDir);
        }
        write(`\\?\` ~ longName, "long");
        assert(content.load(longName) && content.text == "long"d);
        SysTime t = timeLastModified(`\\?\` ~ longName) + 10.seconds;
        setTimes(`\\?\` ~ longName, t, t);
        assert(content.checkExternalChange() == FileChangeKind.unchanged && content.fileState.modified == t);
    }
}

// reloadReplacement(): replacing only the changed lines turns the old lines into the new ones (#1279)
unittest {
    import std.array : join;
    import std.conv : to;
    static class OldLine {
        size_t line;
        this(size_t line) {
            this.line = line;
        }
    }
    dstring[][2][] cases = [
        [["a"d, "b", "c"], ["a"d, "X", "c"]],      // a middle line
        [["a"d, "b"], ["a"d, "b", "c"]],           // appended
        [["a"d, "b", "c"], ["a"d]],                // removed at the end
        [["a"d, "b"], ["X"d, "b"]],                // the first line
        [["b"d], ["a"d, "b"]],                     // inserted at the start
        [["a"d], ["x"d, "y", "z"]],                // all different
        [[""d], ["a"d, "b"]],                      // was empty
        [["a"d, "b"], [""d]],                      // now empty
        [["a"d, "a"], ["a"d]],                     // repeated lines
        [["a"d], ["a"d, "a"]],
        [["a"d, "b", "a"], ["a"d, "a"]],
        [["a"d, "b", "c", "d"], ["a"d, "x", "y", "z", "d"]],
    ];
    foreach (i, c; cases) {
        auto content = new EditableContent(true);
        content.text = c[0].join("\n"d);
        TextRange range;
        dstring[] newContent;
        assert(EditableContent.reloadReplacement(c[0], c[1], range, newContent), to!string(i));
        assert(content.performOperation(new EditOperation(EditAction.Replace, range, newContent), null));
        assert(content.text == c[1].join("\n"d), to!string(i) ~ ": " ~ to!string(content.text));
        assert(content.undo(null) && content.text == c[0].join("\n"d));
        // a bookmark on every old line: the unchanged first and last lines keep theirs at their new positions,
        // and no line has two
        foreach (l; 0 .. c[0].length)
            content.lineIcons.add(new LineIcon(LineIconType.bookmark, cast(int)l, new OldLine(l)));
        assert(content.redo(null));
        size_t prefix = 0;
        while (prefix < c[0].length && prefix < c[1].length && c[0][prefix] == c[1][prefix])
            prefix++;
        size_t suffix = 0;
        while (suffix < c[0].length - prefix && suffix < c[1].length - prefix
                && c[0][$ - 1 - suffix] == c[1][$ - 1 - suffix])
            suffix++;
        size_t[int] iconLine; // new line -> old line of its icon
        foreach (k; 0 .. content.lineIcons.length) {
            LineIcon icon = content.lineIcons[k];
            assert(icon.line >= 0 && icon.line < c[1].length && icon.line !in iconLine,
                    to!string(i) ~ ": icon on line " ~ to!string(icon.line));
            iconLine[icon.line] = (cast(OldLine)icon.objectParam).line;
        }
        foreach (l; 0 .. prefix)
            assert(iconLine.get(cast(int)l, size_t.max) == l, to!string(i));
        foreach (j; 0 .. suffix)
            assert(iconLine.get(cast(int)(c[1].length - 1 - j), size_t.max) == c[0].length - 1 - j,
                    to!string(i) ~ ": " ~ to!string(iconLine));
    }
    TextRange range;
    dstring[] newContent;
    assert(!EditableContent.reloadReplacement(["a"d, "b"], ["a"d, "b"], range, newContent));
}

// reload(): one undoable edit; the history before it stays usable (#1279)
unittest {
    import std.file : write, remove, tempDir, exists;
    import std.path : buildPath;
    import std.conv : to;
    import std.datetime : Clock;
    string fn = buildPath(tempDir, "dlangui-reload-" ~ to!string(Clock.currStdTime) ~ ".txt");
    scope (exit)
        if (exists(fn))
            remove(fn);
    void insertText(EditableContent c, int line, int pos, dstring text) {
        assert(c.performOperation(new EditOperation(EditAction.Replace,
                TextRange(TextPosition(line, pos), TextPosition(line, pos)), [text]), null));
    }
    auto content = new EditableContent(true);
    write(fn, "one\ntwo\nthree\n");
    assert(content.load(fn));
    insertText(content, 1, 0, "X");
    assert(content.save(fn));
    content.lineIcons.add(new LineIcon(LineIconType.bookmark, 2)); // on "three"
    // another program inserts a line; the text has an unsaved edit
    write(fn, "one\nXtwo\nnew\nthree\n");
    insertText(content, 0, 0, "Y");
    assert(content.modified);
    int notifications = 0;
    EditAction lastAction;
    bool savedAtReload, fileStateAtReload;
    content.contentChanged = delegate(EditableContent c, EditOperation op, ref TextRange before, ref TextRange after,
            Object source) {
        notifications++;
        lastAction = op.action;
        if (op.action == EditAction.Reload) {
            // listeners see the reloaded state already: no modified flicker, no stale file state
            savedAtReload = !c.modified;
            fileStateAtReload = c.checkExternalChange() == FileChangeKind.unchanged;
        }
    };
    assert(content.reload());
    assert(content.text == "one\nXtwo\nnew\nthree"d && !content.modified);
    assert(content.checkExternalChange() == FileChangeKind.unchanged);
    assert(notifications == 2 && lastAction == EditAction.SaveContent); // the reload edit, then saved
    assert(savedAtReload && fileStateAtReload);
    // the bookmark moved with its line, which wasn't replaced
    assert(content.lineIcons.findNext(LineIconType.bookmark, 0, 1).line == 3);
    // typing after the reload is a separate undo step
    insertText(content, 3, 5, "!");
    assert(content.modified && content.undo(null));
    assert(content.text == "one\nXtwo\nnew\nthree"d && !content.modified);
    // undo: the text before the reload, with its unsaved edit; then the saved text; then the loaded one
    assert(content.undo(null) && content.text == "Yone\nXtwo\nthree"d && content.modified);
    assert(content.undo(null) && content.text == "one\nXtwo\nthree"d && content.modified);
    assert(content.undo(null) && content.text == "one\ntwo\nthree"d && !content.hasUndo);
    // redo back to the reloaded text, which is the saved state
    foreach (i; 0 .. 3)
        assert(content.redo(null));
    assert(content.text == "one\nXtwo\nnew\nthree"d && !content.modified);
    content.contentChanged.clear();

    // the same content on disk: no edit, the text is saved
    insertText(content, 0, 0, "Z");
    assert(content.undo(null));
    size_t before = content.text.length;
    assert(content.reload() && content.text.length == before && !content.modified);

    // another encoding: the content gets the file's format
    {
        import dlangui.core.linestream : EncodingType;
        ubyte[] utf16 = [0xFF, 0xFE, 'a', 0, '\n', 0, 'b', 0];
        write(fn, utf16);
        content.keepFileContent = true;
        assert(content.reload() && content.text == "a\nb"d && content._format.encoding == EncodingType.UTF16LE);
        assert(content.fileContent == cast(immutable(ubyte)[])utf16);
        content.keepFileContent = false;
    }

    // typing is never merged into the reload step, also when the reload isn't the saved state
    write(fn, "");
    assert(content.reload() && content.text == ""d);
    write(fn, "x");
    assert(content.reload() && content.text == "x"d); // Reload (0,0)-(0,0) -> ["x"]
    insertText(content, 0, 1, "y");
    assert(content.save(fn) && content.undo(null) && content.text == "x"d);
    insertText(content, 0, 1, "z");
    assert(content.undo(null) && content.text == "x"d);

    // a file too large for memory is decoded while read
    {
        ulong savedLimit = EditableContent.maxInMemoryLoadSize;
        EditableContent.maxInMemoryLoadSize = 4;
        scope (exit)
            EditableContent.maxInMemoryLoadSize = savedLimit;
        write(fn, "large\nfile\n");
        assert(content.reload() && content.text == "large\nfile"d);
        assert(!content.fileState.hasChecksum && !content.fileStateUncertain && content.fileState.size == 11);
    }

    // read-only content reloads too
    write(fn, "read only\n");
    content.readOnly = true;
    assert(content.reload() && content.text == "read only"d);
    content.readOnly = false;

    // a file that can't be read: the content stays as it was
    remove(fn);
    assert(!content.reload() && content.text == "read only"d);
    // content that didn't come from a file
    auto other = new EditableContent(true);
    other.text = "no file";
    assert(!other.reload() && other.text == "no file"d);
}

/// measureLine() of a line that doesn't exist is an empty measure, not a range violation (#1330, buggins/dlangide#195)
unittest {
    auto content = new EditableContent(true);
    content.text = "  ab"d;
    auto m = content.measureLine(0);
    assert(m.len == 4 && m.firstNonSpace == 2 && m.lastNonSpace == 3);
    foreach (line; [-1, 1, 5]) {
        m = content.measureLine(line);
        assert(m.len == 0 && m.firstNonSpace == -1 && m.lastNonSpace == -1);
        assert(m.firstNonSpaceX == -1 && m.lastNonSpaceX == -1);
    }
}

/// syntaxSupport can be set on a new content, before any text (#1333: ArrayIndexError in clearTokenProps())
unittest {
    import dlangui.dml.dmlhighlight : DMLSyntaxSupport;
    auto content = new EditableContent(true);
    content.syntaxSupport = new DMLSyntaxSupport("");
    assert(content.length == 1 && content.line(0) == ""d);
    assert(content.lineTokenProps(0).length == 0);
    content.text = "Foo { }"d;
    assert(content.lineTokenProps(0).length == 7);
    // a single line content too
    auto single = new EditableContent(false);
    single.syntaxSupport = new DMLSyntaxSupport("");
    single.text = "x"d;
    assert(single.lineTokenProps(0).length == 1);
    // removing the syntax support drops the token props
    content.syntaxSupport = null;
    assert(content.lineTokenProps(0) is null);
    // clear() leaves no per-line data behind
    content.syntaxSupport = new DMLSyntaxSupport("");
    content.text = "a\nb\nc"d;
    content.clear();
    assert(content.length == 0 && content.editMarks.length == 0 && content.lineTokenProps(0) is null);
    content.syntaxSupport = new DMLSyntaxSupport("");
    content.text = "d"d;
    assert(content.lineTokenProps(0).length == 1 && content.editMarks.length == 1);
}

// a new content (load(), the text setter) is highlighted once, all lines, also by a highlighter that uses the
// changed range; an edit passes its lines (#1340)
unittest {
    import dlangui.core.streams : MemoryInputStream;
    static class RangeSyntax : SyntaxSupport {
        EditableContent _content;
        int[2][] calls;
        @property EditableContent content() { return _content; }
        @property SyntaxSupport content(EditableContent content) { _content = content; return this; }
        void updateHighlight(dstring[] lines, TokenPropString[] props, int changeStartLine, int changeEndLine) {
            calls ~= [changeStartLine, changeEndLine];
            foreach (i; changeStartLine .. changeEndLine)
                foreach (ref p; props[i])
                    p = TokenCategory.Keyword;
        }
        @property bool supportsToggleLineComment() { return false; }
        bool canToggleLineComment(TextRange range) { return false; }
        void toggleLineComment(TextRange range, Object source) {}
        @property bool supportsToggleBlockComment() { return false; }
        bool canToggleBlockComment(TextRange range) { return false; }
        void toggleBlockComment(TextRange range, Object source) {}
        TextPosition findPairedBracket(TextPosition p) { return p; }
        bool supportsSmartIndents() { return false; }
        void applySmartIndent(EditOperation op, Object source) {}
    }
    auto content = new EditableContent(true);
    auto syntax = new RangeSyntax;
    content.syntaxSupport = syntax;
    bool allHighlighted() {
        foreach (i; 0 .. content.length)
            foreach (p; content.lineTokenProps(i))
                if (p != TokenCategory.Keyword)
                    return false;
        return true;
    }
    syntax.calls = null;
    assert(content.load(new MemoryInputStream(cast(ubyte[])"a b\nc d\ne f\n".dup), "t.txt"));
    assert(content.length == 3 && syntax.calls == [[0, 3]] && allHighlighted());
    syntax.calls = null;
    content.text = "x\ny\nz\nw"d;
    assert(syntax.calls == [[0, 4]] && allHighlighted()); // once (it was twice)
    syntax.calls = null;
    auto op = new EditOperation(EditAction.Replace, TextRange(TextPosition(2, 0), TextPosition(2, 1)), ["zz"d]);
    assert(content.performOperation(op, null));
    assert(syntax.calls == [[2, 3]] && allHighlighted());
}

/// undo brings back the line icons the undone edit removed with their lines (reported as moved), redo removes them
/// again; icons set in between move with their lines; an icon an application added again is not added twice (#1388)
unittest {
    static class MarksListener : EditableContentMarksChangeListener {
        LineIcon[] moved, removed;
        void onMarksChange(EditableContent content, LineIcon[] movedMarks, LineIcon[] removedMarks) {
            moved = movedMarks;
            removed = removedMarks;
        }
    }
    auto content = new EditableContent(true);
    scope(exit) destroy(content);
    content.text = "a\nb\nc\nd\ne"d;
    auto listener = new MarksListener();
    content.marksChanged = listener;
    auto bpObject = new Object();
    content.lineIcons.toggleBookmark(1);
    content.lineIcons.add(new LineIcon(LineIconType.breakpoint, 2, bpObject));
    content.lineIcons.toggleBookmark(4);
    LineIcon bookmark = content.lineIcons.findByLineAndType(1, LineIconType.bookmark);
    LineIcon breakpoint = content.lineIcons.findByLineAndType(2, LineIconType.breakpoint);
    // lines 1 and 2 deleted
    content.performOperation(new EditOperation(EditAction.Replace, TextRange(TextPosition(1, 0), TextPosition(3, 0)),
            [""d]), null);
    assert(listener.removed.length == 2 && content.lineIcons.length == 1);
    assert(content.lineIcons.findByLineAndType(2, LineIconType.bookmark)); // the last one moved up
    assert(content.undo(null));
    assert(content.lineIcons.length == 3 && listener.removed.length == 0 && listener.moved.length == 3);
    assert(content.lineIcons.findByLineAndType(1, LineIconType.bookmark) is bookmark);
    assert(content.lineIcons.findByLineAndType(2, LineIconType.breakpoint) is breakpoint && breakpoint.objectParam is bpObject);
    assert(content.lineIcons.findByLineAndType(4, LineIconType.bookmark));
    assert(content.lineIcons[0] is bookmark && content.lineIcons[1] is breakpoint); // sorted
    // redo removes them again, undo brings them back again
    assert(content.redo(null));
    assert(listener.removed.length == 2 && content.lineIcons.length == 1);
    assert(content.undo(null));
    assert(content.lineIcons.length == 3 && content.lineIcons.findByLineAndType(2, LineIconType.breakpoint) is breakpoint);
    // a bookmark set in between moves with its line ("d"); the breakpoint added again by the application: once
    assert(content.redo(null));
    content.lineIcons.toggleBookmark(1);
    content.lineIcons.add(breakpoint);
    assert(content.undo(null));
    assert(content.lineIcons.findByType(LineIconType.bookmark).length == 3 && content.lineIcons.length == 4);
    assert(content.lineIcons.findByLineAndType(3, LineIconType.bookmark) && content.lineIcons.findByLineAndType(1, LineIconType.bookmark) is bookmark);
    assert(content.lineIcons.findByType(LineIconType.breakpoint) == [breakpoint]);
    // a delete within lines (from the middle of line 0 to the start of line 3) removes the icons of the lines
    // between; an edit that removes none keeps nothing for undo
    content.lineIcons.removeByType(LineIconType.bookmark);
    content.lineIcons.removeByType(LineIconType.breakpoint);
    content.lineIcons.toggleBookmark(1);
    content.lineIcons.add(new LineIcon(LineIconType.breakpoint, 2, bpObject));
    content.performOperation(new EditOperation(EditAction.Replace, TextRange(TextPosition(0, 1), TextPosition(3, 0)),
            [""d]), null);
    assert(content.lineIcons.length == 0);
    content.performOperation(new EditOperation(EditAction.Replace, TextPosition(0, 0), "x"d), null);
    assert(content.undo(null) && content.lineIcons.length == 0);
    assert(content.undo(null) && content.lineIcons.length == 2);
    assert(content.lineIcons.findByLineAndType(1, LineIconType.bookmark) && content.lineIcons.findByLineAndType(2, LineIconType.breakpoint));
}

/// an edit a listener makes while an undo is reported is an edit, not an undo (#1388)
unittest {
    static class Editor : EditableContentListener {
        bool once;
        void onContentChange(EditableContent content, EditOperation operation, ref TextRange rangeBefore,
                ref TextRange rangeAfter, Object source) {
            if (once)
                return;
            once = true;
            // deletes line 0 while the undo that restored line 1 is reported
            content.performOperation(new EditOperation(EditAction.Replace, TextRange(TextPosition(0, 0),
                    TextPosition(1, 0)), [""d]), null);
        }
    }
    auto content = new EditableContent(true);
    scope(exit) destroy(content);
    content.text = "a\nb\nc"d;
    content.lineIcons.toggleBookmark(0);
    content.lineIcons.toggleBookmark(1);
    content.performOperation(new EditOperation(EditAction.Replace, TextRange(TextPosition(1, 0), TextPosition(2, 0)),
            [""d]), null);
    auto editor = new Editor();
    content.contentChanged = editor;
    assert(content.undo(null));
    // line 1 and its bookmark came back, then line 0 and its bookmark were deleted by the listener's edit
    assert(content.text == "b\nc"d && content.lineIcons.length == 1);
    assert(content.lineIcons.findByLineAndType(0, LineIconType.bookmark));
    // the listener's edit is undone like any edit: its bookmark comes back
    assert(content.undo(null) && content.text == "a\nb\nc"d && content.lineIcons.length == 2);
}

/// undo and redo put line icons back at the lines they had when removed, not after the application cleared their type
/// or has an icon for the same object; redo puts back the icons undo removed (on lines the edit had inserted) (#1388)
unittest {
    auto content = new EditableContent(true);
    scope(exit) destroy(content);
    content.text = "a\nb\nc\nd"d;
    void deleteLines(int first, int end) {
        content.performOperation(new EditOperation(EditAction.Replace, TextRange(TextPosition(first, 0),
                TextPosition(end, 0)), [""d]), null);
    }
    // at the line it had, also if the object was changed in between
    auto bpObject = new Object();
    auto breakpoint = new LineIcon(LineIconType.breakpoint, 2, bpObject);
    content.lineIcons.add(breakpoint);
    deleteLines(2, 3);
    breakpoint.line = 0;
    assert(content.undo(null) && content.lineIcons.findByLineAndType(2, LineIconType.breakpoint) is breakpoint);
    // not if an icon for the same object was set in between (the application made a new icon for it)
    assert(content.redo(null) && content.lineIcons.length == 0);
    auto again = new LineIcon(LineIconType.breakpoint, 0, bpObject);
    content.lineIcons.add(again);
    assert(content.undo(null) && content.lineIcons.findByType(LineIconType.breakpoint) == [again]);
    // not if the application added it again (a bookmark: no object); it moved with its line
    content.lineIcons.removeByType(LineIconType.breakpoint);
    content.lineIcons.toggleBookmark(1);
    LineIcon bookmark = content.lineIcons.findByLineAndType(1, LineIconType.bookmark);
    deleteLines(1, 2);
    content.lineIcons.add(bookmark);
    assert(content.undo(null) && content.lineIcons.findByType(LineIconType.bookmark) == [bookmark] && bookmark.line == 2);
    content.lineIcons.removeByType(LineIconType.bookmark);
    // not after the application cleared the type (e.g. error marks of a new build); other types still come back
    content.lineIcons.removeByType(LineIconType.breakpoint);
    content.lineIcons.add(new LineIcon(LineIconType.error, 1));
    content.lineIcons.toggleBookmark(2);
    deleteLines(1, 3);
    assert(content.lineIcons.length == 0);
    content.lineIcons.removeByType(LineIconType.error);
    content.lineIcons.add(new LineIcon(LineIconType.error, 0));
    assert(content.undo(null) && content.lineIcons.length == 2);
    assert(content.lineIcons.findByLineAndType(2, LineIconType.bookmark) && !content.lineIcons.findByLineAndType(1, LineIconType.error));
    // pasted lines with a bookmark set on one: undo removes it, redo puts it back, undo removes it again
    content.lineIcons.removeByType(LineIconType.bookmark);
    content.lineIcons.removeByType(LineIconType.error);
    content.performOperation(new EditOperation(EditAction.Replace, TextRange(TextPosition(1, 0), TextPosition(1, 0)),
            ["x"d, "y"d, ""d]), null);
    content.lineIcons.toggleBookmark(2);
    LineIcon pasted = content.lineIcons.findByLineAndType(2, LineIconType.bookmark);
    assert(content.undo(null) && content.lineIcons.length == 0);
    assert(content.redo(null) && content.lineIcons.findByLineAndType(2, LineIconType.bookmark) is pasted);
    assert(content.undo(null) && content.lineIcons.length == 0);
    assert(content.redo(null) && content.lineIcons.length == 1);
}

// LineIcons are sorted by line, then type, whatever the order they were added in (#1389)
unittest {
    LineIcons icons;
    auto bm5 = new LineIcon(LineIconType.bookmark, 5);
    auto bp1 = new LineIcon(LineIconType.breakpoint, 1);
    auto bm3 = new LineIcon(LineIconType.bookmark, 3);
    auto bm7 = new LineIcon(LineIconType.bookmark, 7);
    auto err3 = new LineIcon(LineIconType.error, 3);
    auto bp3 = new LineIcon(LineIconType.breakpoint, 3);
    foreach (icon; [bm5, bp1, bm3, bm7, err3, bp3])
        icons.add(icon);
    LineIcon[] expected = [bp1, bm3, bp3, err3, bm5, bm7];
    assert(icons.length == expected.length);
    foreach (i, icon; expected)
        assert(icons[cast(int)i] is icon);
    // Go to next/previous bookmark picks by list order: the nearest one, not the first added
    assert(icons.findNext(LineIconType.bookmark, 4, 1) is bm5);
    assert(icons.findNext(LineIconType.bookmark, 6, -1) is bm5);
}

/// a change that ends inside a line joins that line's rest to its last new line: the line's icons go with it (unless
/// that line has one of the type), undo and redo move them back and forth; icons of lines inside the changed range
/// stay while new lines remain, else they are removed (#1390, #1392)
unittest {
    static class MarksListener : EditableContentMarksChangeListener {
        LineIcon[] moved, removed;
        void onMarksChange(EditableContent content, LineIcon[] movedMarks, LineIcon[] removedMarks) {
            moved = movedMarks;
            removed = removedMarks;
        }
    }
    auto content = new EditableContent(true);
    scope(exit) destroy(content);
    auto listener = new MarksListener();
    content.marksChanged = listener;
    void replace(int startLine, int startPos, int endLine, int endPos, dstring[] text) {
        content.performOperation(new EditOperation(EditAction.Replace,
                TextRange(TextPosition(startLine, startPos), TextPosition(endLine, endPos)), text), null);
    }
    void setText(dstring text) { // the text setter keeps the icons
        content.text = text;
        foreach (type; [LineIconType.bookmark, LineIconType.breakpoint, LineIconType.error])
            content.lineIcons.removeByType(type);
    }
    // #1390: "c" joins "a"; its bookmark goes with it and sorts before the breakpoint of that line
    setText("a\nb\nc"d);
    auto breakpoint = new LineIcon(LineIconType.breakpoint, 0);
    content.lineIcons.add(breakpoint);
    content.lineIcons.toggleBookmark(2);
    LineIcon bookmark = content.lineIcons.findByLineAndType(2, LineIconType.bookmark);
    replace(0, 1, 2, 0, [""d]);
    assert(content.text == "ac"d);
    assert(content.lineIcons.length == 2 && content.lineIcons[0] is bookmark && bookmark.line == 0);
    assert(listener.moved == [bookmark] && listener.removed.length == 0);
    assert(content.undo(null) && content.text == "a\nb\nc"d);
    assert(bookmark.line == 2 && listener.moved == [bookmark] && content.lineIcons[1] is bookmark);
    assert(content.redo(null) && bookmark.line == 0 && content.lineIcons[0] is bookmark);
    assert(content.undo(null) && bookmark.line == 2 && breakpoint.line == 0 && content.lineIcons.length == 2);
    // a bookmark on the joined line stays; the one of the end line is removed, and comes back with undo
    content.lineIcons.toggleBookmark(0);
    LineIcon first = content.lineIcons.findByLineAndType(0, LineIconType.bookmark);
    replace(0, 1, 2, 0, [""d]);
    assert(content.lineIcons.findByType(LineIconType.bookmark) == [first] && listener.removed == [bookmark]);
    assert(content.undo(null) && first.line == 0 && bookmark.line == 2 && content.lineIcons.length == 3);
    // two icons of a type on the end line both move (one of the joined line's types only blocks); undo: both back
    setText("a\nb\nc"d);
    auto error1 = new LineIcon(LineIconType.error, 2);
    auto error2 = new LineIcon(LineIconType.error, 2);
    content.lineIcons.add(error1);
    content.lineIcons.add(error2);
    replace(0, 1, 2, 0, [""d]);
    assert(error1.line == 0 && error2.line == 0 && content.lineIcons.length == 2 && listener.removed.length == 0);
    assert(content.undo(null) && error1.line == 2 && error2.line == 2 && content.lineIcons.length == 2);
    // no text of the end line left (deleted to its end): its icons are removed, not moved; undo brings them back
    setText("x\nfoo\nbar"d);
    breakpoint = new LineIcon(LineIconType.breakpoint, 2);
    content.lineIcons.add(breakpoint);
    replace(0, 1, 2, 3, [""d]);
    assert(content.text == "x"d && content.lineIcons.length == 0 && listener.removed == [breakpoint]);
    assert(content.undo(null) && content.lineIcons.length == 1 && breakpoint.line == 2);
    // an icon the application moved after the join stays where the application put it
    setText("a\nb\nc\nd"d);
    content.lineIcons.toggleBookmark(2);
    bookmark = content.lineIcons.findByLineAndType(2, LineIconType.bookmark);
    replace(0, 1, 2, 0, [""d]);
    assert(content.text == "ac\nd"d && bookmark.line == 0);
    content.lineIcons.remove(bookmark);
    bookmark.line = 1;
    content.lineIcons.add(bookmark);
    assert(content.undo(null) && content.text == "a\nb\nc\nd"d && bookmark.line == 3); // moved with "d"
    // an undo that joins lines: redo moves the icon back to its line
    setText("ab\nc"d);
    replace(0, 1, 0, 1, [""d, "X"d]);
    assert(content.text == "a\nXb\nc"d);
    content.lineIcons.toggleBookmark(1);
    bookmark = content.lineIcons.findByLineAndType(1, LineIconType.bookmark);
    assert(content.undo(null) && content.text == "ab\nc"d && bookmark.line == 0);
    assert(content.redo(null) && content.text == "a\nXb\nc"d && bookmark.line == 1 && listener.moved == [bookmark]);
    // #1392: lines 3-6 replaced by 2 lines: the bookmark of line 4 is removed, not moved to line 2; the breakpoint of
    // line 6 joins line 4, the error mark of line 7 moves to line 5
    setText("0\n1\n2\n3\n4\n5\n66\n7"d);
    content.lineIcons.add(new LineIcon(LineIconType.error, 3));
    content.lineIcons.toggleBookmark(4);
    content.lineIcons.add(new LineIcon(LineIconType.breakpoint, 6));
    content.lineIcons.add(new LineIcon(LineIconType.error, 7));
    replace(3, 1, 6, 1, ["X"d, "Y"d]);
    assert(content.text == "0\n1\n2\n3X\nY6\n7"d);
    assert(content.lineIcons.length == 3 && listener.removed.length == 1 && listener.removed[0].type == LineIconType.bookmark);
    assert(content.lineIcons[0].line == 3 && content.lineIcons[0].type == LineIconType.error);
    assert(content.lineIcons[1].line == 4 && content.lineIcons[1].type == LineIconType.breakpoint);
    assert(content.lineIcons[2].line == 5 && content.lineIcons[2].type == LineIconType.error);
    assert(content.undo(null) && content.lineIcons.length == 4);
    assert(content.lineIcons.findByLineAndType(4, LineIconType.bookmark) && content.lineIcons.findByLineAndType(6, LineIconType.breakpoint));
    assert(content.lineIcons.findByLineAndType(7, LineIconType.error) && content.lineIcons.findByLineAndType(3, LineIconType.error));
    // replaced by 3 lines: the bookmark of line 4 stays, sorted after the error mark of line 3
    replace(3, 1, 6, 1, ["X"d, "Y"d, "Z"d]);
    assert(content.lineIcons.length == 4 && listener.removed.length == 0);
    assert(content.lineIcons[1].line == 4 && content.lineIcons[1].type == LineIconType.bookmark);
    assert(content.lineIcons[2].line == 5 && content.lineIcons[2].type == LineIconType.breakpoint);
    assert(content.lineIcons[3].line == 6 && content.lineIcons[3].type == LineIconType.error);
    assert(content.undo(null) && content.lineIcons.findByLineAndType(6, LineIconType.breakpoint));
    assert(content.lineIcons.findByLineAndType(4, LineIconType.bookmark) && content.lineIcons.findByLineAndType(7, LineIconType.error));
}

/// a change that starts at column 0 leaves no text of the start line before it: the start line's icons go with the
/// text after a range within the line (a paste at column 0), are removed when the end line's text takes the start
/// line's place, and stay on a line of the new text; undo and redo move them back (#1394)
unittest {
    static class MarksListener : EditableContentMarksChangeListener {
        LineIcon[] moved, removed;
        void onMarksChange(EditableContent content, LineIcon[] movedMarks, LineIcon[] removedMarks) {
            moved = movedMarks;
            removed = removedMarks;
        }
    }
    auto content = new EditableContent(true);
    scope(exit) destroy(content);
    auto listener = new MarksListener();
    content.marksChanged = listener;
    void replace(int startLine, int startPos, int endLine, int endPos, dstring[] text) {
        content.performOperation(new EditOperation(EditAction.Replace,
                TextRange(TextPosition(startLine, startPos), TextPosition(endLine, endPos)), text), null);
    }
    LineIcon bp1, bp3;
    void setText(dstring text, bool both = true) { // with breakpoints on lines 1 and 3 (or only 1)
        content.text = text; // keeps the icons
        content.lineIcons.removeByType(LineIconType.breakpoint);
        content.lineIcons.removeByType(LineIconType.bookmark);
        bp1 = new LineIcon(LineIconType.breakpoint, 1);
        bp3 = new LineIcon(LineIconType.breakpoint, 3);
        content.lineIcons.add(bp1);
        if (both)
            content.lineIcons.add(bp3);
    }
    // delete from the start of line 1 into line 3: the rest of line 3 takes line 1's place, with its breakpoint
    setText("l0\nl1\nl2\nl3x\nl4"d);
    replace(1, 0, 3, 2, [""d]);
    assert(content.text == "l0\nx\nl4"d);
    assert(content.lineIcons.findByType(LineIconType.breakpoint) == [bp3] && bp3.line == 1 && listener.removed == [bp1]);
    assert(content.undo(null) && content.text == "l0\nl1\nl2\nl3x\nl4"d);
    assert(bp1.line == 1 && bp3.line == 3 && content.lineIcons[0] is bp1 && content.lineIcons[1] is bp3);
    assert(content.redo(null) && content.lineIcons.findByType(LineIconType.breakpoint) == [bp3] && bp3.line == 1);
    assert(content.undo(null) && bp1.line == 1 && bp3.line == 3 && content.lineIcons.length == 2);
    // also without an icon on the end line: line 1's text is gone
    setText("l0\nl1\nl2\nl3x\nl4"d, false);
    replace(1, 0, 3, 2, [""d]);
    assert(content.lineIcons.length == 0 && listener.removed == [bp1]);
    assert(content.undo(null) && content.lineIcons.findByType(LineIconType.breakpoint) == [bp1] && bp1.line == 1);
    // replaced by two lines: line 1 is a line of the new text and keeps its breakpoint; line 3's joins line 2
    setText("l0\nl1\nl2\nl3x\nl4"d);
    replace(1, 0, 3, 2, ["A"d, "B"d]);
    assert(content.text == "l0\nA\nBx\nl4"d && bp1.line == 1 && bp3.line == 2 && content.lineIcons.length == 2);
    assert(content.undo(null) && bp1.line == 1 && bp3.line == 3);
    // a paste at column 0: the line's text moves after the pasted text, with its breakpoint; undo and redo
    setText("l0\nl1\nl2"d, false);
    replace(1, 0, 1, 0, ["X"d, "Y"d]);
    assert(content.text == "l0\nX\nYl1\nl2"d && bp1.line == 2 && listener.moved == [bp1]);
    assert(content.undo(null) && content.text == "l0\nl1\nl2"d && bp1.line == 1 && listener.moved == [bp1]);
    assert(content.redo(null) && bp1.line == 2);
    assert(content.undo(null) && bp1.line == 1 && content.lineIcons.length == 1);
    // into an empty line: no text moves, the breakpoint stays; in the middle of a line: it stays with the text before
    setText("l0\n\nl2"d, false);
    replace(1, 0, 1, 0, ["X"d, "Y"d]);
    assert(content.text == "l0\nX\nY\nl2"d && bp1.line == 1);
    setText("l0\nl1\nl2"d, false);
    replace(1, 1, 1, 1, ["X"d, "Y"d]);
    assert(content.text == "l0\nlX\nY1\nl2"d && bp1.line == 1);
}

// mixed line endings are kept, and follow their lines (#1508)
unittest {
    import std.exception : assertThrown;
    static EditableContent loaded(string text) {
        auto content = new EditableContent(true);
        assert(content.load(new MemoryInputStream(cast(ubyte[])text.dup), "test"));
        return content;
    }
    static string saved(EditableContent content) {
        return cast(string)content.encodeText("test", content._format).idup;
    }
    static void replace(EditableContent content, int line, int pos, int endLine, int endPos, dstring[] text...) {
        content.performOperation(new EditOperation(EditAction.Replace,
                TextRange(TextPosition(line, pos), TextPosition(endLine, endPos)), text), null);
    }
    // an edit, its undo and its redo
    static void check(string before, string after, int line, int pos, int endLine, int endPos, dstring[] text...) {
        auto content = loaded(before);
        scope(exit) destroy(content);
        replace(content, line, pos, endLine, endPos, text);
        assert(saved(content) == after, saved(content));
        content.undo(null);
        assert(saved(content) == before, saved(content));
        content.redo(null);
        assert(saved(content) == after, saved(content));
        content.undo(null);
        assert(saved(content) == before, saved(content));
    }
    // saved as loaded; LF and CR without CRLF, and as many CR as LF beside CRLF, are mixed too
    foreach (text; ["a\r\nb\nc\n", "a\nb\rc", "a\r\nb\nc\r", "a\r\r\nb\n", "a\r\n\nb", "\n\r\n"]) {
        auto content = loaded(text);
        scope(exit) destroy(content);
        assert(content.hasMixedLineEndings && content.lineEnding == LineEnding.MIXED);
        assert(saved(content) == text, text);
    }
    // one kind, or none: not mixed, saved as before
    foreach (c; [["a\nb", "a\nb\n"], ["a\r\nb\r\n", "a\r\nb\r\n"], ["a\rb\r", "a\rb\r"],
            ["a", SYSTEM_LINE_ENDING == LineEnding.CRLF ? "a\r\n" : "a\n"]]) {
        auto content = loaded(c[0]);
        scope(exit) destroy(content);
        assert(!content.hasMixedLineEndings && content.lineEnding != LineEnding.MIXED);
        assert(saved(content) == c[1], c[0]);
    }
    enum M = "a\r\nb\nc\rd";
    check(M, "aX\r\nb\nc\rd", 0, 1, 0, 1, "X"d);                 // within a line
    check(M, "a\r\n\r\nb\nc\rd", 0, 1, 0, 1, ""d, ""d);           // Enter at the end of a line
    check(M, "a\r\nb\n1\n2\nc\rd", 1, 1, 1, 1, ""d, "1"d, "2"d);  // more lines
    check(M, "a\r\nb\nc\rd\r", 3, 1, 3, 1, ""d, ""d);              // after the last line, which has no line end
    check(M, "a\r\nb\nc\rd\re", 3, 1, 3, 1, ""d, "e"d);
    check(M, "ab\nc\rd", 0, 1, 1, 0, ""d);                         // joined lines
    check(M, "a\r\nc\rd", 1, 0, 2, 0, ""d);                       // a deleted line
    check(M, "a\r\nb\nc", 2, 1, 3, 1, ""d);                       // the last line
    check(M, "\ta\r\n\tb\n\tc\rd", 0, 0, 2, 1, "\ta"d, "\tb"d, "\tc"d); // indented lines
    check(M, "x\r\ny\ny2\ny3\nz\rd", 0, 0, 2, 1, "x"d, "y"d, "y2"d, "y3"d, "z"d); // more lines than before
    check(M, "x", 0, 0, 3, 1, "x"d);                              // everything
    // converted: an edit that can be undone, and leaves the text, its positions and the caret alone
    auto content = loaded(M);
    scope(exit) destroy(content);
    immutable revision = content.revision;
    assert(content.convertLineEndings(LineEnding.CRLF) && content.modified && !content.hasMixedLineEndings);
    assert(saved(content) == "a\r\nb\r\nc\r\nd\r\n" && content.revision == revision);
    assert(!content.convertLineEndings(LineEnding.CRLF)); // nothing to do
    replace(content, 1, 1, 1, 1, ""d, "new"d);
    content.undo(null);
    content.undo(null);
    assert(saved(content) == M && !content.modified);
    content.redo(null);
    assert(content.lineEnding == LineEnding.CRLF && content.modified);
    content.undo(null);
    // an edit before the conversion is undone after it
    replace(content, 0, 0, 1, 0, ""d);
    content.convertLineEndings(LineEnding.LF);
    content.undo(null);
    content.undo(null);
    assert(saved(content) == M);
    content.readOnly = true;
    assertThrown(content.convertLineEndings(LineEnding.LF));
    content.readOnly = false;
    // a new text has no mixed line endings any more
    content.text = "a\nb"d;
    assert(!content.hasMixedLineEndings && content.lineEnding == LineEnding.UNKNOWN);
}

// mixed line endings in files: saved, reloaded, with one line ending in another format (#1508)
unittest {
    import std.file : read, remove, tempDir, write;
    import std.path : buildPath;
    import std.process : thisProcessID;
    string fn = buildPath(tempDir, "dlangui-line-endings-test-" ~ to!string(thisProcessID) ~ ".txt");
    write(fn, "a\r\nb\nc\n");
    scope(exit) remove(fn);
    auto content = new EditableContent(true);
    scope(exit) destroy(content);
    assert(content.load(fn) && content.save() && read(fn) == "a\r\nb\nc\n" && content.hasMixedLineEndings);
    // reloaded: the file's, undone with the text
    write(fn, "a\nb\r\nc\r\nd\r\n");
    assert(content.reload() && content.save() && read(fn) == "a\nb\r\nc\r\nd\r\n");
    content.undo(null);
    assert(content.save() && read(fn) == "a\r\nb\nc\n");
    content.redo(null);
    assert(content.save() && read(fn) == "a\nb\r\nc\r\nd\r\n");
    // only the line endings changed
    write(fn, "a\nb\nc\r\nd\n");
    assert(content.reload() && !content.modified && content.save() && read(fn) == "a\nb\nc\r\nd\n");
    write(fn, "a\nb\nc\nd\n");
    assert(content.reload() && !content.hasMixedLineEndings && content.save() && read(fn) == "a\nb\nc\nd\n");
    // redone over line endings that were saved or read since: modified
    write(fn, "a\r\nb\n");
    assert(content.load(fn) && content.convertLineEndings(LineEnding.LF) && content.save() && !content.modified);
    write(fn, "a\r\nb\r\n");
    assert(content.reload() && !content.modified);
    content.undo(null);
    assert(content.modified);
    content.redo(null);
    assert(content.lineEnding == LineEnding.LF && content.modified);
    assert(content.save() && !content.modified && read(fn) == "a\nb\n");
    // a file that doesn't exist after one with CRLF: an empty text, not modified
    write(fn, "a\r\n");
    assert(content.load(fn) && !content.load(fn ~ ".missing") && !content.modified);
    // an edit that is redone and undone after a reload that changed only the line endings
    write(fn, "a\r\nb\nc\n");
    assert(content.load(fn));
    content.performOperation(new EditOperation(EditAction.Replace,
            TextRange(TextPosition(0, 1), TextPosition(1, 0)), [""d]), null);
    content.undo(null);
    write(fn, "a\nb\r\nc\n");
    assert(content.reload() && content.redo(null) && content.text == "ab\nc"d && content.undo(null));
    assert(!content.modified && content.save() && read(fn) == "a\nb\r\nc\n");
    // a new text after a conversion isn't modified
    content.convertLineEndings(LineEnding.CR);
    content.text = "x"d;
    assert(!content.modified);
    // saved with one line ending, in UTF-16 with each line's own
    write(fn, "a\r\nb\n");
    assert(content.load(fn));
    assert(content.save(fn, TextFileFormat(EncodingType.UTF16LE, LineEnding.MIXED, false)));
    assert(read(fn) == cast(ubyte[])"a\0\r\0\n\0b\0\n\0");
    assert(content.save(fn, TextFileFormat(EncodingType.UTF8, LineEnding.LF, false)));
    assert(read(fn) == "a\nb\n" && !content.hasMixedLineEndings && content.lineEnding == LineEnding.LF);
}
