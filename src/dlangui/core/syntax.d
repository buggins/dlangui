// Written in the D programming language.

/**
Common code of the syntax supports for editors: paired brackets, comments and smart indent.

A simple language derives its syntax support from SyntaxSupportBase and implements `updateHighlight()`; with
`lineCommentStart`, or `blockCommentStart`, `blockCommentEnd` and `findComments()` its comments can be toggled.

Synopsis:

----
import dlangui.core.syntax;

class IniSyntaxSupport : SyntaxSupportBase {
    override void updateHighlight(dstring[] lines, TokenPropString[] props, int changeStartLine, int changeEndLine) {
        foreach (i, line; lines)
            props[i][] = line.length && line[0] == ';' ? TokenCategory.Comment : TOKEN_UNKNOWN;
    }
    override protected @property dstring lineCommentStart() { return ";"d; }
}
----

Copyright: Vadim Lopatin, 2026
License:   Boost License 1.0
*/
module dlangui.core.syntax;

import dlangui.core.editable;

/// a comment in the text, see `SyntaxSupportBase.findComments()`
struct TextComment {
    /// the comment with its comment characters
    TextRange range;
    /// a block comment, not a line comment
    bool block;
    /// a block comment that has its end
    bool closed;
}

/// Base class for syntax supports: everything but the highlighting itself
abstract class SyntaxSupportBase : SyntaxSupport {

    protected EditableContent _content;

    /// returns editable content
    override @property EditableContent content() { return _content; }
    /// set editable content
    override @property SyntaxSupport content(EditableContent content) {
        _content = content;
        return this;
    }

    /// categorize characters in content by token types; `props` of unchanged lines still have their old values
    abstract override void updateHighlight(dstring[] lines, TokenPropString[] props, int changeStartLine, int changeEndLine);

    // ---- brackets ----

    /// true for one of `(){}[]`
    static bool isBracket(dchar ch) @safe pure nothrow @nogc {
        return pairedBracket(ch) != 0;
    }
    /// the other bracket of a pair, 0 if `ch` isn't one of `(){}[]`
    static dchar pairedBracket(dchar ch) @safe pure nothrow @nogc {
        return pairedChar("(){}[]"d, ch);
    }
    /// true for one of `({[`
    static bool isOpenBracket(dchar ch) @safe pure nothrow @nogc {
        return ch == '(' || ch == '{' || ch == '[';
    }
    /// true for one of `)}]`
    static bool isCloseBracket(dchar ch) @safe pure nothrow @nogc {
        return ch == ')' || ch == '}' || ch == ']';
    }

    private static dchar pairedChar(dstring pairs, dchar ch) @safe pure nothrow @nogc {
        foreach (i, c; pairs) {
            if (c == ch)
                return pairs[i ^ 1];
        }
        return 0;
    }

    /// the brackets `findPairedBracket()` matches: each opening one is followed by its closing one
    protected @property dstring bracketPairs() {
        return "(){}[]"d;
    }

    /// goes to the next (`dir` > 0) or previous bracket of the code and returns it, 0 if there are no more
    protected dchar nextBracket(int dir, ref TextPosition p) {
        for (;;) {
            immutable TextPosition oldpos = p;
            p = dir < 0 ? _content.prevCharPos(p) : _content.nextCharPos(p);
            if (p == oldpos)
                return 0;
            if (tokenCategory(_content.tokenProp(p)) == TokenCategory.Op) {
                dchar ch = _content[p];
                if (pairedChar(bracketPairs, ch))
                    return ch;
            }
        }
    }

    /// returns the position of the bracket paired with the one at `p`; `p` if there is none, or if there is no bracket of
    /// the code at `p`
    override TextPosition findPairedBracket(TextPosition p) {
        if (p.line < 0 || p.line >= content.length)
            return p;
        dstring s = content.line(p.line);
        if (p.pos < 0 || p.pos >= s.length || tokenCategory(content.tokenProp(p)) != TokenCategory.Op)
            return p;
        dstring pairs = bracketPairs;
        dchar expected = pairedChar(pairs, s[p.pos]);
        if (!expected)
            return p;
        static bool isOpening(dstring pairs, dchar ch) {
            foreach (i, c; pairs) {
                if (c == ch)
                    return i % 2 == 0;
            }
            return false;
        }
        immutable TextPosition startPos = p;
        immutable bool forward = isOpening(pairs, s[p.pos]);
        dchar[] stack = [expected];
        for (;;) {
            immutable dchar ch = nextBracket(forward ? 1 : -1, p);
            if (!ch) // no more brackets
                return startPos;
            if (isOpening(pairs, ch) == forward) {
                stack ~= pairedChar(pairs, ch);
            } else {
                if (stack[$ - 1] != ch)
                    return startPos;
                stack.length--;
                if (!stack.length)
                    return p;
            }
        }
    }

