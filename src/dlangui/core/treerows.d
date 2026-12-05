/**
The visible rows of a tree, without widgets (#1345, phase 1 of #1332).

`TreeRowMap` keeps the flattened list of the rows of a tree: the nodes whose ancestors are all expanded, in the
order a tree widget shows them, with their depth and an optional size (width and height, with the row positions).
It is updated in place when a node is expanded or collapsed or its children change. Tree views that draw only the
visible rows use it to map between row indexes and nodes.

Synopsis:

----
import dlangui.core.treerows;

auto rows = new TreeRowMap(treeItems); // TreeItem implements TreeNode
TreeNode first = rows.node(0);
// after an item was expanded or collapsed, or children were added to it or removed from it
rows.update(item);
// after expandAll() or collapseAll(): the items it changed, at once
rows.update(changedItems);
----
*/
module dlangui.core.treerows;

import dlangui.core.types : Point;

/// A node of a tree, as `TreeRowMap` sees it (#1345); `TreeItem` implements it
interface TreeNode {
    /// parent node, null for the root
    @property TreeNode parentNode();
    /// number of children
    @property int childCount();
    /// child by index, `0 .. childCount`
    TreeNode childNode(int index);
    /// true when the children are shown
    @property bool expanded();
}

/**
The visible rows of a tree (#1345).

The root is not a row. A node is a row when all its ancestors are expanded, the root included. Row indexes count
from 0; the depth of a top-level node is 0.

The map doesn't watch the tree. After a change, call:
- `update(node)` for each node that was expanded or collapsed or got or lost children, in any order (a node that
  is not a row is skipped); `TreeItem.expand()` also expands the parents: each one it changed;
- `update(nodes)` for many changed nodes at once (`expandAll()`, `collapseAll()`): only the outermost are updated;
- `updateSize(node)` after a change of a node's size (text, icon);
- `rebuild()` when the changed nodes are not known; `rebuild(true)` keeps the sizes of the rows that stay at the
  same depth (a node changed while it was not in the tree keeps its old size when it is added again before the
  next update: update its size then).

Rows can have different heights (#1353): `rowTop()`, `totalHeight` and `rowAtY()` give the positions, recomputed
when they are next used from the first row a change moved.

With `TreeItems`, `rowsChangeListener` gets each item that was expanded or collapsed (#1350); adding or removing
children notifies `contentListener`, without the item. The listeners hold a single delegate, which a `TreeWidget`
uses: don't assign them for a tree shown in one.
*/
class TreeRowMap {
    private static struct Row {
        TreeNode node;
        void* key; // nodeKey(node), computed while the node is alive
        int depth;
        int width;
        int height;
    }

    private static struct KnownSize {
        int depth;
        int width;
        int height;
    }

    private TreeNode _root;
    private Row[] _rows;
    private Row[] _newRows; // reused buffer for the rows `update()` inserts; holds no nodes between calls
    private ptrdiff_t[void*] _index; // node -> row; built on demand
    private bool _indexValid;
    private Point delegate(TreeNode node, int depth) _rowSize;
    private size_t[int] _widthCounts; // number of rows per width
    private int _maxRowWidth;
    private int[] _tops; // _tops[i]: the top of row i, _tops[rowCount]: the total height; valid below _topsValid
    private size_t _topsValid;

    /// creates the rows of the tree below `root` (null: no rows)
    this(TreeNode root, Point delegate(TreeNode node, int depth) rowSize = null) {
        _root = root;
        _rowSize = rowSize;
        rebuild();
    }

    /// the root node; it is not a row
    @property TreeNode root() { return _root; }
    /// sets another root and creates its rows
    @property TreeRowMap root(TreeNode root) {
        _root = root;
        rebuild();
        return this;
    }

    /// the size of a row (width, height), at least 0: called for each row when it is inserted; null: all sizes are 0
    @property Point delegate(TreeNode node, int depth) rowSize() { return _rowSize; }
    /// sets the size function and measures all rows with it
    @property TreeRowMap rowSize(Point delegate(TreeNode node, int depth) dg) {
        _rowSize = dg;
        remeasure();
        return this;
    }

