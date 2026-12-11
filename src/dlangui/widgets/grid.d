// Written in the D programming language.

/**

This module contains implementation of grid widgets


GridWidgetBase - abstract grid widget

StringGridWidget - grid of strings


Synopsis:

----
import dlangui.widgets.grid;

StringGridWidget grid = new StringGridWidget("GRID1");
grid.layoutWidth(FILL_PARENT).layoutHeight(FILL_PARENT);
grid.showColHeaders = true;
grid.showRowHeaders = true;
grid.resize(30, 50);
grid.fixedCols = 3;
grid.fixedRows = 2;
//grid.rowSelect = true; // testing full row selection
grid.selectCell(4, 6, false);
// create sample grid content
for (int y = 0; y < grid.rows; y++) {
    for (int x = 0; x < grid.cols; x++) {
        grid.setCellText(x, y, UIString.fromRaw("cell("d ~ to!dstring(x + 1) ~ ","d ~ to!dstring(y + 1) ~ ")"d));
    }
    grid.setRowTitle(y, to!dstring(y + 1));
}
for (int x = 0; x < grid.cols; x++) {
    int col = x + 1;
    dstring res;
    int n1 = col / 26;
    int n2 = col % 26;
    if (n1)
        res ~= n1 + 'A';
    res ~= n2 + 'A';
    grid.setColTitle(x, res);
}
grid.autoFit();


----

Copyright: Vadim Lopatin, 2014
License:   Boost License 1.0
Authors:   Vadim Lopatin, coolreader.org@gmail.com
*/
module dlangui.widgets.grid;

import dlangui.core.config;
import dlangui.widgets.widget;
import dlangui.widgets.controls;
import dlangui.widgets.scroll;
import dlangui.widgets.menu;
import dlangui.widgets.editors : EditLine, EditWidgetBase;
import std.conv;
import std.container.rbtree;
import std.algorithm : equal, max, min;

/// cellPopupMenu signal handler interface
interface CellPopupMenuHandler {
    MenuItem getCellPopupMenu(GridWidgetBase source, int col, int row);
}

/**
 * Data provider for GridWidget.
 */
interface GridAdapter {
    /// number of columns
    @property int cols();
    /// number of rows
    @property int rows();
    /// returns widget to draw cell at (col, row)
    Widget cellWidget(int col, int row);
    /// returns row header widget, null if no header
    Widget rowHeader(int row);
    /// returns column header widget, null if no header
    Widget colHeader(int col);
}

/**
 */
class StringGridAdapter : GridAdapter {
    protected int _cols;
    protected int _rows;
    protected dstring[][] _data;
    protected dstring[] _rowTitles;
    protected dstring[] _colTitles;
    /// number of columns
    @property int cols() { return _cols; }
    /// number of columns
    @property void cols(int v) { resize(v, _rows); }
    /// number of rows
    @property int rows() { return _rows; }
    /// number of columns
    @property void rows(int v) { resize(_cols, v); }

    /// returns row header title
    dstring rowTitle(int row) {
        return _rowTitles[row];
    }
    /// set row header title
    StringGridAdapter setRowTitle(int row, dstring title) {
        _rowTitles[row] = title;
        return this;
    }
    /// returns row header title
    dstring colTitle(int col) {
        return _colTitles[col];
    }
    /// set col header title
    StringGridAdapter setColTitle(int col, dstring title) {
        _colTitles[col] = title;
        return this;
    }
    /// get cell text
    dstring cellText(int col, int row) {
        return _data[row][col];
    }
    /// set cell text
    StringGridAdapter setCellText(int col, int row, dstring text) {
        _data[row][col] = text;
        return this;
    }
    /// set new size
    void resize(int cols, int rows) {
        if (cols == _cols && rows == _rows)
            return;
        _cols = cols;
        _rows = rows;
        _data.length = _rows;
        for (int y = 0; y < _rows; y++)
            _data[y].length = _cols;
        _colTitles.length = _cols;
        _rowTitles.length = _rows;
    }
    /// returns widget to draw cell at (col, row)
    Widget cellWidget(int col, int row) { return null; }
    /// returns row header widget, null if no header
    Widget rowHeader(int row) { return null; }
    /// returns column header widget, null if no header
    Widget colHeader(int col) { return null; }
}

/// arrow shown in a column header of StringGridWidget, e.g. for the column a list is sorted by
enum SortIndicator : ubyte {
    /// no arrow
    None,
    /// arrow up (resource id "grid_sort_up")
    Up,
    /// arrow down (resource id "grid_sort_down")
    Down,
}

/// grid control action codes
enum GridActions : int {
    /// no action
    None = 0,
    /// move selection up
    Up = 2000,
    /// expend selection up
    SelectUp,
    /// move selection down
    Down,
    /// expend selection down
    SelectDown,
    /// move selection left
    Left,
    /// expend selection left
    SelectLeft,
    /// move selection right
    Right,
    /// expend selection right
    SelectRight,

    /// scroll up, w/o changing selection
    ScrollUp,
    /// scroll down, w/o changing selection
    ScrollDown,
    /// scroll left, w/o changing selection
    ScrollLeft,
    /// scroll right, w/o changing selection
    ScrollRight,

    /// scroll up, w/o changing selection
    ScrollPageUp,
    /// scroll down, w/o changing selection
    ScrollPageDown,
    /// scroll left, w/o changing selection
    ScrollPageLeft,
    /// scroll right, w/o changing selection
    ScrollPageRight,

    /// move cursor one page up
    PageUp,
    /// move cursor one page up with selection
    SelectPageUp,
    /// move cursor one page down
    PageDown,
    /// move cursor one page down with selection
    SelectPageDown,
    /// move cursor to the beginning of page
    PageBegin,
    /// move cursor to the beginning of page with selection
    SelectPageBegin,
    /// move cursor to the end of page
    PageEnd,
    /// move cursor to the end of page with selection
    SelectPageEnd,
    /// move cursor to the beginning of line
    LineBegin,
    /// move cursor to the beginning of line with selection
    SelectLineBegin,
    /// move cursor to the end of line
    LineEnd,
    /// move cursor to the end of line with selection
    SelectLineEnd,
    /// move cursor to the beginning of document
    DocumentBegin,
    /// move cursor to the beginning of document with selection
    SelectDocumentBegin,
    /// move cursor to the end of document
    DocumentEnd,
    /// move cursor to the end of document with selection
    SelectDocumentEnd,
    /// select all entries without moving the cursor
    SelectAll,
    /// Enter key pressed on cell
    ActivateCell,
}

/// Adapter for custom drawing of some cells in grid widgets
///
/// Methods are called for header cells too: they have negative indices
/// (row < 0 for column header rows, col < 0 for row header columns).
interface CustomGridCellAdapter {
    /// return true for custom drawn cell
    bool isCustomCell(int col, int row);
    /// return cell size
    Point measureCell(int col, int row);
    /// draw data cell content
    void drawCell(DrawBuf buf, Rect rc, int col, int row);
}

interface GridModelAdapter {
    @property int fixedCols();
    @property int fixedRows();
    @property void fixedCols(int value);
    @property void fixedRows(int value);
}

/// Callback for handling of cell selection
interface CellSelectedHandler {
    void onCellSelected(GridWidgetBase source, int col, int row);
}

/// Callback for handling of cell double click or Enter key press
interface CellActivatedHandler {
    void onCellActivated(GridWidgetBase source, int col, int row);
}

/// Callback for handling of view scroll (top left visible cell change)
interface ViewScrolledHandler {
    void onViewScrolled(GridWidgetBase source, int col, int row);
}

/// Callback for handling of grid header cell click
interface HeaderCellClickHandler {
    void onHeaderCellClick(GridWidgetBase source, int col, int row);
}

/**
    In-place editing starts in the cell (`col`, `row`, without the header cells) (#1372): return false if the cell
    can't be edited. `editor` holds the cell's text (selected); the handler may change it, or the editor's properties.
*/
interface CellEditStartHandler {
    bool onCellEditStart(GridWidgetBase source, int col, int row, EditLine editor);
}

/**
    Enter was pressed in the editor of the cell (`col`, `row`, without the header cells) with `text` (#1372): apply
    the value (set the cell, start an assignment) and return true to close the editor, or false to keep it open
    (an invalid value). The grid must not be destroyed here.
*/
interface CellEditEndHandler {
    bool onCellEditEnd(GridWidgetBase source, int col, int row, dstring text);
}

/// Abstract grid widget
class GridWidgetBase : ScrollWidgetBase, GridModelAdapter, MenuItemActionHandler {
    /// Callback to handle selection change
    Listener!CellSelectedHandler cellSelected;

    /// Callback to handle cell double click
    Listener!CellActivatedHandler cellActivated;

    /// Callback for handling of view scroll (top left visible cell change)
    Listener!ViewScrolledHandler viewScrolled;

    /// Callback for handling header cell click
    Listener!HeaderCellClickHandler headerCellClicked;

    /**
        In-place editing of cells (#1372): F2 or `editCell()` opens an editor over the current cell, Enter applies the
        text through `cellEditEnd`, Escape or the focus moving elsewhere cancels. Cells are edited only while
        `cellEditEnd` is assigned; `cellEditStart` may refuse a cell or change the text to edit.
    */
    Listener!CellEditStartHandler cellEditStart;
    /// ditto
    Listener!CellEditEndHandler cellEditEnd;

    protected CustomGridCellAdapter _customCellAdapter;

    /// Get adapter to override drawing of some particular cells
    @property CustomGridCellAdapter customCellAdapter() { return _customCellAdapter; }
    /// Set adapter to override drawing of some particular cells
    @property GridWidgetBase customCellAdapter(CustomGridCellAdapter adapter) { _customCellAdapter = adapter; return this; }

    protected GridModelAdapter _gridModelAdapter;
    /// Get adapter to hold grid model data
    @property GridModelAdapter gridModelAdapter() { return _gridModelAdapter; }
    /++ Set adapter to hold grid model data: while it is set, fixedCols and fixedRows are the adapter's.
        The adapter doesn't notify the grid: change them through the grid's fixedCols/fixedRows, or call
        requestLayout() after changing them on the adapter. Setting the grid itself as its adapter sets none
        (the grid keeps its own counts). +/
    @property GridWidgetBase gridModelAdapter(GridModelAdapter adapter) {
        // the grid is a GridModelAdapter itself: as its own adapter, fixedCols/fixedRows would call themselves (#993)
        _gridModelAdapter = adapter is cast(GridModelAdapter)this ? null : adapter;
        onNonScrollCellsChanged();
        return this;
    }

    protected bool _smoothHScroll = true;
    /// Get smooth horizontal scroll flag - when true - scrolling by pixels, when false - by cells
    @property bool smoothHScroll() { return _smoothHScroll; }
    /// Get smooth horizontal scroll flag - when true - scrolling by pixels, when false - by cells
    @property GridWidgetBase smoothHScroll(bool flgSmoothScroll) {
        if (_smoothHScroll != flgSmoothScroll) {
            _smoothHScroll = flgSmoothScroll;
            // TODO: snap to grid if necessary
            updateScrollBars();
        }
        return this;
    }

    protected bool _smoothVScroll = true;
    /// Get smooth vertical scroll flag - when true - scrolling by pixels, when false - by cells
    @property bool smoothVScroll() { return _smoothVScroll; }
    /// Get smooth vertical scroll flag - when true - scrolling by pixels, when false - by cells
    @property GridWidgetBase smoothVScroll(bool flgSmoothScroll) {
        if (_smoothVScroll != flgSmoothScroll) {
            _smoothVScroll = flgSmoothScroll;
            // TODO: snap to grid if necessary
            updateScrollBars();
        }
        return this;
    }

    /// column count (including header columns and fixed columns)
    protected int _cols;
    /// row count (including header rows and fixed rows)
    protected int _rows;
    /// column widths
    protected int[] _colWidths;
    /// total width from first column to right of this
    protected int[] _colCumulativeWidths;
    /// row heights
    protected int[] _rowHeights;
    /// total height from first row to bottom of this
    protected int[] _rowCumulativeHeights;
    /// when true, shows col headers row
    protected bool _showColHeaders;
    /// when true, shows row headers column
    protected bool _showRowHeaders;
    /// number of header rows (e.g. like col name A, B, C... in excel; 0 for no header row)
    protected int _headerRows;
    /// number of header columns (e.g. like row number in excel; 0 for no header column)
    protected int _headerCols;
    /// number of fixed (non-scrollable) columns
    protected int _fixedCols;
    /// number of fixed (non-scrollable) rows
    protected int _fixedRows;

    /// scroll X offset in pixels
    protected int _scrollX;
    /// scroll Y offset in pixels
    protected int _scrollY;

    /// selected cells when multiselect is enabled
    protected RedBlackTree!Point _selection;
    /// selected cell column
    protected int _col;
    /// selected cell row
    protected int _row;
    /// when true, allows multi cell selection
    protected bool _multiSelect;
    private Point _lastSelectedCell;
    /// when true, allows to select only whole row
    protected bool _rowSelect;
    /// a double-click on the selected cell: activate it when the button is released over it (#852)
    protected bool _activateOnButtonUp;
    protected int _activateCol;
    protected int _activateRow;
    /// default column width as set (pixels or points), SIZE_UNSPECIFIED if not set: use the defColumnWidth getter
    protected int _defColumnWidth = SIZE_UNSPECIFIED;
    /// default row height as set (pixels or points), SIZE_UNSPECIFIED if not set: use the defRowHeight getter
    protected int _defRowHeight = SIZE_UNSPECIFIED;

    // properties

    /// selected cells when multiselect is enabled
    @property RedBlackTree!Point selection() { return _selection; }
    /// selected column
    @property int col() { return _col - _headerCols; }
    /// selected row
    @property int row() { return _row - _headerRows; }
    /// column count
    @property int cols() { return _cols - _headerCols; }
    /// set column count
    @property GridWidgetBase cols(int c) { resize(c, rows); return this; }
    /// row count
    @property int rows() { return _rows - _headerRows; }
    /// set row count
    @property GridWidgetBase rows(int r) { resize(cols, r); return this; }

    protected bool _allowColResizing = true;
    /// get col resizing flag; when true, allow resizing of column with mouse
    @property bool allowColResizing() { return _allowColResizing; }
    /// set col resizing flag; when true, allow resizing of column with mouse
    @property GridWidgetBase allowColResizing(bool flgAllowColResizing) { _allowColResizing = flgAllowColResizing; return this; }

