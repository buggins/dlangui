// Written in the D programming language.

/**
Syntax highlight for XML in editors: themes and state drawables of DlangUI, SVG, project files.

Synopsis:

----
import dlangui.core.xmlsyntax;

editor.content.syntaxSupport = new XMLSyntaxSupport();
----

Names of elements are marked as keywords, names of attributes as `Identifier_Member`, references (`&lt;`) as characters.
Marked as errors: elements that aren't closed, end tags without a start tag, attributes without a quoted value and
other markup that isn't well-formed.

Copyright: Vadim Lopatin, 2026
License:   Boost License 1.0
*/
module dlangui.core.xmlsyntax;

import dlangui.core.editable;
import dlangui.core.syntax;

/// Syntax highlight for XML
class XMLSyntaxSupport : SyntaxSupportBase {

    override protected @property dstring blockCommentStart() { return "<!--"d; }
    override protected @property dstring blockCommentEnd() { return "-->"d; }
    override protected @property bool hasDocBlockComments() { return false; }
    override protected @property dstring bracketPairs() { return "<>()[]"d; }

    /// categorize characters in content by token types
    override void updateHighlight(dstring[] lines, TokenPropString[] props, int changeStartLine, int changeEndLine) {
        // a change can affect all following lines; the old marks of unchanged lines are still there
        foreach (ref p; props)
            p[] = TOKEN_UNKNOWN;
        XmlParser(lines, props).parse();
    }

    private Markup[] parseContent() {
        auto parser = XmlParser(content.lines.dup);
        parser.parse();
        return parser.items;
    }

    override protected TextComment[] findComments(TextRange range) {
        TextComment[] res;
        foreach (ref item; parseContent()) {
            if (item.kind == Markup.Kind.comment && item.range.intersects(range))
                res ~= TextComment(item.range, true, item.finished);
        }
        return res;
    }

    /// a comment can't contain `--` or end with `-`, and can't be inside of other markup
    override protected bool canAddBlockComment(TextRange range) {
        import std.algorithm.searching : canFind, endsWith;
        if (!super.canAddBlockComment(range))
            return false;
        dstring[] text = content.rangeText(range);
        foreach (line; text) {
            if (line.canFind("--"d))
                return false;
        }
        if (text[$ - 1].endsWith("-"d))
            return false;
        foreach (ref item; parseContent()) {
            if (item.contains(range.start) || item.contains(range.end))
                return false;
        }
        return true;
    }

    /// Enter: the new line gets the indent of its place in the document, one tab more in an element that starts in the
    /// line before
    override protected void applyNewLineSmartIndent(EditOperation op, Object source) {
        immutable int line = op.newRange.end.line;
        if (line == 0)
            return; // not for first line
        immutable TextLineMeasure before = content.measureLine(line - 1);
        immutable TextLineMeasure measure = content.measureLine(line);
        dstring indent;
        if (before.empty && !measure.empty)
            indent = content.line(line - 1); // Enter in front of the text of a line: it moves down with its indent
        else
            indent = content.fillSpace(newLineIndent(line));
        auto range = TextRange(TextPosition(line, 0), TextPosition(line, measure.empty ? measure.len : measure.firstNonSpace));
        dstring[] text = [indent];
        if (before.empty && !measure.empty)
            range.end.pos = 0; // spaces behind the caret are a part of its indent
        if (before.empty && before.len) {
            // clear spaces from previous line
            range.start.line--;
            text = ""d ~ text;
        }
        performNewLineIndent(op, range, text, source);
    }