    /// number of rows
    @property size_t rowCount() const { return _rows.length; }
    /// node of a row
    TreeNode node(size_t row) { return _rows[row].node; }
    /// depth of a row, 0 for a top-level node
    int depth(size_t row) const { return _rows[row].depth; }
    /// width of a row, as `rowSize` returned it
    int width(size_t row) const { return _rows[row].width; }
    /// height of a row, as `rowSize` returned it
    int height(size_t row) const { return _rows[row].height; }
    /// the widest row; 0 without rows
    @property int maxRowWidth() const { return _maxRowWidth; }

    /// top of a row: the sum of the heights of the rows before it; `rowTop(rowCount)` is `totalHeight`
    int rowTop(size_t row) {
        assert(row <= _rows.length);
        computeTops(row);
        return _tops[row];
    }

    /// the sum of the heights of all rows
    @property int totalHeight() {
        return rowTop(_rows.length);
    }

    /// the row at `y` (0: the top of the first row), -1 above or below the rows; rows 0 high are never found
    ptrdiff_t rowAtY(int y) {
        if (y < 0 || y >= totalHeight)
            return -1;
        // the last row whose top is at or above y: totalHeight computed all tops
        size_t lo = 0, hi = _rows.length; // _tops[lo] <= y < _tops[hi]
        while (hi - lo > 1) {
            size_t mid = lo + (hi - lo) / 2;
            if (_tops[mid] <= y)
                lo = mid;
            else
                hi = mid;
        }
        return lo;
    }

    /// row of a node, -1 when the node is not a row
    ptrdiff_t rowOf(TreeNode node) {
        return node is null ? -1 : rowOfKey(nodeKey(node));
    }

    /// row of the node with a key from `nodeKey()`, -1 when it is not a row; the node may have been destroyed since
    ptrdiff_t rowOfKey(void* key) {
        if (key is null)
            return -1;
        if (!_indexValid) {
            foreach (i, ref r; _rows)
                _index[r.key] = i;
            _indexValid = true;
        }
        if (auto p = key in _index)
            return *p;
        return -1;
    }

    /**
    The identity of a node, as the rows keep it: the address of its object, the same through any interface or class
    reference (a node class may define opEquals/toHash). Compute it from a live node: comparing it later is safe even
    after the node was destroyed.
    */
    static void* nodeKey(TreeNode node) {
        return cast(void*)cast(Object)node;
    }

    /**
    Creates all rows again. With `keepSizes`, a node that was a row at the same depth keeps its size and only the
    other rows are measured (#1350): for changes of children, when the other rows didn't change. Nodes of the old
    rows are not dereferenced: they may have been destroyed (`TreeItem.clear()`).
    */
    void rebuild(bool keepSizes = false) {
        // the old rows (scanned by the GC) keep the old nodes alive: no new node has the address of an old one
        KnownSize[void*] oldSizes;
        if (keepSizes)
            foreach (ref r; _rows)
                oldSizes[r.key] = KnownSize(r.depth, r.width, r.height);
        _rows = null;
        _widthCounts.clear();
        _maxRowWidth = 0;
        invalidateIndex();
        invalidateTops(0);
        if (_root && _root.expanded)
            appendChildRows(_root, 0, _rows, keepSizes ? oldSizes : null);
        foreach (ref r; _rows)
            addWidth(r.width);
    }

    /**
    Makes the rows below a node match its current state, after it was expanded or collapsed or its children
    changed: removes the rows of its descendants and inserts its visible subtree again. Skipped for a node that is
    not a row; the root rebuilds all rows. Calls for several changed nodes give the same rows in any order.
    */
    void update(TreeNode node) {
        if (node is null)
            return;
        if (node is _root) {
            rebuild();
            return;
        }
        ptrdiff_t r = findRow(node);
        if (r < 0)
            return;
        size_t start = r + 1;
        int d = _rows[r].depth;
        size_t end = start;
        while (end < _rows.length && _rows[end].depth > d)
            end++;
        _newRows.length = 0;
        _newRows.assumeSafeAppend(); // reuse the buffer: appending to a shortened array would allocate a new one
        if (node.expanded)
            appendChildRows(node, d + 1, _newRows);
        foreach (ref row; _rows[start .. end])
            removeWidth(row.width);
        foreach (ref row; _newRows)
            addWidth(row.width);
        replaceRows(start, end, _newRows);
        invalidateTops(start);
        foreach (ref row; _newRows)
            row = Row.init; // the buffer doesn't keep nodes alive
        invalidateIndex();
    }