    protected uint _selectionColor = 0x804040FF;
    protected uint _selectionColorRowSelect = 0xC0A0B0FF;
    protected uint _fixedCellBackgroundColor = 0xC0E0E0E0;
    protected uint _fixedCellBorderColor = 0xC0C0C0C0;
    protected uint _cellBorderColor = 0xC0C0C0C0;
    protected uint _cellHeaderBorderColor = 0xC0202020;
    protected uint _cellHeaderBackgroundColor = 0xC0909090;
    protected uint _cellHeaderSelectedBackgroundColor = 0x80FFC040;
    protected DrawableRef _cellHeaderBackgroundDrawable;
    protected DrawableRef _cellHeaderSelectedBackgroundDrawable;
    protected DrawableRef _cellRowHeaderBackgroundDrawable;
    protected DrawableRef _cellRowHeaderSelectedBackgroundDrawable;

    /// row header column count
    @property int headerCols() { return _headerCols; }
    @property GridWidgetBase headerCols(int c) {
        _headerCols = c;
        onNonScrollCellsChanged();
        return this;
    }
    /// col header row count
    @property int headerRows() { return _headerRows; }
    @property GridWidgetBase headerRows(int r) {
        _headerRows = r;
        onNonScrollCellsChanged();
        return this;
    }

    /// fixed (non-scrollable) data column count
    @property int fixedCols() { return _gridModelAdapter is null ? _fixedCols : _gridModelAdapter.fixedCols; }
    @property void fixedCols(int c) {
        if (_gridModelAdapter is null)
            _fixedCols = c;
        else
            _gridModelAdapter.fixedCols = c;
        onNonScrollCellsChanged();
    }
    /// fixed (non-scrollable) data row count
    @property int fixedRows() { return _gridModelAdapter is null ? _fixedRows : _gridModelAdapter.fixedRows; }
    @property void fixedRows(int r) {
        if (_gridModelAdapter is null)
            _fixedRows = r;
        else
            _gridModelAdapter.fixedRows = r;
        onNonScrollCellsChanged();
    }

    /// the count of header or fixed cells changed: the scrollable area, the scroll position and the scrollbars
    /// follow (#993)
    protected void onNonScrollCellsChanged() {
        // before the first layout there is no client area, and the scroll position would be clamped to nothing:
        // layout() updates the scrollbars
        if (!_clientRect.empty)
            updateScrollBars();
        invalidate();
    }

    /// default column width in pixels - for newly added columns; can be set in points (makePointSize, DML "pt");
    /// if not set: 100 pixels at 100% scaling, scaled to the current screen DPI (#840)
    @property int defColumnWidth() {
        if (_defColumnWidth != SIZE_UNSPECIFIED)
            return toPixels(_defColumnWidth);
        return WIDGET_STYLE_CONSOLE ? 7 : scaledPixels(100);
    }
    @property GridWidgetBase defColumnWidth(int v) {
        _defColumnWidth = v;
        _changedSize = true;
        return this;
    }
    /// default row height in pixels - for newly added rows; can be set in points (makePointSize, DML "pt");
    /// if not set: 16 points at the current screen DPI (#840)
    @property int defRowHeight() {
        if (_defRowHeight != SIZE_UNSPECIFIED)
            return toPixels(_defRowHeight);
        return WIDGET_STYLE_CONSOLE ? 1 : pointsToPixels(16);
    }
    @property GridWidgetBase defRowHeight(int v) {
        _defRowHeight = v;
        _changedSize = true;
        return this;
    }

    /// when true, allows multi cell selection
    @property bool multiSelect() {
        return _multiSelect;
    }
    @property GridWidgetBase multiSelect(bool flg) {
        _multiSelect = flg;
        if (!_multiSelect) {
            selectCurrentOnly();
            invalidate();
        }
        return this;
    }

    /// the selection: the current cell, or its row with `rowSelect` (as `selectCell()` stores it; #1374); empty if
    /// there is no current cell (no rows, a tree grid without a selected item, a grid made smaller)
    protected void selectCurrentOnly() {
        _selection.clear();
        if (_col >= _headerCols && _col < _cols && _row >= _headerRows && _row < _rows)
            _selection.insert(Point(_rowSelect ? 0 : _col - _headerCols, _row - _headerRows));
    }

    /// when true, allows only select the whole row
    @property bool rowSelect() {
        return _rowSelect;
    }
    @property GridWidgetBase rowSelect(bool flg) {
        bool changed = flg != _rowSelect;
        _rowSelect = flg;
        // on: the current row only (also when it was on); turned off: the current cell, not the row's first (#1374)
        if (flg || changed)
            selectCurrentOnly();
        invalidate();
        return this;
    }

    /// set bool property value, for ML loaders
    mixin(generatePropertySettersMethodOverride("setBoolProperty", "bool",
          "showColHeaders", "showColHeaders", "rowSelect", "smoothHScroll", "smoothVScroll", "allowColResizing"));

    /// set int property value, for ML loaders
    mixin(generatePropertySettersMethodOverride("setIntProperty", "int",
          "headerCols", "headerRows", "fixedCols", "fixedRows", "cols", "rows", "defColumnWidth", "defRowHeight"));

    /// flag to enable column headers
    @property bool showColHeaders() {
        return _showColHeaders;
    }

    @property GridWidgetBase showColHeaders(bool show) {
        if (_showColHeaders != show) {
            _showColHeaders = show;
            for (int i = 0; i < _headerRows; i++)
                autoFitRowHeight(i);
            invalidate();
            _changedSize = true;
        }
        return this;
    }

    /// flag to enable row headers
    @property bool showRowHeaders() {
        return _showRowHeaders;
    }

    @property GridWidgetBase showRowHeaders(bool show) {
        if (_showRowHeaders != show) {
            _showRowHeaders = show;
            for (int i = 0; i < _headerCols; i++)
                autoFitColumnWidth(i);
            _changedSize = true;
            invalidate();
        }
        return this;
    }

    protected bool _changedSize = true;

    /// screen DPI the column widths and row heights are for, 0 before the first layout (#1038)
    private int _sizesDpi;
    /// the sizes at BASE_DPI (NaN: not known yet), and the sizes they were last scaled to: a size that differs from
    /// its last scaled value was set (by the app, autoFit() or the mouse) at the current DPI
    private double[] _colWidthsAtBaseDpi, _rowHeightsAtBaseDpi;
    private int[] _colWidthsScaled, _rowHeightsScaled;

    private static void rescaleSizes(int[] sizes, ref double[] atBaseDpi, ref int[] scaled, int oldDpi, int newDpi) {
        import std.math : isNaN, lround;
        atBaseDpi.length = sizes.length; // new elements: NaN
        scaled.length = sizes.length;
        foreach (i, ref size; sizes) {
            if (isNaN(atBaseDpi[i]) || size != scaled[i])
                atBaseDpi[i] = size * cast(double)BASE_DPI / oldDpi;
            size = cast(int)lround(atBaseDpi[i] * newDpi / BASE_DPI);
            scaled[i] = size;
        }
    }

    /**
        Column widths and row heights are pixels at the DPI they were set for: when the screen DPI changes (e.g.
        overrideScreenDPI, or a monitor with another DPI), they are scaled to the new one (#1038).
    */
    protected void followScreenDpi() {
        immutable int dpi = SCREEN_DPI;
        if (dpi == _sizesDpi)
            return;
        if (_sizesDpi > 0) {
            rescaleSizes(_colWidths, _colWidthsAtBaseDpi, _colWidthsScaled, _sizesDpi, dpi);
            rescaleSizes(_rowHeights, _rowHeightsAtBaseDpi, _rowHeightsScaled, _sizesDpi, dpi);
            _changedSize = true;
        }
        _sizesDpi = dpi;
    }

    override void measure(int parentWidth, int parentHeight) {
        followScreenDpi();
        super.measure(parentWidth, parentHeight);
    }

    override void layout(Rect rc) {
        followScreenDpi();
        super.layout(rc);
    }

    /// recalculate colCumulativeWidths, rowCumulativeHeights after resizes
    protected void updateCumulativeSizes() {
        if (!_changedSize)
            return;
        _changedSize = false;
        _colCumulativeWidths.length = _colWidths.length;
        _rowCumulativeHeights.length = _rowHeights.length;
        for (int i = 0; i < _colCumulativeWidths.length; i++) {
            if (i == 0)
                _colCumulativeWidths[i] = _colWidths[i];
            else
                _colCumulativeWidths[i] = _colWidths[i] + _colCumulativeWidths[i - 1];
        }
        for (int i = 0; i < _rowCumulativeHeights.length; i++) {
            if (i == 0)
                _rowCumulativeHeights[i] = _rowHeights[i];
            else
                _rowCumulativeHeights[i] = _rowHeights[i] + _rowCumulativeHeights[i - 1];
        }
    }

    /// set new size
    void resize(int c, int r) {
        if (c == cols && r == rows)
            return;
        cancelEditOnResize();
        _changedSize = true;
        _colWidths.length = c + _headerCols;
        for (int i = _cols; i < c + _headerCols; i++) {
            _colWidths[i] = defColumnWidth;
        }
        _rowHeights.length = r + _headerRows;
        for (int i = _rows; i < r + _headerRows; i++) {
            _rowHeights[i] = defRowHeight;
        }
        _cols = c + _headerCols;
        _rows = r + _headerRows;
        updateCumulativeSizes();
        // no selected cells beyond the new size (#1371: an out of range selectCell() no longer clears them)
        Point[] outside;
        foreach (pt; _selection)
            if (pt.x + _headerCols >= _cols || pt.y + _headerRows >= _rows)
                outside ~= pt;
        foreach (pt; outside)
            _selection.removeKey(pt);
    }

    /// count of non-scrollable columns (header + fixed), at most all columns: fixedCols may be set before the
    /// columns, or come from an adapter (#993); a negative fixedCols counts as 0
    @property int nonScrollCols() { return min(_headerCols + max(fixedCols, 0), _cols); }
    /// count of non-scrollable rows (header + fixed), at most all rows; a negative fixedRows counts as 0
    @property int nonScrollRows() { return min(_headerRows + max(fixedRows, 0), _rows); }
    /// return all (fixed + scrollable) cells size in pixels
    @property Point fullAreaPixels() {
        if (_changedSize) updateCumulativeSizes();
        return Point(_cols ? _colCumulativeWidths[_cols - 1] : 0, _rows ? _rowCumulativeHeights[_rows - 1] : 0);
    }
    /// non-scrollable area size in pixels
    @property Point nonScrollAreaPixels() {
        if (_changedSize) updateCumulativeSizes();
        int nscols = nonScrollCols;
        int nsrows = nonScrollRows;
        return Point(nscols ? _colCumulativeWidths[nscols - 1] : 0, nsrows ? _rowCumulativeHeights[nsrows - 1] : 0);
    }
    /// scrollable area size in pixels
    @property Point scrollAreaPixels() {
        return fullAreaPixels - nonScrollAreaPixels;
    }
    /// get cell rectangle (relative to client area) not counting scroll position
    Rect cellRectNoScroll(int x, int y) {
        if (_changedSize) updateCumulativeSizes();
        if (x < 0 || y < 0 || x >= _cols || y >= _rows)
            return Rect(0,0,0,0);
        return Rect(x ? _colCumulativeWidths[x - 1] : 0, y ? _rowCumulativeHeights[y - 1] : 0,
                _colCumulativeWidths[x], _rowCumulativeHeights[y]);
    }
    /// get cell rectangle moved by scroll pixels (may overlap non-scroll cols!)
    Rect cellRectScroll(int x, int y) {
        Rect rc = cellRectNoScroll(x, y);
        int nscols = nonScrollCols;
        int nsrows = nonScrollRows;
        if (x >= nscols) {
            rc.left -= _scrollX;
            rc.right -= _scrollX;
        }
        if (y >= nsrows) {
            rc.top -= _scrollY;
            rc.bottom -= _scrollY;
        }
        return rc;
    }
    /// returns true if column is inside client area and not overlapped outside scroll area
    bool colVisible(int x) {
        if (_changedSize) updateCumulativeSizes();
        if (x < 0 || x >= _cols)
            return false;
        if (x == 0)
            return true;
        int nscols = nonScrollCols;
        if (x < nscols) {
            // non-scrollable
            return _colCumulativeWidths[x - 1] < _clientRect.width;
        } else {
            // scrollable
            int start = _colCumulativeWidths[x - 1] - _scrollX;
            int end = _colCumulativeWidths[x] - _scrollX;
            if (start >= _clientRect.width)
                return false; // at right
            if (end <= (nscols ? _colCumulativeWidths[nscols - 1] : 0))
                return false; // at left
            return true; // visible
        }
    }
    /// returns true if row is inside client area and not overlapped outside scroll area
    bool rowVisible(int y) {
        if (y < 0 || y >= _rows)
            return false;
        if (_changedSize) updateCumulativeSizes();
        if (y == 0)
            return true; // first row always visible
        int nsrows = nonScrollRows;
        if (y < nsrows) {
            // non-scrollable
            return _rowCumulativeHeights[y - 1] < _clientRect.height;
        } else {
            // scrollable
            int start = _rowCumulativeHeights[y - 1] - _scrollY;
            int end = _rowCumulativeHeights[y] - _scrollY;
            if (start >= _clientRect.height)
                return false; // at right
            if (end <= (nsrows ? _rowCumulativeHeights[nsrows - 1] : 0))
                return false; // at left
            return true; // visible
        }
    }

    void setColWidth(int x, int w) {
        _colWidths[x] = w;
        _changedSize = true;
    }

    void setRowHeight(int y, int w) {
        _rowHeights[y] = w;
        _changedSize = true;
    }

    /// get column width, 0 is header column
    int colWidth(int col) {
        if (col < 0 || col >= _colWidths.length)
            return 0;
        return _colWidths[col];
    }

    /// get row height, 0 is header row
    int rowHeight(int row) {
        if (row < 0 || row >= _rowHeights.length)
            return 0;
        return _rowHeights[row];
    }

    /// returns cell rectangle relative to client area; row 0 is col headers row; col 0 is row headers column
    Rect cellRect(int x, int y) {
        return cellRectScroll(x, y);
    }

    /// converts client rect relative coordinates to cell coordinates
    bool pointToCell(int x, int y, ref int col, ref int row, ref Rect cellRect) {
        if (_changedSize) updateCumulativeSizes();
        Point ns = nonScrollAreaPixels;
        col = colByAbsoluteX(x < ns.x ? x : x + _scrollX);
        row = rowByAbsoluteY(y < ns.y ? y : y + _scrollY);
        cellRect = cellRectScroll(col, row);
        return cellRect.isPointInside(x, y);
    }