    /// indent of a new line, in spaces
    private int newLineIndent(int line) {
        import std.algorithm.searching : startsWith;
        int prevLine = line - 1;
        while (prevLine > 0 && content.lineIsEmpty(prevLine))
            prevLine--;
        int indentOf(int i) {
            return content.measureLine(i).firstNonSpaceX;
        }
        auto items = parseContent();
        immutable start = TextPosition(line, 0);
        // the markup the new line is in, and the last one before it
        int last = -1;
        foreach (i, ref item; items) {
            if (item.range.start >= start)
                break;
            if (item.contains(start)) {
                immutable bool nested = item.kind != Markup.Kind.comment && item.kind != Markup.Kind.cdata
                        && item.range.start.line == prevLine;
                if (item.kind != Markup.Kind.declaration || i + 1 == items.length || items[i + 1].range.start >= start)
                    return nested ? content.nextTab(indentOf(prevLine)) : indentOf(prevLine);
                continue; // in a doctype, behind other declarations
            }
            last = cast(int)i;
        }
        if (last < 0)
            return indentOf(prevLine);
        // the element the new line is in
        int parent = items[last].parent;
        if (items[last].kind == Markup.Kind.startTag)
            parent = last;
        else if (items[last].match >= 0)
            parent = items[items[last].match].parent;
        // a line that starts with an end tag
        immutable TextLineMeasure measure = content.measureLine(line);
        if (parent >= 0 && !measure.empty && content.line(line)[measure.firstNonSpace .. $].startsWith("</"d)) {
            immutable tagStart = TextPosition(line, measure.firstNonSpace);
            foreach (ref item; items[last + 1 .. $]) {
                if (item.range.start == tagStart && item.match >= 0)
                    parent = item.match;
            }
            return indentOf(items[parent].range.start.line);
        }
        if (parent >= 0 && items[parent].range.end.line == prevLine)
            return content.nextTab(indentOf(items[parent].range.start.line));
        // behind a tag in several lines, or an element
        immutable TextPosition end = items[last].range.end;
        if (end.line == prevLine && content.measureLine(prevLine).lastNonSpace < end.pos)
            return indentOf(items[items[last].match >= 0 ? items[last].match : last].range.start.line);
        return indentOf(prevLine);
    }

    /// the `>` of an end tag typed: if the line starts with the tag, it gets the indent of the line with the start tag
    override void applySmartIndent(EditOperation op, Object source) {
        if (_opInProgress)
            return;
        if (op.isInsertNewLine)
            applyNewLineSmartIndent(op, source);
        else if (op.singleChar == '>')
            applyEndTagSmartIndent(op.newRange.end, source);
    }

    private void applyEndTagSmartIndent(TextPosition end, Object source) {
        immutable TextLineMeasure measure = content.measureLine(end.line);
        dstring s = content.line(end.line);
        if (measure.empty || measure.firstNonSpace + 1 >= end.pos || s[measure.firstNonSpace] != '<'
                || s[measure.firstNonSpace + 1] != '/')
            return;
        auto items = parseContent();
        immutable start = TextPosition(end.line, measure.firstNonSpace);
        foreach (ref item; items) {
            if (item.range.start != start)
                continue;
            if (item.range.end != end || item.match < 0 || items[item.match].range.start.line == end.line)
                return;
            immutable int indent = content.measureLine(items[item.match].range.start.line).firstNonSpaceX;
            if (indent == measure.firstNonSpaceX)
                return;
            // with the tag: the caret stays behind it
            performIndentOperation(new EditOperation(EditAction.Replace, TextRange(TextPosition(end.line, 0), end),
                    content.fillSpace(indent) ~ s[measure.firstNonSpace .. end.pos]), source);
            return;
        }
    }
}

/// a tag, a comment or other markup
private struct Markup {
    enum Kind : ubyte {
        startTag,
        emptyTag, /// `<a/>`
        endTag,
        comment,
        cdata,
        instruction, /// `<?name ... ?>`
        declaration, /// `<!DOCTYPE ...>`, `<!ENTITY ...>`
    }
    Kind kind;
    /// from the `<` to behind the `>`, or as far as it could be parsed
    TextRange range;
    /// it has its end
    bool finished;
    TextRange name;
    /// index of the start tag of the element it is in, -1: none
    int parent = -1;
    /// end tag: index of its start tag, -1: none
    int match = -1;

    /// true if `p` is inside, not at one of the ends
    bool contains(TextPosition p) const {
        return p > range.start && (p < range.end || (!finished && p == range.end));
    }
}

/// Goes through the text of an XML file once; continues behind errors with the next `<`
private struct XmlParser {
    private dstring[] _lines;
    /// where to mark the characters, null: nowhere
    private TokenPropString[] _marks;
    /// all markup, ordered by the start. Only declarations have other ones inside
    Markup[] items;

    private TextPosition _p;
    /// index of the start tag of the current element, -1: none
    private int _current = -1;
    /// number of open elements by name
    private int[dstring] _open;

    this(dstring[] lines, TokenPropString[] marks = null) {
        _lines = lines;
        _marks = marks;
    }

