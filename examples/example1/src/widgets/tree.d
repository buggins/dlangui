module widgets.tree;

import dlangui;

class TreeExample : HorizontalLayout
{
    this(string ID)
    {
        super(ID);
        layoutWidth = FILL_PARENT;
        // left half: a tree and a panel controlled by it; right half: a tree grid
        HorizontalLayout treePanel = new HorizontalLayout();
        treePanel.layoutWidth(FILL_PARENT).layoutHeight(FILL_PARENT);

        TreeWidget tree = new TreeWidget("TREE1");
        tree.layoutWidth(WRAP_CONTENT).layoutHeight(FILL_PARENT);
        // item marks: overlay icons on item icons
        enum : uint { MarkModified = 1, MarkError = 2, MarkWarning = 4, MarkAdded = 8 }
        tree.items.markDefs = [
            TreeItemMark(MarkModified, "emblem-modified", OverlayCorner.TopRight, 0, "unsaved changes"d, '*'),
            TreeItemMark(MarkError, "emblem-error", OverlayCorner.BottomLeft, 10, "errors"d, '!'),
            TreeItemMark(MarkWarning, "emblem-warning", OverlayCorner.BottomLeft, 5, "warnings"d, '?'),
            TreeItemMark(MarkAdded, "emblem-added", OverlayCorner.BottomRight, 0, "added"d, '+'),
        ];
        TreeItem tree1 = tree.items.newChild("group1", "Group 1"d, "document-open");
        tree1.newChild("g1_1", "Group 1 item 1"d);
        tree1.newChild("g1_2", "Group 1 item 2"d);
        tree1.newChild("g1_3", "Group 1 item 3"d);
        TreeItem tree2 = tree.items.newChild("group2", "Group 2"d, "document-save");
        tree2.newChild("g2_1", "Group 2 item 1"d, "edit-copy").marks = MarkModified;
        tree2.newChild("g2_2", "Group 2 item 2"d, "edit-cut").marks = MarkError | MarkAdded;
        tree2.newChild("g2_3", "Group 2 item 3"d, "edit-paste");
        tree2.newChild("g2_4", "Group 2 item 4"d);
        TreeItem tree3 = tree.items.newChild("group3", "Group 3"d);
        tree3.newChild("g3_1", "Group 3 item 1"d);
        tree3.newChild("g3_2", "Group 3 item 2"d);
        TreeItem tree32 = tree3.newChild("g3_3", "Group 3 item 3"d);
        tree3.newChild("g3_4", "Group 3 item 4"d);
        tree32.newChild("group3_2_1", "Group 3 item 2 subitem 1"d);
        tree32.newChild("group3_2_2", "Group 3 item 2 subitem 2"d);
        tree32.newChild("group3_2_3", "Group 3 item 2 subitem 3"d);
        tree32.newChild("group3_2_4", "Group 3 item 2 subitem 4"d);
        tree32.newChild("group3_2_5", "Group 3 item 2 subitem 5"d);
        tree3.newChild("g3_5", "Group 3 item 5"d);
        tree3.newChild("g3_6", "Group 3 item 6"d);
        // lazy children (#1356): created when the group is first expanded; the subgroups are lazy too
        TreeItem lazyGroup = tree.items.newChild("lazy", "Lazy group"d);
        lazyGroup.lazyChildren = true;
        tree.childrenNeeded = delegate(TreeItems source, TreeItem item) {
            import std.conv : to;
            foreach (i; 1 .. 4) {
                TreeItem child = item.newChild(item.id ~ "_" ~ to!string(i), item.text ~ " / "d ~ to!dstring(i));
                child.lazyChildren = item.level < 3;
            }
        };

        LinearLayout treeControlledPanel = new VerticalLayout();
        treeControlledPanel.layoutWidth = FILL_PARENT;
        treeControlledPanel.layoutHeight = FILL_PARENT;
        TextWidget treeItemLabel = new TextWidget("TREE_ITEM_DESC");
        treeItemLabel.layoutWidth = FILL_PARENT;
        treeItemLabel.layoutHeight = FILL_PARENT;
        treeItemLabel.alignment = Align.Center;
        treeItemLabel.text = "Sample text"d;
        treeControlledPanel.addChild(treeItemLabel);
        // toggle marks of the selected item
        CheckBox[] markBoxes;
        // (a separate function, so that each delegate gets its own flag)
        CheckBox markBox(dstring name, uint flag) {
            CheckBox cb = new CheckBox(null, name);
            cb.checkChange = delegate(Widget w, bool checked) {
                if (TreeItem item = tree.items.selectedItem)
                    item.setMark(flag, checked);
                return true;
            };
            return cb;
        }
        foreach (i, name; ["Modified (top right)"d, "Error (bottom left)"d, "Warning (bottom left, lower priority)"d, "Added (bottom right)"d]) {
            CheckBox cb = markBox(name, 1u << i);
            markBoxes ~= cb;
            treeControlledPanel.addChild(cb);
        }
        treePanel.addChild(tree);
        treePanel.addChild(new ResizerWidget());
        treePanel.addChild(treeControlledPanel);
        addChild(treePanel);
        addChild(new ResizerWidget());
        addChild(createTreeGrid());

        tree.selectionChange = delegate(TreeItems source, TreeItem selectedItem, bool activated) {
            dstring label = "Selected item: "d ~ toUTF32(selectedItem.id) ~ (activated ? " selected + activated"d : " selected"d);
            treeItemLabel.text = label;
            foreach (i, cb; markBoxes)
                cb.checked = selectedItem.hasMark(1u << i);
        };

        tree.items.selectItem(tree.items.child(0));
    }
    /// a tree grid (#307): the variables of a debugger, with checkboxes in the first column (#1365) and the tree in the
    /// second; "Step" changes some values and marks them as changed
    static Widget createTreeGrid() {
        VerticalLayout panel = new VerticalLayout();
        panel.layoutWidth(FILL_PARENT).layoutHeight(FILL_PARENT);
        auto grid = new TreeGridWidget("TREE_GRID");
        grid.layoutWidth(FILL_PARENT).layoutHeight(FILL_PARENT);
        grid.cols = 4;
        grid.treeColumn = 1;
        grid.setColTitle(0, "Watch"d).setColTitle(1, "Name"d).setColTitle(2, "Type"d).setColTitle(3, "Value"d);
        grid.cellWidgetAdapter = new WatchColumn(); // the grid owns it
        // widths in pixels at 100% (the grid follows DPI changes), or in console cells
        int width(int px, int cells) { return WIDGET_STYLE_CONSOLE ? cells : scaledPixels(px); }
        grid.setColWidth(0, width(60, 7));
        grid.setColWidth(2, width(90, 11));
        grid.setColWidth(3, width(120, 14));

        TreeGridItem variable(TreeItem parent, string id, dstring name, dstring type, dstring value) {
            auto item = new TreeGridItem(id, name, [""d, ""d, type, value]);
            parent.addChild(item);
            return item;
        }
        TreeItem root = grid.items;
        TreeGridItem counter = variable(root, "counter", "counter"d, "int"d, "0"d);
        TreeGridItem p = variable(root, "p", "p"d, "Point"d, "{x: 1, y: 2}"d);
        TreeGridItem px = variable(p, "p.x", "x"d, "int"d, "1"d);
        variable(p, "p.y", "y"d, "int"d, "2"d);
        TreeGridItem r = variable(root, "r", "r"d, "Rect"d, "{...}"d);
        foreach (corner; ["topLeft", "bottomRight"]) {
            TreeGridItem c = variable(r, "r." ~ corner, toUTF32(corner), "Point"d, "{x: 0, y: 0}"d);
            variable(c, "r." ~ corner ~ ".x", "x"d, "int"d, "0"d);
            variable(c, "r." ~ corner ~ ".y", "y"d, "int"d, "0"d);
        }
        TreeGridItem name = variable(root, "name", "name"d, "string"d, "\"hello\""d);
        // 10,000 elements, created when first expanded (lazy children)
        TreeGridItem values = variable(root, "values", "values"d, "int[10000]"d, "[...]"d);
        values.lazyChildren = true;
        grid.childrenNeeded = delegate(TreeItems source, TreeItem item) {
            import std.conv : to;
            if (item !is values)
                return;
            foreach (i; 0 .. 10_000)
                variable(item, "values." ~ to!string(i), "[" ~ to!dstring(i) ~ "]", "int"d, to!dstring(i * i));
        };

        TextWidget selected = new TextWidget(null, "Selected: none"d);
        grid.selectionChange = delegate(TreeItems source, TreeItem item, bool activated) {
            selected.text = "Selected: "d ~ (item ? toUTF32(item.id) : "none"d) ~ (activated ? " (activated)"d : ""d);
        };
        int step;
        Button stepButton = new Button(null, "Step"d);
        stepButton.click = delegate(Widget w) {
            import std.conv : to;
            step++;
            // a value is marked as changed when it differs from the previous step
            void set(TreeGridItem item, dstring value) {
                TreeGridCell c = item.cell(3);
                item.setCell(3, TreeGridCell(value, c.text != value ? GridCellFlag.Changed : GridCellFlag.None));
            }
            set(counter, to!dstring(step));
            set(px, to!dstring(1 + step / 2));
            set(p, "{x: "d ~ to!dstring(1 + step / 2) ~ ", y: 2}"d);
            set(name, step % 3 ? "\"hello\""d : "\"world\""d);
            return true;
        };
        HorizontalLayout bar = new HorizontalLayout();
        bar.layoutWidth = FILL_PARENT;
        bar.addChild(stepButton);
        bar.addChild(selected);
        panel.addChild(bar);
        panel.addChild(grid);
        return panel;
    }
}