    /// update scrollbar positions
    override protected void updateScrollBars() {
        if (_changedSize) updateCumulativeSizes();
        calcScrollableAreaPos();
        correctScrollPos();
        super.updateScrollBars();
    }

    /// search for index of position inside cumulative sizes array
    protected static int findPosIndex(int[] cumulativeSizes, int pos) {
        // binary search
        if (pos < 0 || !cumulativeSizes.length)
            return 0;
        int a = 0; // inclusive lower bound
        int b = cast(int)cumulativeSizes.length; // exclusive upper bound
        if (pos >= cumulativeSizes[$ - 1])
            return b - 1;
        int * w = cumulativeSizes.ptr;
        for(;;) {
            if (a + 1 >= b)
                return a; // single point
            // middle point
            // always inside range
            int c = (a + b) >> 1;
            int start = c ? w[c - 1] : 0;
            int end = w[c];
            if (pos < start) {
                // left
                b = c;
            } else if (pos >= end) {
                // right
                a = c + 1;
            } else {
                // found
                return c;
            }
        }
    }

    /// column by X, ignoring scroll position
    protected int colByAbsoluteX(int x) {
        if (_changedSize) updateCumulativeSizes();
        return findPosIndex(_colCumulativeWidths, x);
    }

    /// row by Y, ignoring scroll position
    protected int rowByAbsoluteY(int y) {
        if (_changedSize) updateCumulativeSizes();
        return findPosIndex(_rowCumulativeHeights, y);
    }

    /// returns first fully visible column in scroll area
    protected int scrollCol() {
        if (_changedSize) updateCumulativeSizes();
        int x = nonScrollAreaPixels.x + _scrollX;
        int col = colByAbsoluteX(x);
        int start = col ? _colCumulativeWidths[col - 1] : 0;
        int end = _colCumulativeWidths[col];
        if (x <= start)
            return col;
        // align to next col
        return colByAbsoluteX(end);
    }

    /// returns last fully visible column in scroll area
    protected int lastScrollCol() {
        if (_changedSize) updateCumulativeSizes();
        int x = nonScrollAreaPixels.x + _scrollX + _visibleScrollableArea.width - 1;
        int col = colByAbsoluteX(x);
        int end = _colCumulativeWidths[col];
        if (x >= end - 1) // fully visible
            return col;
        if (col > nonScrollCols && col > scrollCol)
            col--;
        return col;
    }

    /// returns first fully visible row in scroll area
    protected int scrollRow() {
        if (_changedSize) updateCumulativeSizes();
        int y = nonScrollAreaPixels.y + _scrollY;
        int row = rowByAbsoluteY(y);
        int start = row ? _rowCumulativeHeights[row - 1] : 0;
        int end = _rowCumulativeHeights[row];
        if (y <= start)
            return row;
        // align to next col
        return rowByAbsoluteY(end);
    }

    /// returns last fully visible row in scroll area
    protected int lastScrollRow() {
        if (_changedSize) updateCumulativeSizes();
        int y = nonScrollAreaPixels.y + _scrollY + _visibleScrollableArea.height - 1;
        int row = rowByAbsoluteY(y);
        int end = _rowCumulativeHeights[row];
        if (y >= end - 1) // fully visible
            return row;
        if (row > nonScrollRows && row > scrollRow)
            row--;
        return row;
    }

    /// move scroll position horizontally by dx, and vertically by dy; returns true if scrolled
    bool scrollBy(int dx, int dy) {
        if (_changedSize) updateCumulativeSizes();
        int col = scrollCol + dx;
        int row = scrollRow + dy;
        if (col >= _cols)
            col = _cols - 1;
        if (row >= _rows)
            row = _rows - 1;
        if (col < nonScrollCols)
            col = nonScrollCols;
        if (row < nonScrollRows)
            row = nonScrollRows;
        Rect rc = cellRectNoScroll(col, row);
        Point ns = nonScrollAreaPixels;
        return scrollTo(rc.left - ns.x, rc.top - ns.y);
    }

    /// override to support modification of client rect after change, e.g. apply offset
    override protected void handleClientRectLayout(ref Rect rc) {
        //correctScrollPos();
    }

    // ensure scroll position is inside min/max area
    protected void correctScrollPos() {
        if (_changedSize) updateCumulativeSizes();
        int maxscrollx = _fullScrollableArea.width - _visibleScrollableArea.width;
        int maxscrolly = _fullScrollableArea.height - _visibleScrollableArea.height;
        if (_scrollX < 0)
            _scrollX = 0;
        if (_scrollY < 0)
            _scrollY = 0;
        if (_scrollX > maxscrollx)
            _scrollX = maxscrollx;
        if (_scrollY > maxscrolly)
            _scrollY = maxscrolly;
    }

    /// set scroll position to show specified cell as top left in scrollable area; col or row -1 value means no change
    bool scrollTo(int x, int y, GridWidgetBase source = null, bool doNotify = true) {
        if (_changedSize) updateCumulativeSizes();
        int oldx = _scrollX;
        int oldy = _scrollY;
        _scrollX = x;
        _scrollY = y;
        correctScrollPos();
        updateScrollBars();
        invalidate();
        bool changed = oldx != _scrollX || oldy != _scrollY;
        if (doNotify && changed && viewScrolled.assigned) {
            if (source is null)
                source = this;
            viewScrolled(source, x, y);
        }
        return changed;
    }

    /// process horizontal scrollbar event
    override bool onHScroll(ScrollEvent event) {
        if (event.action == ScrollAction.SliderMoved || event.action == ScrollAction.SliderReleased) {
            scrollTo(event.position, _scrollY);
        } else if (event.action == ScrollAction.PageUp) {
            dispatchAction(new Action(GridActions.ScrollPageLeft));
        } else if (event.action == ScrollAction.PageDown) {
            dispatchAction(new Action(GridActions.ScrollPageRight));
        } else if (event.action == ScrollAction.LineUp) {
            dispatchAction(new Action(GridActions.ScrollLeft));
        } else if (event.action == ScrollAction.LineDown) {
            dispatchAction(new Action(GridActions.ScrollRight));
        }
        return true;
    }

    /// process vertical scrollbar event
    override bool onVScroll(ScrollEvent event) {
        if (event.action == ScrollAction.SliderMoved || event.action == ScrollAction.SliderReleased) {
            scrollTo(_scrollX, event.position);
        } else if (event.action == ScrollAction.PageUp) {
            dispatchAction(new Action(GridActions.ScrollPageUp));
        } else if (event.action == ScrollAction.PageDown) {
            dispatchAction(new Action(GridActions.ScrollPageDown));
        } else if (event.action == ScrollAction.LineUp) {
            dispatchAction(new Action(GridActions.ScrollUp));
        } else if (event.action == ScrollAction.LineDown) {
            dispatchAction(new Action(GridActions.ScrollDown));
        }
        return true;
    }

    /// ensure that cell is visible (scroll if necessary)
    void makeCellVisible(int col, int row) {
        if (_changedSize) updateCumulativeSizes();
        int newx = _scrollX;
        int newy = _scrollY;
        Rect rc = cellRectNoScroll(col, row);
        Rect visibleRc = _visibleScrollableArea;
        if (col >= nonScrollCols) {
            // can scroll X
            if (rc.left < visibleRc.left) {
                // scroll left
                newx += rc.left - visibleRc.left;
            } else if (rc.right > visibleRc.right) {
                // scroll right
                newx += rc.right - visibleRc.right;
            }
        }
        if (row >= nonScrollRows) {
            // can scroll Y
            if (rc.top < visibleRc.top) {
                // scroll left
                newy += rc.top - visibleRc.top;
            } else if (rc.bottom > visibleRc.bottom) {
                // scroll right
                newy += rc.bottom - visibleRc.bottom;
            }
        }
        if (newy < 0)
            newy = 0;
        if (newx < 0)
            newx = 0;
        if (newx != _scrollX || newy != _scrollY) {
            scrollTo(newx, newy);
        }
    }

	bool multiSelectCell(int col, int row, bool expandExisting = false) {
        if (_col == col && _row == row && !expandExisting)
            return false; // same position
        if (col < _headerCols || row < _headerRows || col >= _cols || row >= _rows)
            return false; // out of range
        if (_changedSize) updateCumulativeSizes();
        _lastSelectedCell.x = col;
        _lastSelectedCell.y = row;
        if (_rowSelect) col = _headerCols;
        if (expandExisting) {
            _selection.clear();
            int startX = _col - _headerCols;
            int startY = _row - headerRows;
            int endX = col - _headerCols;
            int endY = row - headerRows;
            if (_rowSelect) startX = 0;
            if (startX > endX) {
                startX = endX;
                endX = _col - _headerCols;
            }
            if (startY > endY) {
                startY = endY;
                endY = _row - _headerRows;
            }
            for (int x = startX; x <= endX; ++x) {
                for (int y = startY; y <= endY; ++y) {
                    _selection.insert(Point(x, y));
                }
            }
        } else {
            _selection.insert(Point(col - _headerCols, row - _headerRows));
            _col = col;
            _row = row;
        }
        invalidate();
        calcScrollableAreaPos();
        makeCellVisible(_lastSelectedCell.x, _lastSelectedCell.y);
        return true;
	}

    /// move selection to specified cell
    bool selectCell(int col, int row, bool makeVisible = true, GridWidgetBase source = null, bool needNotification = true) {
        if (source is null)
            source = this;
        if (col < _headerCols || row < _headerRows || col >= _cols || row >= _rows)
            return false; // out of range: the selection stays (#1371; e.g. Up on the top row)
        bool samePosition = _col == col && _row == row;
        if (_changedSize) updateCumulativeSizes();
        _col = col;
        _row = row;
        _lastSelectedCell = Point(col, row);
        // the selection becomes this cell, also for the current cell (#1371: a click on it emptied the selection;
        // a multi-selection collapses to it, as for another cell)
        Point p = _rowSelect ? Point(0, row - _headerRows) : Point(col - _headerCols, row - _headerRows);
        bool selectionChanged = _selection.length != 1 || p !in _selection;
        if (selectionChanged) {
            _selection.clear();
            _selection.insert(p);
            invalidate(); // not for each mouse move within the current cell
        }
        if (samePosition) {
            if (makeVisible) {
                calcScrollableAreaPos();
                makeCellVisible(_col, _row);
            }
            if (selectionChanged && needNotification && cellSelected.assigned)
                cellSelected(source, _col - _headerCols, _row - _headerRows);
            return false; // the current cell didn't change
        }
        calcScrollableAreaPos();
        if (makeVisible)
            makeCellVisible(_col, _row);
        if (needNotification && cellSelected.assigned)
            cellSelected(source, _col - _headerCols, _row - _headerRows);
        return true;
    }

    /// Select cell and call onCellActivated handler
    bool activateCell(int col, int row) {
        if (_changedSize) updateCumulativeSizes();
        if (_col != col || _row != row) {
            selectCell(col, row, true);
        }
        if (cellActivated.assigned)
            cellActivated(this, this.col, this.row);
        return true;
    }

    // in-place editing (#1372)

    /// the editor: a child created at the first edit, kept (hidden) between edits: it is never destroyed while it
    /// handles its own keys or focus change
    protected EditLine _cellEditor;
    /// the cell being edited (without the header cells), -1 when no cell is edited
    protected int _editCol = -1, _editRow = -1;
    /// the key up of the Escape that cancelled editing: not passed on (e.g. to a dialog, which would close)
    private bool _swallowEscapeUp;
    /// counts the edits started: a handler may start the next edit (e.g. the cell below)
    private uint _editSerial;

    /// the editor's mouse area is its visible part: not under the fixed rows and columns, not outside its cell
    private static class CellEditLine : EditLine {
        Rect visibleRect;
        this(string ID) { super(ID); }
        override bool isPointInside(int x, int y) {
            return super.isPointInside(x, y) && visibleRect.isPointInside(x, y);
        }
        /// removed from the window while editing, with the grid: cancelled, as for any lost focus (#1399)
        override protected void handleFocusDropped() {
            super.handleFocusDropped();
            if (auto grid = cast(GridWidgetBase)parent)
                grid.closeCellEditor(false);
        }
    }

    /// true while a cell is edited
    @property bool isEditing() const { return _editCol >= 0; }
    /// the column of the cell being edited (without the header columns), -1 if none
    @property int editCol() const { return _editCol; }
    /// the row of the cell being edited (without the header rows), -1 if none
    @property int editRow() const { return _editRow; }
    /// the editor (null before the first edit); its text, for tests and handlers
    @property EditLine cellEditor() { return _cellEditor; }

    /**
        Edits the cell (`col`, `row`, without the header cells) in place: selects it, opens the editor with the
        cell's text selected and gives it the focus. Returns false if editing isn't enabled (`cellEditEnd`), the cell
        is out of range or `cellEditStart` refused it. Another cell being edited is cancelled first.
    */
    bool editCell(int col, int row) {
        if (!cellEditEnd.assigned || col < 0 || row < 0 || col + _headerCols >= _cols || row + _headerRows >= _rows)
            return false;
        if (isEditing)
            closeCellEditor(false);
        if (_col != col + _headerCols || _row != row + _headerRows)
            selectCell(col + _headerCols, row + _headerRows); // (not for the current cell: keeps a multi-selection)
        if (!_cellEditor) {
            _cellEditor = new CellEditLine("GRID_CELL_EDITOR");
            _cellEditor.visibility = Visibility.Gone;
            _cellEditor.enterKey = delegate(EditWidgetBase editor) {
                commitCellEdit();
                return true;
            };
            _cellEditor.focusChange = delegate(Widget w, bool focused) {
                // a click elsewhere or another window: cancelled, not applied (#1372)
                if (!focused && isEditing)
                    closeCellEditor(false);
                return true;
            };
            addChild(_cellEditor);
        }
        updateCellEditorStyle();
        _cellEditor.text = cellEditText(col, row);
        if (cellEditStart.assigned && !cellEditStart(this, col, row, _cellEditor)) {
            if (_cellEditor.focused)
                setFocus(); // a cancelled edit's focus: not left on the hidden editor
            return false;
        }
        _editCol = col;
        _editRow = row;
        _editSerial++;
        onCellEditStarted();
        _cellEditor.visibility = Visibility.Visible;
        layoutCellEditor();
        _cellEditor.selectAll();
        _cellEditor.setFocus();
        invalidate();
        return true;
    }

    /// cancels editing: the cell keeps its value, the grid gets the focus back
    void cancelEdit() {
        closeCellEditor(true);
    }