    // ---- comments ----

    /// the characters that start a line comment; null: the language has none
    protected @property dstring lineCommentStart() { return null; }
    /// the characters that start a block comment; null: the language has none
    protected @property dstring blockCommentStart() { return null; }
    /// the characters that end a block comment
    protected @property dstring blockCommentEnd() { return null; }
    /// true if removing a block comment removes repeated characters behind its start too: `/** text */`
    protected @property bool hasDocBlockComments() { return true; }

    /// Returns the comments that have a character in `range` (the end of a line counts as a character), in their order.
    /// Only for block comments: without them toggling line comments doesn't need it.
    protected TextComment[] findComments(TextRange range) {
        return null;
    }

    /// returns the comment at `pos`, with an empty range if there is none
    protected TextComment commentAt(TextPosition pos) {
        auto comments = findComments(TextRange(pos, pos.offset(1)));
        return comments.length ? comments[0] : TextComment.init;
    }

    /// true if `pos` is in a block comment, not at its start
    protected bool isInsideBlockComment(TextPosition pos) {
        immutable TextComment comment = commentAt(pos);
        return comment.block && pos > comment.range.start && pos < comment.range.end;
    }

    /// return true if toggle line comment is supported for file type
    override @property bool supportsToggleLineComment() {
        return lineCommentStart.length > 0;
    }

    /// return true if can toggle line comments for specified text range
    override bool canToggleLineComment(TextRange range) {
        if (!supportsToggleLineComment)
            return false;
        immutable TextRange r = content.fullLinesRange(range);
        return !isInsideBlockComment(r.start) && !isInsideBlockComment(r.end);
    }

    /// true if there is only a line comment in the line
    protected bool isLineComment(dstring s) {
        import std.algorithm.searching : startsWith;
        foreach (i, ch; s) {
            if (ch != ' ' && ch != '\t')
                return s[i .. $].startsWith(lineCommentStart);
        }
        return false;
    }

    /// makes a line comment, whose comment characters are at `commentX`
    protected dstring commentLine(dstring s, int commentX) {
        dstring res;
        int x = 0;
        bool commented = false;
        foreach (ch; s) {
            if (ch == '\t') {
                immutable int newX = (x + _content.tabSize) / _content.tabSize * _content.tabSize;
                if (!commented && newX >= commentX) {
                    commented = true;
                    if (newX != commentX) {
                        // replace tab with space
                        for (; x <= commentX; x++)
                            res ~= ' ';
                    } else {
                        res ~= ch;
                        x = newX;
                    }
                    res ~= lineCommentStart;
                    x += cast(int)lineCommentStart.length;
                } else {
                    res ~= ch;
                    x = newX;
                }
            } else {
                if (!commented && x == commentX) {
                    commented = true;
                    res ~= lineCommentStart;
                    x += cast(int)lineCommentStart.length;
                }
                res ~= ch;
                x++;
            }
        }
        if (!commented) {
            for (; x < commentX; x++)
                res ~= ' ';
            res ~= lineCommentStart;
        }
        return res;
    }

    /// remove single line comment from beginning of line
    protected dstring uncommentLine(dstring s) {
        import std.algorithm.searching : countUntil;
        immutable ptrdiff_t p = s.countUntil(lineCommentStart);
        if (p < 0)
            return s;
        s = s[0 .. p] ~ s[p + lineCommentStart.length .. $];
        foreach (ch; s) {
            if (ch != ' ' && ch != '\t')
                return s;
        }
        return null;
    }

    /// toggle line comments for specified text range
    override void toggleLineComment(TextRange range, Object source) {
        if (!canToggleLineComment(range))
            return;
        TextRange r = content.fullLinesRange(range);
        int lineCount = r.end.line - r.start.line;
        bool noEolAtEndOfRange = false;
        if (lineCount == 0 || r.end.pos > 0) {
            noEolAtEndOfRange = true;
            lineCount++;
        }
        int minLeftX = -1;
        bool hasComments = false;
        bool hasNoComments = false;
        foreach (i; r.start.line .. r.start.line + lineCount) {
            immutable TextLineMeasure m = content.measureLine(i);
            if (m.empty)
                continue;
            if (minLeftX < 0 || minLeftX > m.firstNonSpaceX)
                minLeftX = m.firstNonSpaceX;
            if (isLineComment(content.line(i)))
                hasComments = true;
            else
                hasNoComments = true;
        }
        if (minLeftX < 0)
            minLeftX = 0;
        dstring[] dsttext;
        foreach (i; r.start.line .. r.start.line + lineCount) {
            dstring s = content.line(i);
            dsttext ~= hasNoComments || !hasComments ? commentLine(s, minLeftX) : uncommentLine(s);
        }
        if (!noEolAtEndOfRange)
            dsttext ~= ""d;
        _content.performOperation(new EditOperation(EditAction.Replace, r, dsttext), source);
    }