    void parse() {
        while (!atEnd) {
            if (ch == '<')
                parseMarkup();
            else if (ch == '&')
                parseReference();
            else
                next();
        }
        closeUntil(-1);
    }

    private @property bool atEnd() {
        return _p.line >= cast(int)_lines.length;
    }

    /// the current character, '\n' at the end of a line, 0 at the end of the text
    private @property dchar ch() {
        if (atEnd)
            return 0;
        return _p.pos < _lines[_p.line].length ? _lines[_p.line][_p.pos] : '\n';
    }

    private void next() {
        if (_p.pos < _lines[_p.line].length) {
            _p.pos++;
        } else {
            _p.line++;
            _p.pos = 0;
        }
    }

    private bool startsWith(dstring s) {
        static import std.algorithm.searching;
        return !atEnd && std.algorithm.searching.startsWith(_lines[_p.line][_p.pos .. $], s);
    }

    private void mark(TextPosition start, TextPosition end, TokenCategory category) {
        if (!_marks)
            return;
        for (; start < end; start = TextPosition(start.line + 1, 0))
            _marks[start.line][start.pos .. start.line == end.line ? end.pos : $] = category;
    }

    /// marks characters of the current line and goes behind them
    private void take(int length, TokenCategory category) {
        mark(_p, _p.offset(length), category);
        _p.pos += length;
    }

    /// goes behind the next `s`, or to the end of the text and returns false
    private bool skipBehind(dstring s) {
        import std.algorithm.searching : countUntil;
        while (!atEnd) {
            immutable ptrdiff_t n = _lines[_p.line][_p.pos .. $].countUntil(s);
            if (n >= 0) {
                _p.pos += cast(int)(n + s.length);
                return true;
            }
            _p = TextPosition(_p.line + 1, 0);
        }
        return false;
    }

    private void skipSpaces() {
        while (ch == ' ' || ch == '\t' || ch == '\n')
            next();
    }

    private static bool isNameStart(dchar ch) {
        return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || ch == '_' || ch == ':'
                || (ch >= 0xC0 && ch != 0xD7 && ch != 0xF7);
    }

    private static bool isNameChar(dchar ch) {
        return isNameStart(ch) || (ch >= '0' && ch <= '9') || ch == '-' || ch == '.' || ch == 0xB7;
    }

    /// goes behind the name at the current position, returns its range
    private TextRange takeName(TokenCategory category) {
        immutable start = _p;
        while (isNameChar(ch))
            _p.pos++;
        mark(start, _p, category);
        return TextRange(start, _p);
    }

    private dstring textOf(TextRange range) {
        return _lines[range.start.line][range.start.pos .. range.end.pos];
    }

    /// starts a new item at the current position, returns its index
    private int begin(Markup.Kind kind) {
        Markup item;
        item.kind = kind;
        item.range = TextRange(_p, _p);
        item.parent = _current;
        items ~= item;
        return cast(int)items.length - 1;
    }

    private void end(int item, bool finished) {
        items[item].finished = finished;
        // at the end of the text: behind the last character
        items[item].range.end = atEnd ? TextPosition(cast(int)_lines.length - 1, cast(int)_lines[$ - 1].length) : _p;
    }

    /// closes the elements inside of `item`, -1: all; their end tags are missing
    private void closeUntil(int item) {
        for (; _current != item; _current = items[_current].parent) {
            mark(items[_current].name.start, items[_current].name.end, TokenCategory.Error);
            _open[textOf(items[_current].name)]--;
        }
    }

    private void parseMarkup() {
        if (startsWith("<!--"d))
            parseComment();
        else if (startsWith("<![CDATA["d))
            parseCData();
        else if (startsWith("<!"d))
            parseDeclaration();
        else if (startsWith("<?"d))
            parseInstruction();
        else if (startsWith("</"d))
            parseEndTag();
        else if (_p.pos + 1 < _lines[_p.line].length && isNameStart(_lines[_p.line][_p.pos + 1]))
            parseStartTag();
        else
            take(1, TokenCategory.Error);
    }

    private void parseComment() {
        immutable int item = begin(Markup.Kind.comment);
        _p.pos += 4;
        end(item, skipBehind("-->"d));
        mark(items[item].range.start, items[item].range.end, TokenCategory.Comment);
    }