    /**
    Updates many changed nodes at once, e.g. the items `expandAll()` or `collapseAll()` changed: a node below another
    node of the list is skipped, as the outer node's update creates its rows. Gives the same rows as `update()` for
    each node.
    */
    void update(TreeNode[] nodes) {
        bool[void*] listed;
        foreach (n; nodes)
            if (n)
                listed[nodeKey(n)] = true;
        foreach (n; nodes) {
            if (n is null)
                continue;
            bool inner = false;
            for (TreeNode p = n.parentNode; p && !inner; p = p.parentNode)
                inner = (nodeKey(p) in listed) !is null;
            if (!inner)
                update(n);
        }
    }

    /// measures a row again after its node's size changed (text, icon); skipped for a node that is not a row
    void updateSize(TreeNode node) {
        ptrdiff_t r = rowOf(node); // builds the index: the rows don't change, so it serves the next calls too
        if (r < 0)
            return;
        removeWidth(_rows[r].width);
        Point sz = measure(node, _rows[r].depth);
        _rows[r].width = sz.x;
        if (_rows[r].height != sz.y) {
            _rows[r].height = sz.y;
            invalidateTops(r);
        }
        addWidth(sz.x);
    }

    /// measures all rows again (theme or DPI change)
    void remeasure() {
        _widthCounts.clear();
        _maxRowWidth = 0;
        invalidateTops(0);
        foreach (ref r; _rows) {
            Point sz = measure(r.node, r.depth);
            r.width = sz.x;
            r.height = sz.y;
            addWidth(r.width);
        }
    }

    // drops the index: it would keep nodes that are no longer rows alive
    private void invalidateIndex() {
        _index = null;
        _indexValid = false;
    }

    // rows from `row` on were inserted, removed or changed their height: the tops up to row stay
    private void invalidateTops(size_t row) {
        if (_topsValid > row + 1)
            _topsValid = row + 1;
    }

    // computes the tops up to _tops[row]
    private void computeTops(size_t row) {
        if (row < _topsValid)
            return;
        if (_tops.length != _rows.length + 1)
            _tops.length = _rows.length + 1;
        if (_topsValid == 0) {
            _tops[0] = 0;
            _topsValid = 1;
        }
        foreach (i; _topsValid .. row + 1)
            _tops[i] = _tops[i - 1] + _rows[i - 1].height;
        _topsValid = row + 1;
    }

    // the index after a change would be rebuilt for every update() of a batch (expandAll): a scan is cheaper there
    private ptrdiff_t findRow(TreeNode node) {
        if (node is null)
            return -1;
        if (_indexValid)
            return rowOf(node);
        void* k = nodeKey(node);
        foreach (i, ref r; _rows)
            if (r.key is k)
                return i;
        return -1;
    }

    private Point measure(TreeNode node, int depth) {
        if (!_rowSize)
            return Point(0, 0);
        Point sz = _rowSize(node, depth);
        assert(sz.x >= 0 && sz.y >= 0, "a negative row size"); // maxRowWidth starts at 0, tops must grow
        return sz;
    }

    // knownSizes: sizes of nodes that need no measuring at that depth (rebuild(true))
    private void appendChildRows(TreeNode parent, int depth, ref Row[] rows, KnownSize[void*] knownSizes = null) {
        int count = parent.childCount;
        foreach (i; 0 .. count) {
            TreeNode child = parent.childNode(i);
            if (child is null)
                continue;
            void* k = nodeKey(child);
            const(KnownSize)* known = knownSizes ? k in knownSizes : null;
            Point sz = known && known.depth == depth ? Point(known.width, known.height) : measure(child, depth);
            rows ~= Row(child, k, depth, sz.x, sz.y);
            if (child.expanded)
                appendChildRows(child, depth + 1, rows, knownSizes);
        }
    }