    /// the text to edit in a cell (without the header cells): none here, the cell text in string grids
    protected dstring cellEditText(int col, int row) {
        return null;
    }

    /// called when editing of the cell `_editCol`, `_editRow` started (e.g. to remember what the row shows)
    protected void onCellEditStarted() {
    }

    /// Enter in the editor: the handler applies the text, the editor closes if it accepts it (the edit is cancelled
    /// if the handler was removed while editing)
    protected void commitCellEdit() {
        if (!isEditing)
            return;
        uint serial = _editSerial;
        if (cellEditEnd.assigned && !cellEditEnd(this, _editCol, _editRow, _cellEditor.text))
            return; // kept open
        if (serial == _editSerial)
            closeCellEditor(true); // (not another edit the handler started)
    }

    /// closes the editor; `focusGrid`: the grid gets the focus (not when the focus moved elsewhere)
    protected void closeCellEditor(bool focusGrid) {
        if (!isEditing)
            return;
        _editCol = _editRow = -1; // first: the focus change below doesn't cancel again
        bool hadFocus = _cellEditor.focused;
        if (focusGrid && hadFocus)
            setFocus();
        _cellEditor.visibility = Visibility.Gone;
        invalidate();
    }

    /// the edit line's look without its frame and margins, so that it fits a row: the theme's edit background, a
    /// small padding
    protected void updateCellEditorStyle() {
        _cellEditor.styleId = STYLE_EDIT_LINE;
        _cellEditor.backgroundColor(_cellEditor.style.customColor("edit_background", 0xFFFFFF))
            .margins(Rect(0, 0, 0, 0)).padding(makePointSize(Rect(1, 0, 1, 0))).minWidth(0).minHeight(0)
            .alignment(Align.Left | Align.VCenter);
    }

    /// the edited cell's rectangle in window coordinates
    protected Rect cellEditorCellRect() {
        if (_changedSize) updateCumulativeSizes();
        Rect rc = cellRect(_editCol + _headerCols, _editRow + _headerRows);
        rc.moveBy(_clientRect.left, _clientRect.top);
        return rc;
    }

    /// lays out the editor over its cell: the cell's width, centered at its own height (as EditLine aligns itself);
    /// its visible part: the cell, without the fixed rows and columns if the cell scrolls
    protected void layoutCellEditor() {
        if (!isEditing)
            return;
        Rect rc = cellEditorCellRect();
        if (rc != _cellEditorCell || _cellEditor.needLayout) {
            _cellEditorCell = rc;
            _cellEditor.measure(rc.width, rc.height);
            _cellEditor.layout(rc);
        }
        Rect clip = _clientRect;
        Point ns = nonScrollAreaPixels;
        if (_editCol + _headerCols >= nonScrollCols)
            clip.left = min(clip.right, clip.left + ns.x);
        if (_editRow + _headerRows >= nonScrollRows)
            clip.top = min(clip.bottom, clip.top + ns.y);
        if (!clip.intersect(rc))
            clip = Rect.init;
        (cast(CellEditLine)_cellEditor).visibleRect = clip;
    }
    /// the cell rectangle the editor was laid out in
    private Rect _cellEditorCell;

    /// cancels editing when the rows or columns change: the edited cell may show something else now
    protected void cancelEditOnResize() {
        if (isEditing)
            closeCellEditor(true);
    }

    /// Escape cancels editing (keys the editor doesn't take come here); F2 edits the current cell
    override bool onKeyEvent(KeyEvent event) {
        if (_swallowEscapeUp && !isEditing && event.action == KeyAction.KeyDown)
            _swallowEscapeUp = false; // that key up was lost (e.g. another window got the focus)
        if (event.keyCode == KeyCode.ESCAPE && !event.hasModifiers) {
            if (isEditing) {
                if (event.action == KeyAction.KeyDown) {
                    cancelEdit();
                    _swallowEscapeUp = true;
                }
                return true;
            }
            if (_swallowEscapeUp && event.action == KeyAction.KeyUp) {
                _swallowEscapeUp = false;
                return true;
            }
        }
        if (isEditing)
            return false; // other keys the editor passes on (e.g. Enter without a handler): not for the grid
        if (event.action == KeyAction.KeyDown && event.keyCode == KeyCode.F2 && !event.hasModifiers
                && cellEditEnd.assigned && _col >= _headerCols && _row >= _headerRows) {
            if (editCell(_col - _headerCols, _row - _headerRows))
                return true;
        }
        return super.onKeyEvent(event);
    }

    /// draws the grid, then the editor over its cell, clipped to its visible part (see `layoutCellEditor()`)
    override void onDraw(DrawBuf buf) {
        super.onDraw(buf);
        if (!isEditing || visibility != Visibility.Visible)
            return;
        layoutCellEditor();
        Rect clip = (cast(CellEditLine)_cellEditor).visibleRect;
        if (clip.empty)
            return;
        auto _ = ClipRectSaver(buf, clip, alpha);
        buf.fillRect(_cellEditorCell, _cellEditor.backgroundColor); // the cell around the editor
        _cellEditor.onDraw(buf);
        // a frame in the selection color shows the edited cell (the editor has no frame of its own to fit the row)
        static if (!WIDGET_STYLE_CONSOLE)
            buf.drawFrame(_cellEditorCell, style.customColor("grid_selection_color", 0x804040FF) & 0xFFFFFF,
                Rect(1, 1, 1, 1));
    }

    /// cell popup menu
    Signal!CellPopupMenuHandler cellPopupMenu;
    /// popup menu item action
    Signal!MenuItemActionHandler menuItemAction;

    protected MenuItem getCellPopupMenu(int col, int row) {
        if (cellPopupMenu.assigned)
            return cellPopupMenu(this, col, row);
        return null;
    }

    /// handle popup menu action
    protected override bool onMenuItemAction(const Action action) {
        if (menuItemAction.assigned)
            return menuItemAction(action);
        return false;
    }

    /// returns true if widget can show popup menu (e.g. by mouse right click at point x,y)
    override bool canShowPopupMenu(int x, int y) {
        int col, row;
        Rect rc;
        x -= _clientRect.left;
        y -= _clientRect.top;
        pointToCell(x, y, col, row, rc);
        MenuItem item = getCellPopupMenu(col - _headerCols, row - _headerRows);
        if (!item)
            return false;
        return true;
    }

    /// shows popup menu at (x,y)
    override void showPopupMenu(int xx, int yy) {
        int col, row;
        Rect rc;
        int x = xx - _clientRect.left;
        int y = yy - _clientRect.top;
        pointToCell(x, y, col, row, rc);
        MenuItem menu = getCellPopupMenu(col - _headerCols, row - _headerRows);
        if (menu) {
            import dlangui.widgets.popup;
            menu.updateActionState(this);
            PopupMenu popupMenu = new PopupMenu(menu);
            popupMenu.menuItemAction = this;
            PopupWidget popup = window.showPopup(popupMenu, this, PopupAlign.Point | PopupAlign.Right, xx, yy);
            popup.flags = PopupFlags.CloseOnClickOutside;
        }
    }

    /// returns mouse cursor type for widget
    override uint getCursorType(int x, int y) {
        if (_allowColResizing) {
            if (_colResizingIndex >= 0) // resizing in progress
                return CursorType.SizeWE;
            int col = isColumnResizingPoint(x, y);
            if (col >= 0)
                return CursorType.SizeWE;
        }
        return CursorType.Arrow;
    }

    protected int _colResizingIndex = -1;
    protected int _colResizingStartX = -1;
    protected int _colResizingStartWidth = -1;

    protected void startColResize(int col, int x) {
        _colResizingIndex = col;
        _colResizingStartX = x;
        _colResizingStartWidth = _colWidths[col];
    }
    protected void processColResize(int x) {
        if (_colResizingIndex < 0 || _colResizingIndex >= _cols)
            return;
        int newWidth = _colResizingStartWidth + x - _colResizingStartX;
        if (newWidth < 0)
            newWidth = 0;
        _colWidths[_colResizingIndex] = newWidth;
        _changedSize = true;
        updateCumulativeSizes();
        updateScrollBars();
        invalidate();
    }
    protected void endColResize() {
        _colResizingIndex = -1;
    }

    /// return column index to resize if point is in column resize area in header row, -1 if outside resize area
    int isColumnResizingPoint(int x, int y) {
        if (_changedSize) updateCumulativeSizes();
        x -= _clientRect.left;
        y -= _clientRect.top;
        if (!_headerRows)
            return -1; // no header rows
        if (y >= _rowCumulativeHeights[_headerRows - 1])
            return -1; // not in header row
        // point is somewhere in header row
        int resizeRange = BACKEND_GUI ? 4.pointsToPixels : 1;
        if (x >= nonScrollAreaPixels.x)
            x += _scrollX;
        int col = colByAbsoluteX(x);
        int start = col > 0 ? _colCumulativeWidths[col - 1] : 0;
        int end = (col < _cols ? _colCumulativeWidths[col] : _colCumulativeWidths[$ - 1]) - 1;
        //Log.d("column range ", start, "..", end, " x=", x);
        if (x >= end - resizeRange / 2)
            return col; // resize this column
        if (x <= start + resizeRange / 2)
            return col - 1; // resize previous column
        return -1;
    }

    /// handle mouse wheel events
    override bool onMouseEvent(MouseEvent event) {
        if (visibility != Visibility.Visible)
            return false;
        int c, r; // col, row
        Rect rc;
        bool cellFound = false;
        bool normalCell = false;
        bool insideHeaderRow = false;
        bool insideHeaderCol = false;
        if (_colResizingIndex >= 0) {
            if (event.action == MouseAction.Move) {
                // column resize is active
                processColResize(event.x);
                return true;
            }
            if (event.action == MouseAction.ButtonUp || event.action == MouseAction.Cancel) {
                // stop column resizing
                if (event.action == MouseAction.ButtonUp)
                    processColResize(event.x);
                endColResize();
                return true;
            }
        }
        // convert coordinates
        if (event.action == MouseAction.ButtonUp || event.action == MouseAction.ButtonDown || event.action == MouseAction.Move) {
            int x = event.x;
            int y = event.y;
            x -= _clientRect.left;
            y -= _clientRect.top;
            if (_headerRows)
                insideHeaderRow = y < _rowCumulativeHeights[_headerRows - 1];
            if (_headerCols)
                insideHeaderCol = y < _colCumulativeWidths[_headerCols - 1];
            cellFound = pointToCell(x, y, c, r, rc);
            normalCell = c >= _headerCols && r >= _headerRows;
        }
        if (event.action == MouseAction.ButtonDown && event.button == MouseButton.Left) {
            if (canFocus && !focused)
                setFocus();
            int resizeCol = isColumnResizingPoint(event.x, event.y);
            if (resizeCol >= 0) {
                // start column resizing
                startColResize(resizeCol, event.x);
                event.track(this);
                return true;
            }
            if (cellFound && normalCell) {
                if (c == _col && r == _row && event.doubleClick) {
                    // activated on the release: the activation may close the window (e.g. a file dialog), and the
                    // still pressed button would then reach the window below as a drag (#852)
                    _activateOnButtonUp = true;
                    _activateCol = c;
                    _activateRow = r;
                } else if (_multiSelect && (event.flags & (MouseFlag.Shift | MouseFlag.Control)) != 0) {
                    multiSelectCell(c, r, (event.flags & MouseFlag.Shift) != 0);
                } else {
                    selectCell(c, r);
                }
            }
            return true;
        }
        if (event.action == MouseAction.ButtonUp && event.button == MouseButton.Left) {
            if (_activateOnButtonUp) {
                _activateOnButtonUp = false;
                if (cellFound && normalCell && c == _activateCol && r == _activateRow) {
                    activateCell(c, r);
                    return true;
                }
            }
            if (cellFound && !normalCell) {
                if (headerCellClicked.assigned) {
                    headerCellClicked(this, c, r);
                }
            }
        }
        if (event.action == MouseAction.Cancel)
            _activateOnButtonUp = false; // (not on FocusOut: the release must be over the same cell anyway)
        if (event.action == MouseAction.Move && (event.flags & MouseFlag.LButton)) {
            // TODO: selection
            if (cellFound && normalCell) {
                if (_multiSelect) {
                    multiSelectCell(c, r, true);
                } else {
                    selectCell(c, r);
                }
            }
            return true;
        }
        if (event.action == MouseAction.Wheel) {
            if (event.flags & MouseFlag.Shift)
                scrollBy(-cast(int)event.wheelDelta, 0);
            else
                scrollBy(0, -cast(int)event.wheelDelta);
            return true;
        }
        return super.onMouseEvent(event);
    }

    protected bool _fullColumnOnLeft = true;
    /// Extends scroll area to show full column at left when scrolled to rightmost column
    @property bool fullColumnOnLeft() { return _fullColumnOnLeft; }
    /// Extends scroll area to show full column at left when scrolled to rightmost column
    @property GridWidgetBase fullColumnOnLeft(bool newFullColumnOnLeft) {
        if (_fullColumnOnLeft != newFullColumnOnLeft) {
            _fullColumnOnLeft = newFullColumnOnLeft;
            updateScrollBars();
        }
        return this;
    }

    protected bool _fullRowOnTop = true;
    /// Extends scroll area to show full row at top when scrolled to end row
    @property bool fullRowOnTop() { return _fullRowOnTop; }
    /// Extends scroll area to show full row at top when scrolled to end row
    @property GridWidgetBase fullRowOnTop(bool newFullRowOnTop) {
        if (_fullRowOnTop != newFullRowOnTop) {
            _fullRowOnTop = newFullRowOnTop;
            updateScrollBars();
        }
        return this;
    }