    private void parseCData() {
        immutable int item = begin(Markup.Kind.cdata);
        take(3, TokenCategory.Op);
        take(5, TokenCategory.Keyword);
        take(1, TokenCategory.Op);
        immutable start = _p;
        immutable bool finished = skipBehind("]]>"d);
        end(item, finished);
        immutable textEnd = finished ? _p.offset(-3) : items[item].range.end;
        mark(start, textEnd, TokenCategory.String);
        if (finished)
            mark(textEnd, _p, TokenCategory.Op);
    }

    private void parseInstruction() {
        immutable int item = begin(Markup.Kind.instruction);
        take(2, TokenCategory.Op);
        immutable name = takeName(TokenCategory.Keyword);
        items[item].name = name;
        if (textOf(name) == "xml"d || textOf(name) == "xml-stylesheet"d) {
            end(item, parseAttributes(true));
            return;
        }
        immutable start = _p;
        immutable bool finished = skipBehind("?>"d);
        end(item, finished);
        immutable textEnd = finished ? _p.offset(-2) : items[item].range.end;
        mark(start, textEnd, TokenCategory.String);
        if (finished)
            mark(textEnd, _p, TokenCategory.Op);
    }

    private void parseStartTag() {
        immutable int item = begin(Markup.Kind.startTag);
        take(1, TokenCategory.Op);
        items[item].name = takeName(TokenCategory.Keyword);
        immutable bool finished = parseAttributes(false);
        end(item, finished);
        if (finished && _p.pos >= 2 && _lines[_p.line][_p.pos - 2 .. _p.pos] == "/>"d) {
            items[item].kind = Markup.Kind.emptyTag;
            return;
        }
        if (!finished)
            mark(items[item].name.start, items[item].name.end, TokenCategory.Error);
        _current = item;
        _open.update(textOf(items[item].name), () => 1, (ref int n) => n + 1);
    }

    private void parseEndTag() {
        immutable int item = begin(Markup.Kind.endTag);
        take(2, TokenCategory.Op);
        immutable name = takeName(TokenCategory.Keyword);
        items[item].name = name;
        skipSpaces();
        immutable bool finished = ch == '>';
        if (finished)
            take(1, TokenCategory.Op);
        end(item, finished);
        if (_open.get(textOf(name), 0) > 0) {
            int start = _current;
            while (textOf(items[start].name) != textOf(name))
                start = items[start].parent;
            closeUntil(start);
            _open[textOf(name)]--;
            _current = items[start].parent;
            items[item].match = start;
        }
        if (!finished || items[item].match < 0)
            mark(name.empty ? items[item].range.start : name.start, name.end, TokenCategory.Error);
    }

    /// attributes and the end of a tag, or of an instruction; false if it has no end
    private bool parseAttributes(bool instruction) {
        for (;;) {
            skipSpaces();
            if (atEnd || ch == '<')
                return false;
            if (instruction ? startsWith("?>"d) : startsWith("/>"d)) {
                take(2, TokenCategory.Op);
                return true;
            }
            if (ch == '>' && !instruction) {
                take(1, TokenCategory.Op);
                return true;
            }
            if (ch == '"' || ch == '\'') {
                parseValue(TokenCategory.Error); // without a name
            } else if (isNameStart(ch)) {
                immutable name = takeName(TokenCategory.Identifier_Member);
                skipSpaces();
                if (ch != '=') {
                    mark(name.start, name.end, TokenCategory.Error);
                    continue;
                }
                immutable equals = _p;
                take(1, TokenCategory.Op);
                skipSpaces();
                if (ch == '"' || ch == '\'')
                    parseValue(TokenCategory.String);
                else
                    mark(equals, equals.offset(1), TokenCategory.Error); // the value isn't quoted, or missing
            } else {
                take(1, TokenCategory.Error);
            }
        }
    }

    /// a quoted value of an attribute. It can't contain a `<`: one without its end doesn't take the tags behind it
    private void parseValue(TokenCategory category) {
        immutable start = _p;
        immutable dchar quote = ch;
        next();
        while (!atEnd && ch != quote && ch != '<')
            next();
        if (ch != quote) {
            if (atEnd || _p.line != start.line)
                _p = TextPosition(start.line, cast(int)_lines[start.line].length);
            mark(start, _p, TokenCategory.Error_InvalidString);
            return;
        }
        next();
        immutable end = _p;
        mark(start, end, category);
        if (category != TokenCategory.String)
            return;
        for (_p = start; _p < end;) {
            if (ch == '&')
                parseReference();
            else
                next();
        }
    }