    // replaces rows start .. end with newRows, in place
    private void replaceRows(size_t start, size_t end, Row[] newRows) {
        size_t oldCount = end - start; // end >= start
        size_t tail = _rows.length - end;
        if (newRows.length > oldCount) {
            size_t grow = newRows.length - oldCount;
            _rows.length += grow;
            // move the tail back, from its end
            foreach_reverse (i; 0 .. tail)
                _rows[start + newRows.length + i] = _rows[end + i];
        } else if (newRows.length < oldCount) {
            foreach (i; 0 .. tail)
                _rows[start + newRows.length + i] = _rows[end + i];
            size_t shrink = oldCount - newRows.length;
            foreach (ref r; _rows[$ - shrink .. $])
                r = Row.init;
            _rows.length -= shrink;
        }
        _rows[start .. start + newRows.length] = newRows[];
    }

    private void addWidth(int w) {
        if (auto p = w in _widthCounts)
            (*p)++;
        else
            _widthCounts[w] = 1;
        if (w > _maxRowWidth)
            _maxRowWidth = w;
    }

    private void removeWidth(int w) {
        auto p = w in _widthCounts;
        assert(p, "a row width that was not counted");
        if (--(*p) > 0)
            return;
        _widthCounts.remove(w);
        if (w < _maxRowWidth)
            return;
        // the widest row was removed: the next widest of the remaining widths
        _maxRowWidth = 0;
        foreach (k; _widthCounts.byKey)
            if (k > _maxRowWidth)
                _maxRowWidth = k;
    }
}

/// rows of a small tree: order, depths, rowOf, update after collapse and expand, sizes and positions
unittest {
    import dlangui.widgets.tree : TreeItem, TreeItems;
    auto tree = new TreeItems();
    scope(exit) destroy(tree);
    TreeItem a = tree.newChild("a", "a"d);
    TreeItem a1 = a.newChild("a1", "a1"d);
    TreeItem a11 = a1.newChild("a11", "a11"d);
    TreeItem a2 = a.newChild("a2", "a2"d);
    TreeItem b = tree.newChild("b", "bbbbbb"d);
    // heights: 10 for top-level rows, 5 below
    auto rows = new TreeRowMap(tree, (TreeNode n, int depth) => Point(depth * 10 + cast(int)(cast(TreeItem)n).text.length,
                                                                      depth ? 5 : 10));
    string ids() {
        string s;
        foreach (i; 0 .. rows.rowCount)
            s ~= (s.length ? " " : "") ~ (cast(TreeItem)rows.node(i)).id;
        return s;
    }
    assert(ids() == "a a1 a11 a2 b");
    assert(rows.depth(0) == 0 && rows.depth(1) == 1 && rows.depth(2) == 2 && rows.depth(4) == 0);
    assert(rows.rowOf(a11) == 2 && rows.rowOf(b) == 4 && rows.rowOf(tree) == -1 && rows.rowOf(null) == -1);
    assert(rows.width(2) == 23 && rows.maxRowWidth == 23);
    // positions: a 10, a1 5, a11 5, a2 5, b 10
    assert(rows.height(0) == 10 && rows.height(1) == 5 && rows.rowTop(0) == 0 && rows.rowTop(3) == 20);
    assert(rows.rowTop(5) == 35 && rows.totalHeight == 35);
    assert(rows.rowAtY(0) == 0 && rows.rowAtY(9) == 0 && rows.rowAtY(10) == 1 && rows.rowAtY(24) == 3);
    assert(rows.rowAtY(25) == 4 && rows.rowAtY(34) == 4 && rows.rowAtY(35) == -1 && rows.rowAtY(-1) == -1);

    a1.collapse();
    rows.update(a1);
    assert(ids() == "a a1 a2 b");
    assert(rows.rowOf(a11) == -1 && rows.rowOf(a2) == 2);
    assert(rows.maxRowWidth == 12); // a1, a2 (12), b (6)
    assert(rows.totalHeight == 30 && rows.rowTop(3) == 20 && rows.rowAtY(20) == 3); // b moved up
    a.collapse();
    rows.update(a);
    assert(ids() == "a b");
    rows.update(a11); // not a row: skipped
    assert(ids() == "a b");
    // a11.expand() expands its parents too; their updates in any order
    a11.expand();
    rows.update(a11);
    rows.update(a);
    rows.update(a1);
    assert(ids() == "a a1 a11 a2 b");
    assert(rows.maxRowWidth == 23);

    // widths: a text change, a row removed
    b.text = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"d; // 30
    rows.updateSize(b);
    assert(rows.maxRowWidth == 30);
    tree.removeChild(b);
    rows.update(tree);
    assert(ids() == "a a1 a11 a2" && rows.maxRowWidth == 23);
    destroy(b);
    a1.removeChild(a11);
    rows.update(a1);
    assert(ids() == "a a1 a2" && rows.maxRowWidth == 12);
    destroy(a11);
    // another size function, then none
    rows.rowSize = (TreeNode n, int depth) => Point(5 - depth, 3);
    assert(rows.maxRowWidth == 5 && rows.width(1) == 4 && rows.height(1) == 3 && rows.totalHeight == 9);
    rows.rowSize = null;
    assert(rows.maxRowWidth == 0 && rows.totalHeight == 0 && rows.rowAtY(0) == -1); // rows 0 high: none found
    // a collapsed root has no rows; no root, no rows
    tree.collapse();
    rows.update(tree);
    assert(rows.rowCount == 0 && rows.rowOf(a) == -1 && rows.totalHeight == 0 && rows.rowAtY(0) == -1);
    tree.expand();
    rows.update(tree);
    assert(ids() == "a a1 a2");
    rows.root = null;
    assert(rows.rowCount == 0 && rows.rowOf(a) == -1);
}