/// the "Watch" column of the tree grid example: a checkbox per row, drawn by one reused CheckBox; its state is kept
/// in the item's `intParam` (#1365)
class WatchColumn : TreeGridCellWidgetAdapter {
    protected CheckBox _box;
    protected int _height = -1; // the checkbox height, measured once per theme

    ~this() {
        if (inGCFinalizer()) return;
        if (_box)
            destroy(_box);
    }

    protected CheckBox box() {
        if (!_box)
            _box = new CheckBox(null, ""d);
        return _box;
    }

    Widget cellWidget(TreeNode node, int col, uint state) {
        TreeItem item = cast(TreeItem)node;
        if (col != 0 || !item)
            return null;
        box.checked = item.intParam != 0;
        // drawn as the grid's current cell (or row) when it is
        box.state = (box.state & ~(State.Selected | State.Focused)) | (state & (State.Selected | State.Focused));
        return box;
    }

    int rowHeight(TreeNode node) {
        if (_height < 0) {
            box.measure(SIZE_UNSPECIFIED, SIZE_UNSPECIFIED);
            _height = box.measuredHeight;
        }
        return _height;
    }

    bool onCellClick(TreeNode node, int col, Rect cell, int x, int y) {
        TreeItem item = cast(TreeItem)node;
        if (col != 0 || !item)
            return false;
        item.intParam = item.intParam ? 0 : 1;
        return true; // the grid redraws
    }

    void onThemeChanged() {
        _height = -1;
        if (_box)
            _box.onThemeChanged();
    }
}