    /// return true if toggle block comment is supported for file type
    override @property bool supportsToggleBlockComment() {
        return blockCommentStart.length > 0;
    }

    /// return true if can toggle block comments for specified text range
    override bool canToggleBlockComment(TextRange range) {
        return supportsToggleBlockComment && (!removableComment(range).empty || canAddBlockComment(range));
    }

    /// range of the block comment that has both ends of `range` in it, empty if there is none
    private TextRange removableComment(TextRange range) {
        immutable TextComment start = commentAt(range.start);
        if (!start.block || !start.closed || commentAt(range.end).range != start.range)
            return TextRange.init;
        return start.range;
    }

    /// true if the text of `range` can be put into a block comment
    protected bool canAddBlockComment(TextRange range) {
        if (range.empty)
            return false;
        foreach (comment; findComments(range)) {
            if (comment.block)
                return false; // disable until nested comments support is implemented
            if (comment.range.isInside(range.start) || comment.range.isInside(range.end))
                return false;
        }
        return true;
    }

    /// toggle block comments for specified text range
    override void toggleBlockComment(TextRange range, Object source) {
        if (!supportsToggleBlockComment)
            return;
        immutable TextRange comment = removableComment(range);
        if (!comment.empty)
            removeBlockComment(comment, source);
        else if (canAddBlockComment(range))
            addBlockComment(range, source);
    }

    private void addBlockComment(TextRange range, Object source) {
        dstring[] text = content.rangeText(range).dup;
        text[0] = blockCommentStart ~ text[0];
        text[$ - 1] ~= blockCommentEnd;
        _content.performOperation(new EditOperation(EditAction.Replace, range, text), source);
    }

    private void removeBlockComment(TextRange comment, Object source) {
        dstring[] text = content.rangeText(comment).dup;
        text[$ - 1] = text[$ - 1][0 .. $ - blockCommentEnd.length];
        size_t start = blockCommentStart.length;
        if (hasDocBlockComments) {
            while (start < text[0].length && text[0][start] == text[0][start - 1])
                start++;
        }
        text[0] = text[0][start .. $];
        _content.performOperation(new EditOperation(EditAction.Replace, comment, text), source);
    }

    // ---- smart indent ----

    /// true while the edit of a smart indent is performed: it isn't indented itself
    protected bool _opInProgress;

    /// performs an edit of a smart indent
    protected void performIndentOperation(EditOperation op, Object source) {
        _opInProgress = true;
        scope (exit)
            _opInProgress = false; // also if it throws: else no more smart indents
        _content.performOperation(op, source);
    }

    /// replaces `range`, the indent of the new line of `enter`, with `text`; the caret goes behind it. Does nothing if both
    /// are right already: it would be a step to undo
    protected void performNewLineIndent(EditOperation enter, TextRange range, dstring[] text, Object source) {
        if (_content.rangeText(range) != text || enter.newRange.end != range.end)
            performIndentOperation(new EditOperation(EditAction.Replace, range, text), source);
    }

    /// returns true if smart indent is supported
    override bool supportsSmartIndents() {
        return true;
    }

