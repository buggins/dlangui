module dlangui.dml.dmlhighlight;

import dlangui.core.editable;
import dlangui.core.syntax;
import dlangui.core.textsource;
import dlangui.core.logger;
import dlangui.dml.parser;
import dlangui.widgets.metadata;

/// Syntax highlight for DML and JSON
class DMLSyntaxSupport : SyntaxSupportBase {

    SourceFile _file;
    this (string filename) {
        _file = new SourceFile(filename);
    }

    TokenPropString[] _props;

    override protected @property dstring lineCommentStart() { return "//"d; }
    override protected @property dstring blockCommentStart() { return "/*"d; }
    override protected @property dstring blockCommentEnd() { return "*/"d; }

    static struct TokenWithRange {
        Token token;
        TextRange range;
        @property string toString() const {
            return token.toString ~ range.toString;
        }
    }

    protected Token[] _tokens;
    protected int _tokenIndex;

    protected bool initTokenizer() {
        _tokens = tokenizeML(content.lines);
        _tokenIndex = 0;
        return true;
    }

    protected TokenWithRange nextToken() {
        TokenWithRange res;
        if (_tokenIndex < _tokens.length) {
            res.range.start = TextPosition(_tokens[_tokenIndex].line, _tokens[_tokenIndex].pos);
            if (_tokenIndex + 1 < _tokens.length)
                res.range.end = TextPosition(_tokens[_tokenIndex + 1].line, _tokens[_tokenIndex + 1].pos);
            else
                res.range.end = content.endOfFile();
            res.token = _tokens[_tokenIndex];
            _tokenIndex++;
        } else {
            res.range.end = res.range.start = content.endOfFile();
        }
        return res;
    }

    override protected TextComment[] findComments(TextRange range) {
        import std.algorithm.searching : endsWith;
        TextComment[] res;
        initTokenizer();
        for (;;) {
            TokenWithRange t = nextToken();
            if (t.token.type == TokenType.eof || t.range.start >= range.end)
                return res;
            if (t.token.type != TokenType.comment || !t.range.intersects(range))
                continue;
            auto comment = TextComment(t.range, t.token.isMultilineComment);
            if (comment.block) {
                dstring[] text = content.rangeText(t.range);
                // `/*/` isn't closed
                comment.closed = text[$ - 1].endsWith("*/"d) && (text.length > 1 || text[0].length >= 4);
            }
            res ~= comment;
        }
    }

    /// categorize characters in content by token types
    override void updateHighlight(dstring[] lines, TokenPropString[] props, int changeStartLine, int changeEndLine) {

        initTokenizer();
        _props = props;
        changeStartLine = 0;
        changeEndLine = cast(int)lines.length;
        int tokenPos = 0;
        int tokenLine = 0;
        ubyte category = 0;
        try {
            for (;;) {
                TokenWithRange token = nextToken();
                uint newPos = token.range.start.pos;
                uint newLine = token.range.start.line;

                // fill with category
                foreach(int i; tokenLine .. newLine + 1) {
                    int start = i > tokenLine ? 0 : tokenPos;
                    int end = i < newLine ? cast(int)lines[i].length : newPos;
                    foreach(j; start .. end) {
                        if (j < _props[i].length) {
                            _props[i][j] = category;
                        }
                    }
                }

                if (token.token.type == TokenType.eof)
                    break; // the token before it is marked now

                // handle token - convert to category
                switch(token.token.type) with(TokenType)
                {
                    case comment:
                        category = TokenCategory.Comment;
                        break;
                    case ident:
                        if (isWidgetClassName(token.token.text))
                            category = TokenCategory.Identifier_Class;
                        else
                            category = TokenCategory.Identifier;
                        break;
                    case str:
                        category = TokenCategory.String;
                        break;
                    case integer:
                        category = TokenCategory.Integer;
                        break;
                    case floating:
                        category = TokenCategory.Float;
                        break;
                    case error:
                        category = TokenCategory.Error;
                        break;
                    default:
                        if (token.token.type >= colon)
                            category = TokenCategory.Op;
                        else
                            category = 0;
                        break;
                }
                tokenPos = newPos;
                tokenLine= newLine;

            }
        } catch (Exception e) {
            Log.e("exception while trying to parse DML source", e);
        }
        _props = null;
    }
}