    /// calculate scrollable area info
    protected void calcScrollableAreaPos() {
        // don't calc if client rect was not set
        if (_clientRect.size.x == 0 && _clientRect.size.y == 0) {
            _scrollX = 0;
            _scrollY = 0;
            return;
        }

        if (_scrollX < 0)
            _scrollX = 0;
        if (_scrollY < 0)
            _scrollY = 0;
        // calculate _fullScrollableArea, _visibleScrollableArea relative to clientRect
        Point nonscrollPixels = nonScrollAreaPixels;
        Point fullPixels = fullAreaPixels;
        Point clientPixels = _clientRect.size;
        Point scrollableClient = clientPixels - nonscrollPixels;
        if (scrollableClient.x < 0)
            scrollableClient.x = 0;
        if (scrollableClient.y < 0)
            scrollableClient.y = 0;
        _fullScrollableArea = Rect(nonscrollPixels.x, nonscrollPixels.y, fullPixels.x, fullPixels.y);
        if (_fullScrollableArea.right < clientPixels.x)
            _fullScrollableArea.right = clientPixels.x;
        if (_fullScrollableArea.bottom < clientPixels.y)
            _fullScrollableArea.bottom = clientPixels.y;

        // extending scroll area if necessary
        if (_fullRowOnTop || _fullColumnOnLeft) {
            int maxscrollx = _fullScrollableArea.right - scrollableClient.x;
            int col = colByAbsoluteX(maxscrollx);
            int maxscrolly = _fullScrollableArea.bottom - scrollableClient.y;
            int row = rowByAbsoluteY(maxscrolly);
            Rect rc = cellRectNoScroll(col, row);

            // extend scroll area to show full column at left when scrolled to rightmost column
            if (_fullColumnOnLeft && maxscrollx >= nonscrollPixels.x && rc.left < maxscrollx)
                _fullScrollableArea.right += rc.right - maxscrollx;


            // extend scroll area to show full row at top when scrolled to end row
            if (_fullRowOnTop && maxscrolly >= nonscrollPixels.y && rc.top < maxscrolly)
                _fullScrollableArea.bottom += rc.bottom - maxscrolly;
        }

        // scrollable area
        Point scrollableClientAreaSize = scrollableClient; // size left for scrollable area
        int scrollx = nonscrollPixels.x + _scrollX;
        int scrolly = nonscrollPixels.y + _scrollY;
        _visibleScrollableArea = Rect(scrollx, scrolly, scrollx + scrollableClientAreaSize.x, scrolly + scrollableClientAreaSize.y);
    }

    protected int _maxScrollCol;
    protected int _maxScrollRow;

    override protected bool handleAction(const Action a) {
        calcScrollableAreaPos();
        int actionId = a.id;
        if (_rowSelect) {
            switch(actionId) with(GridActions)
            {
                case Left:
                    actionId = GridActions.ScrollLeft;
                    break;
                case Right:
                    actionId = GridActions.ScrollRight;
                    break;
                //case LineBegin:
                //    actionId = GridActions.ScrollPageLeft;
                //    break;
                //case LineEnd:
                //    actionId = GridActions.ScrollPageRight;
                //    break;
                default:
                    break;
            }
        }

        int sc = scrollCol; // first fully visible column in scroll area
        int sr = scrollRow; // first fully visible row in scroll area
        switch (actionId) with(GridActions)
        {
            case ActivateCell:
                if (cellActivated.assigned) {
                    cellActivated(this, col, row);
                    return true;
                }
                return false;
            case ScrollLeft:
                scrollBy(-1, 0);
                return true;
            case Left:
                selectCell(_col - 1, _row);
                return true;
            case SelectLeft:
                if (_multiSelect) {
                    multiSelectCell(_lastSelectedCell.x - 1, _lastSelectedCell.y, true);
                } else {
                    selectCell(_col - 1, _row);
                }
                return true;
            case ScrollRight:
                scrollBy(1, 0);
                return true;
            case Right:
                selectCell(_col + 1, _row);
                return true;
            case SelectRight:
                if (_multiSelect) {
                    multiSelectCell(_lastSelectedCell.x + 1, _lastSelectedCell.y, true);
                } else {
                    selectCell(_col + 1, _row);
                }
                return true;
            case ScrollUp:
                scrollBy(0, -1);
                return true;
            case Up:
                selectCell(_col, _row - 1);
                return true;
            case SelectUp:
                if (_multiSelect) {
                    multiSelectCell(_lastSelectedCell.x, _lastSelectedCell.y - 1, true);
                } else {
                    selectCell(_col, _row - 1);
                }
                return true;
            case ScrollDown:
                if (lastScrollRow < _rows - 1)
                    scrollBy(0, 1);
                return true;
            case Down:
                selectCell(_col, _row + 1);
                return true;
            case SelectDown:
                if (_multiSelect) {
                    multiSelectCell(_lastSelectedCell.x, _lastSelectedCell.y + 1, true);
                } else {
                    selectCell(_col, _row + 1);
                }
                return true;
            case ScrollPageLeft:
                // scroll left cell by cell
                while (scrollCol > nonScrollCols) {
                    scrollBy(-1, 0);
                    if (lastScrollCol <= sc)
                        break;
                }
                return true;
            case ScrollPageRight:
                int prevCol = lastScrollCol;
                while (scrollCol < prevCol) {
                    if (!scrollBy(1, 0))
                        break;
                }
                return true;
            case ScrollPageUp:
                // scroll up line by line
                while (scrollRow > nonScrollRows) {
                    scrollBy(0, -1);
                    if (lastScrollRow <= sr)
                        break;
                }
                return true;
            case ScrollPageDown:
                int prevRow = lastScrollRow;
                while (scrollRow < prevRow) {
                    if (!scrollBy(0, 1))
                        break;
                }
                return true;
            case SelectLineBegin:
                if (!_multiSelect) goto case LineBegin;
                if (_rowSelect) goto case SelectDocumentBegin;
                if (sc > nonScrollCols && _col > sc) {
                    multiSelectCell(sc, _lastSelectedCell.y, true);
                } else {
                    if (sc > nonScrollCols) {
                        _scrollX = 0;
                        updateScrollBars();
                        invalidate();
                    }
                    multiSelectCell(_headerCols, _lastSelectedCell.y, true);
                }
                return true;
            case LineBegin:
                if (_rowSelect) goto case DocumentBegin;
                if (sc > nonScrollCols && _col > sc) {
                    // move selection and don's scroll
                    selectCell(sc, _row);
                } else {
                    // scroll
                    if (sc > nonScrollCols) {
                        _scrollX = 0;
                        updateScrollBars();
                        invalidate();
                    }
                    selectCell(_headerCols, _row);
                }
                return true;
            case SelectLineEnd:
                if (!_multiSelect) goto case LineEnd;
                if (_rowSelect) goto case SelectDocumentEnd;
                if (_col < lastScrollCol) {
                    // move selection and don's scroll
                    multiSelectCell(lastScrollCol, _lastSelectedCell.y, true);
                } else {
                    multiSelectCell(_cols - 1, _lastSelectedCell.y, true);
                }
                return true;
            case LineEnd:
                if (_rowSelect) goto case DocumentEnd;
                if (_col < lastScrollCol) {
                    // move selection and don's scroll
                    selectCell(lastScrollCol, _row);
                } else {
                    selectCell(_cols - 1, _row);
                }
                return true;
            case SelectDocumentBegin:
                if (!_multiSelect) goto case DocumentBegin;
                if (_scrollY > 0) {
                    _scrollY = 0;
                    updateScrollBars();
                    invalidate();
                }
                multiSelectCell(_lastSelectedCell.x, _headerRows, true);
                return true;
            case DocumentBegin:
                if (_scrollY > 0) {
                    _scrollY = 0;
                    updateScrollBars();
                    invalidate();
                }
                selectCell(_col, _headerRows);
                return true;
            case SelectDocumentEnd:
                if (!_multiSelect) goto case DocumentEnd;
                multiSelectCell(_lastSelectedCell.x, _rows - 1, true);
                return true;
            case DocumentEnd:
                selectCell(_col, _rows - 1);
                return true;
            case SelectAll:
                if (!_multiSelect) return true;
                int endX = row;
                if (_rowSelect) endX = 0;
                for (int x = 0; x <= endX; ++x) {
                    for (int y = 0; y < rows; ++y) {
                        _selection.insert(Point(x, y));
                    }
                }
                invalidate();
                return true;
            case SelectPageBegin:
                if (!_multiSelect) goto case PageBegin;
                if (scrollRow > nonScrollRows)
                    multiSelectCell(_lastSelectedCell.x, scrollRow, true);
                else
                    multiSelectCell(_lastSelectedCell.x, _headerRows, true);
                return true;
            case PageBegin:
                if (scrollRow > nonScrollRows)
                    selectCell(_col, scrollRow);
                else
                    selectCell(_col, _headerRows);
                return true;
            case SelectPageEnd:
                if (!_multiSelect) goto case PageEnd;
                multiSelectCell(_lastSelectedCell.x, lastScrollRow, true);
                return true;
            case PageEnd:
                selectCell(_col, lastScrollRow);
                return true;
            case SelectPageUp:
                if (_row > sr) {
                    // not at top scrollable cell
                    multiSelectCell(_lastSelectedCell.x, sr, true);
                } else {
                    // at top of scrollable area
                    if (scrollRow > nonScrollRows) {
                        // scroll up line by line
                        int prevRow = _row;
                        for (int i = prevRow - 1; i >= _headerRows; i--) {
                            multiSelectCell(_lastSelectedCell.x, i, true);
                            if (lastScrollRow <= prevRow)
                                break;
                        }
                    } else {
                        // scrolled to top - move upper cell
                        multiSelectCell(_lastSelectedCell.x, _headerRows, true);
                    }
                }
                return true;
            case PageUp:
                if (_row > sr) {
                    // not at top scrollable cell
                    selectCell(_col, sr);
                } else {
                    // at top of scrollable area
                    if (scrollRow > nonScrollRows) {
                        // scroll up line by line
                        int prevRow = _row;
                        for (int i = prevRow - 1; i >= _headerRows; i--) {
                            selectCell(_col, i);
                            if (lastScrollRow <= prevRow)
                                break;
                        }
                    } else {
                        // scrolled to top - move upper cell
                        selectCell(_col, _headerRows);
                    }
                }
                return true;
            case SelectPageDown:
                if (_row < _rows - 1) {
                    int lr = lastScrollRow;
                    if (_row < lr) {
                        // not at bottom scrollable cell
                        multiSelectCell(_lastSelectedCell.x, lr, true);
                    } else {
                        // scroll down
                        int prevRow = _row;
                        for (int i = prevRow + 1; i < _rows; i++) {
                            multiSelectCell(_lastSelectedCell.x, i, true);
                            calcScrollableAreaPos();
                            if (scrollRow >= prevRow)
                                break;
                        }
                    }
                }
                return true;
            case PageDown:
                if (_row < _rows - 1) {
                    int lr = lastScrollRow;
                    if (_row < lr) {
                        // not at bottom scrollable cell
                        selectCell(_col, lr);
                    } else {
                        // scroll down
                        int prevRow = _row;
                        for (int i = prevRow + 1; i < _rows; i++) {
                            selectCell(_col, i);
                            calcScrollableAreaPos();
                            if (scrollRow >= prevRow)
                                break;
                        }
                    }
                }
                return true;
            default:
                return super.handleAction(a);
        }
    }

    /// calculate full content size in pixels
    override Point fullContentSize() {
        Point sz;
        for (int i = 0; i < _cols; i++)
            sz.x += _colWidths[i];
        for (int i = 0; i < _rows; i++)
            sz.y += _rowHeights[i];
        return sz;
    }

    protected int _minVisibleCols = 2;
    protected int _minVisibleRows = 2;

    /// returns number of columns from 0 that are taken to measure minimum visible width
    @property int minVisibleCols() {
        return _minVisibleCols;
    }

    /// sets number of columns from 0 that are taken to measure minimum visible width
    @property void minVisibleCols(int newMinVisibleCols) {
        _minVisibleCols = newMinVisibleCols;
        requestLayout();
    }

    /// returns number of rows from 0 that are taken to measure minimum visible height
    @property int minVisibleRows() {
        return _minVisibleRows;
    }

    /// sets number of rows from 0 that are taken to measure minimum visible height, if there are too little rows last row height is multiplied
    @property void minVisibleRows(int newMinVisibleRows) {
        _minVisibleRows = newMinVisibleRows;
        requestLayout();
    }


    /// calculate minimum size of widget
    override Point minimumVisibleContentSize() {
        Point sz;
        if (_cols == 0 || _rows == 0) {
            sz.x = scaledPixels(100); // pixels at 100% scaling (#840)
            sz.y = scaledPixels(100);
            return sz;
        }

        // width:
        int firstVisibleCol = (showRowHeaders) ? 0 : _headerCols;
        for (int i = firstVisibleCol ; i < min(_cols, _minVisibleCols + firstVisibleCol) ; i++)
            sz.x += _colWidths[i];

        // height
        int firstVisibleRow = (showColHeaders) ? 0 : _headerRows;
        for (int i = firstVisibleRow ; i < min(_rows, _minVisibleRows + firstVisibleRow) ; i++)
            sz.y += _rowHeights[i];

        if (_rows<_minVisibleRows)
            sz.y += (_minVisibleRows - _rows) * _rowHeights[_rows-1];

        return sz;
    }

    override protected void drawClient(DrawBuf buf) {
        if (!_cols || !_rows)
            return; // no cells
        auto _ = ClipRectSaver(buf, _clientRect, 0);

        int nscols = nonScrollCols;
        int nsrows = nonScrollRows;
        Point nspixels = nonScrollAreaPixels;
        int maxVisibleCol = colByAbsoluteX(_clientRect.width + _scrollX);
        int maxVisibleRow = rowByAbsoluteY(_clientRect.height + _scrollY);
        // the non-scrollable rows, then the scrollable ones from the first one not scrolled out above (#1362: large
        // trees in a grid; rowVisible() for every row above it was linear in the scroll position)
        int firstScrollRow = max(nsrows, rowByAbsoluteY(nspixels.y + _scrollY));
        int nextRow(int y) { return y + 1 < nsrows ? y + 1 : max(y + 1, firstScrollRow); }
        for (int phase = 0; phase < 2; phase++) { // phase0 == background, phase1 == foreground
            for (int y = 0; y <= maxVisibleRow; y = nextRow(y)) {
                if (!rowVisible(y))
                    continue;
                for (int x = 0; x <= maxVisibleCol; x++) {
                    if (!colVisible(x))
                        continue;
                    Rect cellRect = cellRectScroll(x, y);
                    if (WIDGET_STYLE_CONSOLE && phase == 1) {
                        cellRect.right--;
                    }
                    Rect clippedCellRect = cellRect;
                    if (x >= nscols && cellRect.left < nspixels.x)
                        clippedCellRect.left = nspixels.x; // clip scrolled left
                    if (y >= nsrows && cellRect.top < nspixels.y)
                        clippedCellRect.top = nspixels.y; // clip scrolled left
                    if (clippedCellRect.empty)
                        continue; // completely clipped out

                    cellRect.moveBy(_clientRect.left, _clientRect.top);
                    clippedCellRect.moveBy(_clientRect.left, _clientRect.top);

                    drawCellClipped(buf, phase, x, y, cellRect, clippedCellRect);
                }
            }
        }
    }

