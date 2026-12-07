/**
Tree grid (#307): a grid whose rows are the visible rows of a tree.

`TreeGridWidget` shows a `TreeItems` tree in one of its columns (`treeColumn`), drawn by a `TreeAdapter` as in the
adapter mode of `TreeWidget` (#1350): indentation, expander, icon, label and marks. The other columns show the
cells of the rows: by default the `cells` of `TreeGridItem`s, or the cells a `TreeGridCellAdapter` returns.

The rows follow the tree: expanding, collapsing, lazy children (`TreeItem.lazyChildren`, #1356), items added or
removed. The tree's selected item is the current cell's row, in both directions.

Synopsis:
----
import dlangui.widgets.treegrid;

auto grid = new TreeGridWidget("vars");
grid.cols = 3;
grid.setColTitle(0, "Name"d).setColTitle(1, "Type"d).setColTitle(2, "Value"d);
auto s = new TreeGridItem("s", "s"d, [""d, "Point"d, "{1, 2}"d]);
grid.items.addChild(s);
s.newGridChild("s.x", "x"d, [""d, "int"d, "1"d]);
s.newGridChild("s.y", "y"d, [""d, "int"d, "2"d]);
----

License:   Boost License 1.0
*/
module dlangui.widgets.treegrid;

import dlangui.core.treerows;
import dlangui.core.types;
import dlangui.core.events;
import dlangui.core.i18n;
import dlangui.core.logger : inGCFinalizer;
import dlangui.graphics.drawbuf;
import dlangui.graphics.fonts;
import dlangui.widgets.widget;
import dlangui.widgets.scroll : ScrollBarMode;
import dlangui.widgets.menu : MenuItem;
import dlangui.widgets.grid;
import dlangui.widgets.tree;
import dlangui.core.signals;
import std.algorithm : max;

/// display states of a grid cell, drawn with theme colors
enum GridCellFlag : uint {
    None = 0,
    /// the value changed (e.g. a variable in a debugger after a step): the text has the theme color
    /// `grid_cell_text_color_changed`
    Changed = 1,
}

/**
    A cell of a `TreeGridWidget` row outside the tree column. More fields (e.g. a typed value with format options)
    may be added later: construct cells with the constructors or field names, not by position.
*/
struct TreeGridCell {
    /// the text shown
    UIString text;
    /// flags of `GridCellFlag`
    uint flags;

    this(dstring text, uint flags = 0) {
        this.text = UIString.fromRaw(text);
        this.flags = flags;
    }
    this(UIString text, uint flags = 0) {
        this.text = text;
        this.flags = flags;
    }
}

/// Supplies the cells of a `TreeGridWidget` instead of the `cells` of `TreeGridItem`s
interface TreeGridCellAdapter {
    /// the cell of the row of `node` in column `col` (never the tree column)
    TreeGridCell cell(TreeNode node, int col);
}

/**
    Draws cells of a `TreeGridWidget` outside the tree column with widgets, and handles clicks on cells (#1365):
    checkboxes, icons, progress bars. Cells it returns no widget for are drawn as text. The grid owns it: implement it
    in an object of its own, not in the `TreeGridCellAdapter` (not owned).
*/
interface TreeGridCellWidgetAdapter {
    /// the widget that draws the cell of the row of `node` in column `col` (never the tree column), with `state`
    /// (flags of `State`: Selected for the current cell, or its row with `rowSelect`; Focused when the grid has the
    /// focus too); null to draw the cell as text. The grid measures it, lays it out in the cell and draws it; it is
    /// reused for the next cell, gets no input, and the adapter owns it
    Widget cellWidget(TreeNode node, int col, uint state);
    /// the height the widget cells of the row of `node` need; the row is as high as this and the tree adapter's row
    /// (one value per row: the rows are not measured cell by cell)
    int rowHeight(TreeNode node);
    /// a click (left button down) on the cell of the row of `node` in column `col` (never the tree column), laid
    /// out at `cell`, at (`x`, `y`) (window coordinates), and Space on the current cell (at its center); the cell is
    /// selected first. Return true if handled (the grid redraws), false for the grid's handling (selection, double
    /// click activation)
    bool onCellClick(TreeNode node, int col, Rect cell, int x, int y);
    /// theme, language or DPI changed: the widgets are updated, measured heights dropped
    void onThemeChanged();
}

/**
    A tree item with the cells of its row in a `TreeGridWidget`, by column index; the cell of the tree column is not
    used (the column shows the item). Changing cells through `cells` or `setCell` redraws the row.
*/
class TreeGridItem : TreeItem {
    protected TreeGridCell[] _cells;

    this(string id, dstring label, string iconRes = null) {
        super(id, label, iconRes);
    }
    this(string id, UIString label, string iconRes = null) {
        super(id, label, iconRes);
    }
    /// an item with the texts of its cells, by column index
    this(string id, dstring label, dstring[] cellTexts, string iconRes = null) {
        super(id, label, iconRes);
        setCellTexts(cellTexts);
    }

    /// the cells, by column index
    @property const(TreeGridCell)[] cells() const { return _cells; }
    /// set the cells, by column index (copied: change them through `cells` or `setCell`, which redraw the row)
    @property TreeGridItem cells(const(TreeGridCell)[] value) {
        _cells = value.dup;
        onItemChanged(false);
        return this;
    }

    /// the cell in column `col`; an empty cell outside the cells set
    TreeGridCell cell(int col) const {
        return col >= 0 && col < _cells.length ? _cells[col] : TreeGridCell.init;
    }

    /// set the cell in column `col`; ignored for a negative column
    TreeGridItem setCell(int col, TreeGridCell value) {
        if (col < 0)
            return this;
        if (col >= _cells.length)
            _cells.length = col + 1;
        _cells[col] = value;
        onItemChanged(false);
        return this;
    }

    /// set the cells to these texts, without flags, by column index
    TreeGridItem setCellTexts(dstring[] texts) {
        TreeGridCell[] c = new TreeGridCell[texts.length];
        foreach (i, t; texts)
            c[i] = TreeGridCell(t);
        return cells(c);
    }

    /// create and add a child item with the texts of its cells
    TreeGridItem newGridChild(string id, dstring label, dstring[] cellTexts = null, string iconRes = null) {
        auto res = new TreeGridItem(id, label, cellTexts, iconRes);
        addChild(res);
        return res;
    }
}