    /// `&name;`, `&#10;`, `&#x0A;`
    private void parseReference() {
        import std.ascii : isDigit, isHexDigit;
        immutable dstring s = _lines[_p.line];
        size_t i = _p.pos + 1;
        size_t start = i;
        if (i < s.length && s[i] == '#') {
            immutable bool hex = i + 1 < s.length && s[i + 1] == 'x';
            start = i = i + (hex ? 2 : 1);
            while (i < s.length && (hex ? isHexDigit(s[i]) : isDigit(s[i])))
                i++;
        } else if (i < s.length && isNameStart(s[i])) {
            while (i < s.length && isNameChar(s[i]))
                i++;
        }
        if (i > start && i < s.length && s[i] == ';')
            take(cast(int)(i + 1 - _p.pos), TokenCategory.Character);
        else
            take(1, TokenCategory.Error);
    }

    /// `<!DOCTYPE name SYSTEM "file" [ declarations ]>` and the declarations in it
    private void parseDeclaration() {
        import std.algorithm.comparison : among;
        immutable int item = begin(Markup.Kind.declaration);
        take(2, TokenCategory.Op);
        immutable name = takeName(TokenCategory.Keyword);
        items[item].name = name;
        immutable bool doctype = textOf(name) == "DOCTYPE"d;
        if (!doctype && !textOf(name).among("ELEMENT"d, "ATTLIST"d, "ENTITY"d, "NOTATION"d))
            mark(items[item].range.start, name.end, TokenCategory.Error);
        bool first = true; // the declared name follows
        bool inDeclarations; // between `[` and `]`
        for (;;) {
            skipSpaces();
            if (atEnd)
                break;
            if (inDeclarations && ch == '<') {
                if (startsWith("<!--"d))
                    parseComment();
                else if (startsWith("<?"d))
                    parseInstruction();
                else if (startsWith("<!"d) && !startsWith("<!DOCTYPE"d)) // not nested: a file has one at most
                    parseDeclaration();
                else
                    break; // an unfinished doctype
            } else if (ch == '<') {
                break;
            } else if (ch == '>' && !inDeclarations) {
                take(1, TokenCategory.Op);
                end(item, true);
                return;
            } else if (doctype && ch == (inDeclarations ? ']' : '[')) {
                take(1, TokenCategory.Op);
                inDeclarations = !inDeclarations;
            } else if (ch == '"' || ch == '\'') {
                parseLiteral();
            } else if (ch == '#') {
                take(1, TokenCategory.Keyword); // #REQUIRED
                takeName(TokenCategory.Keyword);
            } else if (ch == '%' && _p.pos + 1 < _lines[_p.line].length && isNameStart(_lines[_p.line][_p.pos + 1])) {
                take(1, TokenCategory.Character); // %name;
                takeName(TokenCategory.Character);
                if (ch == ';')
                    take(1, TokenCategory.Character);
            } else if (isNameChar(ch)) {
                immutable word = takeName(TokenCategory.Identifier);
                if (first)
                    mark(word.start, word.end, TokenCategory.Identifier_Class);
                else if (textOf(word).among("SYSTEM"d, "PUBLIC"d, "NDATA"d, "CDATA"d, "ID"d, "IDREF"d, "IDREFS"d, "ENTITY"d,
                        "ENTITIES"d, "NMTOKEN"d, "NMTOKENS"d, "NOTATION"d, "EMPTY"d, "ANY"d))
                    mark(word.start, word.end, TokenCategory.Keyword);
                first = false;
            } else {
                take(1, ch.among('(', ')', '|', ',', '*', '+', '?', '%') ? TokenCategory.Op : TokenCategory.Error);
            }
        }
        end(item, false);
        mark(name.start, name.end, TokenCategory.Error);
    }

    /// a quoted string of a declaration, it can contain `<`
    private void parseLiteral() {
        immutable start = _p;
        immutable dstring quote = _lines[_p.line][_p.pos .. _p.pos + 1];
        next();
        if (skipBehind(quote)) {
            mark(start, _p, TokenCategory.String);
        } else {
            _p = TextPosition(start.line, cast(int)_lines[start.line].length);
            mark(start, _p, TokenCategory.Error_InvalidString);
        }
    }
}