    // draws cell background (phase 0) or content (phase 1) clipped to clippedCellRect
    private void drawCellClipped(DrawBuf buf, int phase, int x, int y, Rect cellRect, Rect clippedCellRect) {
        auto _ = ClipRectSaver(buf, clippedCellRect, 0);
        bool isHeader = x < _headerCols || y < _headerRows;
        if (phase == 0) {
            if (isHeader)
                drawHeaderCellBackground(buf, cellRect, x - _headerCols, y - _headerRows);
            else
                drawCellBackground(buf, cellRect, x - _headerCols, y - _headerRows);
        } else {
            if (isHeader)
                drawHeaderCell(buf, cellRect, x - _headerCols, y - _headerRows);
            else
                drawCell(buf, cellRect, x - _headerCols, y - _headerRows);
        }
    }

    /// draw data cell content
    protected void drawCell(DrawBuf buf, Rect rc, int col, int row) {
        // override it
    }

    /// draw header cell content
    protected void drawHeaderCell(DrawBuf buf, Rect rc, int col, int row) {
        // override it
    }

    /// draw data cell background
    protected void drawCellBackground(DrawBuf buf, Rect rc, int col, int row) {
        // override it
    }

    /// draw header cell background
    protected void drawHeaderCellBackground(DrawBuf buf, Rect rc, int col, int row) {
        // override it
    }

    protected Point measureCell(int x, int y) {
        // override it! (sizes in pixels at 100% scaling, #840)
        return Point(WIDGET_STYLE_CONSOLE ? 5 : scaledPixels(80), WIDGET_STYLE_CONSOLE ? 1 : scaledPixels(20));
    }

    protected int measureColWidth(int x) {
        if (!showRowHeaders && x < _headerCols)
            return 0;
        int m = 0;
        for (int i = 0; i < _rows; i++) {
            Point sz = measureCell(x - _headerCols, i - _headerRows);
            if (m < sz.x)
                m = sz.x;
        }
        //Log.d("measureColWidth ", x, " = ", m);
        static if (BACKEND_GUI) {
            if (m < scaledPixels(10))
                m = scaledPixels(10); // TODO: use min size (pixels at 100% scaling, #840)
        } else {
            if (m < 1)
                m = 1; // TODO: use min size
        }
        return m;
    }

    protected int measureRowHeight(int y) {
        int m = 0;
        for (int i = 0; i < _cols; i++) {
            Point sz = measureCell(i - _headerCols, y - _headerRows);
            if (m < sz.y)
                m = sz.y;
        }
        static if (BACKEND_GUI) {
            if (m < scaledPixels(12))
                m = scaledPixels(12); // TODO: use min size (pixels at 100% scaling, #840)
        }
        return m;
    }

    void autoFitColumnWidth(int i) {
        _colWidths[i] = (i < _headerCols && !_showRowHeaders) ? 0 : measureColWidth(i) + (WIDGET_STYLE_CONSOLE ? 1 : 3.pointsToPixels);
        _changedSize = true;
    }

    /// extend specified column width to fit client area if grid width
    void fillColumnWidth(int colIndex) {
        int w = _clientRect.width;
        int totalw = 0;
        for (int i = 0; i < _cols; i++)
            totalw += _colWidths[i];
        if (w > totalw)
            _colWidths[colIndex + _headerCols] += w - totalw;
        _changedSize = true;
        invalidate();
    }

    void autoFitColumnWidths() {
        for (int i = 0; i < _cols; i++)
            autoFitColumnWidth(i);
        _changedSize = true;
        invalidate();
    }

    void autoFitRowHeight(int i) {
        _rowHeights[i] = (i < _headerRows && !_showColHeaders) ? 0 : measureRowHeight(i) + (WIDGET_STYLE_CONSOLE ? 0 : scaledPixels(2));
        _changedSize = true;
    }

    void autoFitRowHeights() {
        for (int i = 0; i < _rows; i++)
            autoFitRowHeight(i);
    }

    void autoFit() {
        autoFitColumnWidths();
        autoFitRowHeights();
        updateCumulativeSizes();
    }

    this(string ID = null, ScrollBarMode hscrollbarMode = ScrollBarMode.Visible, ScrollBarMode vscrollbarMode = ScrollBarMode.Visible) {
        super(ID, hscrollbarMode, vscrollbarMode);
        _headerCols = 1;
        _headerRows = 1;
        _selection = new RedBlackTree!Point();

        _showColHeaders = true;
        _showRowHeaders = true;
        acceleratorMap.add( [
            new Action(GridActions.Up, KeyCode.UP, 0),
            new Action(GridActions.Down, KeyCode.DOWN, 0),
            new Action(GridActions.Left, KeyCode.LEFT, 0),
            new Action(GridActions.Right, KeyCode.RIGHT, 0),
            new Action(GridActions.LineBegin, KeyCode.HOME, 0),
            new Action(GridActions.LineEnd, KeyCode.END, 0),
            new Action(GridActions.PageUp, KeyCode.PAGEUP, 0),
            new Action(GridActions.PageDown, KeyCode.PAGEDOWN, 0),
            new Action(GridActions.PageBegin, KeyCode.PAGEUP, KeyFlag.Control),
            new Action(GridActions.PageEnd, KeyCode.PAGEDOWN, KeyFlag.Control),
            new Action(GridActions.DocumentBegin, KeyCode.HOME, KeyFlag.Control),
            new Action(GridActions.DocumentEnd, KeyCode.END, KeyFlag.Control),
            new Action(GridActions.SelectUp, KeyCode.UP, KeyFlag.Shift),
            new Action(GridActions.SelectDown, KeyCode.DOWN, KeyFlag.Shift),
            new Action(GridActions.SelectLeft, KeyCode.LEFT, KeyFlag.Shift),
            new Action(GridActions.SelectRight, KeyCode.RIGHT, KeyFlag.Shift),
            new Action(GridActions.SelectLineBegin, KeyCode.HOME, KeyFlag.Shift),
            new Action(GridActions.SelectLineEnd, KeyCode.END, KeyFlag.Shift),
            new Action(GridActions.SelectPageUp, KeyCode.PAGEUP, KeyFlag.Shift),
            new Action(GridActions.SelectPageDown, KeyCode.PAGEDOWN, KeyFlag.Shift),
            new Action(GridActions.SelectPageBegin, KeyCode.PAGEUP, KeyFlag.Control | KeyFlag.Shift),
            new Action(GridActions.SelectPageEnd, KeyCode.PAGEDOWN, KeyFlag.Control | KeyFlag.Shift),
            new Action(GridActions.SelectDocumentBegin, KeyCode.HOME, KeyFlag.Control | KeyFlag.Shift),
            new Action(GridActions.SelectDocumentEnd, KeyCode.END, KeyFlag.Control | KeyFlag.Shift),
            new Action(GridActions.SelectAll, KeyCode.KEY_A, KeyFlag.Control),
            new Action(GridActions.ActivateCell, KeyCode.RETURN, 0),
        ]);
        focusable = true;
        resize(1,1);
    }
}

/**
    Grid of text cells (#1362: the drawing moved here from `StringGridWidget`, for `TreeGridWidget`): measures and
    draws the texts of `cellText`, `colTitle` and `rowTitle`, cell and header backgrounds, the selection and the
    column sort indicators. Subclasses keep the texts.
*/
class StringGridWidgetBase : GridWidgetBase {
    protected SortIndicator[] _colSortIndicators;

    this(string ID = null, ScrollBarMode hscrollbarMode = ScrollBarMode.Visible, ScrollBarMode vscrollbarMode = ScrollBarMode.Visible) {
        super(ID, hscrollbarMode, vscrollbarMode);
        styleId = STYLE_STRING_GRID;
        onThemeChanged();
    }

    /// set new size: the sort indicators follow the columns
    override void resize(int c, int r) {
        if (c == cols && r == rows)
            return;
        super.resize(c, r);
        _colSortIndicators.length = c;
    }

    /// returns the arrow shown in the header of column col
    SortIndicator colSortIndicator(int col) {
        return _colSortIndicators[col];
    }

    /// set the arrow shown at the right side of the header of column col, e.g. for the sort column (#1076)
    StringGridWidgetBase setColSortIndicator(int col, SortIndicator indicator) {
        if (_colSortIndicators[col] != indicator) {
            _colSortIndicators[col] = indicator;
            invalidate();
        }
        return this;
    }

    /// image of a sort indicator in a column header (themed: the dark theme maps it to a _dark variant), null for none
    protected DrawableRef sortIndicatorDrawable(int col) {
        DrawableRef res;
        if (col < 0 || col >= _colSortIndicators.length || _colSortIndicators[col] == SortIndicator.None)
            return res;
        string id = _colSortIndicators[col] == SortIndicator.Up ? "grid_sort_up" : "grid_sort_down";
        return drawableCache.get(overrideCustomDrawableId(id));
    }

    /// space between a column title and its sort indicator
    protected int sortIndicatorGap() {
        static if (BACKEND_GUI)
            return scaledPixels(4);
        else
            return 1;
    }

    protected override Point measureCell(int x, int y) {
        if (_customCellAdapter && _customCellAdapter.isCustomCell(x, y)) {
            return _customCellAdapter.measureCell(x, y);
        }
        //Log.d("measureCell ", x, ", ", y);
        FontRef fnt = font;
        dstring txt;
        if (x >= 0 && y >= 0)
            txt = cellText(x, y);
        else if (y < 0 && x >= 0)
            txt = colTitle(x);
        else if (y >= 0 && x < 0)
            txt = rowTitle(y);
        Point sz = fnt.textSize(txt);
        if (sz.y < fnt.height)
            sz.y = fnt.height;
        if (y < 0 && x >= 0) {
            DrawableRef arrow = sortIndicatorDrawable(x);
            if (!arrow.isNull) {
                sz.x += sortIndicatorGap() + arrow.width;
                if (sz.y < arrow.height)
                    sz.y = arrow.height;
            }
        }
        Rect p = cellTextPadding();
        sz.x += p.left + p.right;
        return sz;
    }

    /// space between the cell border and the text: a few pixels at the sides in GUI builds (#1037)
    protected Rect cellTextPadding() {
        static if (BACKEND_GUI)
            return Rect(scaledPixels(4), 0, scaledPixels(4), 0); // pixels at 100%, scaled (#840)
        else
            return Rect(0, 0, 0, 0);
    }

    /// text area of a cell: without the padding (GUI), or without the last column (console: a gap)
    protected Rect cellTextRect(Rect rc) {
        static if (BACKEND_GUI) {
            Rect p = cellTextPadding();
            rc.left += p.left;
            rc.right -= p.right;
            rc.top += p.top;
            rc.bottom -= p.bottom;
        } else {
            rc.right--;
        }
        return rc;
    }


    /// draw cell content
    protected override void drawCell(DrawBuf buf, Rect rc, int col, int row) {
        if (_customCellAdapter && _customCellAdapter.isCustomCell(col, row)) {
            return _customCellAdapter.drawCell(buf, rc, col, row);
        }
        rc = cellTextRect(rc);
        FontRef fnt = font;
        dstring txt = cellText(col, row);
        if (!txt.length)
            return;
        // vertically centered like header cells (#1037)
        applyTextAlign(rc, fnt.textSize(txt), Align.Left, Align.VCenter, fnt.get);
        fnt.drawText(buf, rc.left, rc.top, txt, textColor);
    }

    /// draw cell content
    protected override void drawHeaderCell(DrawBuf buf, Rect rc, int col, int row) {
        if (_customCellAdapter && _customCellAdapter.isCustomCell(col, row)) {
            return _customCellAdapter.drawCell(buf, rc, col, row);
        }
        rc = cellTextRect(rc);
        if (row < 0 && col >= 0) {
            // sort indicator at the right side; the title gets the rest
            DrawableRef arrow = sortIndicatorDrawable(col);
            if (!arrow.isNull) {
                Rect arc = rc;
                arc.left = arc.right - arrow.width;
                arc.top += (arc.height - arrow.height) / 2;
                arc.bottom = arc.top + arrow.height;
                arrow.drawTo(buf, arc);
                rc.right = arc.left - sortIndicatorGap();
            }
        }
        FontRef fnt = font;
        dstring txt;
        if (row < 0 && col >= 0)
            txt = colTitle(col);
        else if (row >= 0 && col < 0)
            txt = rowTitle(row);
        if (!txt.length)
            return;
        Point sz = fnt.textSize(txt);
        Align ha = Align.Left;
        if (col < 0)
            ha = Align.Right;
        //if (row < 0)
        //    ha = Align.HCenter;
        Rect textClip = rc; // a narrow column: the title doesn't cover the sort indicator
        applyTextAlign(rc, sz, ha, Align.VCenter, fnt.get);
        uint cl = textColor;
        cl = style.customColor("grid_cell_text_color_header", cl);
        auto _ = ClipRectSaver(buf, textClip);
        fnt.drawText(buf, rc.left, rc.top, txt, cl);
    }

    /// draw cell background
    protected override void drawHeaderCellBackground(DrawBuf buf, Rect rc, int c, int r) {
        bool selectedCol = (c == col) && !_rowSelect;
        bool selectedRow = r == row;
        bool selectedCell = selectedCol && selectedRow;
        if (_rowSelect && selectedRow)
            selectedCell = true;
        if (!selectedCell && _multiSelect) {
            selectedCell = Point(c, r) in _selection || (_rowSelect && Point(0, r) in _selection);
        }
        // draw header cell background
        DrawableRef dw = c < 0 ? _cellRowHeaderBackgroundDrawable : _cellHeaderBackgroundDrawable;
        uint cl = _cellHeaderBackgroundColor;
        if (c >= 0 || r >= 0) {
            if (c < 0 && selectedRow) {
                cl = _cellHeaderSelectedBackgroundColor;
                dw = _cellRowHeaderSelectedBackgroundDrawable;
            } else if (r < 0 && selectedCol) {
                cl = _cellHeaderSelectedBackgroundColor;
                dw = _cellHeaderSelectedBackgroundDrawable;
            }
        }
        if (!dw.isNull)
            dw.drawTo(buf, rc);
        else
            buf.fillRect(rc, cl);
        static if (BACKEND_GUI) {
            buf.drawLine(Point(rc.right - 1, rc.bottom), Point(rc.right - 1, rc.top), _cellHeaderBorderColor); // vertical
            buf.drawLine(Point(rc.left, rc.bottom - 1), Point(rc.right - 1, rc.bottom - 1), _cellHeaderBorderColor); // horizontal
        }
    }