/**
    A grid whose rows are the visible rows of a `TreeItems` tree (#307). See the module documentation.

    - Columns: set their count with `cols` and their titles with `setColTitle`. There is no row header column.
    - The tree column (`treeColumn`, default 0) is drawn by `treeAdapter` (default `TreeItemsAdapter`); its width
      follows the widest row whenever that changes (a column resized with the mouse keeps its width until then).
    - Other columns: `TreeGridCellAdapter` (`cellAdapter`), else the cells of `TreeGridItem`s. Their widths are set
      by the application (`setColWidth`, `autoFitColumnWidths`: measures every row). Cells can be drawn by widgets
      and handle clicks: `cellWidgetAdapter` (#1365).
    - Selection: a current cell; a click selects the clicked cell, and its row's item becomes the tree's selected
      item. A selection made through the tree (`items.selectItem`, `selectItem`) moves the current cell to the item's
      row and scrolls to it. `rowSelect` highlights the whole row. No multiple selection.
    - Mouse: a click on an expander toggles the row; a double click toggles a row with children, else activates
      the item (`selectionChange` with `activated`) and the cell (`cellActivated`); a right click shows `popupMenu`'s
      menu for the item, else the grid's `cellPopupMenu`.
    - Keys: Enter and Space as a double click (Space on a cell handled by `cellWidgetAdapter.onCellClick` is that
      click). Left collapses an expanded row and Right expands a collapsed one, in
      the tree column or with `rowSelect`; else they move between cells (with `rowSelect`: Left goes to the parent
      row, as in a tree).
    - Row heights are the heights the tree adapter measures, or `cellWidgetAdapter.rowHeight` if higher.
*/
class TreeGridWidget : StringGridWidgetBase, OnTreeContentChangeListener, OnTreeStateChangeListener,
        OnTreeSelectionChangeListener, OnTreeExpandedStateListener, OnTreeItemChangeListener,
        OnTreeRowsChangeListener, OnTreeChildrenNeededListener {

    /// the tree's selection changed (also from clicks and keys in the grid); `activated` for an activated leaf
    Signal!OnTreeSelectionChangeListener selectionChange;
    /// an item was expanded or collapsed
    Signal!OnTreeExpandedStateListener expandedChange;
    /// the popup menu of an item (a right click on its row)
    Listener!OnTreePopupMenuListener popupMenu;
    /// adds the children of a lazy item when it is first expanded (`TreeItem.lazyChildren`, #1356)
    Listener!OnTreeChildrenNeededListener childrenNeeded;

    protected TreeItems _tree;
    protected TreeAdapter _treeAdapter; // owned; change it only through treeAdapter: the rows controller keeps it too
    protected TreeRowsController _rowsController;
    protected TreeGridCellAdapter _cellAdapter;
    protected TreeGridCellWidgetAdapter _cellWidgetAdapter; // owned
    protected int _treeColumn;
    protected UIString[] _colTitles;
    protected bool _rowsDirty = true; // the tree changed since the grid's rows were set from the row map
    protected int _treeColumnContentWidth = -1; // the width the tree column got from the rows
    protected void* _keyToShow; // the item to scroll to after the next layout (an address, never dereferenced)
    protected uint _changedTextColor = 0xC00000;
    private bool _inUpdateRows;

    /// empty parameter list constructor - for usage by factory
    this() {
        this(null);
    }

    /// create with ID parameter
    this(string ID, ScrollBarMode hscrollbarMode = ScrollBarMode.Visible, ScrollBarMode vscrollbarMode = ScrollBarMode.Visible) {
        super(ID, hscrollbarMode, vscrollbarMode);
        headerCols = 0;
        // the base class sized the grid with a row header column, now a data column: one column, as the titles
        resize(1, 0);
        _row = -1; // no selected row
        _tree = new TreeItems();
        _tree.contentListener = this;
        _tree.stateListener = this;
        _tree.selectionListener = this;
        _tree.expandListener = this;
        _tree.itemChangeListener = this;
        _tree.rowsChangeListener = this;
        _tree.childrenNeededListener = this;
        treeAdapter = new TreeItemsAdapter();
        acceleratorMap.add([new Action(GridActions.ActivateCell, KeyCode.SPACE, 0)]);
    }

    ~this() {
        if (inGCFinalizer()) return; // finalized by the GC: a leak, touch nothing (#975)
        _rowsController = null;
        if (_cellWidgetAdapter) {
            destroy(cast(Object)_cellWidgetAdapter);
            _cellWidgetAdapter = null;
        }
        if (_treeAdapter) {
            destroy(_treeAdapter);
            _treeAdapter = null;
        }
        if (_tree) {
            destroy(_tree);
            _tree = null;
        }
    }

    /// the tree shown in the tree column; its root is not a row
    @property TreeItems items() { return _tree; }

    /// the adapter that draws the tree column
    @property TreeAdapter treeAdapter() { return _treeAdapter; }
    /// set the adapter that draws the tree column; the grid owns it (the old one is destroyed)
    @property TreeGridWidget treeAdapter(TreeAdapter adapter) {
        assert(adapter, "TreeGridWidget: the tree adapter can't be null");
        if (adapter is _treeAdapter)
            return this;
        TreeAdapter old = _treeAdapter;
        _treeAdapter = adapter;
        // the heights of rows measured again in updateRows() are copied right after it in updateRows()
        _rowsController = new TreeRowsController(() => _tree, adapter, &measureRow, delegate() {});
        _keyToShow = null;
        if (old)
            destroy(old);
        _rowsDirty = true;
        requestLayout();
        return this;
    }

    /// the adapter of the cells outside the tree column, null (default) for the cells of `TreeGridItem`s
    @property TreeGridCellAdapter cellAdapter() { return _cellAdapter; }
    /// set the adapter of the cells outside the tree column (not owned), null for the cells of `TreeGridItem`s
    @property TreeGridWidget cellAdapter(TreeGridCellAdapter adapter) {
        _cellAdapter = adapter;
        invalidate();
        return this;
    }

    /// the adapter that draws cells outside the tree column with widgets and handles clicks on them (#1365), null
    /// (default) for text cells only
    @property TreeGridCellWidgetAdapter cellWidgetAdapter() { return _cellWidgetAdapter; }
    /// set the adapter that draws cells with widgets; the grid owns it (the old one is destroyed): it must not be the
    /// object set as `cellAdapter` (not owned); null for text cells only
    @property TreeGridWidget cellWidgetAdapter(TreeGridCellWidgetAdapter adapter) {
        if (adapter is _cellWidgetAdapter)
            return this;
        TreeGridCellWidgetAdapter old = _cellWidgetAdapter;
        _cellWidgetAdapter = adapter;
        if (old)
            destroy(cast(Object)old);
        _rowsController.onThemeChanged(); // the rows are measured again: their heights
        _rowsDirty = true;
        requestLayout();
        return this;
    }

    /// the column that shows the tree
    @property int treeColumn() { return _treeColumn; }
    /// set the column that shows the tree
    @property TreeGridWidget treeColumn(int col) {
        if (_treeColumn != col) {
            _treeColumn = col;
            _treeColumnContentWidth = -1; // the new tree column gets the width of the rows
            _rowsDirty = true;
            requestLayout();
        }
        return this;
    }

    /// the rows, as drawn; call `updateRows()` before using them outside drawing and input
    @property TreeRowMap rowMap() { return _rowsController.rowMap; }

    /// the node of a grid row (`row` without the header rows), null if out of range or while the rows wait to be
    /// rebuilt after a change of children (the nodes may be destroyed)
    TreeNode nodeAt(int row) {
        TreeRowMap map = _rowsController.rowMap;
        if (_rowsController.rowsNeedRebuild || row < 0 || row >= map.rowCount)
            return null;
        return map.node(row);
    }

    /// the grid row of an item (without the header rows), -1 if it is not a row
    int rowOf(TreeItem item) {
        updateRows();
        return cast(int)_rowsController.rowMap.rowOfKey(cast(void*)item);
    }

    /// select an item: the current cell moves to its row, scrolled into view
    void selectItem(TreeItem item) {
        _tree.selectItem(item);
    }

    /// scroll to the row of an item (after the next layout if one is pending)
    void makeItemVisible(TreeItem item) {
        showItem(cast(void*)item);
    }

    /// the size of a row: the tree adapter's, as high as the widget cells need
    protected Point measureRow(TreeNode node, int depth) {
        Point sz = _treeAdapter.rowSize(node, depth);
        if (_cellWidgetAdapter)
            sz.y = max(sz.y, _cellWidgetAdapter.rowHeight(node));
        return sz;
    }

    /// apply the tree's changes to the rows: their count, heights, the tree column width and the selected row
    void updateRows() {
        if (!_rowsDirty || !_rowsController)
            return;
        _rowsDirty = false;
        _rowsController.updateRows();
        TreeRowMap map = _rowsController.rowMap;
        int n = cast(int)map.rowCount;
        _inUpdateRows = true;
        resize(cols, n);
        _inUpdateRows = false;
        foreach (i; 0 .. n)
            _rowHeights[_headerRows + i] = map.height(i);
        for (int i = 0; i < _headerRows; i++)
            autoFitRowHeight(i);
        if (_treeColumn >= 0 && _treeColumn < cols) {
            // console: cell texts end one cell before the next column (a gap)
            int w = max(map.maxRowWidth + (WIDGET_STYLE_CONSOLE ? 1 : 0), measureCell(_treeColumn, -1).x);
            if (w != _treeColumnContentWidth) {
                _treeColumnContentWidth = w;
                _colWidths[_headerCols + _treeColumn] = w;
            }
        }
        _changedSize = true;
        // the selected item's row
        void* selected = cast(void*)_tree.selectedItem; // may be destroyed (removed): no dereference
        ptrdiff_t r = selected ? map.rowOfKey(selected) : -1;
        int newRow = r >= 0 ? cast(int)r + _headerRows : -1;
        if (newRow != _row) {
            _row = newRow;
            _selection.clear();
            if (newRow >= 0)
                _selection.insert(Point(_rowSelect ? 0 : _col - _headerCols, newRow - _headerRows));
        }
        // the edited cell follows its node's row; editing is cancelled when the node is no longer a row (#1372)
        if (isEditing) {
            ptrdiff_t er = _editKey ? map.rowOfKey(_editKey) : -1;
            if (er < 0)
                closeCellEditor(true);
            else
                _editRow = cast(int)er;
        }
        invalidate();
    }

    // in-place editing (#1372)

    /// the node of the edited row, as `TreeRowMap.nodeKey()` gives it
    private void* _editKey;

    /// edits a cell in place (see `GridWidgetBase.editCell()`); `nodeAt(row)` gives the row's node in the handlers.
    /// The cell follows its row when rows are inserted or removed above it, editing is cancelled when the row goes
    override bool editCell(int col, int row) {
        updateRows(); // the current rows
        return super.editCell(col, row);
    }

    // Enter: the handler gets the edited node's current row (or editing is cancelled if the node went)
    override protected void commitCellEdit() {
        updateRows();
        super.commitCellEdit();
    }

    override protected void onCellEditStarted() {
        TreeNode node = nodeAt(_editRow);
        _editKey = node ? TreeRowMap.nodeKey(node) : null;
    }

    // a row count change in updateRows() is handled there: the edited row is looked up by its node
    override protected void cancelEditOnResize() {
        if (!_inUpdateRows)
            super.cancelEditOnResize();
    }

    // scroll to the row of the item with this key now, or after the next layout while one is pending
    protected void showItem(void* key) {
        _keyToShow = null;
        if (!key)
            return;
        if (needLayout || _rowsDirty) {
            _keyToShow = key;
            return;
        }
        ptrdiff_t r = _rowsController.rowMap.rowOfKey(key);
        if (r >= 0)
            makeCellVisible(_col >= _headerCols && _col < _cols ? _col : _headerCols, cast(int)r + _headerRows);
    }

    // the sizes are rescaled for a new screen DPI first: followScreenDpi() would scale the sizes updateRows() takes
    // from the rows (measured at the new DPI) again
    override void measure(int parentWidth, int parentHeight) {
        followScreenDpi();
        updateRows();
        super.measure(parentWidth, parentHeight);
    }

    override void layout(Rect rc) {
        followScreenDpi();
        updateRows();
        super.layout(rc);
        if (void* key = _keyToShow)
            showItem(key);
    }

    override void onThemeChanged() {
        super.onThemeChanged();
        _changedTextColor = style.customColor("grid_cell_text_color_changed", 0xC00000);
        if (_rowsController) { // null while the base class constructor runs
            if (_cellWidgetAdapter)
                _cellWidgetAdapter.onThemeChanged();
            _rowsController.onThemeChanged();
            _treeColumnContentWidth = -1;
            _rowsDirty = true;
            requestLayout();
        }
    }

    /// set new size: the column titles follow the columns; the row count is the tree's again in the next layout
    override void resize(int c, int r) {
        if (c == cols && r == rows)
            return;
        super.resize(c, r);
        _colTitles.length = c;
        if (!_inUpdateRows) {
            _rowsDirty = true; // the rows and the tree column width
            requestLayout();
        }
    }

    // the cell of a row outside the tree column
    protected TreeGridCell cellOf(TreeNode node, int col) {
        if (!node)
            return TreeGridCell.init;
        if (_cellAdapter)
            return _cellAdapter.cell(node, col);
        if (auto item = cast(TreeGridItem)node)
            return item.cell(col);
        return TreeGridCell.init;
    }

    /// the text of a cell: the item's label in the tree column
    override UIString cellText(int col, int row) {
        TreeNode node = nodeAt(row);
        if (col == _treeColumn) {
            TreeItem item = cast(TreeItem)node;
            return item ? UIString.fromRaw(item.text) : UIString.fromRaw("");
        }
        return cellOf(node, col).text;
    }

    /// set the text of a cell of a `TreeGridItem` row (flags are kept); ignored in the tree column and for other rows
    override StringGridWidgetBase setCellText(int col, int row, UIString text) {
        if (col != _treeColumn && col >= 0) {
            if (auto item = cast(TreeGridItem)nodeAt(row)) {
                TreeGridCell c = item.cell(col);
                c.text = text;
                item.setCell(col, c);
            }
        }
        return this;
    }

    /// no row headers
    override UIString rowTitle(int row) {
        return UIString.fromRaw("");
    }
    /// no row headers: ignored
    override StringGridWidgetBase setRowTitle(int row, UIString title) {
        return this;
    }
    /// the title of a column
    override UIString colTitle(int col) {
        return col >= 0 && col < _colTitles.length ? _colTitles[col] : UIString.fromRaw("");
    }
    /// set the title of a column
    override StringGridWidgetBase setColTitle(int col, UIString title) {
        if (col >= 0 && col < _colTitles.length) {
            _colTitles[col] = title;
            _rowsDirty = true; // the header height and the tree column width
            requestLayout();
        }
        return this;
    }
    /// ditto
    TreeGridWidget setColTitle(int col, dstring title) {
        setColTitle(col, UIString.fromRaw(title));
        return this;
    }

    protected override Point measureCell(int x, int y) {
        if (x == _treeColumn && y >= 0) {
            TreeRowMap map = _rowsController.rowMap;
            return Point(map.maxRowWidth, y < map.rowCount ? map.height(y) : 0);
        }
        if (y >= 0 && !(_customCellAdapter && _customCellAdapter.isCustomCell(x, y))) { // drawn by the custom adapter
            if (Widget w = cellWidgetAt(x, y, 0)) {
                w.measure(SIZE_UNSPECIFIED, SIZE_UNSPECIFIED);
                return Point(w.measuredWidth, w.measuredHeight);
            }
        }
        return super.measureCell(x, y);
    }

    protected override void drawCell(DrawBuf buf, Rect rc, int col, int row) {
        if (_customCellAdapter && _customCellAdapter.isCustomCell(col, row))
            return _customCellAdapter.drawCell(buf, rc, col, row);
        TreeNode node = nodeAt(row);
        if (!node)
            return;
        if (col == _treeColumn) {
            // the row's selection is drawn by the grid, as for the other cells
            Widget w = _treeAdapter.rowWidget(node, _rowsController.rowMap.depth(row), 0);
            w.measure(rc.width, rc.height);
            w.layout(rc);
            w.onDraw(buf);
            return;
        }
        if (Widget w = cellWidgetAt(col, row, cellState(col, row))) {
            w.measure(rc.width, rc.height);
            w.layout(rc);
            w.onDraw(buf);
            return;
        }
        TreeGridCell cell = cellOf(node, col);
        dstring txt = cell.text;
        if (!txt.length)
            return;
        rc = cellTextRect(rc);
        FontRef fnt = font;
        applyTextAlign(rc, fnt.textSize(txt), Align.Left, Align.VCenter, fnt.get);
        fnt.drawText(buf, rc.left, rc.top, txt, (cell.flags & GridCellFlag.Changed) ? _changedTextColor : textColor);
    }

    // the widget of a cell outside the tree column (`row` without the header rows), null for a text cell
    protected Widget cellWidgetAt(int col, int row, uint state) {
        if (!_cellWidgetAdapter || col == _treeColumn || col < 0 || col >= cols)
            return null;
        TreeNode node = nodeAt(row);
        return node ? _cellWidgetAdapter.cellWidget(node, col, state) : null;
    }

    /// the state a cell's widget is drawn with: Selected for the current cell (its row with `rowSelect`), Focused
    /// when the grid has the focus too
    protected uint cellState(int col, int row) {
        uint s = 0;
        if (row == this.row && (_rowSelect || col == this.col)) {
            s |= State.Selected;
            if (focused)
                s |= State.Focused;
        }
        return s;
    }

    // a click on a cell outside the tree column for the cell widget adapter: true if handled (then redrawn)
    protected bool cellClick(int col, int row, Rect rc, int x, int y) {
        if (!_cellWidgetAdapter || col == _treeColumn || col < 0 || col >= cols)
            return false;
        TreeNode node = nodeAt(row);
        if (!node || !_cellWidgetAdapter.onCellClick(node, col, rc, x, y))
            return false;
        invalidate();
        return true;
    }

    // the item of the current cell's row, null if none
    protected TreeItem currentItem() {
        return cast(TreeItem)nodeAt(_row - _headerRows);
    }

    /// select a cell; its row's item becomes the tree's selected item
    override bool selectCell(int col, int row, bool makeVisible = true, GridWidgetBase source = null, bool needNotification = true) {
        bool res = super.selectCell(col, row, makeVisible, source, needNotification);
        if (TreeItem item = currentItem())
            _tree.selectItem(item); // nothing if it is selected already
        return res;
    }

    /// activate a cell: a row with children is expanded or collapsed, else its item and the cell are activated
    override bool activateCell(int col, int row) {
        if (_col != col || _row != row)
            selectCell(col, row, true);
        TreeItem item = currentItem();
        if (!item)
            return false;
        if (item.hasChildren) {
            _tree.toggleExpand(item);
            return true;
        }
        _tree.activateItem(item);
        if (cellActivated.assigned)
            cellActivated(this, this.col, this.row);
        return true;
    }

    override bool onMouseEvent(MouseEvent event) {
        if (visibility != Visibility.Visible)
            return false;
        bool button = event.action == MouseAction.ButtonDown || event.action == MouseAction.ButtonUp;
        if (button && _rowsController.rowsNeedRebuild)
            return true; // the rows as drawn may show destroyed items until they are laid out again (#1337)
        if (event.action == MouseAction.ButtonDown && event.button == MouseButton.Left && _colResizingIndex < 0
                && isColumnResizingPoint(event.x, event.y) < 0) {
            int c, r;
            Rect rc;
            if (pointToCell(event.x - _clientRect.left, event.y - _clientRect.top, c, r, rc)
                    && c - _headerCols == _treeColumn && r >= _headerRows) {
                TreeNode node = nodeAt(r - _headerRows);
                rc.moveBy(_clientRect.left, _clientRect.top);
                if (node && _treeAdapter.expanderAt(node, _rowsController.rowMap.depth(r - _headerRows), rc, event.x, event.y)) {
                    if (canFocus && !focused)
                        setFocus();
                    selectCell(c, r);
                    if (auto item = cast(TreeItem)node)
                        _tree.toggleExpand(item);
                    return true;
                }
            }
            if (_cellWidgetAdapter && pointToCell(event.x - _clientRect.left, event.y - _clientRect.top, c, r, rc)
                    && c >= _headerCols && r >= _headerRows && c - _headerCols != _treeColumn) {
                // the cell is selected first (not scrolled yet: the click and the rectangle stay on it), then gets
                // the click; a handled click starts no double click activation
                if (canFocus && !focused)
                    setFocus();
                selectCell(c, r, false);
                rc.moveBy(_clientRect.left, _clientRect.top);
                if (cellClick(c - _headerCols, r - _headerRows, rc, event.x, event.y)) {
                    makeCellVisible(c, r);
                    return true;
                }
                // the grid's handling, at the same position: then scrolled into view
                bool res = super.onMouseEvent(event);
                if (_col == c && _row == r)
                    makeCellVisible(c, r);
                return res;
            }
        }
        return super.onMouseEvent(event);
    }

    override bool onKeyEvent(KeyEvent event) {
        if (event.action == KeyAction.KeyDown && event.keyCode == KeyCode.F2)
            updateRows(); // F2 edits the current cell: its current row
        // Space on a cell the cell widget adapter handles: a click at its center
        if (event.action == KeyAction.KeyDown && event.keyCode == KeyCode.SPACE && !event.hasModifiers
                && _cellWidgetAdapter) {
            updateRows(); // may move the current row
            if (_row < _headerRows || _row >= _rows || _col < _headerCols || _col >= _cols)
                return super.onKeyEvent(event);
            Rect rc = cellRect(_col, _row);
            rc.moveBy(_clientRect.left, _clientRect.top);
            if (cellClick(_col - _headerCols, _row - _headerRows, rc, (rc.left + rc.right) / 2, (rc.top + rc.bottom) / 2))
                return true;
        }
        return super.onKeyEvent(event);
    }

    override protected bool handleAction(const Action a) {
        updateRows(); // keys use the current rows (not positions on screen)
        switch (a.id) with (GridActions) {
            case ActivateCell:
                return activateCell(_col, _row);
            case Up:
            case Down:
                if (_row < _headerRows && _rows > _headerRows) {
                    // no selected row (yet, or hidden in a collapsed item)
                    selectCell(_col >= _headerCols && _col < _cols ? _col : _headerCols, _headerRows);
                    return true;
                }
                break;
            case Left:
            case Right:
                TreeItem item = currentItem();
                if (!item || !(_rowSelect || _col - _headerCols == _treeColumn))
                    break;
                if (a.id == Left) {
                    if (item.expanded && item.hasChildren && item.canCollapse) {
                        _tree.toggleExpand(item);
                        return true;
                    }
                    if (_rowSelect) {
                        if (item.parent && item.parent.level > 0)
                            _tree.selectItem(item.parent);
                        return true;
                    }
                } else if (!item.expanded && item.hasChildren) {
                    _tree.toggleExpand(item);
                    return true;
                }
                break;
            default:
                break;
        }
        return super.handleAction(a);
    }

    /// the popup menu of a cell: `popupMenu`'s for the row's item, else the grid's `cellPopupMenu`
    override protected MenuItem getCellPopupMenu(int col, int row) {
        if (popupMenu.assigned) {
            if (TreeItem item = cast(TreeItem)nodeAt(row)) {
                if (MenuItem menu = popupMenu(_tree, item))
                    return menu;
            }
        }
        return super.getCellPopupMenu(col, row);
    }

    // tree notifications

    override void onTreeContentChange(TreeItems source) {
        _rowsController.onContentChange();
        _rowsDirty = true;
        requestLayout();
    }

    override void onTreeStateChange(TreeItems source) {
        _rowsDirty = true; // the selected and default rows (their styles may change their size)
        requestLayout();
    }

    override void onTreeItemSelected(TreeItems source, TreeItem selectedItem, bool activated) {
        _rowsDirty = true;
        requestLayout();
        showItem(cast(void*)selectedItem);
        if (selectionChange.assigned)
            selectionChange(source, selectedItem, activated);
    }

    override void onTreeExpandedStateChange(TreeItems source, TreeItem item) {
        _rowsDirty = true;
        requestLayout();
        if (expandedChange.assigned)
            expandedChange(source, item);
    }

    override void onTreeItemChange(TreeItems source, TreeItem item, bool sizeChanged) {
        if (_rowsController.onItemChange(item)) {
            _rowsDirty = true;
            requestLayout();
            return;
        }
        invalidate();
    }

    override void onTreeRowsChange(TreeItems source, TreeItem item) {
        _rowsController.onRowsChange(item);
        _rowsDirty = true;
        requestLayout();
    }

    override void onTreeChildrenNeeded(TreeItems source, TreeItem item) {
        if (childrenNeeded.assigned)
            childrenNeeded(source, item);
    }

    /// set int property value, for ML loaders
    mixin(generatePropertySettersMethodOverride("setIntProperty", "int", "treeColumn"));
}