version (unittest) {
    /// `text` with a letter for each marked character, '.' for others: k keyword, o operator, a attribute, s string,
    /// r reference, c comment, i identifier, n declared name, E error
    private string xmlMarks(dstring text) {
        import std.algorithm.searching : canFind;
        auto content = new EditableContent(true);
        scope (exit)
            destroy(content);
        content.text = text;
        content.syntaxSupport = new XMLSyntaxSupport();
        string res;
        foreach (line; 0 .. content.length) {
            if (line)
                res ~= "|";
            foreach (p; content.lineTokenProps(line)) {
                switch (p) {
                    case TokenCategory.Keyword: res ~= 'k'; break;
                    case TokenCategory.Op: res ~= 'o'; break;
                    case TokenCategory.Identifier_Member: res ~= 'a'; break;
                    case TokenCategory.String: res ~= 's'; break;
                    case TokenCategory.Character: res ~= 'r'; break;
                    case TokenCategory.Comment: res ~= 'c'; break;
                    case TokenCategory.Identifier: res ~= 'i'; break;
                    case TokenCategory.Identifier_Class: res ~= 'n'; break;
                    case TOKEN_UNKNOWN: res ~= '.'; break;
                    default:
                        assert(tokenCategory(p) == TokenCategory.Error);
                        res ~= 'E';
                        break;
                }
            }
        }
        return res;
    }

    private void checkMarks(dstring text, string expected, size_t line = __LINE__) {
        import core.exception : AssertError;
        immutable string res = xmlMarks(text);
        if (res != expected)
            throw new AssertError(res ~ " instead of " ~ expected, __FILE__, line);
    }

    /// what is in the editor after typing `typed` ('\n': Enter) at the '^' of `text`; the result has a '^' at the caret
    private dstring typeInXml(dstring text, dchar typed) {
        import std.string : indexOf;
        static class Editor : EditableContentListener {
            TextPosition caret;
            override void onContentChange(EditableContent content, EditOperation operation, ref TextRange rangeBefore,
                    ref TextRange rangeAfter, Object source) {
                caret = rangeAfter.end;
                content.applySmartIndent(operation, this);
            }
        }
        auto content = new EditableContent(true);
        scope (exit)
            destroy(content);
        auto caret = TextPosition(0, 0);
        dstring[] lines = splitDString(text);
        foreach (i, ref line; lines) {
            immutable p = line.indexOf('^');
            if (p >= 0) {
                caret = TextPosition(cast(int)i, cast(int)p);
                line = line[0 .. p] ~ line[p + 1 .. $];
            }
        }
        content.text = concatDStrings(lines, "\n"d);
        content.syntaxSupport = new XMLSyntaxSupport();
        auto editor = new Editor;
        content.contentChanged = editor;
        dstring[] insert = typed == '\n' ? [""d, ""d] : [""d ~ typed];
        content.performOperation(new EditOperation(EditAction.Replace, TextRange(caret, caret), insert), editor);
        caret = editor.caret;
        content.contentChanged.disconnect(editor);
        content.performOperation(new EditOperation(EditAction.Replace, TextRange(caret, caret), "^"d), null);
        return content.text;
    }

    private void checkTyping(dstring text, dchar typed, dstring expected, size_t line = __LINE__) {
        import core.exception : AssertError;
        import std.utf : toUTF8;
        immutable dstring res = typeInXml(text, typed);
        if (res != expected)
            throw new AssertError(toUTF8("\n"d ~ res ~ "\ninstead of\n"d ~ expected), __FILE__, line);
    }
}

/// Markup that is well-formed
unittest {
    checkMarks(""d, "");
    checkMarks("<a>x</a>"d, "oko.ooko");
    checkMarks("<a/>"d, "okoo");
    checkMarks("<a b = '1>' c=\"\" />"d, "ok.a.o.ssss.aoss.oo");
    checkMarks("<a\n  b\n=\n'x\ny'\n></a\n>"d, "ok|..a|o|ss|ss|oook|o");
    checkMarks("<x:a-1.b xml:c='d'/>"d, "okkkkkkk.aaaaaosssoo");
    checkMarks("&lt; <a b='x&#10;y&#xAf;'/>"d, "rrrr.ok.aossrrrrrsrrrrrrsoo");
    checkMarks("<!-- <a>\n - &x --><b/>"d, "cccccccc|cccccccccokoo");
    checkMarks("<![CDATA[<a>&\n]]></b>]]><c/>"d, "oookkkkkossss|oooooEo...okoo");
    checkMarks("<?xml version='1.0'?>"d, "ookkk.aaaaaaaosssssoo");
    checkMarks("<?php a<b ?>"d, "ookkksssssoo");
    checkMarks("<!DOCTYPE html>"d, "ookkkkkkk.nnnno");
    checkMarks("<!DOCTYPE a SYSTEM 'b<' [\n<!ENTITY c 'd'> %e;\n<!ELEMENT a (#PCDATA|b)*>\n<!-- ] -->\n]><a/>"d,
            "ookkkkkkk.n.kkkkkk.ssss.o|ookkkkkk.n.ssso.rrr|ookkkkkkk.n.okkkkkkkoiooo|cccccccccc|oookoo");
    checkMarks("<\u0444 \u0444='1'/>"d, "ok.aosssoo");
}