/// a batch updates only its outermost nodes: each new row is measured once
unittest {
    import dlangui.widgets.tree : TreeItem, TreeItems;
    auto tree = new TreeItems();
    scope(exit) destroy(tree);
    TreeItem a = tree.newChild("a", "a"d);
    TreeItem a1 = a.newChild("a1", "a1"d);
    a1.newChild("a11", "a11"d);
    TreeItem a2 = a.newChild("a2", "a2"d);
    a2.newChild("a21", "a21"d);
    tree.newChild("b", "b"d);
    int measured;
    auto rows = new TreeRowMap(tree, (TreeNode n, int depth) { measured++; return Point(depth, 1); });
    assert(rows.rowCount == 6 && measured == 6);
    TreeNode[] changed;
    tree.expandListener = delegate(TreeItems source, TreeItem item) { changed ~= item; };
    a.collapseAll();
    assert(changed.length == 3); // a, a1, a2
    rows.update(changed);
    assert(rows.rowCount == 2);
    changed = null;
    measured = 0;
    a.expandAll();
    assert(changed.length == 3);
    rows.update(changed);
    assert(rows.rowCount == 6);
    assert(measured == 4); // a1, a11, a2, a21; with a1 and a2 updated again: 6
    // the root in a batch rebuilds once; nulls are skipped
    measured = 0;
    rows.update([a1, cast(TreeNode)tree, null, a]);
    assert(rows.rowCount == 6 && measured == 6);
    // the insert buffer is reused; the index is dropped after a change (it would keep removed nodes alive)
    rows.update(a);
    auto buffer = rows._newRows.ptr;
    assert(rows.rowOf(a2) == 3 && rows._index.length == 6);
    rows.update(a);
    assert(rows._newRows.ptr is buffer && rows._index is null);
}