version (unittest) {
    // a tree grid without scrollbars (they load images), with helpers for the tests
    private class TestGrid : TreeGridWidget {
        this() { super("tree_grid", ScrollBarMode.Invisible, ScrollBarMode.Invisible); } // scrollbars load images
        @property Rect client() { return _clientRect; }
        // the height of the column header row, as measured from the titles
        int headerHeight() { return measureRowHeight(0) + (WIDGET_STYLE_CONSOLE ? 0 : scaledPixels(2)); }
        // no measure(): scrollbars load their images there, and unittests have no image cache
        void relayout(int height = 300) { layout(Rect(0, 0, 400, height)); }
        string[] ids() {
            string[] res;
            foreach (i; 0 .. rows)
                res ~= (cast(TreeItem)nodeAt(i)).id;
            return res;
        }
        void key(uint keyCode) { onKeyEvent(new KeyEvent(KeyAction.KeyDown, keyCode, 0)); }
        // a point on the expander of a row's tree cell, in window coordinates
        Point expanderPoint(int row) {
            Rect rc = cellRect(_headerCols + _treeColumn, _headerRows + row);
            rc.moveBy(_clientRect.left, _clientRect.top);
            int y = (rc.top + rc.bottom) / 2;
            foreach (x; rc.left .. rc.right)
                if (_treeAdapter.expanderAt(nodeAt(row), rowMap.depth(row), rc, x, y))
                    return Point(x, y);
            assert(0, "no expander");
        }
        void click(Point p) {
            onMouseEvent(new MouseEvent(MouseAction.ButtonDown, MouseButton.Left, 0, cast(short)p.x, cast(short)p.y));
            onMouseEvent(new MouseEvent(MouseAction.ButtonUp, MouseButton.Left, 0, cast(short)p.x, cast(short)p.y));
        }
    }
}