/// Undo and redo of an Enter don't run the smart indent again: the operation they pass is the undone one, whose
/// line may not exist any more (buggins/dlangide#195, #1330: range violation) or may be another line, which got indented
unittest {
    // calls the smart indent as the editor does (EditWidgetBase.onContentChange): for its own edits
    static class Indenter : EditableContentListener {
        override void onContentChange(EditableContent content, EditOperation operation, ref TextRange rangeBefore,
                ref TextRange rangeAfter, Object source) {
            if (source is this && operation.action != EditAction.ReplaceContent
                    && operation.action != EditAction.SaveContent)
                content.applySmartIndent(operation, this);
        }
    }
    foreach (tail; [""d, "\nX"d]) {
        dstring before = "    Foo {Bar}"d ~ tail;
        dstring after = "    Foo {\n        Bar}"d ~ tail; // indented one tab deeper than the line with the '{'
        auto content = new EditableContent(true);
        content.text = before;
        content.syntaxSupport = new DMLSyntaxSupport("");
        auto indenter = new Indenter;
        content.contentChanged = indenter;
        auto enter = new EditOperation(EditAction.Replace, TextRange(TextPosition(0, 9), TextPosition(0, 9)), [""d, ""d]);
        assert(content.performOperation(enter, indenter));
        assert(content.text == after);
        int undos;
        while (content.hasUndo) {
            assert(content.undo(indenter));
            undos++;
        }
        assert(undos == 2); // the indent, then the Enter
        assert(content.text == before);
        int redos;
        while (content.hasRedo) {
            assert(content.redo(indenter));
            redos++;
        }
        assert(redos == 2); // an indent run by the redo of the Enter would have dropped the redo of the indent
        assert(content.text == after);
        // new edits are indented again, after a redo and after an undo
        assert(content.performOperation(new EditOperation(EditAction.Replace,
                TextRange(TextPosition(1, 12), TextPosition(1, 12)), [""d, ""d]), indenter));
        assert(content.text == "    Foo {\n        Bar}\n        "d ~ tail);
        foreach (i; 0 .. 4)
            assert(content.undo(indenter));
        assert(content.text == before);
        assert(content.performOperation(new EditOperation(EditAction.Replace,
                TextRange(TextPosition(0, 9), TextPosition(0, 9)), [""d, ""d]), indenter));
        assert(content.text == after);
    }
}

/// Only the undone or redone operation skips the smart indent (#1330): an edit a listener makes while an undo
/// notifies is indented, and after an undo nested in a listener the outer undo's operation is skipped again
unittest {
    static class Indenter : EditableContentListener {
        override void onContentChange(EditableContent content, EditOperation operation, ref TextRange rangeBefore,
                ref TextRange rangeAfter, Object source) {
            if (source is this && operation.action != EditAction.ReplaceContent
                    && operation.action != EditAction.SaveContent)
                content.applySmartIndent(operation, this);
        }
    }
    // reacts once to the next change: types an Enter (as `editor`), or undoes
    static class Reactor : EditableContentListener {
        Object editor;
        bool enter, undo, redo;
        override void onContentChange(EditableContent content, EditOperation operation, ref TextRange rangeBefore,
                ref TextRange rangeAfter, Object source) {
            if (enter) {
                enter = false;
                assert(content.performOperation(new EditOperation(EditAction.Replace,
                        TextRange(TextPosition(0, 9), TextPosition(0, 9)), [""d, ""d]), editor));
            } else if (undo) {
                undo = false;
                assert(content.undo(this));
            } else if (redo) {
                redo = false;
                assert(content.redo(this));
            }
        }
    }
    auto other = new Object;
    auto content = new EditableContent(true);
    content.text = "    Foo {Bar}\nX"d;
    content.syntaxSupport = new DMLSyntaxSupport("");
    auto indenter = new Indenter;
    auto reactor = new Reactor;
    reactor.editor = indenter;
    content.contentChanged.connect(reactor); // notified first
    content.contentChanged.connect(indenter);
    // an edit made while an undo notifies is indented
    assert(content.performOperation(new EditOperation(EditAction.Replace,
            TextRange(TextPosition(1, 1), TextPosition(1, 1)), ["Z"d]), other));
    reactor.enter = true;
    assert(content.undo(other));
    assert(content.text == "    Foo {\n        Bar}\nX"d);
    // an undo nested in the notification of an undone Enter: the Enter still skips the smart indent, which would
    // indent the "X" line now at its newRange
    content.text = "    Foo {Bar}\nX"d;
    assert(content.performOperation(new EditOperation(EditAction.Replace,
            TextRange(TextPosition(0, 13), TextPosition(0, 13)), ["Z"d]), other));
    assert(content.performOperation(new EditOperation(EditAction.Replace,
            TextRange(TextPosition(0, 9), TextPosition(0, 9)), [""d, ""d]), other)); // not indented: not the editor's
    assert(content.text == "    Foo {\nBar}Z\nX"d);
    reactor.undo = true;
    assert(content.undo(indenter));
    assert(content.text == "    Foo {Bar}\nX"d);
    // the same for a redo nested in the notification of a redone Enter
    content.text = "    Foo {Bar}\nX"d;
    assert(content.performOperation(new EditOperation(EditAction.Replace,
            TextRange(TextPosition(0, 9), TextPosition(0, 9)), [""d, ""d]), other));
    assert(content.performOperation(new EditOperation(EditAction.Replace,
            TextRange(TextPosition(2, 1), TextPosition(2, 1)), ["Z"d]), other));
    assert(content.undo(other)); // the "Z"
    assert(content.undo(other)); // the Enter
    assert(content.text == "    Foo {Bar}\nX"d);
    reactor.redo = true;
    assert(content.redo(indenter)); // the Enter; the reactor redoes the "Z"
    assert(content.text == "    Foo {\nBar}\nXZ"d);
}