    /// draw cell background
    protected override void drawCellBackground(DrawBuf buf, Rect rc, int c, int r) {
        bool selectedCol = c == col;
        bool selectedRow = r == row;
        bool selectedCell = selectedCol && selectedRow;
        if (_rowSelect && selectedRow)
            selectedCell = true;
        if (!selectedCell && _multiSelect) {
            selectedCell = Point(c, r) in _selection || (_rowSelect && Point(0, r) in _selection);
        }
        uint borderColor = _cellBorderColor;
        if (c < fixedCols || r < fixedRows) {
            // fixed cell background
            buf.fillRect(rc, _fixedCellBackgroundColor);
            borderColor = _fixedCellBorderColor;
        }
        static if (BACKEND_GUI) {
            buf.drawLine(Point(rc.left, rc.bottom + 1), Point(rc.left, rc.top), borderColor); // vertical
            buf.drawLine(Point(rc.left, rc.bottom - 1), Point(rc.right - 1, rc.bottom - 1), borderColor); // horizontal
        }
        if (selectedCell) {
            static if (BACKEND_GUI) {
                if (_rowSelect)
                    buf.drawFrame(rc, _selectionColorRowSelect, Rect(0,1,0,1), _cellBorderColor);
                else
                    buf.drawFrame(rc, _selectionColor, Rect(1,1,1,1), _cellBorderColor);
            } else {
                if (_rowSelect)
                    buf.fillRect(rc, _selectionColorRowSelect);
                else
                    buf.fillRect(rc, _selectionColor);
            }
        }
    }


    /// handle theme change: e.g. reload some themed resources
    override void onThemeChanged() {
        super.onThemeChanged();
        _selectionColor = style.customColor("grid_selection_color", 0x804040FF);
        _selectionColorRowSelect = style.customColor("grid_selection_color_row", 0xC0A0B0FF);
        _fixedCellBackgroundColor = style.customColor("grid_cell_background_fixed", 0xC0E0E0E0);
        _cellBorderColor = style.customColor("grid_cell_border_color", 0xC0C0C0C0);
        _fixedCellBorderColor = style.customColor("grid_cell_border_color_fixed", _cellBorderColor);
        _cellHeaderBorderColor = style.customColor("grid_cell_border_color_header", 0xC0202020);
        _cellHeaderBackgroundColor = style.customColor("grid_cell_background_header", 0xC0909090);
        _cellHeaderSelectedBackgroundColor = style.customColor("grid_cell_background_header_selected", 0x80FFC040);
        _cellHeaderBackgroundDrawable = style.customDrawable("grid_cell_background_header");
        _cellHeaderSelectedBackgroundDrawable = style.customDrawable("grid_cell_background_header_selected");
        _cellRowHeaderBackgroundDrawable = style.customDrawable("grid_cell_background_row_header");
        _cellRowHeaderSelectedBackgroundDrawable = style.customDrawable("grid_cell_background_row_header_selected");
    }
    /// get cell text
    abstract UIString cellText(int col, int row);

    /// the cell text is edited (#1372)
    override protected dstring cellEditText(int col, int row) {
        return cellText(col, row).value;
    }
    /// set cell text
    abstract StringGridWidgetBase setCellText(int col, int row, UIString text);
    /// returns row header title
    abstract UIString rowTitle(int row);
    /// set row header title
    abstract StringGridWidgetBase setRowTitle(int row, UIString title);
    /// returns row header title
    abstract UIString colTitle(int col);
    /// set col header title
    abstract StringGridWidgetBase setColTitle(int col, UIString title);

    ///// selected column
    //@property override int col() { return _col - _headerCols; }
    ///// selected row
    //@property override int row() { return _row - _headerRows; }
    ///// column count
    //@property override int cols() { return _cols - _headerCols; }
    ///// set column count
    //@property override GridWidgetBase cols(int c) { resize(c, rows); return this; }
    ///// row count
    //@property override int rows() { return _rows - _headerRows; }
    ///// set row count
    //@property override GridWidgetBase rows(int r) { resize(cols, r); return this; }
    //
    ///// set new size
    //override void resize(int cols, int rows) {
    //    super.resize(cols + _headerCols, rows + _headerRows);
    //}

}

/**
 * Grid view with string data shown. All rows are of the same height
 */
class StringGridWidget : StringGridWidgetBase {

    protected UIString[][] _data;
    protected UIString[] _rowTitles;
    protected UIString[] _colTitles;

    /// empty parameter list constructor - for usage by factory
    this() {
        this(null);
    }
    /// create with ID parameter
    this(string ID) {
        super(ID);
    }

    /// get cell text
    override UIString cellText(int col, int row) {
        if (col >= 0 && col < cols && row >= 0 && row < rows)
            return _data[row][col];
        return UIString.fromRaw("");
    }

    /// set cell text
    override StringGridWidgetBase setCellText(int col, int row, UIString text) {
        if (col >= 0 && col < cols && row >= 0 && row < rows)
            _data[row][col] = text;
        return this;
    }

    deprecated("This overload is deprecated, use the `UIString` overload instead")
    StringGridWidgetBase setCellText(int col, int row, dstring text) {
        if (col >= 0 && col < cols && row >= 0 && row < rows)
            _data[row][col] = text;
        return this;
    }

    /// set new size
    override void resize(int c, int r) {
        if (c == cols && r == rows)
            return;
        super.resize(c, r);
        _data.length = r;
        for (int y = 0; y < r; y++)
            _data[y].length = c;
        _colTitles.length = c;
        _rowTitles.length = r;
    }

    /// returns row header title
    override UIString rowTitle(int row) {
        return _rowTitles[row];
    }
    /// set row header title
    override StringGridWidgetBase setRowTitle(int row, UIString title) {
        _rowTitles[row] = title;
        return this;
    }

    deprecated("This overload is deprecated, use the `UIString` overload instead")
    StringGridWidgetBase setRowTitle(int row, dstring title) {
        _rowTitles[row] = title;
        return this;
    }

    /// returns row header title
    override UIString colTitle(int col) {
        return _colTitles[col];
    }

    /// set col header title
    override StringGridWidgetBase setColTitle(int col, UIString title) {
        _colTitles[col] = title;
        return this;
    }

    deprecated("This overload is deprecated, use the `UIString` overload instead")
    StringGridWidgetBase setColTitle(int col, dstring title) {
        _colTitles[col] = title;
        return this;
    }

}

//import dlangui.widgets.metadata;
//mixin(registerWidgets!(StringGridWidget)());

// in-place editing (#1372): enabled by cellEditEnd, refused cells, Enter applies (or keeps the editor open), Escape
// and focus loss cancel, F2 starts, a resize cancels, the editor is drawn over its cell
unittest {
    import dlangui.widgets.styles : useTestTheme;
    import dlangui.graphics.fonts : FontManager;
    import dlangui.graphics.drawbuf : ColorDrawBuf;
    import dlangui.widgets.tree : TreeTestFonts;
    if (FontManager.instance !is null)
        return; // the editor needs a font manager: the test's own (it would leak a set one)
    FontManager.instance = new TreeTestFonts.TestFontManager;
    scope(exit) FontManager.instance = null;
    auto _ = useTestTheme();

    auto grid = new StringGridWidget("grid");
    scope(exit) destroy(grid);
    grid.resize(3, 3);
    grid.setCellText(1, 0, UIString.fromRaw("one"d));
    grid.setCellText(2, 1, UIString.fromRaw("two"d));
    immutable int hc = grid.headerCols, hr = grid.headerRows;
    void key(Widget w, uint keyCode) {
        w.onKeyEvent(new KeyEvent(KeyAction.KeyDown, keyCode, 0));
        w.onKeyEvent(new KeyEvent(KeyAction.KeyUp, keyCode, 0));
    }
    // no cellEditEnd: no editing
    assert(!grid.editCell(1, 0) && !grid.isEditing && grid.cellEditor is null);

    string[] applied;
    bool accept = true;
    grid.cellEditEnd = delegate(GridWidgetBase source, int col, int row, dstring text) {
        applied ~= text.to!string;
        if (accept)
            (cast(StringGridWidget)source).setCellText(col, row, UIString.fromRaw(text));
        return accept;
    };
    grid.cellEditStart = delegate(GridWidgetBase source, int col, int row, EditLine editor) {
        return col != 0; // the first column can't be edited
    };
    assert(!grid.editCell(0, 0) && !grid.isEditing);
    assert(!grid.editCell(3, 0) && !grid.editCell(1, 3) && !grid.editCell(-1, 0)); // out of range
    assert(grid.editCell(1, 0));
    assert(grid.isEditing && grid.editCol == 1 && grid.editRow == 0 && grid.col == 1 && grid.row == 0);
    assert(grid.cellEditor.text == "one"d && grid.cellEditor.visibility == Visibility.Visible);

    // Enter: refused (kept open), then applied
    grid.cellEditor.text = "1"d;
    accept = false;
    key(grid.cellEditor, KeyCode.RETURN);
    assert(applied == ["1"] && grid.isEditing);
    accept = true;
    key(grid.cellEditor, KeyCode.RETURN);
    assert(applied == ["1", "1"] && !grid.isEditing && grid.cellText(1, 0) == "1"d);
    assert(grid.cellEditor.visibility == Visibility.Gone);

    // Escape (passed on by the editor) cancels; its key up isn't passed on, the next one is
    assert(grid.editCell(2, 1) && grid.cellEditor.text == "two"d);
    grid.cellEditor.text = "2"d;
    assert(grid.onKeyEvent(new KeyEvent(KeyAction.KeyDown, KeyCode.ESCAPE, 0)));
    assert(!grid.isEditing && grid.cellText(2, 1) == "two"d && applied.length == 2);
    assert(grid.onKeyEvent(new KeyEvent(KeyAction.KeyUp, KeyCode.ESCAPE, 0)));
    assert(!grid.onKeyEvent(new KeyEvent(KeyAction.KeyUp, KeyCode.ESCAPE, 0)));

    // the focus moves elsewhere: cancelled
    assert(grid.editCell(2, 1));
    grid.cellEditor.focusChange(grid.cellEditor, false);
    assert(!grid.isEditing && applied.length == 2);
    // the grid is removed from its window (#1399)
    {
        import dlangui.graphics.drawbuf : DrawBufRef;
        import dlangui.platforms.common.platform : Window;
        import dlangui.widgets.layouts : VerticalLayout;
        static class TestWindow : Window {
            override void show() {}
            override @property dstring windowCaption() const { return null; }
            override @property void windowCaption(dstring caption) {}
            override @property void windowIcon(DrawBufRef icon) {}
            override void invalidate() {}
            override void close() {}
        }
        auto window = new TestWindow();
        scope(exit) destroy(window);
        auto root = new VerticalLayout("root");
        root.addChild(grid);
        window.mainWidget = root;
        assert(grid.editCell(2, 1) && window.focusedWidget is grid.cellEditor);
        root.removeChild(grid);
        assert(!grid.isEditing && grid.cellEditor.visibility == Visibility.Gone && applied.length == 2);
    }

    // F2 edits the current cell (2, 1)
    assert(grid.onKeyEvent(new KeyEvent(KeyAction.KeyDown, KeyCode.F2, 0)) && grid.isEditing);
    assert(grid.editCol == 2 && grid.editRow == 1);
    assert(Point(2, 1) in grid.selection); // still drawn as selected (review of #1372)
    // another cell while editing: the first is cancelled
    assert(grid.editCell(1, 1) && grid.editCol == 1 && applied.length == 2);

    // drawn over its cell
    grid.measure(400, 300);
    grid.layout(Rect(0, 0, 400, 300));
    auto buf = new ColorDrawBuf(400, 300);
    scope(exit) destroy(buf);
    grid.onDraw(buf);
    Rect rc = grid.cellRect(1 + hc, 1 + hr);
    rc.moveBy(grid.clientRect.left, grid.clientRect.top);
    // the cell's width, centered in its height (EditLine aligns itself at its own height)
    Rect ed = grid.cellEditor.pos;
    assert(ed.left == rc.left && ed.right == rc.right && ed.top >= rc.top && ed.bottom <= rc.bottom);
    assert(ed.top - rc.top - (rc.bottom - ed.bottom) <= 1 && ed.top - rc.top - (rc.bottom - ed.bottom) >= -1);
    // the rest of the cell has the editor's background: the cell's own text doesn't show around it (console: a
    // cell is one character high)
    static if (!WIDGET_STYLE_CONSOLE) {
        uint bg = grid.cellEditor.backgroundColor;
        assert(buf.scanLine(rc.top + 1)[rc.left + 2] == bg && buf.scanLine(rc.bottom - 2)[rc.left + 2] == bg);
    }
    // scrolled partly under the column headers: the hidden part isn't drawn and takes no clicks (console: rows are
    // one character high, no partly hidden row)
    static if (!WIDGET_STYLE_CONSOLE) {
        grid.layout(Rect(0, 0, 400, 50));
        grid.scrollTo(0, grid.rowHeight(hr) + grid.rowHeight(hr + 1) / 2);
        grid.onDraw(buf);
        Rect vis = (cast(GridWidgetBase.CellEditLine)grid.cellEditor).visibleRect;
        ed = grid.cellEditor.pos;
        assert(!vis.empty && ed.top < vis.top && vis.top < ed.bottom); // (else the checks below can't fail)
        assert(!grid.cellEditor.isPointInside(ed.left + 2, ed.top));
        assert(grid.cellEditor.isPointInside(ed.left + 2, vis.top));
    }

    // the rows change: cancelled
    grid.resize(3, 4);
    assert(!grid.isEditing && applied.length == 2);

    // a handler that starts editing the next cell: that edit stays open (review of #1372)
    grid.cellEditEnd = delegate(GridWidgetBase source, int col, int row, dstring text) {
        grid.setCellText(col, row, UIString.fromRaw(text));
        if (row + 1 < grid.rows)
            grid.editCell(col, row + 1);
        return true;
    };
    assert(grid.editCell(1, 0));
    grid.cellEditor.text = "a"d;
    key(grid.cellEditor, KeyCode.RETURN);
    assert(grid.cellText(1, 0) == "a"d && grid.isEditing && grid.editCol == 1 && grid.editRow == 1);
    grid.cancelEdit();
    assert(!grid.isEditing);
}