// the rows follow the tree (expand, collapse, lazy children, removed items), the cells come from the items or an
// adapter, the selection follows in both directions, keys and expander clicks toggle rows (#307)
unittest {
    import dlangui.widgets.styles : useTestTheme;
    import dlangui.widgets.tree : TreeTestFonts, TreeTestAdapter;
    if (FontManager.instance !is null)
        return; // the test needs its own font manager
    FontManager.instance = new TreeTestFonts.TestFontManager;
    scope(exit) FontManager.instance = null;
    auto _ = useTestTheme();

    static class RecordingAdapter : TreeTestAdapter {
        string[] drawn;
        override Widget rowWidget(TreeNode node, int depth, uint state) {
            drawn ~= (cast(TreeItem)node).id;
            return super.rowWidget(node, depth, state);
        }
    }
    auto grid = new TestGrid;
    scope(exit) destroy(grid);
    auto adapter = new RecordingAdapter;
    grid.treeAdapter = adapter;
    grid.cols = 3;
    grid.treeColumn = 1;
    grid.setColTitle(0, "Kind"d).setColTitle(1, "Name"d).setColTitle(2, "Value"d);
    auto a = new TreeGridItem("a", "A"d, ["k_a"d, ""d, "1"d]);
    grid.items.addChild(a);
    TreeGridItem a1 = a.newGridChild("a1", "A1"d, ["k_a1"d, ""d, "2"d]);
    a.newGridChild("a2", "A2"d, ["k_a2"d, ""d, "3"d]);
    auto b = new TreeGridItem("b", "B"d, ["k_b"d]);
    grid.items.addChild(b);
    b.lazyChildren = true;
    int filled;
    grid.childrenNeeded = delegate(TreeItems source, TreeItem item) {
        filled++;
        (cast(TreeGridItem)item).newGridChild("b1", "B1"d, [""d, ""d, "x"d]);
    };
    string activatedId;
    grid.selectionChange = delegate(TreeItems source, TreeItem item, bool activated) {
        if (activated)
            activatedId = item.id;
    };
    int activatedCells;
    grid.cellActivated = delegate(GridWidgetBase source, int col, int row) { activatedCells++; };

    // rows, their heights and the tree column width come from the row map
    grid.relayout();
    assert(grid.ids == ["a", "a1", "a2", "b"]);
    foreach (i; 0 .. grid.rows)
        assert(grid.rowHeight(grid.headerRows + i) == grid.rowMap.height(i));
    assert(grid.headerCols == 0 && grid.rowHeight(0) == grid.headerHeight); // a column header row, no row header column
    assert(grid.headerHeight != grid.defRowHeight); // (else the check above can't fail)
    assert(grid.colWidth(1) == max(grid.rowMap.maxRowWidth, grid.measureCell(1, -1).x));
    // cells: the item cells, the label in the tree column; cells not set are empty
    assert(grid.cellText(0, 1) == "k_a1"d && grid.cellText(1, 1) == "A1"d && grid.cellText(2, 2) == "3"d);
    assert(grid.cellText(2, 3) == ""d && grid.cellText(0, 10) == ""d);
    static class Cells : TreeGridCellAdapter {
        TreeGridCell cell(TreeNode node, int col) { return TreeGridCell((cast(TreeItem)node).text ~ "!"d, GridCellFlag.Changed); }
    }
    auto cells = new Cells;
    grid.cellAdapter = cells;
    assert(grid.cellText(2, 1) == "A1!"d && grid.cellText(1, 1) == "A1"d);
    grid.cellAdapter = null;
    grid.setCellText(2, 1, UIString.fromRaw("22"d));
    assert(a1.cell(2).text == "22"d && a1.cell(0).text == "k_a1"d);

    // a new grid has one column (#307 review: the base class's row header column became a second one)
    {
        auto g = new TreeGridWidget("g", ScrollBarMode.Invisible, ScrollBarMode.Invisible);
        scope(exit) destroy(g);
        assert(g.cols == 1);
        g.cols = 2;
        g.setColTitle(1, "Value"d);
        g.setColSortIndicator(1, SortIndicator.Up);
        assert(g.cols == 2 && g.colTitle(1) == "Value"d && g.colSortIndicator(1) == SortIndicator.Up);
    }
    // a screen DPI change: the heights are the rows' as measured at the new DPI, not scaled again by the grid
    {
        immutable int savedDpi = overrideScreenDPI;
        scope(exit) {
            overrideScreenDPI = savedDpi;
            grid.onThemeChanged();
            grid.relayout();
        }
        foreach (dpi; [192, 96]) {
            overrideScreenDPI = dpi;
            grid.onThemeChanged(); // as Platform.onThemeChanged() after a DPI change
            grid.relayout();
            foreach (i; 0 .. grid.rows)
                assert(grid.rowHeight(grid.headerRows + i) == grid.rowMap.height(i));
            assert(grid.rowHeight(0) == grid.headerHeight);
            assert(grid.colWidth(1) == max(grid.rowMap.maxRowWidth + (WIDGET_STYLE_CONSOLE ? 1 : 0),
                    grid.measureCell(1, -1).x));
        }
    }
    // a size set from outside: the rows are the tree's again in the next layout
    grid.rows = 100;
    grid.relayout();
    assert(grid.rows == 4);
    // cells: copied when set, a negative column ignored
    TreeGridCell[] arr = [TreeGridCell("x"d)];
    auto copied = new TreeGridItem("c", "C"d);
    copied.cells = arr;
    arr[0].text = UIString.fromRaw("y"d);
    copied.setCell(-1, TreeGridCell("z"d));
    assert(copied.cells.length == 1 && copied.cell(0).text == "x"d);

    // the rows follow a collapse after the next layout
    a.collapse();
    grid.relayout();
    assert(grid.ids == ["a", "b"]);
    // a selection through the tree moves the current row; expanding a row above it keeps it on the item
    grid.selectItem(b);
    grid.relayout();
    assert(grid.row == 1);
    a.expand();
    grid.relayout();
    assert(grid.row == 3 && grid.ids == ["a", "a1", "a2", "b"]);
    // a selected cell selects its row's item
    grid.selectCell(0, grid.headerRows + 1);
    assert(grid.items.selectedItem is a1 && grid.col == 0);

    // keys: Left/Right collapse and expand in the tree column, move between cells in others
    grid.selectCell(1, grid.headerRows);
    grid.key(KeyCode.LEFT);
    assert(!a.expanded);
    grid.relayout();
    assert(grid.ids == ["a", "b"] && grid.row == 0);
    grid.key(KeyCode.RIGHT);
    assert(a.expanded);
    grid.relayout();
    grid.selectCell(2, grid.headerRows);
    grid.key(KeyCode.LEFT);
    assert(a.expanded && grid.col == 1);
    // with rowSelect, Left on a leaf goes to its parent
    grid.rowSelect = true;
    grid.selectCell(2, grid.headerRows + 2); // a2
    grid.key(KeyCode.LEFT);
    assert(grid.items.selectedItem is a);
    grid.rowSelect = false;

    // Enter on a lazy row fills and expands it; on a leaf it activates the item and the cell
    grid.selectItem(b);
    grid.relayout();
    grid.key(KeyCode.RETURN);
    assert(filled == 1 && b.expanded && activatedId is null && activatedCells == 0);
    grid.relayout();
    assert(grid.ids == ["a", "a1", "a2", "b", "b1"]);
    grid.key(KeyCode.DOWN);
    assert(grid.items.selectedItem.id == "b1");
    grid.key(KeyCode.SPACE);
    assert(activatedId == "b1" && activatedCells == 1);

    // a click on an expander toggles the row
    grid.click(grid.expanderPoint(0));
    assert(!a.expanded && grid.items.selectedItem is a);
    grid.relayout();
    assert(grid.ids == ["a", "b", "b1"]);

    // after a change of children the rows as drawn may show destroyed items: no clicks until the next layout
    grid.selectCell(1, grid.headerRows);
    grid.items.removeChild(b);
    grid.click(Point(grid.client.left + 2, grid.client.top + grid.rowHeight(0) + grid.rowHeight(1) + 2));
    assert(grid.row == 0);
    grid.relayout();
    assert(grid.ids == ["a"] && grid.rows == 1);

    // nothing selected (the selected item removed): Down selects the first row
    grid.items.selectItem(null);
    grid.relayout();
    assert(grid.row < 0);
    grid.key(KeyCode.DOWN);
    assert(grid.items.selectedItem is a && grid.row == 0);

    // a selection through the tree scrolls to the item's row after the pending layout
    TreeGridItem last;
    foreach (i; 0 .. 50)
        last = a.newGridChild("many" ~ cast(char)('a' + i % 26) ~ cast(char)('a' + i / 26), "M"d);
    a.expand();
    grid.selectItem(last);
    assert(grid.rows == 1); // not laid out yet: the scroll waits for the rows
    grid.relayout();
    int lastRow = grid.rowOf(last);
    assert(lastRow == 52 && grid.row == lastRow && grid.rowVisible(grid.headerRows + lastRow));
    assert(!grid.rowVisible(grid.headerRows)); // scrolled
    foreach (i; 0 .. 50)
        a.removeChild(a.childCount - 1);
    grid.relayout();

    // the popup menu of a row comes from popupMenu, for the row's item
    import dlangui.widgets.menu : MenuItem;
    auto menu = new MenuItem(null);
    TreeItem menuItem;
    grid.popupMenu = delegate(TreeItems source, TreeItem item) { menuItem = item; return menu; };
    assert(grid.getCellPopupMenu(2, 0) is menu && menuItem is a);
    assert(grid.getCellPopupMenu(2, -1) is null); // the header row
    // no menu for the item: the grid's cellPopupMenu
    auto cellMenu = new MenuItem(null);
    grid.popupMenu = delegate(TreeItems source, TreeItem item) { return cast(MenuItem)null; };
    grid.cellPopupMenu = delegate(GridWidgetBase source, int col, int row) { return cellMenu; };
    assert(grid.getCellPopupMenu(2, 0) is cellMenu);

    // drawing: the tree column with the adapter (the rows in view), the other cells as text
    a.newGridChild("a3", "A3"d);
    a.expand();
    grid.relayout();
    auto buf = new ColorDrawBuf(400, 300);
    scope(exit) destroy(buf);
    adapter.drawn = null;
    grid.onDraw(buf);
    assert(adapter.drawn == ["a", "a1", "a2", "a3"]);
}