/// random trees and changes: the rows always match the visible items of the tree in order (`TreeItem.isVisible()`)
unittest {
    import std.random : Random, uniform;
    import std.conv : to;
    import dlangui.widgets.tree : TreeItem, TreeItems;
    auto rnd = Random(1345);
    auto tree = new TreeItems();
    scope(exit) destroy(tree);
    TreeItem[] all; // items in the tree
    int nextId;
    TreeItem addRandom() {
        TreeItem parent = all.length && uniform(0, 8, rnd) ? all[uniform(0, all.length, rnd)] : tree;
        int index = uniform(-1, parent.childCount + 1, rnd);
        string id = to!string(nextId++);
        auto item = new TreeItem(id, to!dstring(id ~ "xxxxxxxxxx"[0 .. uniform(0, 10, rnd)]));
        parent.addChild(item, index >= parent.childCount ? -1 : index);
        if (uniform(0, 3, rnd) == 0)
            item.collapse();
        all ~= item;
        return item;
    }
    foreach (i; 0 .. 300)
        addRandom();
    Point sizeOf(TreeNode n, int depth) {
        int len = cast(int)(cast(TreeItem)n).text.length;
        return Point(depth * 7 + len, len % 3 * 4); // some rows 0 high
    }
    auto rows = new TreeRowMap(tree, &sizeOf);
    // the per-item notifications of toggles and expandAll()/collapseAll() update the map, one by one or in a batch
    bool batchMode;
    TreeNode[] pending;
    tree.expandListener = delegate(TreeItems source, TreeItem item) {
        if (batchMode && source.expandedStatesChanging)
            pending ~= item;
        else
            rows.update(item);
    };

    void check(string step) {
        TreeItem[] expected;
        void collect(TreeItem item) {
            foreach (c; item) {
                if (c.isVisible)
                    expected ~= c;
                collect(c);
            }
        }
        collect(tree);
        assert(rows.rowCount == expected.length, step);
        int maxWidth;
        int top;
        foreach (i, item; expected) {
            assert(rows.node(i) is item, step);
            assert(rows.depth(i) == item.level - 1, step);
            Point sz = sizeOf(item, item.level - 1);
            assert(rows.width(i) == sz.x && rows.height(i) == sz.y, step);
            if (rows.width(i) > maxWidth)
                maxWidth = rows.width(i);
            // positions: only some, so the lazy recomputation is used from rows in the middle too
            if (uniform(0, 4, rnd) == 0) {
                assert(rows.rowTop(i) == top, step);
                if (sz.y) {
                    assert(rows.rowAtY(top) == i && rows.rowAtY(top + sz.y - 1) == i, step);
                }
            }
            top += sz.y;
        }
        assert(rows.maxRowWidth == maxWidth, step);
        assert(rows.totalHeight == top && rows.rowAtY(top) == -1, step);
        foreach (k; 0 .. 5) {
            TreeItem item = all[uniform(0, all.length, rnd)];
            ptrdiff_t expectedRow = -1;
            foreach (i, e; expected)
                if (e is item)
                    expectedRow = i;
            assert(rows.rowOf(item) == expectedRow, step);
        }
    }
    check("initial");
    foreach (step; 0 .. 3000) {
        int op = uniform(0, 8, rnd);
        TreeItem item = all[uniform(0, all.length, rnd)];
        string name = to!string(step) ~ ": " ~ to!string(op);
        final switch (op) {
            case 0: // collapse one item
                item.collapse();
                rows.update(item);
                break;
            case 1: { // expand an item and its parents; updates from the leaf up
                TreeItem[] changed;
                for (TreeItem p = item; p && !p.isRoot; p = p.parent)
                    if (!p.expanded)
                        changed ~= p;
                item.expand();
                foreach (p; changed)
                    rows.update(p);
                break;
            }
            case 2: // expandAll/collapseAll: the expandListener gets each changed item
                batchMode = uniform(0, 2, rnd) == 1;
                pending = null;
                if (uniform(0, 2, rnd))
                    item.expandAll();
                else
                    item.collapseAll();
                if (batchMode)
                    rows.update(pending);
                batchMode = false;
                break;
            case 3: // add an item
                rows.update(addRandom().parent);
                break;
            case 4: // remove an item (and its subtree)
                if (all.length > 50) {
                    TreeItem parent = item.parent;
                    parent.removeChild(item);
                    rows.update(parent);
                    TreeItem[] left;
                    foreach (x; all)
                        if (x !is item && !item.isAncestorOf(x))
                            left ~= x;
                    all = left;
                    destroy(item);
                }
                break;
            case 5: // text change
                item.text = to!dstring(item.id ~ "yyyyyyyyyyyyyyyy"[0 .. uniform(0, 16, rnd)]);
                rows.updateSize(item);
                break;
            case 6: // the same updates again change nothing
                rows.update(item);
                rows.update(item.parent);
                break;
            case 7: // the index is used for rowOf() between updates
                break;
        }
        check(name);
    }
    // rebuild gives the same rows
    size_t count = rows.rowCount;
    rows.rebuild();
    assert(rows.rowCount == count);
    check("rebuild");
}