/// A smart indent whose edit throws doesn't turn the smart indent off for good (#1330 review)
unittest {
    auto content = new EditableContent(true);
    content.text = "    Foo {Bar}"d;
    auto syntax = new DMLSyntaxSupport("");
    content.syntaxSupport = syntax;
    auto other = new Object;
    auto enter = new EditOperation(EditAction.Replace, TextRange(TextPosition(0, 9), TextPosition(0, 9)), [""d, ""d]);
    assert(content.performOperation(enter, other)); // no listener: not indented
    assert(content.text == "    Foo {\nBar}"d);
    content.readOnly = true;
    bool thrown;
    try {
        syntax.applySmartIndent(enter, other);
    } catch (Exception e) { // expected: "content is readonly"
        thrown = true;
    }
    assert(thrown);
    content.readOnly = false;
    syntax.applySmartIndent(enter, other);
    assert(content.text == "    Foo {\n        Bar}"d);
    // the same for the indent of a typed '}'
    content.text = "    Foo {\n  "d;
    auto brace = new EditOperation(EditAction.Replace, TextRange(TextPosition(1, 2), TextPosition(1, 2)), ["}"d]);
    assert(content.performOperation(brace, other));
    assert(content.text == "    Foo {\n  }"d);
    content.readOnly = true;
    thrown = false;
    try {
        syntax.applySmartIndent(brace, other);
    } catch (Exception e) { // expected: "content is readonly"
        thrown = true;
    }
    assert(thrown);
    content.readOnly = false;
    syntax.applySmartIndent(brace, other);
    assert(content.text == "    Foo {\n    }"d);
}

/// Comments (SyntaxSupportBase)
unittest {
    import std.utf : toUTF8;
    auto content = new EditableContent(true);
    scope (exit)
        destroy(content);
    auto syntax = new DMLSyntaxSupport("");
    content.syntaxSupport = syntax;
    string toggled(dstring text, int start, int end) {
        content.text = text;
        auto range = TextRange(TextPosition(0, start), TextPosition(content.length - 1, end));
        immutable bool can = syntax.canToggleBlockComment(range);
        syntax.toggleBlockComment(range, null);
        assert(can == (content.text != text));
        return toUTF8(content.text);
    }
    assert(toggled("a { b: 1 }"d, 4, 8) == "a { /*b: 1*/ }");
    assert(toggled("a { /*b: 1*/ }"d, 6, 6) == "a { b: 1 }");
    assert(toggled("a\nb"d, 0, 1) == "/*a\nb*/");
    assert(toggled("/** a\nb*/ c"d, 1, 1) == " a\nb c");
    assert(toggled("a /* b */ c"d, 0, 11) == "a /* b */ c");
    assert(toggled("a // b"d, 0, 4) == "a // b");
    assert(toggled("/* a"d, 3, 3) == "/* a"); // not finished
    assert(toggled("/*/"d, 1, 1) == "/*/");
    content.text = "a {\n  /* b\n c */\n}"d;
    static TextRange line(int i) { return TextRange(TextPosition(i, 0), TextPosition(i, 1)); }
    assert(syntax.canToggleLineComment(line(0)) && !syntax.canToggleLineComment(line(2)));
    syntax.toggleLineComment(line(2), null);
    assert(content.line(2) == " c */"d);
    syntax.toggleLineComment(line(0), null);
    assert(content.line(0) == "//a {"d);
}