// cells drawn by widgets; clicks and Space on them go to the adapter; rows as high as the widget cells need (#1365)
unittest {
    import dlangui.widgets.styles : useTestTheme;
    import dlangui.widgets.tree : TreeTestFonts, TreeTestAdapter;
    import dlangui.widgets.controls : TextWidget;
    if (FontManager.instance !is null)
        return; // the test needs its own font manager
    FontManager.instance = new TreeTestFonts.TestFontManager;
    scope(exit) FontManager.instance = null;
    auto _ = useTestTheme();

    // a "checkbox" column 0: a text widget showing [x] or [ ], toggled by clicks
    static class CheckCells : TreeGridCellWidgetAdapter {
        static int destroyed;
        TextWidget box;
        bool[string] checked;
        string[] clicks;
        uint[string] drawnStates; // the last state each row's cell was drawn with
        int themeChanges;
        this() { box = new TextWidget(null, ""d); box.minWidth(33); } // a width text cells don't get
        ~this() {
            if (inGCFinalizer()) return;
            destroy(box);
            destroyed++;
        }
        Widget cellWidget(TreeNode node, int col, uint state) {
            assert(col >= 0 && col < 3 && col != 1, "a column outside the grid or the tree column");
            if (col != 0)
                return null;
            string id = (cast(TreeItem)node).id;
            drawnStates[id] = state;
            box.text = checked.get(id, false) ? "[x]"d : "[ ]"d;
            return box;
        }
        int rowHeight(TreeNode node) { return (cast(TreeItem)node).id == "a1" ? 40 : 0; }
        bool onCellClick(TreeNode node, int col, Rect cell, int x, int y) {
            assert(col != 1, "a click in the tree column");
            if (col != 0)
                return false;
            assert(cell.isPointInside(x, y));
            string id = (cast(TreeItem)node).id;
            clicks ~= id;
            checked[id] = !checked.get(id, false);
            return true;
        }
        void onThemeChanged() { themeChanges++; }
    }
    auto grid = new TestGrid;
    scope(exit) destroy(grid);
    grid.treeAdapter = new TreeTestAdapter;
    grid.cols = 3;
    grid.treeColumn = 1;
    auto a = new TreeGridItem("a", "A"d, [""d, ""d, "1"d]);
    grid.items.addChild(a);
    a.newGridChild("a1", "A1"d, [""d, ""d, "2"d]);
    a.newGridChild("a2", "A2"d, [""d, ""d, "3"d]);
    auto b = new TreeGridItem("b", "B"d, [""d, ""d, "4"d]);
    grid.items.addChild(b);
    string activatedId;
    grid.selectionChange = delegate(TreeItems source, TreeItem item, bool activated) {
        if (activated)
            activatedId = item.id;
    };
    grid.relayout();
    int treeRowHeight = grid.rowMap.height(1);
    auto cells = new CheckCells;
    grid.cellWidgetAdapter = cells;
    grid.relayout();
    assert(grid.ids == ["a", "a1", "a2", "b"]);
    // the row of a1 is as high as its widget cells need; the others keep the tree adapter's height
    assert(treeRowHeight < 40 && grid.rowHeight(grid.headerRows + 1) == 40 && grid.rowMap.height(1) == 40);
    assert(grid.rowHeight(grid.headerRows + 2) == treeRowHeight);
    // widget cells are measured with their widget, text cells as text
    cells.cellWidget(b, 0, 0);
    cells.box.measure(SIZE_UNSPECIFIED, SIZE_UNSPECIFIED);
    assert(cells.box.measuredWidth >= 33 && grid.measureCell(0, 3) == Point(cells.box.measuredWidth, cells.box.measuredHeight));
    assert(grid.measureCell(2, 3).x < 33);

    // a click on a widget cell selects it, then the adapter handles it: no activation
    Point center(int col, int row) {
        Rect rc = grid.cellRect(col, grid.headerRows + row);
        return Point(grid.client.left + (rc.left + rc.right) / 2, grid.client.top + (rc.top + rc.bottom) / 2);
    }
    grid.click(center(0, 3));
    assert(cells.clicks == ["b"] && cells.checked["b"] && grid.items.selectedItem is b && grid.col == 0);
    assert(activatedId is null);
    // a cell the adapter doesn't handle: the grid's selection
    grid.click(center(2, 0));
    assert(cells.clicks == ["b"] && grid.items.selectedItem is a && grid.col == 2);
    // Space: a click on the current cell if the adapter handles it, else activation (a: toggled)
    grid.key(KeyCode.SPACE);
    assert(cells.clicks == ["b"] && !a.expanded);
    a.expand();
    grid.relayout();
    grid.selectCell(0, grid.headerRows + 2); // a2
    grid.key(KeyCode.SPACE);
    assert(cells.clicks == ["b", "a2"] && cells.checked["a2"] && activatedId is null);
    // Space in the tree column: never the adapter's (a2: a leaf, activated)
    grid.selectCell(1, grid.headerRows + 2);
    grid.key(KeyCode.SPACE);
    assert(cells.clicks == ["b", "a2"] && activatedId == "a2");
    activatedId = null;
    grid.selectCell(0, grid.headerRows + 2);
    // Enter activates, also on a widget cell
    grid.key(KeyCode.RETURN);
    assert(cells.clicks == ["b", "a2"] && activatedId == "a2");

    // columns outside the grid are never the adapter's (it asserts)
    grid.measureCell(-1, 0);
    grid.measureCell(3, 0);
    // a custom cell adapter draws and measures its cells before the widget adapter
    static class Custom : CustomGridCellAdapter {
        bool isCustomCell(int col, int row) { return col == 0 && row == 0; }
        Point measureCell(int col, int row) { return Point(77, 5); }
        void drawCell(DrawBuf buf, Rect rc, int col, int row) {}
    }
    auto custom = new Custom;
    grid.customCellAdapter = custom;
    assert(grid.measureCell(0, 0) == Point(77, 5) && grid.measureCell(0, 3) != Point(77, 5));
    grid.customCellAdapter = null;
    // a click on a partly visible row: the clicked cell, scrolled fully into view after the adapter's or the grid's
    // handling (a cell the adapter doesn't handle)
    {
        Rect rcA2 = grid.cellRect(2, grid.headerRows + 2);
        int bottomPadding = 300 - grid.client.bottom;
        scope(exit)
            grid.relayout();
        grid.selectCell(2, grid.headerRows); // the layout keeps the current cell in view
        grid.scrollTo(0, 0);
        grid.relayout(grid.client.top + rcA2.top + rcA2.height / 2 + bottomPadding); // a2: half visible
        bool a2FullyVisible() { return grid.cellRect(2, grid.headerRows + 2).bottom <= grid.client.height; }
        assert(!a2FullyVisible());
        grid.click(Point(grid.client.left + rcA2.left + 5, grid.client.bottom - 2));
        assert(grid.items.selectedItem.id == "a2" && a2FullyVisible());
        grid.selectCell(2, grid.headerRows);
        grid.scrollTo(0, 0);
        assert(!a2FullyVisible());
        grid.click(Point(grid.client.left + 5, grid.client.bottom - 2)); // its widget cell
        assert(cells.clicks[$ - 1] == "a2" && grid.items.selectedItem.id == "a2" && a2FullyVisible());
        cells.checked["a2"] = !cells.checked["a2"]; // as it was
        cells.clicks.length--;
    }

    // drawing: the current cell's widget is drawn Selected, the others without state
    auto buf = new ColorDrawBuf(400, 300);
    scope(exit) destroy(buf);
    cells.drawnStates = null;
    grid.onDraw(buf);
    assert(cells.drawnStates.length == 4 && (cells.drawnStates["a2"] & State.Selected));
    assert(cells.drawnStates["a"] == 0 && cells.drawnStates["b"] == 0);
    grid.rowSelect = true;
    grid.selectCell(2, grid.headerRows + 3); // b: a text cell, but the whole row is selected
    cells.drawnStates = null;
    grid.onDraw(buf);
    assert((cells.drawnStates["b"] & State.Selected) && cells.drawnStates["a2"] == 0);
    grid.rowSelect = false;

    // Space after the rows changed: the current row is taken after they are updated (b removed: the selection moved
    // to another item, which gets the click)
    grid.selectCell(0, grid.headerRows + 3);
    grid.items.removeChild(b);
    size_t clickCount = cells.clicks.length;
    grid.key(KeyCode.SPACE);
    TreeItem sel = grid.items.selectedItem;
    assert(sel && sel.id != "b" && cells.clicks.length == clickCount + 1 && cells.clicks[$ - 1] == sel.id);
    cells.checked[sel.id] = !cells.checked[sel.id]; // as it was
    cells.clicks.length--;
    b = new TreeGridItem("b", "B"d, [""d, ""d, "4"d]);
    grid.items.addChild(b);
    grid.relayout();

    // theme changes reach the adapter; replacing it destroys it, and the rows are measured again
    grid.onThemeChanged();
    assert(cells.themeChanges == 1);
    grid.cellWidgetAdapter = null;
    assert(CheckCells.destroyed == 1);
    grid.relayout();
    assert(grid.rowHeight(grid.headerRows + 1) == treeRowHeight);
    grid.click(center(0, 3)); // text cells again: the grid's selection
    assert(grid.items.selectedItem is b);
}