/// Errors, and what follows them
unittest {
    checkMarks("<a><b></a><c/>"d, "okooEoookookoo");
    checkMarks("<a></b></a>"d, "okoooEoooko");
    checkMarks("<a>"d, "oEo");
    checkMarks("<a "d, "oE.");
    checkMarks("<a <b/></a>"d, "oE.okooooko");
    checkMarks("</a <b/>"d, "ooE.okoo");
    checkMarks("</>"d, "EEo");
    checkMarks("< a&b & c"d, "E..E..E..");
    checkMarks("<a b c=1 'd' e= />"d, "ok.E.aEE.EEE.aE.oo");
    checkMarks("<a b=\"c>\n<d/></a>"d, "oE.aoEEE|okooooko");
    checkMarks("<a b='c\n d='e'/>"d, "oE.aoss|ssssEEEE");
    checkMarks("<!-- a"d, "cccccc");
    checkMarks("<!foo>"d, "EEEEEo");
    checkMarks("<!DOCTYPE a <b/>"d, "ooEEEEEEE.n.okoo");
    checkMarks("<![CDATA[ a"d, "oookkkkkoss");
}

/// Brackets of the markup, not those in values and comments
unittest {
    auto content = new EditableContent(true);
    scope (exit)
        destroy(content);
    auto syntax = new XMLSyntaxSupport();
    content.text = "<a b='>'><!-- > --><c/></a>"d;
    content.syntaxSupport = syntax;
    int paired(int pos) {
        immutable p = syntax.findPairedBracket(TextPosition(0, pos));
        assert(p.line == 0);
        return p.pos;
    }
    foreach (pair; [[0, 8], [19, 22], [23, 26]]) {
        assert(paired(pair[0]) == pair[1]);
        assert(paired(pair[1]) == pair[0]);
    }
    foreach (pos; [1, 6, 9, 14, 18])
        assert(paired(pos) == pos);
}

/// Block comments
unittest {
    import std.utf : toUTF8;
    auto content = new EditableContent(true);
    scope (exit)
        destroy(content);
    auto syntax = new XMLSyntaxSupport();
    content.syntaxSupport = syntax;
    string toggled(dstring text, int start, int end) {
        content.text = text;
        auto range = TextRange(TextPosition(0, start), TextPosition(content.length - 1, end));
        immutable bool can = syntax.canToggleBlockComment(range);
        syntax.toggleBlockComment(range, null);
        assert(can == (content.text != text));
        return toUTF8(content.text);
    }
    assert(!syntax.supportsToggleLineComment);
    assert(syntax.supportsToggleBlockComment);
    assert(toggled("<a><b/></a>"d, 3, 7) == "<a><!--<b/>--></a>");
    assert(toggled("<a><!--<b/>--></a>"d, 5, 5) == "<a><b/></a>");
    assert(toggled("<b>\n</b>"d, 0, 4) == "<!--<b>\n</b>-->");
    assert(toggled("<!--<b>\n</b>-->"d, 2, 1) == "<b>\n</b>");
    assert(toggled("-a"d, 0, 2) == "<!---a-->");
    assert(toggled("<!---a-->"d, 4, 4) == "-a"); // the text keeps its '-'
    // no comment
    assert(toggled("<a/>"d, 0, 0) == "<a/>");
    assert(toggled("a--b"d, 0, 4) == "a--b");
    assert(toggled("a-"d, 0, 2) == "a-");
    assert(toggled("<a b='c'/>"d, 3, 10) == "<a b='c'/>");
    assert(toggled("<![CDATA[ab]]>"d, 9, 11) == "<![CDATA[ab]]>");
    assert(toggled("<a/><!--b--><c/>"d, 0, 16) == "<a/><!--b--><c/>");
    assert(toggled("<!-- a"d, 5, 5) == "<!-- a");
}