    /// Enter: the new line gets the indent of the line before, one tab more after a `{`
    protected void applyNewLineSmartIndent(EditOperation op, Object source) {
        import std.algorithm.searching : startsWith;
        immutable int line = op.newRange.end.line;
        if (line == 0)
            return; // not for first line
        int prevLine = line - 1;
        immutable TextLineMeasure lineMeasurement = _content.measureLine(line);
        TextLineMeasure prevLineMeasurement = _content.measureLine(prevLine);
        immutable bool prevLineSpaceOnly = prevLineMeasurement.empty && prevLineMeasurement.len;
        while (prevLineMeasurement.empty && prevLine > 0) {
            prevLine--;
            prevLineMeasurement = _content.measureLine(prevLine);
        }
        if (lineMeasurement.firstNonSpaceX < 0 || lineMeasurement.firstNonSpaceX > prevLineMeasurement.firstNonSpaceX)
            return;
        dstring prevLineText = _content.line(prevLine);
        TokenPropString prevLineTokenProps = _content.lineTokenProps(prevLine);
        dchar lastOpChar = 0;
        for (int j = prevLineMeasurement.lastNonSpace; j >= 0; j--) {
            immutable cat = j < prevLineTokenProps.length ? tokenCategory(prevLineTokenProps[j]) : 0;
            if (cat == TokenCategory.Op) {
                lastOpChar = prevLineText[j];
                break;
            } else if (cat != TokenCategory.Comment && cat != TokenCategory.WhiteSpace) {
                break;
            }
        }
        int spacex = prevLineMeasurement.firstNonSpaceX;
        auto startPos = TextPosition(line, 0);
        auto endPos = TextPosition(line, lineMeasurement.firstNonSpace >= 0 ? lineMeasurement.firstNonSpace : 0);
        immutable TextPosition open = _content.line(line)[endPos.pos .. $].startsWith("}"d) ? findPairedBracket(endPos) : endPos;
        if (open != endPos)
            spacex = _content.measureLine(open.line).firstNonSpaceX; // as when the brace is typed
        else if (lastOpChar == '{')
            spacex = _content.nextTab(spacex);
        dstring[] newContent = [_content.fillSpace(spacex)];
        if (prevLineSpaceOnly) {
            // clear spaces from previous line
            startPos.line--;
            newContent = ""d ~ newContent;
        }
        performNewLineIndent(op, TextRange(startPos, endPos), newContent, source);
    }

    /// `}` typed as the first character of a line: the line gets the indent of the line with the `{`
    protected void applyClosingCurlySmartIndent(EditOperation op, Object source) {
        immutable int line = op.newRange.end.line;
        immutable TextPosition p2 = findPairedBracket(op.newRange.start);
        if (p2 == op.newRange.start || p2.line > op.newRange.start.line)
            return;
        immutable TextLineMeasure lineMeasurement = _content.measureLine(line);
        immutable int spacex = _content.measureLine(p2.line).firstNonSpaceX;
        if (lineMeasurement.firstNonSpace != op.newRange.start.pos)
            return; // not in beginning of line
        if (lineMeasurement.firstNonSpaceX == spacex)
            return;
        auto range = TextRange(TextPosition(line, 0), TextPosition(line, lineMeasurement.firstNonSpace + 1));
        performIndentOperation(new EditOperation(EditAction.Replace, range, _content.fillSpace(spacex) ~ "}"d), source);
    }

    /// apply smart indent, if supported
    override void applySmartIndent(EditOperation op, Object source) {
        if (_opInProgress)
            return;
        if (op.isInsertNewLine) {
            // Enter key pressed - new line inserted or splitted
            applyNewLineSmartIndent(op, source);
        } else if (op.singleChar == '}') {
            // } entered - probably need unindent
            applyClosingCurlySmartIndent(op, source);
        }
    }
}

/// A language with only its highlighting and the characters of its line comments
unittest {
    static class HashSyntax : SyntaxSupportBase {
        override void updateHighlight(dstring[] lines, TokenPropString[] props, int changeStartLine, int changeEndLine) {
            foreach (i, line; lines)
                props[i][] = line.length && line[0] == '"' ? TokenCategory.String : TokenCategory.Op;
        }
        override protected @property dstring lineCommentStart() { return "#"d; }
    }
    auto content = new EditableContent(true);
    scope (exit)
        destroy(content);
    auto syntax = new HashSyntax;
    content.text = "a(\n\"(\n[)])\n  b\n\n    c"d;
    content.syntaxSupport = syntax;
    static TextPosition at(int line, int pos) { return TextPosition(line, pos); }
    int[] paired(int line, int pos) {
        immutable p = syntax.findPairedBracket(at(line, pos));
        return [p.line, p.pos];
    }
    // not closed in the right order; the one in the string isn't a bracket
    assert(paired(0, 1) == [0, 1]);
    assert(paired(1, 1) == [1, 1]);
    assert(paired(2, 0) == [2, 0]);
    content.text = "a(\n\"(\n[])\n  b\n\n    c"d;
    assert(paired(0, 1) == [2, 2]);
    assert(paired(2, 2) == [0, 1]);
    assert(paired(2, 1) == [2, 0]);
    // comments
    auto range = TextRange(at(3, 1), at(5, 2));
    assert(!syntax.supportsToggleBlockComment && !syntax.canToggleBlockComment(range));
    assert(syntax.supportsToggleLineComment && syntax.canToggleLineComment(range));
    syntax.toggleLineComment(range, null);
    assert(content.lines[3 .. 6] == ["  #b"d, "  #"d, "  #  c"d]);
    syntax.toggleLineComment(range, null);
    assert(content.lines[3 .. 6] == ["  b"d, ""d, "    c"d]);
}