/// rebuild(true) measures only the new rows (#1350), also when old rows hold destroyed nodes (`TreeItem.clear()`)
unittest {
    import dlangui.widgets.tree : TreeItem, TreeItems;
    auto tree = new TreeItems();
    scope(exit) destroy(tree);
    TreeItem a = tree.newChild("a", "a"d);
    a.newChild("a1", "a1"d);
    a.newChild("a2", "a2"d);
    TreeItem b = tree.newChild("b", "bb"d);
    string[] measured;
    Point size(TreeNode n, int depth) {
        TreeItem item = cast(TreeItem)n;
        measured ~= item.id;
        return Point(cast(int)item.text.length * 10 + depth, 10 + depth);
    }
    auto rows = new TreeRowMap(tree, &size);
    assert(rows.rowCount == 4 && measured.length == 4);
    measured = null;
    b.newChild("b1", "b1, the widest"d);
    rows.rebuild(true);
    assert(rows.rowCount == 5 && measured == ["b1"] && rows.maxRowWidth == 141);
    assert(rows.width(rows.rowOf(b)) == 20 && rows.height(rows.rowOf(b)) == 10); // kept
    measured = null;
    a.clear(); // destroys a1 and a2, which are still rows
    rows.rebuild(true);
    assert(rows.rowCount == 3 && measured.length == 0 && rows.maxRowWidth == 141);
    rows.rebuild(); // all measured
    assert(rows.rowCount == 3 && measured.length == 3);
    // updateSize() builds the index: no scan for the next calls
    measured = null;
    b.text = "b, renamed"d;
    rows.updateSize(b);
    assert(rows._indexValid && measured == ["b"] && rows.width(rows.rowOf(b)) == 100);
    // a node moved to another depth is measured there: its width has the indentation
    measured = null;
    TreeItem b1 = b.child(0);
    b.removeChild(b1);
    tree.addChild(b1);
    rows.rebuild(true);
    assert(rows.rowCount == 3 && measured == ["b1"] && rows.width(rows.rowOf(b1)) == 140 && rows.maxRowWidth == 140);
    assert(rows.height(rows.rowOf(b1)) == 10 && rows.totalHeight == 30); // the height at depth 0 too
}

/// a node class that lists TreeNode again has another TreeNode reference than through its base class: the same row
/// for both (#1350)
unittest {
    import dlangui.widgets.tree : TreeItem, TreeItems;
    static class Relisted : TreeItem, TreeNode {
        this(string id) { super(id, "r"d); }
        override @property TreeNode parentNode() { return super.parentNode; }
        override @property int childCount() { return super.childCount; }
        override TreeNode childNode(int index) { return super.childNode(index); }
        override @property bool expanded() { return super.expanded; }
    }
    auto tree = new TreeItems();
    scope(exit) destroy(tree);
    auto r = new Relisted("r");
    tree.addChild(r);
    r.newChild("r1", "r1"d);
    TreeNode own = r;
    TreeNode viaBase = cast(TreeItem)r; // as the rows get it from TreeItem.childNode()
    assert(cast(void*)own !is cast(void*)viaBase); // the case tested
    auto rows = new TreeRowMap(tree);
    assert(rows.rowCount == 2 && rows.rowOf(own) == 0 && rows.rowOf(viaBase) == 0);
    assert(rows.rowOfKey(TreeRowMap.nodeKey(own)) == 0 && TreeRowMap.nodeKey(own) is cast(void*)r);
    r.collapse();
    rows.update(own); // no index: a scan
    assert(rows.rowCount == 1);
    r.expand();
    rows.update([own]);
    assert(rows.rowCount == 2);
}