/// Enter: the indent of the new line, and no undo step of its own if there is nothing to indent
unittest {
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
    content.syntaxSupport = new DMLSyntaxSupport("");
    void check(dstring text, int line, int pos, dstring expected, int caretPos, int undos, size_t n = __LINE__) {
        import core.exception : AssertError;
        import std.conv : to;
        content.contentChanged.clear();
        content.text = text;
        auto editor = new Editor;
        content.contentChanged = editor;
        immutable caret = TextPosition(line, pos);
        content.performOperation(new EditOperation(EditAction.Replace, TextRange(caret, caret), [""d, ""d]), editor);
        dstring res = content.text;
        immutable after = editor.caret;
        int count;
        for (; content.hasUndo; count++)
            content.undo(null);
        if (res != expected || after.line != line + 1 || after.pos != caretPos || count != undos)
            throw new AssertError(to!string(res) ~ " caret " ~ to!string(after) ~ " undos " ~ to!string(count), __FILE__, n);
    }
    check("Foo {"d, 0, 5, "Foo {\n    "d, 4, 2);
    check("Foo {}"d, 0, 5, "Foo {\n}"d, 0, 1);
    check("Foo {\n}"d, 1, 0, "Foo {\n\n}"d, 0, 1);
    check("  Foo {\n    a: 1}"d, 1, 8, "  Foo {\n    a: 1\n  }"d, 2, 2);
    check("  Foo {}"d, 0, 7, "  Foo {\n  }"d, 2, 2);
    check("abc"d, 0, 3, "abc\n"d, 0, 1);
    check("  a:    b"d, 0, 4, "  a:\n    b"d, 0, 1);
    check("  a:  b"d, 0, 4, "  a:\n  b"d, 2, 2); // the caret goes behind the indent
}

/// The last character of a text without a newline at its end is highlighted, and its bracket is matched
unittest {
    auto content = new EditableContent(true);
    scope (exit)
        destroy(content);
    auto syntax = new DMLSyntaxSupport("");
    content.syntaxSupport = syntax;
    foreach (s; ["a { b: 1 }"d, "{\n  \"a\": [ 1 ]\n}"d]) {
        content.text = s;
        immutable last = TextPosition(content.length - 1, cast(int)content.line(content.length - 1).length - 1);
        assert(tokenCategory(content.tokenProp(last)) == TokenCategory.Op);
        immutable open = syntax.findPairedBracket(last);
        assert(open.line == 0 && content[open] == '{');
        immutable close = syntax.findPairedBracket(open);
        assert(close == last);
    }
    content.text = "a // b"d;
    assert(tokenCategory(content.tokenProp(TextPosition(0, 5))) == TokenCategory.Comment);
}

/// More than 65535 lines, and a line with more characters than that (minified JSON)
unittest {
    import std.array : replicate;
    auto content = new EditableContent(true);
    scope (exit)
        destroy(content);
    content.syntaxSupport = new DMLSyntaxSupport("");
    void check(dstring separator) {
        content.text = "["d ~ replicate("1,"d ~ separator, 70_000) ~ "\"a\"]"d;
        immutable last = content.length - 1;
        immutable int end = cast(int)content.line(last).length;
        assert(tokenCategory(content.tokenProp(TextPosition(last, end - 1))) == TokenCategory.Op);
        assert(tokenCategory(content.tokenProp(TextPosition(last, end - 2))) == TokenCategory.String);
        immutable int line = last ? 30_000 : 0;
        assert(tokenCategory(content.tokenProp(TextPosition(line, last ? 0 : 1))) == TokenCategory.Integer);
        assert(tokenCategory(content.tokenProp(TextPosition(line, last ? 1 : 2))) == TokenCategory.Op);
    }
    check("\n"d);
    check(""d);
}