/// Enter without anything to indent is one step to undo
unittest {
    auto content = new EditableContent(true);
    scope (exit)
        destroy(content);
    auto syntax = new XMLSyntaxSupport();
    content.text = "<a/>"d;
    content.syntaxSupport = syntax;
    immutable caret = TextPosition(0, 4);
    auto enter = new EditOperation(EditAction.Replace, TextRange(caret, caret), [""d, ""d]);
    content.performOperation(enter, null);
    syntax.applySmartIndent(enter, null);
    assert(content.text == "<a/>\n"d);
    content.undo(null);
    assert(content.text == "<a/>"d);
}

/// Smart indent
unittest {
    // Enter
    checkTyping("<a>^"d, '\n', "<a>\n    ^"d);
    checkTyping("  <a>^"d, '\n', "  <a>\n    ^"d);
    checkTyping("<a>^</a>"d, '\n', "<a>\n^</a>"d);
    checkTyping("<a>\n    <b/>^\n</a>"d, '\n', "<a>\n    <b/>\n    ^\n</a>"d);
    checkTyping("<a>\n    <b>x</b>^\n</a>"d, '\n', "<a>\n    <b>x</b>\n    ^\n</a>"d);
    checkTyping("<a>\n    <b/>^</a>"d, '\n', "<a>\n    <b/>\n^</a>"d);
    checkTyping("<a>\n    <b/>^<c/>\n</a>"d, '\n', "<a>\n    <b/>\n    ^<c/>\n</a>"d);
    checkTyping("<a>text^"d, '\n', "<a>text\n    ^"d);
    checkTyping("<a>\n    text^"d, '\n', "<a>\n    text\n    ^"d);
    checkTyping("<a>\n</a>^"d, '\n', "<a>\n</a>\n^"d);
    // in a tag, and behind one with several lines
    checkTyping("<a^ b='c'/>"d, '\n', "<a\n    ^b='c'/>"d);
    checkTyping("<a\n   b='c'^ d='e'/>"d, '\n', "<a\n   b='c'\n   ^d='e'/>"d);
    checkTyping("<a\n   b='c'/>^"d, '\n', "<a\n   b='c'/>\n^"d);
    checkTyping("<a\n   b='c'>^"d, '\n', "<a\n   b='c'>\n    ^"d);
    checkTyping("<a^"d, '\n', "<a\n    ^"d);
    // in front of a line's text; behind an empty line
    checkTyping("<a>\n  ^  <b/>\n</a>"d, '\n', "<a>\n\n  ^  <b/>\n</a>"d);
    checkTyping("^    <b/>"d, '\n', "\n^    <b/>"d);
    checkTyping("<a>\n    ^\n</a>"d, '\n', "<a>\n\n    ^\n</a>"d);
    // spaces behind the caret
    checkTyping("<a>\n    <b/>^    \n</a>"d, '\n', "<a>\n    <b/>\n    ^\n</a>"d);
    checkTyping("<a>^    <b/>\n</a>"d, '\n', "<a>\n    ^<b/>\n</a>"d);
    // comments and declarations
    checkTyping("  <!-- a^"d, '\n', "  <!-- a\n  ^"d);
    checkTyping("  <!-- <a> -->^"d, '\n', "  <!-- <a> -->\n  ^"d);
    checkTyping("<!DOCTYPE a [^\n]>"d, '\n', "<!DOCTYPE a [\n    ^\n]>"d);
    checkTyping("<!DOCTYPE a [\n  <!ENTITY b 'c'>^\n]>"d, '\n', "<!DOCTYPE a [\n  <!ENTITY b 'c'>\n  ^\n]>"d);
    // an end tag
    checkTyping("  <a>\n    <b/>\n    </a^"d, '>', "  <a>\n    <b/>\n  </a>^"d);
    checkTyping("  <a>\n    </b^"d, '>', "  <a>\n    </b>^"d);
    checkTyping("  <a>\n    x</a^"d, '>', "  <a>\n    x</a>^"d);
    checkTyping("  <a>\n    <b^"d, '>', "  <a>\n    <b>^"d);
}