// in-place editing in a tree grid (#1372): the handlers get the row's node; the edited cell follows its node's row
// when rows are removed above it; editing is cancelled when the node is no longer a row
unittest {
    import dlangui.widgets.editors : EditLine;
    import dlangui.widgets.styles : useTestTheme;
    import dlangui.widgets.tree : TreeTestFonts, TreeTestAdapter;
    if (FontManager.instance !is null)
        return; // the test needs its own font manager
    FontManager.instance = new TreeTestFonts.TestFontManager;
    scope(exit) FontManager.instance = null;
    auto _ = useTestTheme();

    auto grid = new TestGrid;
    scope(exit) destroy(grid);
    grid.treeAdapter = new TreeTestAdapter;
    grid.cols = 2;
    grid.treeColumn = 0;
    auto a = new TreeGridItem("a", "A"d, [""d, "1"d]);
    grid.items.addChild(a);
    a.newGridChild("a1", "A1"d, [""d, "2"d]);
    auto b = new TreeGridItem("b", "B"d, [""d, "3"d]);
    grid.items.addChild(b);
    grid.relayout();
    assert(grid.ids == ["a", "a1", "b"]);
    string started;
    dstring applied;
    grid.cellEditStart = delegate(GridWidgetBase source, int col, int row, EditLine editor) {
        started = (cast(TreeItem)(cast(TreeGridWidget)source).nodeAt(row)).id;
        return col == 1; // the values only
    };
    grid.cellEditEnd = delegate(GridWidgetBase source, int col, int row, dstring text) {
        auto item = cast(TreeGridItem)(cast(TreeGridWidget)source).nodeAt(row);
        item.setCell(col, TreeGridCell(text));
        applied = text;
        return true;
    };
    assert(!grid.editCell(0, 2)); // the tree column: refused by the handler
    assert(grid.editCell(1, 2) && started == "b" && grid.cellEditor.text == "3"d);
    // a's children are hidden: b moves up, still edited
    a.collapse();
    grid.updateRows();
    assert(grid.ids == ["a", "b"] && grid.isEditing && grid.editRow == 1);
    grid.cellEditor.text = "4"d;
    grid.cellEditor.onKeyEvent(new KeyEvent(KeyAction.KeyDown, KeyCode.RETURN, 0));
    grid.cellEditor.onKeyEvent(new KeyEvent(KeyAction.KeyUp, KeyCode.RETURN, 0));
    assert(applied == "4"d && !grid.isEditing && b.cell(1).text.value == "4"d);
    // F2 and Enter while the rows aren't updated yet: b's current row (review of #1372)
    a.expand();
    grid.updateRows();
    grid.selectCell(1, grid.headerRows + 2);
    assert(grid.ids == ["a", "a1", "b"] && grid.row == 2);
    a.collapse(); // b is at row 1 now
    grid.key(KeyCode.F2);
    assert(grid.isEditing && started == "b" && grid.editRow == 1 && grid.cellEditor.text == "4"d);
    auto c = new TreeGridItem("c", "C"d, [""d, "0"d]);
    grid.items.addChild(c, 0); // b is at row 2 now; the rows are rebuilt at the next update
    grid.cellEditor.text = "5"d;
    grid.cellEditor.onKeyEvent(new KeyEvent(KeyAction.KeyDown, KeyCode.RETURN, 0));
    grid.cellEditor.onKeyEvent(new KeyEvent(KeyAction.KeyUp, KeyCode.RETURN, 0));
    assert(applied == "5"d && !grid.isEditing && b.cell(1).text.value == "5"d);
    destroy(grid.items.removeChild(c));
    grid.updateRows();
    assert(grid.ids == ["a", "b"]);
    // b removed while edited: cancelled
    assert(grid.editCell(1, 1));
    destroy(grid.items.removeChild(b));
    grid.updateRows();
    assert(grid.ids == ["a"] && !grid.isEditing);
}