// selecting the current cell again keeps it selected (a click on it emptied the selection), a position out of range
// leaves the selection alone (Up on the top row emptied it), a multi-selection collapses to the current cell (#1371)
unittest {
    import dlangui.widgets.styles : useTestTheme;
    auto _ = useTestTheme();

    auto grid = new StringGridWidget("grid");
    scope(exit) destroy(grid);
    grid.resize(3, 3);
    int notifications;
    grid.cellSelected = delegate(GridWidgetBase source, int col, int row) { notifications++; };
    immutable int hc = grid.headerCols, hr = grid.headerRows;
    assert(grid.selectCell(hc + 1, hr, false));
    assert(grid.selection.length == 1 && Point(1, 0) in grid.selection && notifications == 1);
    assert(!grid.selectCell(hc + 1, hr, false)); // the current cell: not a change, no notification
    assert(grid.selection.length == 1 && Point(1, 0) in grid.selection && notifications == 1);
    assert(!grid.selectCell(hc + 1, hr - 1, false)); // out of range (above the top row)
    assert(grid.selection.length == 1 && Point(1, 0) in grid.selection);
    grid.handleAction(new Action(GridActions.Up)); // Up on the top row
    assert(grid.row == 0 && grid.selection.length == 1 && Point(1, 0) in grid.selection);
    grid.multiSelect = true;
    grid.multiSelectCell(hc + 1, hr + 2, true);
    assert(grid.selection.length > 1);
    immutable int before = notifications;
    grid.selectCell(grid.col + hc, grid.row + hr, false);
    assert(grid.selection.length == 1 && Point(grid.col, grid.row) in grid.selection);
    assert(notifications == before + 1); // the selection changed
    // a smaller grid: no selected cells beyond it
    grid.multiSelectCell(hc + 2, hr + 2, true);
    grid.resize(2, 2);
    foreach (pt; grid.selection)
        assert(pt.x < 2 && pt.y < 2);
}

// the rowSelect and multiSelect setters select the current row with rowSelect, else the current cell (#1374: the cell
// was stored, but rows are selected as Point(0, row), so the row wasn't drawn as selected)
unittest {
    import dlangui.widgets.styles : useTestTheme;
    auto _ = useTestTheme();
    auto grid = new StringGridWidget("grid");
    scope(exit) destroy(grid);
    grid.resize(4, 4);
    immutable int hc = grid.headerCols, hr = grid.headerRows;
    grid.selectCell(hc + 2, hr + 1, false);
    assert(grid.selection.length == 1 && Point(2, 1) in grid.selection);
    grid.rowSelect = true;
    assert(grid.selection.length == 1 && Point(0, 1) in grid.selection);
    grid.rowSelect = false;
    assert(grid.selection.length == 1 && Point(2, 1) in grid.selection);
    grid.multiSelect = true;
    grid.multiSelectCell(hc + 3, hr + 3, true);
    assert(grid.selection.length > 1);
    grid.multiSelect = false;
    assert(grid.selection.length == 1 && Point(grid.col, grid.row) in grid.selection);
    grid.rowSelect = true;
    grid.multiSelect = true;
    grid.multiSelectCell(hc + 1, hr + 2, true);
    assert(grid.selection.length > 1);
    grid.rowSelect = true; // already on: still collapses to the current row, as before
    assert(grid.selection.length == 1 && Point(0, grid.row) in grid.selection);
    grid.multiSelectCell(hc + 1, hr + 3, true);
    grid.multiSelect = false;
    assert(grid.selection.length == 1 && Point(0, grid.row) in grid.selection);
    // no current cell: nothing selected (not a cell outside the grid)
    auto empty = new StringGridWidget("empty");
    scope(exit) destroy(empty);
    empty.rowSelect = true;
    empty.rowSelect = false;
    empty.multiSelect = false;
    assert(empty.selection.length == 0);
}

// fullColumnOnLeft and fullRowOnTop are separate settings (#986)
unittest {
    import dlangui.widgets.styles : useTestTheme;
    auto _ = useTestTheme();

    auto grid = new StringGridWidget("grid");
    scope(exit) destroy(grid);
    foreach (column; [false, true]) {
        foreach (row; [false, true]) {
            grid.fullColumnOnLeft = column;
            grid.fullRowOnTop = row;
            assert(grid.fullColumnOnLeft == column && grid.fullRowOnTop == row);
        }
    }
}

// fixedCols and fixedRows are kept apart, also by an external GridModelAdapter (#990)
unittest {
    import dlangui.widgets.styles : useTestTheme;
    auto _ = useTestTheme();

    static class TestModelAdapter : GridModelAdapter {
        int cols, rows;
        @property int fixedCols() { return cols; }
        @property int fixedRows() { return rows; }
        @property void fixedCols(int value) { cols = value; }
        @property void fixedRows(int value) { rows = value; }
    }
    auto grid = new StringGridWidget("grid");
    scope(exit) destroy(grid);
    auto adapter = new TestModelAdapter;
    scope(exit) grid.gridModelAdapter = null;
    foreach (withAdapter; [false, true]) {
        grid.gridModelAdapter = withAdapter ? adapter : null;
        grid.fixedCols = 3;
        grid.fixedRows = 2;
        assert(grid.fixedCols == 3 && grid.fixedRows == 2);
        if (withAdapter)
            assert(adapter.cols == 3 && adapter.rows == 2);
    }
}

// fixed rows and columns: counts larger than the grid, scrollbars following a change, the grid as its own
// adapter (#993)
unittest {
    import dlangui.widgets.styles : useTestTheme;
    auto _ = useTestTheme();

    auto grid = new StringGridWidget("grid");
    scope(exit) destroy(grid);
    grid.resize(3, 3);
    // more fixed rows and columns than the grid has (e.g. DML setting fixedRows before rows)
    grid.fixedCols = 5;
    grid.fixedRows = 5;
    assert(grid.nonScrollCols == grid.headerCols + 3 && grid.nonScrollRows == grid.headerRows + 3);
    assert(grid.nonScrollAreaPixels == grid.fullAreaPixels);
    // a negative count doesn't make header columns scroll
    grid.fixedCols = -1;
    assert(grid.nonScrollCols == grid.headerCols);
    grid.fixedCols = 0;
    grid.fixedRows = 0;

    // before the first layout, a change doesn't clamp the scroll position to the empty client area
    grid.resize(3, 100);
    grid._scrollY = 50;
    grid.fixedRows = 1;
    grid.headerRows = 1;
    assert(grid._scrollY == 50);
    grid._scrollY = 0;
    grid.fixedRows = 0;

    // the scrollbars follow a change of the fixed or header rows without a new layout
    // no measure(): scrollbars load their images there, and unittests have no image cache
    grid.layout(Rect(0, 0, 300, 200));
    immutable int range = grid.vscrollbar.maxValue - grid.vscrollbar.minValue;
    grid.fixedRows = 10;
    immutable int rangeFixed = grid.vscrollbar.maxValue - grid.vscrollbar.minValue;
    assert(rangeFixed < range);
    grid.headerRows = 5;
    assert(grid.vscrollbar.maxValue - grid.vscrollbar.minValue < rangeFixed);
    grid.headerRows = 1;

    // the grid as its own adapter is no adapter
    grid.gridModelAdapter = grid;
    assert(grid.gridModelAdapter is null);
    assert(grid.fixedRows == 10);
}

// scrollBy() keeps the rows below the non-scrolling ones reachable with more non-scrolling columns than rows (#1000)
unittest {
    import dlangui.widgets.styles : useTestTheme;
    auto _ = useTestTheme();

    auto grid = new StringGridWidget("grid");
    scope(exit) destroy(grid);
    grid.resize(5, 100);
    grid.fixedCols = 2; // with the row header: 3 non-scrolling columns, 1 non-scrolling row
    assert(grid.nonScrollCols == 3 && grid.nonScrollRows == 1);
    // no measure(): scrollbars load their images there, and unittests have no image cache
    // about 10 rows high, in pixels or console cells (#1030)
    grid.layout(Rect(0, 0, 300, 10 * grid.defRowHeight));
    assert(grid.scrollRow == 1);
    grid.scrollBy(0, 2);
    assert(grid.scrollRow == 3);
    grid.scrollBy(0, -1); // to row 2: it jumped to row 1, the first scrollable one
    assert(grid.scrollRow == 2);
    grid.scrollBy(0, -5);
    assert(grid.scrollRow == 1);
}

// default sizes follow the screen DPI when the grid gets new columns and rows; set ones are kept (#840)
static if (!WIDGET_STYLE_CONSOLE) unittest {
    import dlangui.widgets.styles : useTestTheme;
    auto _ = useTestTheme();
    immutable int savedDpi = overrideScreenDPI;
    scope(exit) overrideScreenDPI = savedDpi;

    auto grid = new StringGridWidget("grid");
    scope(exit) destroy(grid);
    overrideScreenDPI = BASE_DPI;
    assert(grid.defColumnWidth == 100 && grid.defRowHeight == 21); // 16 pt
    grid.resize(1, 1);
    assert(grid._colWidths[grid.headerCols] == 100);
    overrideScreenDPI = 192; // 200%: after a change, new columns and rows get the scaled sizes
    assert(grid.defColumnWidth == 200 && grid.defRowHeight == 42);
    grid.resize(2, 2);
    assert(grid._colWidths[grid.headerCols] == 100); // existing column kept
    assert(grid._colWidths[grid.headerCols + 1] == 200);
    assert(grid._rowHeights[grid.headerRows + 1] == 42);
    grid.defColumnWidth = 80; // set by the application: pixels, not scaled
    grid.resize(3, 2);
    assert(grid.defColumnWidth == 80 && grid._colWidths[grid.headerCols + 2] == 80);
    grid.defColumnWidth = 0; // zero width columns (0 isn't "not set")
    assert(grid.defColumnWidth == 0);
    grid.defRowHeight = makePointSize(12); // in points: converted
    assert(grid.defRowHeight == 32);
}

// column widths and row heights follow screen DPI changes, without rounding drift (#1038)
unittest {
    import dlangui.widgets.styles : useTestTheme;
    auto _ = useTestTheme();
    immutable int savedDpi = overrideScreenDPI;
    scope(exit) overrideScreenDPI = savedDpi;
    static if (!WIDGET_STYLE_CONSOLE) {
        overrideScreenDPI = BASE_DPI;
        auto grid = new StringGridWidget("grid");
        scope(exit) destroy(grid);
        grid.resize(3, 3);
        grid.setColWidth(grid.headerCols, 100);
        grid.setRowHeight(grid.headerRows, 21);
        void relayout() { grid.layout(Rect(0, 0, 500, 300)); } // no measure(): no image cache for scrollbars
        relayout();
        overrideScreenDPI = 120;
        relayout();
        assert(grid._colWidths[grid.headerCols] == 125 && grid._rowHeights[grid.headerRows] == 26); // 26.25
        overrideScreenDPI = 144;
        relayout();
        assert(grid._colWidths[grid.headerCols] == 150 && grid._rowHeights[grid.headerRows] == 32); // 31.5
        overrideScreenDPI = BASE_DPI;
        relayout();
        assert(grid._colWidths[grid.headerCols] == 100 && grid._rowHeights[grid.headerRows] == 21); // no drift
        // a width set at 192 DPI is 192 DPI pixels
        overrideScreenDPI = 192;
        relayout();
        grid.setColWidth(grid.headerCols, 150);
        overrideScreenDPI = BASE_DPI;
        relayout();
        assert(grid._colWidths[grid.headerCols] == 75);
    }
}
unittest {
    // column sort indicators (#1076); drawing and measuring need fonts and images: checked in the file dialog
    import dlangui.widgets.styles : useTestTheme;
    auto _ = useTestTheme();

    auto grid = new StringGridWidget("grid");
    scope(exit) destroy(grid);
    grid.resize(3, 2);
    assert(grid.colSortIndicator(0) == SortIndicator.None && grid.colSortIndicator(2) == SortIndicator.None);
    grid.setColSortIndicator(1, SortIndicator.Down);
    grid.setColSortIndicator(2, SortIndicator.Up);
    assert(grid.colSortIndicator(1) == SortIndicator.Down && grid.colSortIndicator(2) == SortIndicator.Up);
    grid.resize(4, 2); // new columns have none, existing ones keep theirs
    assert(grid.colSortIndicator(3) == SortIndicator.None && grid.colSortIndicator(1) == SortIndicator.Down);
    // no image for none, a row header or a column out of range
    assert(grid.sortIndicatorDrawable(0).isNull && grid.sortIndicatorDrawable(-1).isNull && grid.sortIndicatorDrawable(10).isNull);
    grid.setColSortIndicator(1, SortIndicator.None);
    assert(grid.sortIndicatorDrawable(1).isNull);
}

// drawing starts at the first scrollable row not scrolled out: the same cells as checking every row, with
// rowVisible() called only near the visible rows (#1362)
unittest {
    import dlangui.widgets.styles : useTestTheme;
    import dlangui.graphics.drawbuf : ColorDrawBuf;
    import std.algorithm : sort;
    auto _ = useTestTheme();

    static class TestGrid : GridWidgetBase {
        int rowVisibleCalls;
        bool[int] drawnRows; // grid rows, header rows included
        this() { super("grid"); }
        override bool rowVisible(int y) {
            rowVisibleCalls++;
            return super.rowVisible(y);
        }
        override protected void drawCell(DrawBuf buf, Rect rc, int col, int row) { drawnRows[row + _headerRows] = true; }
        override protected void drawHeaderCell(DrawBuf buf, Rect rc, int col, int row) { drawnRows[row + _headerRows] = true; }
    }
    auto grid = new TestGrid;
    scope(exit) destroy(grid);
    auto buf = new ColorDrawBuf(400, 400);
    scope(exit) destroy(buf);
    foreach (headerAndFixed; [true, false]) {
        grid.headerRows = headerAndFixed ? 1 : 0;
        grid.fixedRows = headerAndFixed ? 2 : 0;
        grid.resize(3, 1000);
        // no measure(): scrollbars load their images there, and unittests have no image cache
        grid.layout(Rect(0, 0, 300, 10 * grid.defRowHeight));
        foreach (scrollRows; [0, 1, 497, 990]) {
            grid.scrollTo(0, 0);
            grid.scrollBy(0, scrollRows);
            grid._scrollY += grid.defRowHeight / 2; // a partly visible first row
            // as checking every row: the rows rowVisible() accepts (row 0 always, also scrolled out) and that are not
            // clipped out above the scrollable area
            bool[int] expected;
            foreach (y; 0 .. grid._rows)
                if (grid.rowVisible(y) && (y < grid.nonScrollRows
                        || grid.cellRectScroll(0, y).bottom > grid.nonScrollAreaPixels.y))
                    expected[y] = true;
            grid.rowVisibleCalls = 0;
            grid.drawnRows = null;
            grid.drawClient(buf);
            assert(grid.drawnRows.keys.sort.equal(expected.keys.sort));
            assert(grid.rowVisibleCalls <= 2 * (expected.length + 2)); // both phases
        }
    }
}
