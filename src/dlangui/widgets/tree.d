// Written in the D programming language.

/**

This module contains tree widgets implementation


TreeWidgetBase - abstract tree widget

TreeWidget - Tree widget with items which can have icons and labels


Synopsis:

----
import dlangui.widgets.tree;

// tree view example
TreeWidget tree = new TreeWidget("TREE1");
tree.layoutWidth(WRAP_CONTENT).layoutHeight(FILL_PARENT);
TreeItem tree1 = tree.items.newChild("group1", "Group 1"d, "document-open");
tree1.newChild("g1_1", "Group 1 item 1"d);
tree1.newChild("g1_2", "Group 1 item 2"d);
tree1.newChild("g1_3", "Group 1 item 3"d);
TreeItem tree2 = tree.items.newChild("group2", "Group 2"d, "document-save");
tree2.newChild("g2_1", "Group 2 item 1"d, "edit-copy");
tree2.newChild("g2_2", "Group 2 item 2"d, "edit-cut");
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

LinearLayout treeLayout = new HorizontalLayout("TREE");
LinearLayout treeControlledPanel = new VerticalLayout();
treeLayout.layoutWidth = FILL_PARENT;
treeControlledPanel.layoutWidth = FILL_PARENT;
treeControlledPanel.layoutHeight = FILL_PARENT;
TextWidget treeItemLabel = new TextWidget("TREE_ITEM_DESC");
treeItemLabel.layoutWidth = FILL_PARENT;
treeItemLabel.layoutHeight = FILL_PARENT;
treeItemLabel.alignment = Align.Center;
treeItemLabel.text = "Sample text"d;
treeControlledPanel.addChild(treeItemLabel);
treeLayout.addChild(tree);
treeLayout.addChild(new ResizerWidget());
treeLayout.addChild(treeControlledPanel);

tree.selectionListener = delegate(TreeItems source, TreeItem selectedItem, bool activated) {
    dstring label = "Selected item: "d ~ toUTF32(selectedItem.id) ~ (activated ? " selected + activated"d : " selected"d);
    treeItemLabel.text = label;
};

tree.items.selectItem(tree.items.child(0));
----

Copyright: Vadim Lopatin, 2014
License:   Boost License 1.0
Authors:   Vadim Lopatin, coolreader.org@gmail.com
*/
module dlangui.widgets.tree;

import dlangui.core.treerows : TreeNode, TreeRowMap;
import dlangui.widgets.widget;
import dlangui.widgets.controls;
import dlangui.widgets.scroll;
import dlangui.widgets.menu;
import dlangui.widgets.popup;
import dlangui.widgets.layouts;
import std.conv;
import std.algorithm;

// tree widget item data container
/**
 * Definition of a tree item mark: an overlay icon (emblem) drawn in a corner of the item icon when the item
 * has the mark flag set (see TreeItem.marks, TreeItems.markDefs).
 */
struct TreeItemMark {
    /// single bit; meaning defined by the application
    uint flag;
    /// overlay icon resource id, e.g. "emblem-modified"
    string drawableId;
    /// corner of the item icon
    OverlayCorner corner = OverlayCorner.BottomRight;
    /// if several set marks use the same corner, the one with the highest priority is drawn
    int priority;
    /// shown in the item tooltip when the mark is set (optional)
    dstring tooltip;
    /// console mode: shown after the item text instead of the icon (optional)
    dchar consoleChar;
}

/// marks to draw for the given flags: per corner the set mark with the highest priority, in corner order
TreeItemMark[] visibleTreeItemMarks(uint marks, const(TreeItemMark)[] defs) {
    TreeItemMark[4] best;
    bool[4] found;
    foreach (ref d; defs) {
        if (!(marks & d.flag))
            continue;
        size_t c = d.corner;
        if (!found[c] || d.priority > best[c].priority) {
            best[c] = d;
            found[c] = true;
        }
    }
    TreeItemMark[] res;
    foreach (c; 0 .. 4)
        if (found[c])
            res ~= best[c];
    return res;
}

unittest {
    enum Modified = 1, Error = 2, Warning = 4, GitModified = 8;
    TreeItemMark[] defs = [
        TreeItemMark(Modified, "emblem-modified", OverlayCorner.TopRight),
        TreeItemMark(Error, "emblem-error", OverlayCorner.BottomLeft, 10, "errors"d),
        TreeItemMark(Warning, "emblem-warning", OverlayCorner.BottomLeft, 5, "warnings"d),
        TreeItemMark(GitModified, "emblem-important", OverlayCorner.BottomRight),
    ];
    assert(visibleTreeItemMarks(0, defs).length == 0);
    auto v = visibleTreeItemMarks(Warning | Error | Modified, defs);
    assert(v.length == 2);
    assert(v[0].flag == Modified); // TopRight
    assert(v[1].flag == Error); // BottomLeft: error beats warning
    v = visibleTreeItemMarks(Warning | GitModified, defs);
    assert(v.length == 2 && v[0].flag == Warning && v[1].flag == GitModified);
}

/// an item of a tree; the root is `TreeItems`
class TreeItem : TreeNode {
    protected TreeItem _parent;
    protected string _id;
    protected string _iconRes;
    protected uint _marks;
    protected int _level;
    protected UIString _text;
    protected ObjectList!TreeItem _children;
    protected bool _expanded;
    protected bool _lazyChildren;

    this(string id) {
        _id = id;
        _expanded = true;
    }
    this(string id, dstring label, string iconRes = null) {
        _id = id;
        _expanded = true;
        _iconRes = iconRes;
        _text.value = label;
    }
    this(string id, UIString label, string iconRes = null) {
        _id = id;
        _expanded = true;
        _iconRes = iconRes;
        _text = label;
    }
    this(string id, string labelRes, string iconRes = null) {
        _id = id;
        _expanded = true;
        _iconRes = iconRes;
        _text.id = labelRes;
    }
    /// create and add new child item
    TreeItem newChild(string id, dstring label, string iconRes = null) {
        TreeItem res = new TreeItem(id, label, iconRes);
        addChild(res);
        return res;
    }

    /// returns true if item supports collapse
    @property bool canCollapse() {
        if (auto r = root) {
            return r.canCollapse(this);
        }
        return true;
    }

    /// returns topmost item
    @property TreeItems root() {
        TreeItem p = this;
        while (p._parent)
            p = p._parent;
        return cast(TreeItems)p;
    }

    /// returns true if this item is root item
    @property bool isRoot() {
        return false;
    }

    void clear() {
        TreeItems r = root; // null for an item removed from its tree (#1337)
        // the selection is cleared when it is below this item; the content change first, so the tree shows the new
        // selection in its recreated rows (#1337)
        bool selectionRemoved = r && isAncestorOf(r.selectedItem);
        foreach(c; _children)
            c.parent = null;
        _children.clear();
        if (r) {
            r.onUpdate(this);
            if (selectionRemoved)
                r.selectItem(null);
        }
    }

    /// true if item is below this one (a child, a child of a child, ...)
    bool isAncestorOf(TreeItem item) {
        for (TreeItem p = item ? item._parent : null; p !is null; p = p._parent)
            if (p is this)
                return true;
        return false;
    }

    @property TreeItem parent() { return _parent; }
    @property protected TreeItem parent(TreeItem p) { _parent = p; return this; }
    @property string id() { return _id; }
    @property TreeItem id(string id) { _id = id; return this; }
    @property string iconRes() { return _iconRes; }
    @property TreeItem iconRes(string res) {
        if (_iconRes != res) {
            _iconRes = res;
            onItemChanged(true);
        }
        return this;
    }

    /// bit set of marks (see TreeItems.markDefs); 0 = no marks
    @property uint marks() { return _marks; }
    /// ditto; updates only this item's widget
    @property TreeItem marks(uint flags) {
        if (_marks != flags) {
            _marks = flags;
            onItemChanged(false);
        }
        return this;
    }
    /// set or clear a mark flag
    TreeItem setMark(uint flag, bool on = true) {
        return marks(on ? (_marks | flag) : (_marks & ~flag));
    }
    /// returns true if all bits of flag are set
    bool hasMark(uint flag) { return (_marks & flag) == flag && flag != 0; }

    /// notify the tree widget that this item's text, icon or marks changed
    protected void onItemChanged(bool sizeChanged) {
        if (auto r = root)
            r.onItemChange(this, sizeChanged);
    }
    @property int level() { return _level; }
    @property protected TreeItem level(int level) {
        _level = level;
        for (int i = 0; i < childCount; i++)
            child(i).level = _level + 1;
        return this;
    }
    @property bool expanded() { return _expanded; }
    @property protected TreeItem expanded(bool expanded) { _expanded = expanded; return this; }

    /**
        True if the children are created when the item is first expanded (#1356): `TreeWidgetBase.childrenNeeded`
        (or `TreeItems.childrenNeededListener` without a tree widget) adds them. While set, `hasChildren` is true.
        Setting it to true removes the children (as `clear()`: a selection below the item is cleared) and collapses
        the item (the expand listener gets it, as from `collapseAll()`); the item is filled again on its next
        expand. `expandAll()` skips lazy items below the item it is called on, unless asked to fill them.
    */
    @property bool lazyChildren() { return _lazyChildren; }
    /// ditto
    @property TreeItem lazyChildren(bool value) {
        if (_lazyChildren == value)
            return this;
        _lazyChildren = value;
        if (!value) {
            onUpdate(this); // the expander changes
            return this;
        }
        bool collapsed = _expanded;
        _expanded = false;
        clear(); // notifies the content change: the expander and the rows below it change
        if (collapsed)
            notifyExpandedStates([this]);
        return this;
    }

    // asks the tree for the children of a lazy item, once; false if the item is not in a tree (it stays lazy)
    private bool fillLazyChildren() {
        if (!_lazyChildren)
            return true;
        TreeItems r = root;
        if (!r)
            return false;
        _lazyChildren = false; // before the call: the listener may expand this item itself
        r.onChildrenNeeded(this);
        return true;
    }

    /** Returns true if this item and all parents are expanded. */
    bool isFullyExpanded() {
        if (!_expanded)
            return false;
        if (!_parent)
            return true;
        return _parent.isFullyExpanded();
    }
    /** Returns true if all parents are expanded. */
    bool isVisible() {
        if (_parent)
            return _parent.isFullyExpanded();
        return false;
    }
    /// expands this item and its parents; a lazy item gets its children first (#1356), and stays collapsed while
    /// it is not in a tree
    void expand() {
        if (!_expanded) {
            if (!fillLazyChildren())
                return;
            if (!_expanded) { // the listener may have expanded it
                _expanded = true;
                onExpandedStateChanged();
            }
        }
        if (_parent)
            _parent.expand();
    }
    void collapse() {
        if (_expanded) {
            _expanded = false;
            onExpandedStateChanged();
        }
    }
    /// the tree widget refreshes its rows (expanders, visibility of children) also when expand() or collapse() is
    /// called directly (#1334); the expandedChange signal is for toggles (toggleExpand) and expandAll()/collapseAll()
    protected void onExpandedStateChanged() {
        if (auto r = root) {
            r.onRowsChange(this);
            r.onStateChange();
        }
    }
    /// expand this node, all nodes below it (also below already expanded ones) and its parents; the tree is notified
    /// once, the expandedChange signal gets each changed item (#1336: a layout per folder made this slow for large
    /// trees). The states are set directly: overrides of expand() or toggleExpand() aren't called.
    /// Lazy items below this node stay collapsed unless `fillLazy` is true: then they get their children and are
    /// expanded too (#1356). This node gets its children as with `expand()`.
    void expandAll(bool fillLazy = false) {
        TreeItem[] changed;
        collectSubtreeExpanded(true, changed, true, fillLazy);
        for (TreeItem p = _parent; p !is null && !p.isRoot; p = p._parent) {
            if (!p._expanded) {
                p._expanded = true;
                changed ~= p;
            }
        }
        notifyExpandedStates(changed);
    }
    /// collapse this node and all nodes below it that can collapse; notified as expandAll() (#1336)
    void collapseAll() {
        TreeItem[] changed;
        collectSubtreeExpanded(false, changed, true);
        notifyExpandedStates(changed);
    }
    private void notifyExpandedStates(TreeItem[] changed) {
        if (changed.length)
            if (auto r = root)
                r.onExpandedStatesChange(changed);
    }
    /// nodes with children; the node expandAll() is called on also without children; lazy nodes are filled first
    /// (the top one always, the others with fillLazy) or skipped
    private void collectSubtreeExpanded(bool expand, ref TreeItem[] changed, bool top, bool fillLazy = false) {
        if (expand && _lazyChildren && (!(top || fillLazy) || !fillLazyChildren()))
            return; // stays collapsed
        if (!hasChildren && !(top && expand))
            return;
        if (expand ? !_expanded : (_expanded && canCollapse)) {
            _expanded = expand;
            changed ~= this;
        }
        foreach (c; _children)
            c.collectSubtreeExpanded(expand, changed, false, fillLazy);
    }

    @property TreeItem selectedItem() {
        auto r = root; // null for an item removed from its tree (#1337)
        return r ? r.selectedItem() : null;
    }

    @property TreeItem defaultItem() {
        auto r = root;
        return r ? r.defaultItem() : null;
    }

    @property bool isSelected() {
        return (selectedItem is this);
    }

    @property bool isDefault() {
        return (defaultItem is this);
    }

    /// get widget text
    @property dstring text() { return _text; }
    /// set text to show
    @property TreeItem text(dstring s) {
        _text = s;
        onItemChanged(true);
        return this;
    }
    /// set text to show
    @property TreeItem text(UIString s) {
        _text = s;
        onItemChanged(true);
        return this;
    }
    /// set text resource ID to show
    @property TreeItem textResource(string s) {
        _text = s;
        onItemChanged(true);
        return this;
    }

    bool compareId(string id) {
        return _id !is null && _id.equal(id);
    }

    @property TreeItem topParent() {
        if (!_parent)
            return this;
        return _parent.topParent;
    }


    protected int _intParam;
    @property int intParam() {
        return _intParam;
    }
    @property TreeItem intParam(int value) {
        _intParam = value;
        return this;
    }

    protected Object _objectParam;
    @property Object objectParam() {
        return _objectParam;
    }

    @property TreeItem objectParam(Object value) {
        _objectParam = value;
        return this;
    }

    /// Support foreach
    int opApply(int delegate(ref TreeItem) callback) {
        return _children.opApply(callback);
    }

    /// returns true if item has at least one child, or gets its children when expanded (`lazyChildren`)
    @property bool hasChildren() { return childCount > 0 || _lazyChildren; }

    /// returns number of children of this widget
    @property int childCount() { return _children.count; }
    /// returns child by index
    TreeItem child(int index) { return _children.tryGet(index); }
    /// TreeNode (#1345): the parent, null for the root
    @property TreeNode parentNode() { return _parent; }
    /// TreeNode (#1345): child by index
    TreeNode childNode(int index) { return child(index); }
    /// adds child, returns added item
    TreeItem addChild(TreeItem item, int index = -1) {
        TreeItem res = _children.insert(item, index).parent(this).level(_level + 1);
        onUpdate(res); // no root for an item removed from its tree (#1337)
        return res;
    }
    /// removes child, returns removed item
    TreeItem removeChild(int index) {
        if (index < 0 || index >= _children.count)
            return null;
        TreeItems r = root; // null for an item removed from its tree (#1337)
        TreeItem res = _children.remove(index);
        if (res is null)
            return null;
        // the selection moves only when it is the removed item or below it (before, removing any item cleared it)
        bool selectionRemoved = r && (r.selectedItem is res || res.isAncestorOf(r.selectedItem));
        res.parent = null;
        TreeItem newSelection = null;
        if (selectionRemoved) {
            if (index < _children.count)
                newSelection = _children[index];
            else if (index > 0)
                newSelection = _children[index - 1];
            else
                newSelection = this;
        }
        if (r) {
            r.onUpdate(this); // the content change first: the tree shows the new selection in its recreated rows
            if (selectionRemoved)
                r.selectItem(newSelection);
        }
        return res;
    }
    /// removes child by reference, returns removed item
    TreeItem removeChild(TreeItem child) {
        int index = _children.indexOf(child);
        return removeChild(index);
    }
    /// removes child by ID, returns removed item
    TreeItem removeChild(string ID) {
        int index = _children.indexOf(ID);
        return removeChild(index);
    }
    /// returns index of widget in child list, -1 if passed widget is not a child of this widget
    int childIndex(TreeItem item) { return _children.indexOf(item); }
    /// notify listeners
    protected void onUpdate(TreeItem item) {
        if (root)
            root.onUpdate(item);
    }
    // an item removed from its tree has no root; its row may still get input until the rows are recreated (#1337)
    protected void toggleExpand(TreeItem item) {
        if (auto r = root)
            r.toggleExpand(item);
    }
    protected void selectItem(TreeItem item) {
        if (auto r = root)
            r.selectItem(item);
    }
    protected void activateItem(TreeItem item) {
        if (auto r = root)
            r.activateItem(item);
    }

    protected TreeItem nextVisible(TreeItem item, ref bool found) {
        if (this is item)
            found = true;
        else if (found && isVisible)
            return this;
        for (int i = 0; i < childCount; i++) {
            TreeItem res = child(i).nextVisible(item, found);
            if (res)
                return res;
        }
        return null;
    }

    protected TreeItem prevVisible(TreeItem item, ref TreeItem prevFoundVisible) {
        if (this is item)
            return prevFoundVisible;
        else if (isVisible)
            prevFoundVisible = this;
        for (int i = 0; i < childCount; i++) {
            TreeItem res = child(i).prevVisible(item, prevFoundVisible);
            if (res)
                return res;
        }
        return null;
    }

    /// returns item by id, null if not found
    TreeItem findItemById(string id) {
        if (_id.equal(id))
            return this;
        for (int i = 0; i < childCount; i++) {
            TreeItem res = child(i).findItemById(id);
            if (res)
                return res;
        }
        return null;
    }
}

interface OnTreeContentChangeListener {
    void onTreeContentChange(TreeItems source);
}

interface OnTreeStateChangeListener {
    void onTreeStateChange(TreeItems source);
}

interface OnTreeExpandedStateListener {
    void onTreeExpandedStateChange(TreeItems source, TreeItem item);
}

interface OnTreeSelectionChangeListener {
    void onTreeItemSelected(TreeItems source, TreeItem selectedItem, bool activated);
}

/// text, icon or marks of a single item changed (sizeChanged: text or icon, may need relayout)
interface OnTreeItemChangeListener {
    void onTreeItemChange(TreeItems source, TreeItem item, bool sizeChanged);
}

/// an item was expanded or collapsed: the rows below it change (#1350); also for `expand()`/`collapse()` called
/// directly and for each item `expandAll()`/`collapseAll()` changed
interface OnTreeRowsChangeListener {
    void onTreeRowsChange(TreeItems source, TreeItem item);
}

/// a lazy item (`TreeItem.lazyChildren`) is expanded for the first time: add its children (#1356); none makes it a
/// leaf
interface OnTreeChildrenNeededListener {
    void onTreeChildrenNeeded(TreeItems source, TreeItem item);
}

class TreeItems : TreeItem {
    // signal handler OnTreeContentChangeListener
    Listener!OnTreeContentChangeListener contentListener;
    Listener!OnTreeStateChangeListener stateListener;
    Listener!OnTreeSelectionChangeListener selectionListener;
    Listener!OnTreeExpandedStateListener expandListener;
    Listener!OnTreeItemChangeListener itemChangeListener;
    Listener!OnTreeRowsChangeListener rowsChangeListener;
    /// adds the children of lazy items (#1356); a tree widget forwards it to `TreeWidgetBase.childrenNeeded`
    Listener!OnTreeChildrenNeededListener childrenNeededListener;

    protected TreeItemMark[] _markDefs;
    /// definitions of item marks: overlay icons drawn on item icons for set TreeItem.marks flags
    @property const(TreeItemMark)[] markDefs() { return _markDefs; }
    /// ditto
    @property TreeItems markDefs(TreeItemMark[] defs) {
        _markDefs = defs;
        onUpdate(this); // recreate item widgets
        return this;
    }

    /// called by items when their expanded state changes: the tree widget refreshes its rows
    void onStateChange() {
        if (stateListener.assigned)
            stateListener(this);
    }

    protected bool _expandedStatesChanging;
    /// true while onExpandedStatesChange() sends the expand listener the items of one change (expandAll(),
    /// collapseAll()); the state listener is called after the last one (#1336)
    @property bool expandedStatesChanging() const { return _expandedStatesChanging; }

    /// called by items when expandAll()/collapseAll() changed the expanded state of several items: the expand
    /// listener gets each item (apps save expanded states), then the state listener once (the tree lays out once)
    void onExpandedStatesChange(TreeItem[] changed) {
        {
            bool outer = _expandedStatesChanging; // a listener may expand or collapse all, too
            _expandedStatesChanging = true;
            scope(exit) _expandedStatesChanging = outer;
            foreach (item; changed) {
                onRowsChange(item);
                if (expandListener.assigned)
                    expandListener(this, item);
            }
        }
        onStateChange();
    }

    /// called by lazy items when they are first expanded (#1356)
    void onChildrenNeeded(TreeItem item) {
        if (childrenNeededListener.assigned)
            childrenNeededListener(this, item);
    }

    /// called by items when they were expanded or collapsed (#1350)
    void onRowsChange(TreeItem item) {
        if (rowsChangeListener.assigned)
            rowsChangeListener(this, item);
    }

    /// called by items when text, icon or marks change
    void onItemChange(TreeItem item, bool sizeChanged) {
        if (itemChangeListener.assigned)
            itemChangeListener(this, item, sizeChanged);
    }

    protected bool _noCollapseForSingleTopLevelItem;
    @property bool noCollapseForSingleTopLevelItem() { return _noCollapseForSingleTopLevelItem; }
    @property TreeItems noCollapseForSingleTopLevelItem(bool flg) {
        if (_noCollapseForSingleTopLevelItem != flg) {
            _noCollapseForSingleTopLevelItem = flg;
            onUpdate(this); // indentation and expanders of the item widgets change: recreate them
        }
        return this;
    }

    protected TreeItem _selectedItem;
    protected TreeItem _defaultItem;

    this() {
        super("tree");
    }

    /// returns true if this item is root item
    override @property bool isRoot() {
        return true;
    }

    /// notify listeners
    override protected void onUpdate(TreeItem item) {
        if (contentListener.assigned)
            contentListener(this);
    }

    bool canCollapse(TreeItem item) {
        if (!_noCollapseForSingleTopLevelItem)
            return true;
        if (!hasChildren)
            return false;
        if (_children.count == 1 && _children[0] is item)
            return false;
        return true;
    }

    bool canCollapseTopLevel() {
        if (!_noCollapseForSingleTopLevelItem)
            return true;
        if (!hasChildren)
            return false;
        if (_children.count == 1)
            return false;
        return true;
    }

    override void toggleExpand(TreeItem item) {
        bool expandChanged = false;
        if (item.expanded) {
            if (item.canCollapse()) {
                item.collapse();
                expandChanged = true;
            }
        } else {
            item.expand();
            expandChanged = true;
        }
        // expand() and collapse() notified the state listener
        if (expandChanged && expandListener.assigned)
            expandListener(this, item);
    }

    override void selectItem(TreeItem item) {
        if (_selectedItem is item)
            return;
        _selectedItem = item;
        if (stateListener.assigned)
            stateListener(this);
        if (selectionListener.assigned)
            selectionListener(this, _selectedItem, false);
    }

    void setDefaultItem(TreeItem item) {
        _defaultItem = item;
        if (stateListener.assigned)
            stateListener(this);
    }

    override void activateItem(TreeItem item) {
        if (!(_selectedItem is item)) {
            _selectedItem = item;
            if (stateListener.assigned)
                stateListener(this);
        }
        if (selectionListener.assigned)
            selectionListener(this, _selectedItem, true);
    }

    @property override TreeItem selectedItem() {
        return _selectedItem;
    }

    @property override TreeItem defaultItem() {
        return _defaultItem;
    }

    void selectNext() {
        if (!hasChildren)
            return;
        if (!_selectedItem)
            selectItem(child(0));
        bool found = false;
        TreeItem next = nextVisible(_selectedItem, found);
        if (next)
            selectItem(next);
    }

    void selectPrevious() {
        if (!hasChildren)
            return;
        TreeItem found = null;
        TreeItem prev = prevVisible(_selectedItem, found);
        if (prev)
            selectItem(prev);
    }
}

/// grid control action codes
enum TreeActions : int {
    /// no action
    None = 0,
    /// move selection up
    Up = 2000,
    /// move selection down
    Down,
    /// move selection left
    Left,
    /// move selection right
    Right,

    /// scroll up, w/o changing selection
    ScrollUp,
    /// scroll down, w/o changing selection
    ScrollDown,
    /// scroll left, w/o changing selection
    ScrollLeft,
    /// scroll right, w/o changing selection
    ScrollRight,

    /// scroll top w/o changing selection
    ScrollTop,
    /// scroll bottom, w/o changing selection
    ScrollBottom,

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
}


const int DOUBLE_CLICK_TIME_MS = 250;

/// tree level indentation in console builds, in cells (#1335)
enum CONSOLE_TREE_LEVEL_INDENT = 2;

interface OnTreePopupMenuListener {
    MenuItem onTreeItemPopupMenu(TreeItems source, TreeItem selectedItem);
}

/// Item widget for displaying in trees
class TreeItemWidget : HorizontalLayout {
    TreeItem _item;
    TextWidget _tab;
    ImageWidget _expander;
    ImageWidget _icon;
    TextWidget _label;
    HorizontalLayout _body;
    long lastClickTime;

    Listener!OnTreePopupMenuListener popupMenuListener;

    @property TreeItem item() { return _item; }


    this(TreeItem item) {
        super(item.id);
        styleId = STYLE_TREE_ITEM;

        clickable = true;
        focusable = true;
        trackHover = true;

        _item = item;
        _tab = new TextWidget("tab");
        //dchar[] tabText;
        //dchar[] singleTab = [' ', ' ', ' ', ' '];
        //for (int i = 1; i < _item.level; i++)
        //    tabText ~= singleTab;
        //_tab.text = cast(dstring)tabText;
        updateTab();
        if (_item.canCollapse())
            _expander = createExpander(); // its arrow and visibility: applyItemState() below
        click = delegate(Widget source) {
            long ts = currentTimeMillis();
            _item.selectItem(_item);
            if (ts - lastClickTime < DOUBLE_CLICK_TIME_MS) {
                if (_item.hasChildren) {
                    _item.toggleExpand(_item);
                } else {
                    _item.activateItem(_item);
                }
            }
            lastClickTime = ts;
            return true;
        };
        _body = new HorizontalLayout("item_body");
        _body.styleId = STYLE_TREE_ITEM_BODY;
        _body.setState(State.Parent);
        if (_item.iconRes.length > 0) {
            _icon = createIconWidget();
            _body.addChild(_icon);
            updateIcon();
        }
        _label = new TextWidget("label", labelText);
        scope(exit) updateTooltip();
        _label.styleId = STYLE_TREE_ITEM_LABEL;
        _label.setState(State.Parent);
        _body.addChild(_label);
        // append children
        addChild(_tab);
        if (_expander)
            addChild(_expander);
        addChild(_body);
        // visibility (Gone under collapsed items), expander and selection from the item now, while the row has no
        // window: set later, each change invalidates and walks the window's widgets, for every row (#1334: about
        // 45 s for 13,000 rows on Windows)
        applyItemState();
    }

    /// the expand/collapse arrow; not virtual: the constructor calls it
    private ImageWidget createExpander() {
        auto expander = new ImageWidget("expander");
        expander.styleId = STYLE_TREE_ITEM_EXPAND_ICON;
        expander.clickable = true;
        expander.trackHover = true;
        // the item when clicked: the row may have been bound to another one since (#1347)
        expander.click = delegate(Widget source) {
            _item.selectItem(_item);
            _item.toggleExpand(_item);
            return true;
        };
        return expander;
    }

    /**
        Bind this row widget to another item (#1347), with the same result as constructing one for it: id,
        indentation, expander, icon, label, marks, tooltip, and the state from the item (visibility, selected,
        default). `TreeItemsAdapter` draws and measures all rows of a tree with one widget this way. Not from the
        widget's own event handlers: bind() may destroy the expander.
    */
    void bind(TreeItem item) {
        assert(item, "TreeItemWidget.bind: null item");
        _item = item;
        id = item.id;
        lastClickTime = 0; // a double click is on one item
        updateTab();
        if (item.canCollapse()) {
            if (!_expander) {
                _expander = createExpander();
                insertChild(_expander, 1); // after the indentation, as in the constructor
            }
        } else if (_expander) {
            removeChild(_expander);
            destroy(_expander);
            _expander = null;
        }
        updateFromItem();
        applyItemState();
    }

    override void layout(Rect rc) {
        super.layout(rc);
        if (visibility != Visibility.Visible || !_icon || !_label || _icon.visibility != Visibility.Visible)
            return;
        // the icon's middle at the middle of the label's letters, not of the row (see Widget.iconTopNextToText)
        Rect area = _body.pos;
        Rect bm = _body.margins;
        Rect bp = _body.padding;
        area.top += bm.top + bp.top;
        area.bottom -= bm.bottom + bp.bottom;
        Rect textArea = _label.pos;
        Rect lm = _label.margins;
        Rect lp = _label.padding;
        textArea.top += lm.top + lp.top;
        textArea.bottom -= lm.bottom + lp.bottom;
        Rect iconRc = _icon.pos;
        int h = _icon.measuredHeight;
        iconRc.top = iconTopNextToText(Rect(iconRc.left, area.top, iconRc.right, area.bottom), h, textArea, _label.font);
        iconRc.bottom = iconRc.top + h;
        _icon.layout(iconRc);
    }

    override bool onKeyEvent(KeyEvent event) {
        if (keyEvent.assigned && keyEvent(this, event))
            return true; // processed by external handler
        if (!focused || !visible)
            return false;
        if (event.action != KeyAction.KeyDown)
            return false;
        switch (event.keyCode) with(KeyCode) {
            case SPACE:
            case RETURN:
                if (_item.hasChildren)
                    _item.toggleExpand(_item);
                else
                    _item.activateItem(_item);
                return true;
            default:
                break;
        }
        return false;
    }

    /// process mouse event; return true if event is processed by widget.
    override bool onMouseEvent(MouseEvent event) {
        if (event.action == MouseAction.ButtonDown && event.button == MouseButton.Right) {
            if (popupMenuListener.assigned && _item.root) { // no menu for a row of a removed item (#1337)
                MenuItem menu = popupMenuListener(_item.root, _item);
                if (menu) {
                    PopupMenu popupMenu = new PopupMenu(menu);
                    PopupWidget popup = window.showPopup(popupMenu, this, PopupAlign.Point | PopupAlign.Right, event.x, event.y);
                    popup.flags = PopupFlags.CloseOnClickOutside;
                    return true;
                }
            }
        }
        return super.onMouseEvent(event);
    }

    protected ImageWidget createIconWidget() {
        ImageWidget icon = new ImageWidget("icon", _item.iconRes);
        icon.styleId = STYLE_TREE_ITEM_ICON;
        icon.setState(State.Parent);
        icon.padding(Rect(0, 0, BACKEND_GUI ? makePointSize(4) : 0, 0)); // 4 pt: 5 px at 100%, follows the DPI (#840)
        return icon;
    }

    /// marks to show for the item (empty if none)
    protected TreeItemMark[] visibleMarks() {
        if (!_item.marks)
            return null;
        TreeItems r = _item.root;
        return r ? visibleTreeItemMarks(_item.marks, r.markDefs) : null;
    }

    protected int _tabWidth = -1;

    /// indentation of the item's level: 3/4 of the font size per level; in console builds whole cells
    /// (CONSOLE_TREE_LEVEL_INDENT): 3/4 of a one-cell font is no indentation for the first level (#1335)
    protected int levelIndent() {
        int level = _item.level - 1;
        auto r = _item.root; // null for an item removed from its tree (#1337)
        if (r && !r.canCollapseTopLevel())
            level--;
        if (level < 0)
            level = 0;
        static if (BACKEND_GUI)
            return level * style.font.size * 3 / 4;
        else
            return level * CONSOLE_TREE_LEVEL_INDENT;
    }

    /// set the width of the indentation from the level and, in GUI builds, the font (again after a theme or DPI
    /// change, #1334); returns true if it changed
    protected bool updateTab() {
        int w = levelIndent();
        if (w == _tabWidth)
            return false;
        _tabWidth = w;
        _tab.minWidth = w;
        _tab.maxWidth = w;
        // measured again: TextWidget skips measuring while its font and text are the same (bind(), #1347)
        _tab.requestLayout();
        return true;
    }

    /// item text; in console mode followed by the characters of set marks
    protected dstring labelText() {
        dstring txt = _item.text;
        static if (!BACKEND_GUI) {
            dchar[] chars;
            foreach (m; visibleMarks())
                if (m.consoleChar)
                    chars ~= m.consoleChar;
            if (chars.length)
                txt = txt ~ " "d ~ chars.idup;
        }
        return txt;
    }

    protected string _shownIconRes;
    // the icon and marks of the overlay icon shown, to build it again only when they change (#1348: a new overlay at
    // each bind, i.e. for every row a measure pass of TreeItemsAdapter goes through); forgotten at a theme change, so
    // the overlay is built again with the theme's drawables
    private bool _overlayShown;
    private string _overlayIconRes;
    private TreeItemMark[] _overlayMarks;

    /// the icon with mark overlays is built from the theme's drawables: build it again for the new theme;
    /// a language change comes here too: the text of a resource id may have changed; in GUI builds the indentation
    /// follows the font
    override void onThemeChanged() {
        super.onThemeChanged();
        _overlayShown = false; // the theme's drawables may be other ones
        bool sizeChanged = updateFromItem();
        if (updateTab()) // the font size may have changed
            sizeChanged = true;
        if (sizeChanged)
            requestLayout();
    }

    /// set the icon drawable: plain icon, or icon with mark overlays (no relayout: the size stays the same)
    protected void updateIcon() {
        if (!_icon)
            return;
        _shownIconRes = _item.iconRes;
        TreeItemMark[] marks = visibleMarks();
        static if (BACKEND_GUI) {
            if (marks.length) {
                if (_overlayShown && _overlayIconRes == _item.iconRes && sameOverlays(_overlayMarks, marks))
                    return;
                // icon ids may be mapped to other drawables by the theme, e.g. _dark variants (#846)
                DrawableRef base = drawableCache.get(overrideCustomDrawableId(_item.iconRes));
                OverlayDrawable d = new OverlayDrawable(base);
                foreach (m; marks)
                    d.add(drawableCache.get(overrideCustomDrawableId(m.drawableId)), m.corner);
                _icon.drawable = DrawableRef(d);
                _overlayShown = true;
                _overlayIconRes = _item.iconRes;
                _overlayMarks = marks.dup; // a copy: an overridden visibleMarks() may reuse its array
                return;
            }
        }
        _overlayShown = false;
        _icon.drawable(_item.iconRes); // no-op if the same id is already shown
    }

    // true if the marks draw the same overlays (#1348)
    private static bool sameOverlays(const(TreeItemMark)[] a, const(TreeItemMark)[] b) {
        if (a.length != b.length)
            return false;
        foreach (i; 0 .. a.length)
            if (a[i].drawableId != b[i].drawableId || a[i].corner != b[i].corner)
                return false;
        return true;
    }

    /// update text, icon and marks from the item; returns true if the size may have changed
    bool updateFromItem() {
        bool sizeChanged = false;
        if (_item.iconRes.length && !_icon) {
            _icon = createIconWidget();
            _body.insertChild(_icon, 0);
            sizeChanged = true;
        } else if (!_item.iconRes.length && _icon) {
            _body.removeChild(_icon);
            destroy(_icon);
            _icon = null;
            _overlayShown = false; // a new icon widget shows nothing yet
            sizeChanged = true;
        }
        if (_icon && _shownIconRes != _item.iconRes)
            sizeChanged = true;
        updateIcon();
        dstring txt = labelText;
        if (_label.text != txt) {
            _label.text = txt;
            sizeChanged = true;
        }
        updateTooltip();
        return sizeChanged;
    }

    /// tooltip: tooltips of the set marks
    protected dstring marksTooltip() {
        if (!_item.marks)
            return null;
        TreeItems r = _item.root;
        if (!r)
            return null;
        dstring res;
        foreach (ref d; r.markDefs) {
            if ((_item.marks & d.flag) && d.tooltip.length)
                res ~= (res.length ? ", "d : ""d) ~ d.tooltip;
        }
        return res;
    }

    /// set the marks tooltip on the item parts (they track hover, so mouse moves don't reach this widget)
    protected void updateTooltip() {
        dstring tip = marksTooltip;
        foreach (Widget w; [cast(Widget)this, _body, _icon, _label])
            if (w)
                w.tooltipText = tip;
    }

    void updateWidget() {
        applyItemState();
    }

    /// the row's state from the item; not virtual: the constructor calls it (#1334)
    private void applyItemState() {
        if (_expander) {
            // as in the constructor: the arrow only for items with children
            _expander.drawable = _item.hasChildren && _item.expanded ? "arrow_right_down_black" : "arrow_right_hollow";
            _expander.visibility = _item.hasChildren ? Visibility.Visible : Visibility.Invisible;
        }
        if (_item.isVisible)
            visibility = Visibility.Visible;
        else
            visibility = Visibility.Gone;
        if (_item.isSelected)
            setState(State.Selected);
        else
            resetState(State.Selected);
        if (_item.isDefault)
            setState(State.Default);
        else
            resetState(State.Default);
    }
}

/**
    Draws and measures the rows of a tree with widgets it reuses, instead of a widget per item (#1347, phase 2 of
    #1332). Rows are `TreeNode`s, e.g. the rows of a `TreeRowMap`; `TreeItemsAdapter` handles `TreeItem`s.

    Changes of the tree don't go through the adapter: the tree widget gets them from its items.
*/
interface TreeAdapter {
    /// the widget that draws the row of `node`, at `depth` (0 for a top-level row) with the row's `state` (flags
    /// of `State`: selected, focused, hovered, pressed) as the tree keeps it; the caller measures it and
    /// lays it out; it is reused for the next row, and the adapter owns it
    Widget rowWidget(TreeNode node, int depth, uint state);
    /// the measured size of the row of `node` (`WRAP_CONTENT`), without the states of `rowWidget()`; the tree
    /// draws each row with the height returned here (#1353): with `uniformRowHeight` return the same height for
    /// every row
    Point rowSize(TreeNode node, int depth);
    /// true if the point (`x`, `y`) is on the expand/collapse arrow of the row of `node`, laid out at `row` (#1350)
    bool expanderAt(TreeNode node, int depth, Rect row, int x, int y);
    /// true if `rowSize()` returns the same height for all rows (the first measured one); when it changes, the tree
    /// measures all rows again
    @property bool uniformRowHeight();
    /// theme, language or DPI changed: the reused widgets are updated or created again, measured heights dropped
    void onThemeChanged();
}

/**
    `TreeAdapter` for `TreeItem`s (#1347): one `TreeItemWidget`, bound to each row in turn with
    `TreeItemWidget.bind()`. The indentation and the default state come from the item. The widget only draws and
    measures: input goes to the tree. It changes its state for each row (with focus notifications): don't connect
    listeners to it.
*/
class TreeItemsAdapter : TreeAdapter {
    protected TreeItemWidget _rowWidget;
    protected bool _uniformRowHeight = true;
    protected int _rowHeight = -1; // the uniform height; -1 while not measured

    /// the state flags of a row that `rowWidget()` sets from its `state`; `rowSize()` measures without them,
    /// except Selected from the item
    enum uint ROW_STATES = State.Selected | State.Focused | State.Hovered | State.Pressed;

    ~this() {
        if (inGCFinalizer()) return; // finalized by the GC: a leak, touch nothing (#975)
        if (_rowWidget)
            destroy(_rowWidget);
    }

    /// create the reused row widget, for the first row's item
    protected TreeItemWidget createRowWidget(TreeItem item) {
        return new TreeItemWidget(item);
    }

    /// the reused row widget bound to the item of `node`
    protected TreeItemWidget bound(TreeNode node) {
        TreeItem item = cast(TreeItem)node;
        assert(item, "TreeItemsAdapter: the node is not a TreeItem");
        if (!_rowWidget)
            _rowWidget = createRowWidget(item);
        else
            _rowWidget.bind(item);
        _rowWidget.visibility = Visibility.Visible; // a row is drawn: not measured as Gone (0 high) when the item is
                                                     // not visible (yet) for TreeItem.isVisible()
        return _rowWidget;
    }

    override Widget rowWidget(TreeNode node, int depth, uint state) {
        TreeItemWidget w = bound(node);
        w.state = (w.state & ~ROW_STATES) | (state & ROW_STATES);
        return w;
    }

    override Point rowSize(TreeNode node, int depth) {
        TreeItemWidget w = bound(node);
        w.resetState(ROW_STATES & ~State.Selected); // not the state of the row rowWidget() was called for last
        w.measure(SIZE_UNSPECIFIED, SIZE_UNSPECIFIED);
        if (!_uniformRowHeight)
            return Point(w.measuredWidth, w.measuredHeight);
        if (_rowHeight < 0)
            _rowHeight = w.measuredHeight;
        return Point(w.measuredWidth, _rowHeight);
    }

    override bool expanderAt(TreeNode node, int depth, Rect row, int x, int y) {
        TreeItemWidget w = bound(node);
        w.measure(row.width, row.height);
        w.layout(row);
        return w._expander && w._expander.visibility == Visibility.Visible && w._expander.pos.isPointInside(x, y);
    }

    override @property bool uniformRowHeight() { return _uniformRowHeight; }
    /// all rows as high as the first measured one (default), or each row measured
    @property TreeItemsAdapter uniformRowHeight(bool uniform) {
        _uniformRowHeight = uniform;
        _rowHeight = -1;
        return this;
    }

    override void onThemeChanged() {
        // created again for the next row: it may be bound to an item destroyed since (TreeItem.clear())
        if (_rowWidget) {
            destroy(_rowWidget);
            _rowWidget = null;
        }
        _rowHeight = -1;
    }
}

/**
    The rows of a `TreeItems` tree drawn by a `TreeAdapter` (#1350, #1362): a `TreeRowMap` kept up to date from the
    tree's notifications, for widgets that draw tree rows (`TreeWidgetBase` in adapter mode, the tree grid #307).

    The host forwards the notifications of its tree (`onContentChange`, `onRowsChange`, `onItemChange`,
    `onThemeChanged`) and calls `updateRows()` before it uses the rows: the changes are applied then. The tree is read
    through a delegate, as the host may replace it (`TreeWidgetBase.items` is a `ref` property). `layoutNeeded` is
    called when a row measured again in `updateRows()` changed the content size: this may run from drawing or
    scrolling, without a pending layout. The host owns the adapter.
*/
final class TreeRowsController {
    /// more pending updates than this: the rows are rebuilt instead
    enum MAX_PENDING_ROW_UPDATES = 1024;

    private TreeItems delegate() _items;
    private TreeAdapter _adapter;
    private void delegate() _layoutNeeded;
    private TreeRowMap _rowMap;
    private TreeNode[] _pendingRowUpdates; // expanded or collapsed since the last update of the rows
    private bool _rowsNeedRebuild; // children changed (or many pending updates): rebuilt, keeping the sizes of the rows that stay
    private bool _rowsNeedMeasure; // all rows measured again (theme)
    private bool _measuredCanCollapseTopLevel; // as when the rows were measured: indentation and expanders
    private bool _measuredUniformRowHeight; // ditto: the adapter's heights
    private TreeItemMark[] _measuredMarkDefs; // ditto, a copy: console labels show the marks
    // the items whose rows were measured as selected and as default (their style may change the size); addresses
    // only, never dereferenced: compared with TreeRowMap keys
    private void* _measuredSelected;
    private void* _measuredDefault;

    /**
        `items` returns the host's current tree, `measureRow` the size of a row (usually `adapter.rowSize`);
        `layoutNeeded` requests a layout of the host.
    */
    this(TreeItems delegate() items, TreeAdapter adapter, Point delegate(TreeNode node, int depth) measureRow,
            void delegate() layoutNeeded) {
        _items = items;
        _adapter = adapter;
        _layoutNeeded = layoutNeeded;
        _rowMap = new TreeRowMap(null, measureRow);
    }

    /// the rows; call `updateRows()` before using them
    @property TreeRowMap rowMap() { return _rowMap; }
    /// the adapter the rows are measured with
    @property TreeAdapter adapter() { return _adapter; }
    /// true after a change of children until `updateRows()`: the rows may show destroyed items, so no row gets input
    @property bool rowsNeedRebuild() { return _rowsNeedRebuild; }

    /// apply the changes since the last call to the rows
    void updateRows() {
        TreeItems tree = _items();
        // by value: the definitions may be changed in place and set again
        if (tree.canCollapseTopLevel() != _measuredCanCollapseTopLevel || tree.markDefs != _measuredMarkDefs
                || _adapter.uniformRowHeight != _measuredUniformRowHeight) {
            _measuredCanCollapseTopLevel = tree.canCollapseTopLevel();
            _measuredMarkDefs = tree.markDefs.dup;
            _measuredUniformRowHeight = _adapter.uniformRowHeight;
            _adapter.onThemeChanged(); // drops the measured (uniform) height: the rows may be measured another way
            _rowsNeedMeasure = true;
        }
        bool measuredAll = _rowMap.root !is tree || _rowsNeedMeasure;
        if (measuredAll) {
            if (_rowMap.root !is tree)
                _rowMap.root = tree; // builds and measures all rows
            else
                _rowMap.rebuild();
        } else if (_rowsNeedRebuild) {
            _rowMap.rebuild(true);
        } else if (_pendingRowUpdates.length) {
            _rowMap.update(_pendingRowUpdates);
        }
        _rowsNeedMeasure = false;
        _rowsNeedRebuild = false;
        _pendingRowUpdates = null;
        // rows are measured with the selected and default styles of their items: measure the rows that got or lost one
        void* selected = cast(void*)tree.selectedItem; // may be destroyed (TreeItems.setDefaultItem() is kept): no dereference
        void* def = cast(void*)tree.defaultItem;
        if (!measuredAll) {
            if (selected !is _measuredSelected) {
                measureRowAgain(_measuredSelected);
                measureRowAgain(selected);
            }
            if (def !is _measuredDefault) {
                measureRowAgain(_measuredDefault);
                measureRowAgain(def);
            }
        }
        _measuredSelected = selected;
        _measuredDefault = def;
    }

    /// children changed: the rows are rebuilt (the removed items may be destroyed: no pending update may refer to them)
    void onContentChange() {
        _rowsNeedRebuild = true;
        _pendingRowUpdates = null;
    }

    /// an item was expanded or collapsed: the rows below it are updated before they are used next
    void onRowsChange(TreeItem item) {
        if (_rowsNeedRebuild)
            return;
        if (_pendingRowUpdates.length < MAX_PENDING_ROW_UPDATES) {
            _pendingRowUpdates ~= item;
        } else {
            // e.g. many changes while the tree is not laid out (hidden): one rebuild, not a growing list
            _rowsNeedRebuild = true;
            _pendingRowUpdates = null;
        }
    }

    /// an item's text, icon or marks changed: its row is measured again (also without a size change: console labels
    /// show the marks); true if the content size changed (lay out), false if the row only needs drawing
    bool onItemChange(TreeItem item) {
        ptrdiff_t r = _rowMap.root is _items() ? _rowMap.rowOf(item) : -1;
        return r >= 0 && measureRowAgainAt(r);
    }

    /// the theme changed: all rows are measured again
    void onThemeChanged() {
        _adapter.onThemeChanged();
        _rowsNeedMeasure = true;
    }

    // the row of the node with this key, if it is a row (then the node is alive: it is in the tree); a layout when
    // the content size changed
    private void measureRowAgain(void* key) {
        ptrdiff_t r = _rowMap.rowOfKey(key);
        if (r >= 0 && measureRowAgainAt(r))
            _layoutNeeded();
    }

    // measures a row again; true if the content size changed. Compares the row, not totalHeight: that would compute
    // the tops of all rows after it on every call
    private bool measureRowAgainAt(size_t r) {
        int oldMax = _rowMap.maxRowWidth;
        int oldHeight = _rowMap.height(r);
        _rowMap.updateSize(_rowMap.node(r));
        return _rowMap.maxRowWidth != oldMax || _rowMap.height(r) != oldHeight;
    }
}

/**
    The content of a tree in adapter mode (#1350): draws the rows that cross the clip rectangle with the adapter's
    widget, and handles the input of all rows (the reused widget gets none).
*/
class TreeRowsWidget : Widget {
    protected TreeWidgetBase _treeWidget;
    protected TreeNode _hoverNode; // reset when children change: the nodes may be destroyed
    protected TreeNode _pressedNode;
    protected bool _pressedOnExpander;
    protected TreeNode _lastClickNode;
    protected long _lastClickTime;

    this(TreeWidgetBase treeWidget) {
        super("TREE_ROWS");
        _treeWidget = treeWidget;
        focusable = true;
        trackHover = true;
    }

    /// row at a y coordinate of the window, -1 if none
    ptrdiff_t rowAt(int y) {
        TreeRowMap rows = _treeWidget.rowMap;
        return rows ? rows.rowAtY(y - _pos.top) : -1;
    }

    /// rectangle of a row, in window coordinates
    Rect rowRect(size_t row) {
        TreeRowMap rows = _treeWidget.rowMap;
        int top = _pos.top + rows.rowTop(row);
        return Rect(_pos.left, top, _pos.right, top + rows.height(row));
    }

    /// the state a row is drawn with: Selected, Focused (selected while the tree has the focus), Hovered, Pressed
    uint rowState(TreeNode node) {
        uint s = 0;
        TreeItems items = _treeWidget._tree;
        if (items && TreeRowMap.nodeKey(node) is cast(void*)items.selectedItem) {
            s |= State.Selected;
            if (state & State.Focused)
                s |= State.Focused;
        }
        if (node is _hoverNode)
            s |= State.Hovered;
        if (node is _pressedNode)
            s |= State.Pressed;
        return s;
    }

    /// forget the rows under the mouse: the rows change (their nodes may be destroyed)
    void resetMouseRows() {
        _hoverNode = null;
        _pressedNode = null;
        _lastClickNode = null;
        tooltipText = null;
    }

    override void measure(int parentWidth, int parentHeight) {
        _treeWidget.updateRows();
        TreeRowMap rows = _treeWidget.rowMap;
        int w = rows ? rows.maxRowWidth : 0;
        int h = rows ? rows.totalHeight : 0;
        measuredContent(parentWidth, parentHeight, w, h);
    }

    // no background and focus frame: the rows show the focus
    override void onDraw(DrawBuf buf) {
        _needDraw = false; // as Widget.onDraw(): else the window redraws after every event
        if (visibility != Visibility.Visible)
            return;
        _treeWidget.updateRows();
        TreeRowMap rows = _treeWidget.rowMap;
        TreeAdapter adapter = _treeWidget.adapter;
        if (!rows || !adapter)
            return;
        Rect clip = buf.clipRect;
        if (!clip.intersect(_pos))
            return;
        ptrdiff_t first = rows.rowAtY(clip.top - _pos.top);
        if (first < 0)
            return;
        for (size_t r = first; r < rows.rowCount && rows.rowTop(r) < clip.bottom - _pos.top; r++) {
            TreeNode node = rows.node(r);
            Widget w = adapter.rowWidget(node, rows.depth(r), rowState(node));
            Rect rc = rowRect(r);
            w.measure(rc.width, rc.height);
            w.layout(rc);
            w.onDraw(buf);
        }
    }

    protected void setHoverNode(TreeNode node, ptrdiff_t row) {
        if (node is _hoverNode)
            return;
        _hoverNode = node;
        updateTooltip(row);
        invalidate();
    }

    /// the tooltip of the hovered row (its marks), at `row` (-1: looked up); again when its item changes
    void updateTooltip(ptrdiff_t row = -1) {
        dstring tip;
        TreeRowMap rows = _treeWidget.rowMap;
        if (_hoverNode && rows) {
            if (row < 0)
                row = rows.rowOf(_hoverNode);
            if (row >= 0)
                tip = _treeWidget.adapter.rowWidget(_hoverNode, rows.depth(row), 0).tooltipText;
        }
        tooltipText = tip;
    }

    override bool onMouseEvent(MouseEvent event) {
        TreeAdapter adapter = _treeWidget.adapter;
        TreeItems items = _treeWidget._tree;
        if (!adapter || !items)
            return false;
        // the rows as drawn: changes are applied when they are laid out. After a change of children they may show
        // destroyed items: no row gets input until then (as in item mode, #1337)
        TreeRowMap rows = _treeWidget.rowMap;
        ptrdiff_t row = _treeWidget.rowsController.rowsNeedRebuild ? -1 : rowAt(event.y);
        TreeNode node = row >= 0 ? rows.node(row) : null;
        TreeItem item = cast(TreeItem)node;
        switch (event.action) with (MouseAction) {
            case Move:
                setHoverNode(node, row);
                if (!event.hasModifiers && hasTooltip)
                    scheduleTooltip(200);
                return true;
            case Leave:
            case FocusOut:
            case Cancel:
                if (_hoverNode || _pressedNode)
                    invalidate();
                _hoverNode = null;
                _pressedNode = null;
                return true;
            case ButtonDown:
                if (event.button == MouseButton.Left) {
                    setFocus();
                    _pressedNode = node;
                    _pressedOnExpander = node && adapter.expanderAt(node, rows.depth(row), rowRect(row), event.x, event.y);
                    invalidate();
                    return true;
                }
                if (event.button == MouseButton.Right && item) {
                    MenuItem menu = _treeWidget.onTreeItemPopupMenu(items, item);
                    if (menu && window) {
                        PopupMenu popupMenu = new PopupMenu(menu);
                        PopupWidget popup = window.showPopup(popupMenu, this, PopupAlign.Point | PopupAlign.Right, event.x, event.y);
                        popup.flags = PopupFlags.CloseOnClickOutside;
                    }
                    return true;
                }
                return false;
            case ButtonUp:
                if (event.button != MouseButton.Left)
                    return false;
                TreeNode pressed = _pressedNode;
                _pressedNode = null;
                invalidate();
                if (!item || node !is pressed)
                    return true; // a click: down and up on the same row
                if (_pressedOnExpander) {
                    if (adapter.expanderAt(node, rows.depth(row), rowRect(row), event.x, event.y)) {
                        items.selectItem(item);
                        items.toggleExpand(item);
                    }
                    return true;
                }
                long ts = currentTimeMillis();
                bool doubleClick = node is _lastClickNode && ts - _lastClickTime < DOUBLE_CLICK_TIME_MS;
                _lastClickNode = node;
                _lastClickTime = ts;
                items.selectItem(item);
                if (doubleClick) {
                    if (item.hasChildren)
                        items.toggleExpand(item);
                    else
                        items.activateItem(item);
                }
                return true;
            default:
                return false; // the wheel scrolls the tree
        }
    }

    override bool onKeyEvent(KeyEvent event) {
        if (_treeWidget.onKey(this, event))
            return true;
        if (event.action == KeyAction.KeyDown && (event.keyCode == KeyCode.SPACE || event.keyCode == KeyCode.RETURN)) {
            TreeItems items = _treeWidget._tree;
            if (TreeItem item = items ? items.selectedItem : null) {
                if (item.hasChildren)
                    items.toggleExpand(item);
                else
                    items.activateItem(item);
            }
            return true;
        }
        return super.onKeyEvent(event);
    }
}

/// Abstract tree widget
class TreeWidgetBase :  ScrollWidget, OnTreeContentChangeListener, OnTreeStateChangeListener, OnTreeSelectionChangeListener, OnTreeExpandedStateListener, OnTreeItemChangeListener, OnTreeRowsChangeListener, OnTreeChildrenNeededListener, OnKeyHandler {

    protected TreeItems _tree;

    @property ref TreeItems items() { return _tree; }

    Signal!OnTreeSelectionChangeListener selectionChange;
    Signal!OnTreeExpandedStateListener expandedChange;
    /// allows to provide individual popup menu for items
    Listener!OnTreePopupMenuListener popupMenu;
    /// adds the children of a lazy item when it is first expanded (`TreeItem.lazyChildren`, #1356)
    Listener!OnTreeChildrenNeededListener childrenNeeded;

    protected bool _needUpdateWidgets;
    protected bool _needUpdateWidgetStates;

    // adapter mode (#1350)
    protected TreeAdapter _adapter; // change it only through the adapter property: the rows controller keeps it too
    protected TreeRowsController _rowsController; // the rows, null without an adapter (#1362)
    /// more pending updates than this: the rows are rebuilt instead
    enum MAX_PENDING_ROW_UPDATES = TreeRowsController.MAX_PENDING_ROW_UPDATES;

    /// the adapter that draws the rows (#1350), null (default) for a widget per item
    @property TreeAdapter adapter() { return _adapter; }
    /**
        Draw the rows with an adapter instead of a widget per item (#1350): for large trees; null for a widget per
        item again. The tree owns the adapter. In adapter mode `createItemWidget()` is not used and
        `findItemWidget()` returns null. Rows have the heights the adapter measures (#1353).
    */
    @property TreeWidgetBase adapter(TreeAdapter newAdapter) {
        if (newAdapter is _adapter)
            return this;
        TreeAdapter old = _adapter;
        _adapter = newAdapter;
        _itemToShow = null;
        if (newAdapter) {
            contentWidget = new TreeRowsWidget(this); // destroys the item widgets
            _rowsController = new TreeRowsController(() => _tree, newAdapter, &measureRow, &requestLayout);
            _needUpdateWidgets = false;
            _needUpdateWidgetStates = false;
        } else {
            contentWidget = new VerticalLayout("TREE_CONTENT");
            _rowsController = null;
            _needUpdateWidgets = true;
            _needUpdateWidgetStates = true;
        }
        if (old)
            destroy(old);
        requestLayout();
        return this;
    }

    /// the visible rows in adapter mode, null without an adapter; call `updateRows()` before using them
    @property TreeRowMap rowMap() { return _rowsController ? _rowsController.rowMap : null; }

    /// the rows of adapter mode and their updates (#1362), null without an adapter
    @property TreeRowsController rowsController() { return _rowsController; }

    /// the row size for TreeRowMap
    protected Point measureRow(TreeNode node, int depth) {
        return _adapter.rowSize(node, depth);
    }

    /// apply the changes since the last call to the rows (adapter mode)
    void updateRows() {
        if (_rowsController)
            _rowsController.updateRows();
    }

    protected bool _noCollapseForSingleTopLevelItem;
    @property bool noCollapseForSingleTopLevelItem() {
        return _noCollapseForSingleTopLevelItem;
    }
    @property TreeWidgetBase noCollapseForSingleTopLevelItem(bool flg) {
        _noCollapseForSingleTopLevelItem = flg;
        if (_tree)
            _tree.noCollapseForSingleTopLevelItem = flg;
        return this;
    }

    protected MenuItem onTreeItemPopupMenu(TreeItems source, TreeItem selectedItem) {
        if (popupMenu)
            return popupMenu(source, selectedItem);
        return null;
    }

    /// empty parameter list constructor - for usage by factory
    this() {
        this(null);
    }
    /// create with ID parameter
    this(string ID, ScrollBarMode hscrollbarMode = ScrollBarMode.Visible, ScrollBarMode vscrollbarMode = ScrollBarMode.Visible) {
        super(ID, hscrollbarMode, vscrollbarMode);
        contentWidget = new VerticalLayout("TREE_CONTENT");
        _tree = new TreeItems();
        _tree.contentListener = this;
        _tree.stateListener = this;
        _tree.selectionListener = this;
        _tree.expandListener = this;
        _tree.itemChangeListener = this;
        _tree.rowsChangeListener = this;
        _tree.childrenNeededListener = this;

        _needUpdateWidgets = true;
        _needUpdateWidgetStates = true;
        acceleratorMap.add( [
            new Action(TreeActions.Up, KeyCode.UP, 0),
            new Action(TreeActions.Down, KeyCode.DOWN, 0),
            new Action(TreeActions.ScrollLeft, KeyCode.LEFT, 0),
            new Action(TreeActions.ScrollRight, KeyCode.RIGHT, 0),
            //new Action(TreeActions.LineBegin, KeyCode.HOME, 0),
            //new Action(TreeActions.LineEnd, KeyCode.END, 0),
            new Action(TreeActions.PageUp, KeyCode.PAGEUP, 0),
            new Action(TreeActions.PageDown, KeyCode.PAGEDOWN, 0),
            //new Action(TreeActions.PageBegin, KeyCode.PAGEUP, KeyFlag.Control),
            //new Action(TreeActions.PageEnd, KeyCode.PAGEDOWN, KeyFlag.Control),
            new Action(TreeActions.ScrollTop, KeyCode.HOME, KeyFlag.Control),
            new Action(TreeActions.ScrollBottom, KeyCode.END, KeyFlag.Control),
            new Action(TreeActions.ScrollPageUp, KeyCode.PAGEUP, KeyFlag.Control),
            new Action(TreeActions.ScrollPageDown, KeyCode.PAGEDOWN, KeyFlag.Control),
            new Action(TreeActions.ScrollUp, KeyCode.UP, KeyFlag.Control),
            new Action(TreeActions.ScrollDown, KeyCode.DOWN, KeyFlag.Control),
            new Action(TreeActions.ScrollLeft, KeyCode.LEFT, KeyFlag.Control),
            new Action(TreeActions.ScrollRight, KeyCode.RIGHT, KeyFlag.Control),
        ]);
    }

    ~this() {
        if (inGCFinalizer()) return; // finalized by the GC: a leak, touch nothing (#975)
        _rowsController = null;
        if (_adapter) {
            destroy(_adapter);
            _adapter = null;
        }
        if (_tree) {
            destroy(_tree);
            _tree = null;
        }
    }

    /** Override to use custom tree item widgets. */
    protected Widget createItemWidget(TreeItem item) {
        TreeItemWidget res = new TreeItemWidget(item);
        res.keyEvent = this;
        res.popupMenuListener = &onTreeItemPopupMenu;
        return res;
    }

    /// returns item by id, null if not found
    TreeItem findItemById(string id) {
        return _tree.findItemById(id);
    }

    override bool onKey(Widget source, KeyEvent event) {
        if (event.action == KeyAction.KeyDown) {
            Action action = findKeyAction(event.keyCode, event.flags); // & (KeyFlag.Shift | KeyFlag.Alt | KeyFlag.Control)
            if (action !is null) {
                return handleAction(action);
            }
        }
        return false;
    }

    protected void addWidgets(TreeItem item) {
        if (item.level > 0)
            _contentWidget.addChild(createItemWidget(item));
        for (int i = 0; i < item.childCount; i++)
            addWidgets(item.child(i));
    }

    protected void updateWidgets() {
        if (_adapter) {
            _needUpdateWidgets = false; // no item widgets: the rows are updated from the notifications
            return;
        }
        // the focused row is destroyed with the others: the selected item's new row gets the focus (#1356: e.g. a
        // lazy item filled from the keyboard)
        Window w = window;
        Widget focused = w ? w.focusedWidget : null;
        bool rowFocused = focused && _contentWidget.isChild(focused);
        _contentWidget.removeAllChildren();
        addWidgets(_tree);
        _needUpdateWidgets = false;
        _needUpdateWidgetStates = true; // new rows are visible and not selected: set visibility, selection (#1334)
        if (rowFocused)
            if (TreeItem item = _tree.selectedItem)
                if (TreeItemWidget widget = findItemWidget(item)) // applies the row states
                    if (widget.visibility == Visibility.Visible)
                        widget.setFocus();
    }

    void clearAllItems() {
        _itemToShow = null;
        items.clear();
        updateWidgets();
        requestLayout();
    }

    protected void updateWidgetStates() {
        if (_adapter) {
            _needUpdateWidgetStates = false; // drawn with the states of the moment
            return;
        }
        for (int i = 0; i < _contentWidget.childCount; i++) {
            TreeItemWidget child = cast(TreeItemWidget)_contentWidget.child(i);
            if (child)
                child.updateWidget();
        }
        _needUpdateWidgetStates = false;
    }

    /// Set widget rectangle to specified value and layout widget contents. (Step 2 of two phase layout).
    override void layout(Rect rc) {
        if (visibility == Visibility.Gone) {
            return;
        }
        if (_needUpdateWidgets)
            updateWidgets();
        if (_needUpdateWidgetStates)
            updateWidgetStates();
        super.layout(rc);
        if (_itemToShow && !_needUpdateWidgets) {
            // selected or made visible while the rows waited to be recreated (#1337)
            TreeItem item = _itemToShow;
            _itemToShow = null;
            showItem(item, false);
        }
    }

    /// rows waiting to be recreated may show destroyed items (e.g. after items.clear() while the tree is hidden):
    /// recreate them before they get the theme change (#1334)
    override void onThemeChanged() {
        if (_needUpdateWidgets)
            updateWidgets();
        if (_rowsController) {
            _rowsController.onThemeChanged();
            requestLayout();
        }
        super.onThemeChanged();
    }

    override Point minimumVisibleContentSize() {
        return Point(100.pointsToPixels, 100.pointsToPixels);
    }

    /// calculate full content size in pixels
    override Point fullContentSize() {
        if (_needUpdateWidgets)
            updateWidgets();
        if (_needUpdateWidgetStates)
            updateWidgetStates();
        updateRows(); // adapter mode; the rows widget measures the content
        return super.fullContentSize();
        //_contentWidget.measure(SIZE_UNSPECIFIED, SIZE_UNSPECIFIED);
        //return Point(_contentWidget.measuredWidth,_contentWidget.measuredHeight);
    }

    /// Measure widget according to desired width and height constraints. (Step 1 of two phase layout).
    override void measure(int parentWidth, int parentHeight) {
        if (visibility == Visibility.Gone) {
            return;
        }
        if (_needUpdateWidgets)
            updateWidgets();
        if (_needUpdateWidgetStates)
            updateWidgetStates();
        super.measure(parentWidth, parentHeight);
    }

    /// listener
    override void onTreeContentChange(TreeItems source) {
        if (_rowsController) {
            // the removed items may be destroyed: no pending update or mouse row may refer to them
            _rowsController.onContentChange();
            if (auto rows = cast(TreeRowsWidget)_contentWidget)
                rows.resetMouseRows();
            requestLayout();
            return;
        }
        _needUpdateWidgets = true;
        requestLayout();
        //updateScrollBars();
    }

    protected bool _layoutAfterExpandedStates;

    override void onTreeStateChange(TreeItems source) {
        if (_layoutAfterExpandedStates && !source.expandedStatesChanging) {
            // the end of expandAll()/collapseAll(): rows and positions up to date when it returns, as after a toggle
            _layoutAfterExpandedStates = false;
            _needUpdateWidgetStates = true;
            layoutUnlessRowsRecreated();
            return;
        }
        _needUpdateWidgetStates = true;
        requestLayout();
        //updateScrollBars();
    }

    /// lays out at once after expanded state changes, so that rows and positions are up to date when they return;
    /// rows waiting to be recreated (e.g. a lazy item just filled, #1356) are recreated in the next layout instead:
    /// this runs from input handlers of the rows, which must not be destroyed while they run
    protected void layoutUnlessRowsRecreated() {
        if (_needUpdateWidgets)
            requestLayout();
        else
            layout(pos);
    }

    /// forwards to `childrenNeeded` (#1356)
    override void onTreeChildrenNeeded(TreeItems source, TreeItem item) {
        if (childrenNeeded.assigned)
            childrenNeeded(source, item);
    }

    /// adapter mode: the rows below an expanded or collapsed item are updated before they are used next (#1350)
    override void onTreeRowsChange(TreeItems source, TreeItem item) {
        if (_rowsController)
            _rowsController.onRowsChange(item);
    }

    /// a single item's text, icon or marks changed: update only its widget
    override void onTreeItemChange(TreeItems source, TreeItem item, bool sizeChanged) {
        if (_rowsController) {
            auto rows = cast(TreeRowsWidget)_contentWidget;
            if (rows && rows._hoverNode && TreeRowMap.nodeKey(rows._hoverNode) is cast(void*)item)
                rows.updateTooltip(); // the marks
            if (_rowsController.onItemChange(item)) {
                requestLayout();
                return;
            }
            invalidate();
            return;
        }
        if (_needUpdateWidgets)
            return; // widgets will be recreated anyway
        for (int i = 0; i < _contentWidget.childCount; i++) {
            TreeItemWidget w = cast(TreeItemWidget)_contentWidget.child(i);
            if (w && w.item is item) {
                if (w.updateFromItem() || sizeChanged)
                    requestLayout();
                else
                    w.invalidate();
                return;
            }
        }
    }

    override void onTreeExpandedStateChange(TreeItems source, TreeItem item) {
        if (expandedChange.assigned)
            expandedChange(source, item);
        if (source.expandedStatesChanging)
            _layoutAfterExpandedStates = true; // one of many items (expandAll/collapseAll): lay out once, after all (#1336)
        else
            layoutUnlessRowsRecreated();
        //requestLayout();
        //updateScrollBars();
    }

    /// the row of an item, with pending row states applied; null while the rows wait to be recreated after a content
    /// change (they are recreated in the next layout, not here: this runs from input handlers of the rows, #1337)
    TreeItemWidget findItemWidget(TreeItem item) {
        if (_needUpdateWidgets || _adapter)
            return null;
        if (_needUpdateWidgetStates)
            updateWidgetStates();
        for (int i = 0; i < _contentWidget.childCount; i++) {
            TreeItemWidget child = cast(TreeItemWidget) _contentWidget.child(i);
            if (child && child.item is item)
                return child;
        }
        return null;
    }

    override void onTreeItemSelected(TreeItems source, TreeItem selectedItem, bool activated) {
        showItem(selectedItem, true);
        if (selectionChange.assigned)
            selectionChange(source, selectedItem, activated);
    }

    void makeItemVisible(TreeItem item) {
        showItem(item, false);
    }

    protected TreeItem _itemToShow;

    /// scroll to the row of an item (and focus it); while the rows wait to be recreated, scroll to it after the next
    /// layout, without focusing it: the focus may be elsewhere by then (#1337: e.g. the selection restored right after
    /// a reload). A later request replaces a waiting one; no item (a cleared selection) drops it.
    protected void showItem(TreeItem item, bool focus) {
        if (_adapter) {
            // adapter mode (#1350): the rows widget has the focus; the scroll waits for a pending layout
            _itemToShow = null;
            if (!item)
                return;
            if (focus)
                _contentWidget.setFocus();
            if (needLayout) {
                _itemToShow = item;
                return;
            }
            scrollToRow(item);
            return;
        }
        if (!item || !_needUpdateWidgets)
            _itemToShow = null;
        if (!item)
            return;
        if (_needUpdateWidgets) {
            _itemToShow = item;
            requestLayout();
            return;
        }
        TreeItemWidget widget = findItemWidget(item);
        if (widget && widget.visibility == Visibility.Visible) {
            if (focus)
                widget.setFocus();
            makeWidgetVisible(widget, false, true);
        }
    }

    /// adapter mode: scroll to the row of an item, if it has one (#1350)
    protected void scrollToRow(TreeItem item) {
        updateRows();
        TreeRowMap rowMap = _rowsController.rowMap;
        ptrdiff_t r = rowMap.rowOf(item);
        if (r < 0)
            return;
        int top = rowMap.rowTop(r);
        makeRectVisible(Rect(0, top, rowMap.maxRowWidth, top + rowMap.height(r)), false, true);
    }

    void clearSelection() {
        _tree.selectItem(null);
    }

    void selectItem(TreeItem item, bool makeVisible = true) {
        if (!item) {
            clearSelection();
            return;
        }
        _tree.selectItem(item);
        if (makeVisible)
            makeItemVisible(item);
    }

    void selectItem(string itemId, bool makeVisible = true) {
        TreeItem item = findItemById(itemId);
        selectItem(item, makeVisible);
    }

    override protected bool handleAction(const Action a) {
        Log.d("tree.handleAction ", a.id);
        switch (a.id) with(TreeActions)
        {
            case ScrollLeft:
                if (_hscrollbar)
                    _hscrollbar.sendScrollEvent(ScrollAction.LineUp);
                break;
            case ScrollRight:
                if (_hscrollbar)
                    _hscrollbar.sendScrollEvent(ScrollAction.LineDown);
                break;
            case ScrollUp:
                if (_vscrollbar)
                    _vscrollbar.sendScrollEvent(ScrollAction.LineUp);
                break;
            case ScrollPageUp:
                if (_vscrollbar)
                    _vscrollbar.sendScrollEvent(ScrollAction.PageUp);
                break;
            case ScrollDown:
                if (_vscrollbar)
                    _vscrollbar.sendScrollEvent(ScrollAction.LineDown);
                break;
            case ScrollPageDown:
                if (_vscrollbar)
                    _vscrollbar.sendScrollEvent(ScrollAction.PageDown);
                break;
            case Up:
                _tree.selectPrevious();
                break;
            case Down:
                _tree.selectNext();
                break;
            case PageUp:
                // TODO: implement page up
                _tree.selectPrevious();
                break;
            case PageDown:
                // TODO: implement page down
                _tree.selectPrevious();
                break;
            default:
                return super.handleAction(a);
        }
        return true;
    }
}

/// Tree widget with items which can have icons and labels
class TreeWidget :  TreeWidgetBase {
    /// empty parameter list constructor - for usage by factory
    this() {
        this(null);
    }
    /// create with ID parameter
    this(string ID, ScrollBarMode hscrollbarMode = ScrollBarMode.Visible, ScrollBarMode vscrollbarMode = ScrollBarMode.Visible) {
        super(ID, hscrollbarMode, vscrollbarMode);
    }
}

/// invalidate() keeps the item widgets (#1334: every scroll step recreated all of them); changes that need new
/// widgets still get them
unittest {
    import dlangui.widgets.styles : useTestTheme;
    auto _ = useTestTheme();
    static class TestTree : TreeWidget {
        this() { super("test_tree"); }
        // TreeItemWidget needs fonts, which unittests don't have
        override protected Widget createItemWidget(TreeItem item) { return new Widget(item.id); }
        Widget[] itemWidgets() {
            Widget[] res;
            foreach (i; 0 .. _contentWidget.childCount)
                res ~= _contentWidget.child(i);
            return res;
        }
        void updateIfNeeded() {
            if (_needUpdateWidgets)
                updateWidgets();
        }
        @property bool needsUpdate() { return _needUpdateWidgets; }
        @property bool needsStateUpdate() { return _needUpdateWidgetStates; }
        void updateStates() { updateWidgetStates(); }
    }
    auto tree = new TestTree;
    scope(exit) destroy(tree);
    TreeItem a = tree.items.newChild("a", "A"d);
    a.newChild("a1", "A1"d);
    tree.items.newChild("b", "B"d);
    tree.updateIfNeeded();
    assert(tree.needsStateUpdate); // new rows get their visibility and selection
    tree.updateStates();
    Widget[] before = tree.itemWidgets;
    assert(before.length == 3);
    tree.invalidate();
    assert(!tree.needsUpdate);
    Widget[] after = tree.itemWidgets;
    assert(after.length == 3);
    foreach (i; 0 .. 3)
        assert(after[i] is before[i]);
    // the top level flag changes indentation and expanders: new widgets, but only when it changes
    tree.noCollapseForSingleTopLevelItem = true;
    assert(tree.needsUpdate);
    tree.updateIfNeeded();
    tree.noCollapseForSingleTopLevelItem = true;
    assert(!tree.needsUpdate);
    // expand() and collapse() called directly refresh the rows, when the state changes
    tree.updateStates();
    a.collapse();
    assert(tree.needsStateUpdate && !tree.needsUpdate);
    tree.updateStates();
    a.collapse();
    assert(!tree.needsStateUpdate);
    a.expand();
    assert(tree.needsStateUpdate);
    tree.updateStates();
    // rows recreated after a content change get their states (visibility under collapsed items, selection)
    tree.items.newChild("c", "C"d);
    assert(tree.needsUpdate);
    tree.updateStates();
    assert(!tree.needsStateUpdate);
    tree.updateIfNeeded();
    assert(tree.needsStateUpdate && tree.itemWidgets.length == 4);
    tree.updateStates();
    // a theme change while rows wait to be recreated (their items are destroyed) recreates them first
    tree.items.clear();
    assert(tree.needsUpdate && tree.itemWidgets.length == 4);
    tree.onThemeChanged();
    assert(!tree.needsUpdate && tree.itemWidgets.length == 0);
}

version (unittest) {
    // TreeItemWidget measures its text, and unittests have no FontManager.instance: one test font for every request
    // (in a struct, for the import: an imported!"dlangui.graphics.fonts" base class breaks the console test link;
    // package: the tree grid tests use it too)
    package struct TreeTestFonts {
        import dlangui.graphics.fonts : Font, FontManager, FontRef, FontList, FontFamily, FontFaceProps, Glyph;
        import dlangui.core.logger : inGCFinalizer;
        static class TestFont : Font {
            static int fontSize = 12;
            override @property int size() { return fontSize; }
            override @property int height() { return 14; }
            override @property int weight() { return 400; }
            override @property int baseline() { return 12; }
            override @property bool italic() { return false; }
            override @property string face() { return "Test"; }
            override @property FontFamily family() { return FontFamily.SansSerif; }
            override @property bool isNull() { return false; }
            override Glyph * getCharGlyph(dchar ch, bool withImage = true) { return null; }
            override void checkpoint() {}
            override void cleanup() {}
            override void clearGlyphCache() {}
        }
        static class TestFontManager : FontManager {
            FontList _fonts;
            ~this() {
                if (inGCFinalizer()) return;
                releaseFallbackFonts();
                _fonts.clear();
            }
            override ref FontRef getFont(int size, int weight, bool italic, FontFamily family, string face) {
                if (_fonts.length)
                    return _fonts.get(0);
                return _fonts.add(new TestFont);
            }
            override FontFaceProps[] getFaces() { return [FontFaceProps("Test", FontFamily.SansSerif)]; }
            override void checkpoint() {}
            override protected void forEachFontList(scope void delegate(ref FontList list) callback) { callback(_fonts); }
        }
    }

    // the arrow images are not in the drawable cache of unittests: an expander of a fixed size, so that expander hits
    // can be tested (package: the tree grid tests use it)
    package class TreeTestAdapter : TreeItemsAdapter {
        override protected TreeItemWidget bound(TreeNode node) {
            TreeItemWidget w = super.bound(node);
            if (w._expander)
                w._expander.minWidth(10).minHeight(10);
            return w;
        }
    }
}

/// TreeItemWidget.onThemeChanged() refreshes the label: the text of a resource id changes with the language without
/// a notification (#1334; before, any invalidate() recreated the widgets)
unittest {
    import dlangui.widgets.styles : useTestTheme;
    import dlangui.graphics.fonts : FontManager;
    if (FontManager.instance !is null)
        return; // the test needs its own font manager
    FontManager.instance = new TreeTestFonts.TestFontManager;
    scope(exit) FontManager.instance = null;
    auto _ = useTestTheme();
    auto items = new TreeItems;
    scope(exit) destroy(items);
    TreeItem a = items.newChild("a", "A"d);
    auto w = new TreeItemWidget(a);
    scope(exit) destroy(w);
    assert(w._label.text == "A"d);
    a._text = UIString.fromRaw("A, renamed"d); // as a new language changes the text of a resource id
    w.onThemeChanged();
    assert(w._label.text == "A, renamed"d);
    // the indentation follows the font size after a theme or DPI change
    TreeItem a1 = a.newChild("a1", "A1"d);
    auto w1 = new TreeItemWidget(a1);
    scope(exit) destroy(w1);
    static if (BACKEND_GUI)
        assert(w1._tabWidth == 9); // level 1 below the top: 3/4 of 12
    else
        assert(w1._tabWidth == CONSOLE_TREE_LEVEL_INDENT); // whole cells: 3/4 of a one-cell font would be 0 (#1335)
    TreeTestFonts.TestFont.fontSize = 24;
    scope(exit) TreeTestFonts.TestFont.fontSize = 12;
    w1.onThemeChanged();
    static if (BACKEND_GUI)
        assert(w1._tabWidth == 18);
    else
        assert(w1._tabWidth == CONSOLE_TREE_LEVEL_INDENT); // cells don't change with the font
    // deeper levels: one more step each
    auto w3 = new TreeItemWidget(a1.newChild("a11", "A11"d));
    scope(exit) destroy(w3);
    static if (BACKEND_GUI)
        assert(w3._tabWidth == 36); // 2 levels below the top: 2 * 3/4 of 24
    else
        assert(w3._tabWidth == 2 * CONSOLE_TREE_LEVEL_INDENT);
    // a row gets its state when created, before it has a window: under a collapsed item it is hidden at once
    a.collapse();
    auto w2 = new TreeItemWidget(a.newChild("a2", "A2"d));
    scope(exit) destroy(w2);
    assert(w2.visibility == Visibility.Gone);
    assert(w.visibility == Visibility.Visible); // a top level row
    // the expander follows the item: the arrow down only for an expanded item with children, hidden without children
    a.expand();
    w.updateWidget();
    assert(w._expander.drawableId == "arrow_right_down_black" && w._expander.visibility == Visibility.Visible);
    a.removeChild("a1");
    a.removeChild("a2");
    w.updateWidget();
    assert(w._expander.drawableId == "arrow_right_hollow" && w._expander.visibility == Visibility.Invisible);

    // rows waiting to be recreated after a content change (#1337)
    static class RowsTree : TreeWidget {
        this() { super("rows_tree"); }
        void updateIfNeeded() {
            if (_needUpdateWidgets)
                updateWidgets();
        }
        TreeItemWidget row(int i) { return cast(TreeItemWidget)_contentWidget.child(i); }
    }
    auto tree = new RowsTree;
    scope(exit) destroy(tree);
    TreeItem x = tree.items.newChild("x", "X"d);
    TreeItem y = tree.items.newChild("y", "Y"d);
    y.newChild("y1", "Y1"d);
    tree.updateIfNeeded();
    TreeItemWidget yRow = tree.row(1);
    assert(yRow.item is y && yRow._expander !is null);
    int menuRequests;
    yRow.popupMenuListener = delegate(TreeItems source, TreeItem item) { menuRequests++; return cast(MenuItem)null; };
    // the row of a removed item (no root) may still get input before the rows are recreated: nothing happens
    assert(tree.items.removeChild("y") is y && y.root is null);
    yRow.click(yRow);
    yRow.click(yRow); // a double click would toggle the item
    yRow._expander.click(yRow._expander);
    yRow.onMouseEvent(new MouseEvent(MouseAction.ButtonDown, MouseButton.Right, 0, 1, 1));
    assert(menuRequests == 0 && tree.items.selectedItem is null && y.expanded);
    int activations;
    tree.items.selectionListener = delegate(TreeItems source, TreeItem item, bool activated) {
        if (activated)
            activations++;
    };
    TreeItemWidget xRow = tree.row(0);
    assert(tree.items.removeChild("x") is x && x.root is null);
    xRow.click(xRow);
    xRow.click(xRow); // a double click would activate the leaf
    assert(activations == 0);
    tree.items.selectionListener = tree; // the tree's own listener again
    // while the rows wait to be recreated there is no row: a click on an old row doesn't recreate the rows inside
    // its own handler, and the selected item is shown (focused, scrolled to) after the next layout
    TreeItem wi = tree.items.newChild("w", "W"d);
    tree.updateIfNeeded();
    TreeItemWidget wRow = tree.row(0);
    assert(wRow.item is wi);
    TreeItem z = tree.items.newChild("z", "Z"d); // rows wait to be recreated
    assert(tree.findItemWidget(wi) is null && tree.findItemWidget(z) is null);
    wRow.click(wRow);
    assert(tree.items.selectedItem is wi && tree.row(0) is wRow);
    assert(tree._itemToShow is wi);
    tree.makeItemVisible(z); // a later request replaces it
    assert(tree._itemToShow is z);
    tree.clearSelection(); // no selection: nothing to show
    assert(tree._itemToShow is null);
    tree.selectItem(z);
    assert(tree._itemToShow is z);
    tree.layout(Rect(0, 0, 200, 200)); // recreates the rows, then shows the item
    assert(tree._itemToShow is null);
    tree.updateIfNeeded();
    TreeItemWidget zRow = tree.findItemWidget(z);
    assert(zRow !is null && zRow.item is z && zRow.visibility == Visibility.Visible);
    // a request that waits is replaced by one made after the rows were recreated (e.g. by measure())
    tree.items.newChild("v", "V"d);
    tree.makeItemVisible(z);
    assert(tree._itemToShow is z);
    tree.updateIfNeeded();
    tree.makeItemVisible(wi);
    assert(tree._itemToShow is null);
    // removing items: the selection moves only when it is removed (also below the removed item), after the content
    // change, so it is shown in the recreated rows
    TreeItem p = tree.items.newChild("p", "P"d);
    TreeItem p1 = p.newChild("p1", "P1"d);
    tree.items.newChild("q", "Q"d);
    tree.updateIfNeeded();
    tree.selectItem(p1);
    tree.items.removeChild("q"); // not selected: the selection stays
    assert(tree.items.selectedItem is p1);
    tree.updateIfNeeded();
    TreeItem before = tree.items.child(tree.items.childIndex(p) - 1);
    tree.items.removeChild("p"); // the selection was below it: the item before it gets it
    assert(tree.items.selectedItem is before && tree._itemToShow is before);
    TreeItem c = tree.items.newChild("c", "C"d);
    TreeItem c11 = c.newChild("c1", "C1"d).newChild("c11", "C11"d);
    tree.updateIfNeeded();
    tree.selectItem(c11);
    c.clear(); // the selection was below it: cleared
    assert(tree.items.selectedItem is null);
    // findItemWidget() applies pending row states: a row hidden by a collapse is not visible
    TreeItem f = tree.items.newChild("f", "F"d);
    TreeItem f1 = f.newChild("f1", "F1"d);
    tree.updateIfNeeded();
    assert(tree.findItemWidget(f1).visibility == Visibility.Visible);
    f.collapse();
    assert(tree.findItemWidget(f1).visibility == Visibility.Gone);
    // removeChild() and clear() of an item removed from its tree (no root)
    assert(tree.items.removeChild("f") is f && f.root is null);
    f.newChild("f2", "F2"d);
    assert(f.removeChild("f2") !is null);
    f.clear();
    assert(f.childCount == 0);
    assert(f.selectedItem is null && f.defaultItem is null && !f.isSelected);
    auto fRow = new TreeItemWidget(f); // e.g. a custom row for an item about to be added
    scope(exit) destroy(fRow);
    assert(fRow._tabWidth == 0);
    // clearAllItems() drops a request that waits
    tree.items.newChild("u", "U"d);
    tree.makeItemVisible(z);
    assert(tree._itemToShow is z);
    tree.clearAllItems();
    assert(tree._itemToShow is null);

    // TreeItemWidget.bind(): a row widget bound to items in turn is the same as one constructed for each (#1347)
    auto bt = new TreeItems;
    scope(exit) destroy(bt);
    bt.noCollapseForSingleTopLevelItem = true;
    bt.markDefs = [TreeItemMark(1, "emblem-modified", OverlayCorner.BottomRight, 0, "modified"d, '*')];
    TreeItem s = bt.newChild("s", "S"d); // the single top-level item: no expander
    TreeItem s1 = s.newChild("s1", "S1"d);
    TreeItem s11 = s1.newChild("s11", "S11"d);
    TreeItem s2 = s.newChild("s2", "S2, marked"d);
    s2.marks = 1;
    TreeItem s3 = s.newChild("s3", "S3"d);
    s3.iconRes = "folder";
    // measure: false for rows with an icon (measuring loads its drawable, and unittests have no drawable cache)
    void checkBound(TreeItemWidget bound, TreeItem item, bool measure = true) {
        auto fresh = new TreeItemWidget(item);
        scope(exit) destroy(fresh);
        assert(bound.item is item && bound.id == fresh.id);
        assert(bound.childCount == fresh.childCount);
        foreach (i; 0 .. bound.childCount)
            assert(bound.child(i).id == fresh.child(i).id);
        assert(bound._body.childCount == fresh._body.childCount);
        foreach (i; 0 .. bound._body.childCount)
            assert(bound._body.child(i).id == fresh._body.child(i).id);
        assert(bound._tabWidth == fresh._tabWidth && bound._tab.minWidth == fresh._tab.minWidth);
        assert((bound._expander is null) == (fresh._expander is null));
        if (bound._expander)
            assert(bound._expander.drawableId == fresh._expander.drawableId
                && bound._expander.visibility == fresh._expander.visibility);
        assert((bound._icon is null) == (fresh._icon is null));
        if (bound._icon)
            assert(bound._icon.drawableId == fresh._icon.drawableId);
        assert(bound._label.text == fresh._label.text);
        assert(bound.tooltipText == fresh.tooltipText && bound._label.tooltipText == fresh._label.tooltipText);
        assert(bound.visibility == fresh.visibility);
        assert((bound.state & (State.Selected | State.Default)) == (fresh.state & (State.Selected | State.Default)));
        if (measure) {
            bound.measure(SIZE_UNSPECIFIED, SIZE_UNSPECIFIED);
            fresh.measure(SIZE_UNSPECIFIED, SIZE_UNSPECIFIED);
            assert(bound.measuredWidth == fresh.measuredWidth && bound.measuredHeight == fresh.measuredHeight);
        }
    }
    auto bw = new TreeItemWidget(s);
    scope(exit) destroy(bw);
    assert(bw._expander is null);
    bt.selectItem(s1);
    foreach (item; [s1, s11, s2, s]) { // expander added, leaf (hidden arrow), marks, expander removed
        bw.bind(item);
        checkBound(bw, item);
    }
    assert(bw._expander is null && bw._label.tooltipText is null);
    bw.bind(s2);
    assert(bw._expander !is null && bw._label.tooltipText == "modified"d);
    s1.collapse(); // hollow arrow; s11 hidden
    bt.setDefaultItem(s11);
    foreach (item; [s1, s11, s3, s2]) { // an icon added and removed again
        bw.bind(item);
        checkBound(bw, item, item !is s3);
    }
    assert(bw.visibility == Visibility.Visible && bw._icon is null);
    bw.bind(s11);
    assert(bw.visibility == Visibility.Gone && (bw.state & State.Default));
    s1.expand();
    // a click on another item is not the second click of a double click
    bw.bind(s2);
    bw.click(bw);
    bw.bind(s1);
    bw.click(bw); // a double click would collapse it
    assert(s1.expanded && bt.selectedItem is s1);

    // TreeItemsAdapter: one widget for all rows, with the state from the tree
    static class TestAdapter : TreeItemsAdapter {
        int created;
        int topPadding; // of the row widgets it creates
        override protected TreeItemWidget createRowWidget(TreeItem item) {
            created++;
            auto w = new TreeItemWidget(item);
            if (topPadding)
                w.padding(Rect(0, topPadding, 0, 0));
            return w;
        }
    }
    auto adapter = new TestAdapter;
    scope(exit) destroy(adapter);
    assert(adapter.uniformRowHeight);
    Widget rw = adapter.rowWidget(s2, 1, State.Selected | State.Hovered | State.Checked);
    assert(adapter.created == 1 && rw.id == "s2" && (cast(TreeItemWidget)rw).item is s2);
    assert((rw.state & TreeItemsAdapter.ROW_STATES) == (State.Selected | State.Hovered));
    assert(!(rw.state & State.Checked)); // not a row state
    assert(rw.enabled); // other flags stay
    assert(adapter.rowWidget(s1, 1, State.Focused) is rw && adapter.created == 1);
    assert((rw.state & TreeItemsAdapter.ROW_STATES) == State.Focused && rw.id == "s1"); // not the item's selection
    // the default state comes from the item
    assert(adapter.rowWidget(s11, 2, State.Hovered) is rw && (rw.state & State.Default));
    assert(!(adapter.rowWidget(s2, 1, State.Hovered).state & State.Default));
    // a row is measured as shown, also for an item that TreeItem.isVisible() doesn't count as visible (yet)
    s1.collapse();
    Point gs = adapter.rowSize(s11, 2);
    assert(gs.x > 0 && gs.y > 0 && rw.visibility == Visibility.Visible);
    s1.expand();
    // measured without the states of the row drawn last; selected from the item
    adapter.rowWidget(s2, 1, State.Selected | State.Focused | State.Hovered | State.Pressed);
    adapter.rowSize(s2, 1);
    assert(!(rw.state & TreeItemsAdapter.ROW_STATES));
    adapter.rowWidget(s2, 1, State.Focused);
    adapter.rowSize(s1, 1);
    assert((rw.state & TreeItemsAdapter.ROW_STATES) == State.Selected);
    foreach (item; [s, s1, s11, s2]) {
        auto fresh = new TreeItemWidget(item);
        scope(exit) destroy(fresh);
        fresh.measure(SIZE_UNSPECIFIED, SIZE_UNSPECIFIED);
        assert(adapter.rowSize(item, item.level - 1) == Point(fresh.measuredWidth, fresh.measuredHeight));
    }
    // the uniform height is the first measured one, measured again after a theme change
    int h = adapter.rowSize(s1, 1).y;
    rw.padding(Rect(0, 10, 0, 0));
    assert(adapter.rowSize(s2, 1).y == h);
    assert(rw.measuredHeight == h + 10); // measured: the width is needed
    adapter.topPadding = 10;
    adapter.onThemeChanged(); // the row widget is created again
    rw = adapter.rowWidget(s2, 1, 0);
    assert(adapter.created == 2);
    assert(adapter.rowSize(s2, 1).y == h + 10);
    rw.padding(Rect(0, 20, 0, 0));
    assert(adapter.rowSize(s2, 1).y == h + 10);
    adapter.uniformRowHeight = false; // each row measured
    assert(!adapter.uniformRowHeight && adapter.rowSize(s2, 1).y == h + 20);
    rw.padding(Rect(0, 30, 0, 0));
    assert(adapter.rowSize(s2, 1).y == h + 30);
    adapter.uniformRowHeight = true; // the height measured again
    assert(adapter.rowSize(s2, 1).y == h + 30);
    rw.padding(Rect(0, 20, 0, 0));
    assert(adapter.rowSize(s2, 1).y == h + 30);
    // the item drawn last was destroyed (TreeItem.clear()): a theme change doesn't touch it
    auto other = new TreeItems;
    scope(exit) destroy(other);
    adapter.rowWidget(other.newChild("g", "G"d), 0, 0);
    other.clear();
    adapter.onThemeChanged();
    assert(adapter.rowWidget(s2, 1, 0).id == "s2" && adapter.created == 3);
}

/// adapter mode (#1350): the rows come from a TreeRowMap updated from the notifications, the adapter draws the rows
/// on screen, and the tree handles the input of all rows
unittest {
    import dlangui.widgets.styles : useTestTheme;
    import dlangui.graphics.fonts : FontManager;
    import dlangui.graphics.drawbuf : ColorDrawBuf;
    if (FontManager.instance !is null)
        return; // the test needs its own font manager
    FontManager.instance = new TreeTestFonts.TestFontManager;
    scope(exit) FontManager.instance = null;
    auto _ = useTestTheme();

    // records the rows drawn and measured
    static class RecordingAdapter : TreeTestAdapter { // an expander of a fixed size
        string[] drawn;
        uint[] drawnStates;
        string[] measured;
        string tallId; // a row higher than the others
        int themeChanges;
        override void onThemeChanged() {
            themeChanges++;
            super.onThemeChanged();
        }
        override Widget rowWidget(TreeNode node, int depth, uint state) {
            drawn ~= (cast(TreeItem)node).id;
            drawnStates ~= state;
            return super.rowWidget(node, depth, state);
        }
        override Point rowSize(TreeNode node, int depth) {
            measured ~= (cast(TreeItem)node).id;
            Point sz = super.rowSize(node, depth);
            if ((cast(TreeItem)node).id == tallId)
                sz.y += 7;
            return sz;
        }
    }
    static class TestTree : TreeWidget {
        this() { super("adapter_tree", ScrollBarMode.Invisible, ScrollBarMode.Invisible); } // scrollbars load images
        @property TreeRowsWidget rows() { return cast(TreeRowsWidget)_contentWidget; }
        void layoutRows() { layoutContent(); }
        string[] rowIds() {
            updateRows();
            string[] res;
            foreach (i; 0 .. rowMap.rowCount)
                res ~= (cast(TreeItem)rowMap.node(i)).id;
            return res;
        }
    }
    auto tree = new TestTree;
    scope(exit) destroy(tree);
    TreeItem a = tree.items.newChild("a", "A"d);
    TreeItem a1 = a.newChild("a1", "A1"d);
    TreeItem a2 = a.newChild("a2", "A2"d);
    a2.newChild("a21", "A21"d);
    TreeItem b = tree.items.newChild("b", "B"d);
    TreeItem c = tree.items.newChild("c", "C"d);
    foreach (i; 1 .. 4)
        c.newChild("c" ~ cast(char)('0' + i), "C"d);
    assert(tree.adapter is null && tree.rowMap is null);
    auto adapter = new RecordingAdapter;
    tree.adapter = adapter;
    assert(tree.adapter is adapter && tree.rows !is null && tree.findItemWidget(a) is null);
    assert(adapter.measured.length == 0); // measured when used
    string[] all = ["a", "a1", "a2", "a21", "b", "c", "c1", "c2", "c3"];
    assert(tree.rowIds == all && adapter.measured == all); // each row measured once
    int h = tree.rowMap.height(0);
    assert(h > 0 && adapter.rowSize(b, 0).y == h && tree.rowMap.totalHeight == 9 * h); // uniform
    adapter.measured = null;

    // the content: the widest row x the rows; laid out for 4 rows
    tree.rows.measure(SIZE_UNSPECIFIED, SIZE_UNSPECIFIED);
    assert(tree.rows.measuredWidth == tree.rowMap.maxRowWidth && tree.rows.measuredHeight == 9 * h);
    tree.layout(Rect(0, 0, 300, 4 * h));
    tree.layoutRows();
    Rect rp = tree.rows.pos;
    assert(rp.top == tree.clientRect.top && rp.height == 9 * h);
    assert(tree.rows.rowRect(2) == Rect(rp.left, rp.top + 2 * h, rp.right, rp.top + 3 * h));
    assert(tree.rows.rowAt(rp.top + 2 * h) == 2 && tree.rows.rowAt(rp.top + 2 * h - 1) == 1);
    assert(tree.rows.rowAt(rp.top - 1) == -1 && tree.rows.rowAt(rp.top + 9 * h) == -1);

    // only the rows that cross the clip rectangle are drawn, with the tree's states
    auto buf = new ColorDrawBuf(300, 10 * h);
    scope(exit) destroy(buf);
    void draw(int top, int bottom) {
        adapter.drawn = null;
        adapter.drawnStates = null;
        buf.clipRect = Rect(0, top, 300, bottom);
        tree.rows.onDraw(buf);
    }
    draw(rp.top + h + 1, rp.top + 3 * h - 1);
    assert(adapter.drawn == ["a1", "a2"]);
    assert(!tree.rows.needDraw); // else the window redraws after every event
    tree.selectItem(a2, false);
    draw(rp.top, rp.top + 4 * h);
    assert(adapter.drawn == ["a", "a1", "a2", "a21"]);
    assert(adapter.measured == ["a2"]); // measured with the selected style
    adapter.measured = null;
    assert(adapter.drawnStates == [0, 0, State.Selected, 0]); // not focused
    tree.rows.setState(State.Focused);
    tree.rows.onMouseEvent(new MouseEvent(MouseAction.Move, MouseButton.None, 0, 5, cast(short)(rp.top + h + 2)));
    draw(rp.top, rp.top + 4 * h);
    assert(adapter.drawnStates == [0, State.Hovered, State.Selected | State.Focused, 0]);
    tree.rows.onMouseEvent(new MouseEvent(MouseAction.Leave, MouseButton.None, 0, 5, 5));
    tree.rows.resetState(State.Focused);
    assert(tree.rows.rowState(a1) == 0);

    // expanded and collapsed: updated before the next use; only new rows are measured
    a.collapse();
    assert(tree.rowIds == ["a", "b", "c", "c1", "c2", "c3"] && adapter.measured.length == 0);
    a.expand();
    assert(tree.rowIds == all && adapter.measured == ["a1", "a2", "a21"]);
    adapter.measured = null;
    tree.items.toggleExpand(c);
    assert(tree.rowIds == ["a", "a1", "a2", "a21", "b", "c"]);
    a.collapseAll(); // a and a2
    assert(tree.rowIds == ["a", "b", "c"]);
    a.expandAll();
    c.expandAll();
    assert(tree.rowIds == all);
    assert(adapter.measured == ["a1", "a2", "a21", "c1", "c2", "c3"]); // once each: a batch
    adapter.measured = null;
    // children added and removed: a rebuild that keeps the sizes; a pending collapse is in the rebuild
    a.collapse();
    TreeItem b1 = b.newChild("b1", "B1"d);
    assert(tree._rowsController._pendingRowUpdates.length == 0);
    assert(tree.rowIds == ["a", "b", "b1", "c", "c1", "c2", "c3"] && adapter.measured == ["b1"]);
    adapter.measured = null;
    a.expand();
    a2.collapse(); // a child is expanded: not a row
    c.removeChild("c2");
    assert(tree.rowIds == ["a", "a1", "a2", "b", "b1", "c", "c1", "c3"] && adapter.measured == ["a1", "a2"]);
    adapter.measured = null;
    // clear(): the items are destroyed before the rows are rebuilt, and nothing refers to them after it
    tree.rows.onMouseEvent(new MouseEvent(MouseAction.Move, MouseButton.None, 0, 5, cast(short)(rp.top + h + 2)));
    assert(tree.rows._hoverNode is cast(TreeNode)a1);
    a.collapse();
    assert(tree._rowsController._pendingRowUpdates.length == 1);
    a.clear();
    assert(tree.rows._hoverNode is null && tree._rowsController._pendingRowUpdates.length == 0);
    assert(tree.rowIds == ["a", "b", "b1", "c", "c1", "c3"] && adapter.measured.length == 0);
    // the rows that got or lost the selected or default style are measured again, also after a rebuild
    TreeItem oldC1 = c.child(0), oldC3 = c.child(1);
    tree.selectItem(b1, false);
    tree.items.setDefaultItem(oldC1);
    assert(tree.rowIds.length == 6 && adapter.measured == ["b1", "c1"]);
    adapter.measured = null;
    tree.selectItem(oldC3, false);
    c.newChild("c4", "C4"d);
    assert(tree.rowIds.length == 7 && adapter.measured == ["c4", "b1", "c3"]);
    adapter.measured = null;
    tree.items.setDefaultItem(null);
    c.removeChild("c4");
    assert(tree.rowIds.length == 6 && adapter.measured == ["c1"]);
    adapter.measured = null;
    // many expand/collapse changes before the rows are used: a rebuild, not a growing list
    foreach (i; 0 .. TreeWidgetBase.MAX_PENDING_ROW_UPDATES + 10) {
        if (b.expanded)
            b.collapse();
        else
            b.expand();
    }
    assert(tree._rowsController._rowsNeedRebuild && tree._rowsController._pendingRowUpdates.length == 0);
    assert(tree.rowIds == ["a", "b", "b1", "c", "c1", "c3"] && adapter.measured.length == 0);
    // rows of different heights (#1353): a taller row moves the rows below it
    adapter.tallId = "b1";
    tree.layout(Rect(0, 0, 300, 3 * h));
    tree.layout(Rect(0, 0, 300, 3 * h));
    assert(!tree.needLayout);
    int oldMaxWidth = tree.rowMap.maxRowWidth;
    b1.text = "b1"d; // measured again
    assert(adapter.measured == ["b1"] && tree.rowMap.height(2) == h + 7 && tree.rowMap.totalHeight == 6 * h + 7);
    assert(tree.rowMap.maxRowWidth == oldMaxWidth && tree.needLayout); // the content height changed
    adapter.measured = null;
    tree.layout(Rect(0, 0, 300, 3 * h));
    tree.layoutRows();
    rp = tree.rows.pos;
    assert(rp.height == 6 * h + 7);
    assert(tree.rows.rowRect(2) == Rect(rp.left, rp.top + 2 * h, rp.right, rp.top + 3 * h + 7));
    assert(tree.rows.rowRect(3) == Rect(rp.left, rp.top + 3 * h + 7, rp.right, rp.top + 4 * h + 7));
    assert(tree.rows.rowAt(rp.top + 3 * h + 6) == 2 && tree.rows.rowAt(rp.top + 3 * h + 7) == 3);
    assert(tree.rows.rowAt(rp.top + 6 * h + 7) == -1);
    draw(rp.top + 3 * h + 6, rp.top + 3 * h + 8);
    assert(adapter.drawn == ["b1", "c"]);
    draw(rp.top + 4 * h + 7, rp.top + 5 * h + 7);
    assert(adapter.drawn == ["c1"]);
    // scrolled to a row below the taller one
    tree.makeItemVisible(a); // scrolled to the end by the selections above
    tree.layout(Rect(0, 0, 300, 3 * h));
    tree.layout(Rect(0, 0, 300, 3 * h));
    assert(!tree.needLayout && tree.scrollPos.y == 0);
    tree.makeItemVisible(b1); // its bottom
    assert(tree._itemToShow is null && tree.scrollPos.y == 3 * h + 7 - tree.clientRect.height);
    tree.layout(Rect(0, 0, 300, 3 * h));
    tree.makeItemVisible(tree.items.findItemById("c3"));
    assert(tree._itemToShow is null && tree.scrollPos.y == 6 * h + 7 - tree.clientRect.height);
    tree.layout(Rect(0, 0, 300, 3 * h));
    tree.makeItemVisible(b1); // partly above: its top
    assert(tree.scrollPos.y == 2 * h);
    tree.layout(Rect(0, 0, 300, 3 * h));
    tree.makeItemVisible(a);
    tree.layout(Rect(0, 0, 300, 3 * h));
    assert(tree.scrollPos.y == 0);
    // the selected row measured again without a pending layout (from drawing or scrolling): a layout if it changed
    TreeItem c1x = tree.items.findItemById("c1");
    tree.layout(Rect(0, 0, 300, 3 * h));
    assert(!tree.needLayout);
    adapter.tallId = "c1";
    TreeItem oldSelected = tree.items._selectedItem;
    tree.items._selectedItem = c1x; // no notification
    tree.updateRows();
    assert(tree.rowMap.height(tree.rowMap.rowOf(c1x)) == h + 7 && tree.needLayout);
    tree.items._selectedItem = oldSelected;
    // a theme change with a taller first row: all rows measured again, the rows below it moved
    adapter.tallId = "a";
    tree.onThemeChanged();
    assert(tree.rowIds.length == 6 && tree.rowMap.height(0) == h + 7 && tree.rowMap.totalHeight == 6 * h + 7);
    tree.layout(Rect(0, 0, 300, 3 * h));
    tree.layoutRows();
    rp = tree.rows.pos;
    assert(tree.rows.rowRect(1) == Rect(rp.left, rp.top + h + 7, rp.right, rp.top + 2 * h + 7));
    adapter.tallId = null;
    tree.onThemeChanged();
    assert(tree.rowIds.length == 6 && tree.rowMap.totalHeight == 6 * h);
    adapter.measured = null;
    // a text change: the row measured again, and the widest row (a layout for the content width)
    tree.layout(Rect(0, 0, 300, 3 * h));
    tree.layout(Rect(0, 0, 300, 3 * h));
    assert(!tree.needLayout);
    int maxw = tree.rowMap.maxRowWidth;
    b1.text = "B1, a longer text than the others"d;
    assert(adapter.measured == ["b1"] && tree.rowMap.maxRowWidth > maxw && tree.needLayout);
    adapter.measured = null;
    // a theme change, other marks: all rows measured again
    assert(adapter._rowWidget !is null);
    tree.onThemeChanged();
    assert(adapter._rowWidget is null); // the adapter got it: created again with the new theme
    assert(tree.rowIds.length == 6 && adapter.measured.length == 6);
    adapter.measured = null;
    TreeItemMark[] defs = [TreeItemMark(1, "emblem-modified", OverlayCorner.BottomRight, 0, "modified"d)];
    int themeChanges = adapter.themeChanges;
    tree.items.markDefs = defs;
    assert(tree.rowIds.length == 6 && adapter.measured.length == 6);
    assert(adapter.themeChanges == themeChanges + 1); // the adapter dropped its measured height
    adapter.measured = null;
    defs[0].consoleChar = '*'; // changed in place and set again
    tree.items.markDefs = defs;
    assert(tree.rowIds.length == 6 && adapter.measured.length == 6);
    adapter.measured = null;
    // the adapter measures heights another way: all rows measured again
    adapter.uniformRowHeight = false;
    assert(tree.rowIds.length == 6 && adapter.measured.length == 6);
    adapter.measured = null;
    adapter.uniformRowHeight = true;
    assert(tree.rowIds.length == 6 && adapter.measured.length == 6);
    adapter.measured = null;
    // the top-level flag: all rows measured when it changes the indentation (a single top-level item)
    tree.noCollapseForSingleTopLevelItem = true; // three top-level items: no change
    assert(tree.rowIds.length == 6 && adapter.measured.length == 0);
    tree.items.removeChild("b");
    tree.items.removeChild("c");
    assert(tree.rowIds == ["a"] && adapter.measured == ["a"]);
    adapter.measured = null;
    tree.noCollapseForSingleTopLevelItem = false; // the indentation again
    assert(tree.rowIds == ["a"] && adapter.measured == ["a"]);
    adapter.measured = null;
    b = tree.items.newChild("b", "B"d);
    b1 = b.newChild("b1", "B1"d);
    c = tree.items.newChild("c", "C"d);
    TreeItem c1 = c.newChild("c1", "C1"d);
    assert(tree.rowIds == ["a", "b", "b1", "c", "c1"] && adapter.measured == ["b", "b1", "c", "c1"]);
    adapter.measured = null;

    // mouse: a click selects (down and up on the same row), a double click toggles a folder or activates a leaf
    tree.layout(Rect(0, 0, 300, 4 * h));
    tree.layoutRows();
    rp = tree.rows.pos;
    short rowY(size_t r) { return cast(short)(rp.top + r * h + h / 2); }
    void mouse(MouseAction action, MouseButton button, short x, short y) {
        tree.rows.onMouseEvent(new MouseEvent(action, button, 0, x, y));
    }
    void click(short x, short y) {
        mouse(MouseAction.ButtonDown, MouseButton.Left, x, y);
        mouse(MouseAction.ButtonUp, MouseButton.Left, x, y);
    }
    int activations;
    TreeItem activated;
    tree.selectionChange = delegate(TreeItems source, TreeItem item, bool act) {
        if (act) {
            activations++;
            activated = item;
        }
    };
    short tx = cast(short)(rp.right - 5); // on the text side of the rows
    tree.clearSelection();
    mouse(MouseAction.ButtonDown, MouseButton.Left, tx, rowY(1));
    assert(tree.items.selectedItem is null); // a press doesn't select
    assert(tree.rows.rowState(b) == State.Pressed);
    mouse(MouseAction.ButtonUp, MouseButton.Left, tx, rowY(2)); // released on another row: no click
    assert(tree.items.selectedItem is null && tree.rows.rowState(b) == 0);
    click(tx, rowY(1));
    assert(tree.items.selectedItem is b && b.expanded);
    click(tx, rowY(1)); // double click on a folder
    assert(!b.expanded && activations == 0);
    assert(tree.rowIds == ["a", "b", "c", "c1"]);
    click(tx, rowY(3));
    click(tx, rowY(3)); // double click on a leaf
    assert(activations == 1 && activated is c1);
    click(tx, rowY(2));
    click(tx, rowY(1)); // a click on another row is not a double click
    assert(b.expanded == false && tree.items.selectedItem is b);
    // children changed: no row gets input until the rows are rebuilt (they may show destroyed items)
    TreeItem z = tree.items.newChild("z", "Z"d, null);
    tree.items.removeChild("z");
    tree.items.addChild(z, 0);
    click(tx, rowY(2));
    mouse(MouseAction.Move, MouseButton.None, tx, rowY(2));
    assert(tree.items.selectedItem is b && tree.rows._hoverNode is null);
    assert(tree.rowIds == ["z", "a", "b", "c", "c1"]);
    tree.items.removeChild("z");
    destroy(z);
    assert(tree.rowIds == ["a", "b", "c", "c1"]);
    // the expander: found by the adapter
    short ex = -1;
    foreach (x; rp.left .. rp.right)
        if (adapter.expanderAt(c, 0, tree.rows.rowRect(2), x, rowY(2))) {
            ex = cast(short)x;
            break;
        }
    assert(ex >= 0);
    click(ex, rowY(2));
    assert(!c.expanded && tree.items.selectedItem is c);
    click(ex, rowY(2)); // not a double click: the expander toggles once per click
    assert(c.expanded);
    // the right button: the popup menu of the item
    TreeItem menuItem;
    tree.popupMenu = delegate(TreeItems source, TreeItem item) { menuItem = item; return cast(MenuItem)null; };
    mouse(MouseAction.ButtonDown, MouseButton.Right, tx, rowY(0));
    assert(menuItem is a);
    // the tooltip of the row under the mouse: its marks
    c1.marks = 1;
    mouse(MouseAction.Move, MouseButton.None, tx, rowY(3));
    assert(tree.rows._hoverNode is cast(TreeNode)c1 && tree.rows.tooltipText == "modified"d);
    c1.marks = 0; // the tooltip follows the marks of the hovered row
    assert(tree.rows.tooltipText.length == 0);
    c1.marks = 1;
    assert(tree.rows.tooltipText == "modified"d);
    mouse(MouseAction.Move, MouseButton.None, tx, rowY(2));
    assert(tree.rows._hoverNode is cast(TreeNode)c && tree.rows.tooltipText.length == 0);
    // the wheel goes to the scroll widget
    assert(!tree.rows.onMouseEvent(new MouseEvent(MouseAction.Wheel, MouseButton.None, 0, tx, rowY(0), -1)));

    // keys: Up, Down, and Space/Return toggle a folder or activate a leaf
    tree.selectItem(a, false);
    tree.rows.onKeyEvent(new KeyEvent(KeyAction.KeyDown, KeyCode.DOWN, 0));
    assert(tree.items.selectedItem is b);
    tree.rows.onKeyEvent(new KeyEvent(KeyAction.KeyDown, KeyCode.RETURN, 0));
    assert(b.expanded);
    tree.rows.onKeyEvent(new KeyEvent(KeyAction.KeyDown, KeyCode.DOWN, 0));
    assert(tree.items.selectedItem is b1);
    tree.rows.onKeyEvent(new KeyEvent(KeyAction.KeyDown, KeyCode.SPACE, 0));
    assert(activations == 2 && activated is b1);
    tree.rows.onKeyEvent(new KeyEvent(KeyAction.KeyDown, KeyCode.UP, 0));
    assert(tree.items.selectedItem is b);

    // lazy items (#1356): the expander fills and expands them, as a double click and Enter do
    int filled;
    tree.childrenNeeded = delegate(TreeItems source, TreeItem item) {
        filled++;
        item.newChild(item.id ~ "_1", "Child"d);
    };
    TreeItem lz = tree.items.newChild("lz", "Lazy"d);
    lz.lazyChildren = true;
    tree.layout(Rect(0, 0, 300, 8 * h));
    tree.layoutRows();
    rp = tree.rows.pos;
    assert(tree.rowIds == ["a", "b", "b1", "c", "c1", "lz"]);
    ex = -1;
    foreach (x; rp.left .. rp.right)
        if (adapter.expanderAt(lz, 0, tree.rows.rowRect(5), x, rowY(5))) {
            ex = cast(short)x;
            break;
        }
    assert(ex >= 0); // a lazy item has an expander
    click(ex, rowY(5));
    assert(filled == 1 && lz.expanded && tree.rowIds == ["a", "b", "b1", "c", "c1", "lz", "lz_1"]);
    lz.clear();
    lz.lazyChildren = true; // filled again on the next expand
    assert(!lz.expanded && tree.rowIds == ["a", "b", "b1", "c", "c1", "lz"]);
    tree.layout(Rect(0, 0, 300, 8 * h));
    tree.layoutRows();
    click(tx, rowY(5));
    click(tx, rowY(5)); // a double click toggles it: it has children
    assert(filled == 2 && lz.expanded && activations == 2);
    assert(tree.rowIds == ["a", "b", "b1", "c", "c1", "lz", "lz_1"]);
    lz.clear();
    lz.lazyChildren = true;
    tree.selectItem(lz, false);
    tree.rows.onKeyEvent(new KeyEvent(KeyAction.KeyDown, KeyCode.RETURN, 0));
    assert(filled == 3 && lz.expanded && activations == 2);
    tree.selectItem(a, false); // removing the selected item would select and show c
    tree.items.removeChild("lz");
    destroy(lz);
    tree.layout(Rect(0, 0, 300, 8 * h));

    // scrolled to a selected item after the pending layout; focused at once
    assert(tree.rowIds == ["a", "b", "b1", "c", "c1"]);
    tree.layout(Rect(0, 0, 300, 2 * h));
    assert(tree.scrollPos.y == 0);
    tree.selectItem(c1);
    assert(tree._itemToShow is c1); // the focus needs a window
    tree.layout(Rect(0, 0, 300, 2 * h));
    assert(tree._itemToShow is null && tree.scrollPos.y == 5 * h - tree.clientRect.height);
    tree.makeItemVisible(a); // the scroll requested a layout: waits for it
    assert(tree._itemToShow is a && tree.needLayout);
    tree.layout(Rect(0, 0, 300, 2 * h));
    assert(tree._itemToShow is null && tree.scrollPos.y == 0);
    tree.layout(Rect(0, 0, 300, 2 * h)); // the one the scroll requested
    assert(!tree.needLayout);
    tree.makeItemVisible(c1); // laid out: at once
    assert(tree._itemToShow is null && tree.scrollPos.y == 5 * h - tree.clientRect.height);
    tree.layout(Rect(0, 0, 300, 2 * h));
    tree.makeItemVisible(c); // on screen: no scroll
    assert(!tree.needLayout && tree.scrollPos.y == 5 * h - tree.clientRect.height);

    // back to a widget per item: the adapter is destroyed (a leak otherwise)
    tree.adapter = null;
    assert(tree.rowMap is null && cast(TreeRowsWidget)tree.contentWidget is null);
    tree.layout(Rect(0, 0, 300, 4 * h));
    assert(tree.findItemWidget(c1) !is null);
    tree.adapter = new TreeItemsAdapter; // destroyed with the tree
    assert(tree.rowIds == ["a", "b", "b1", "c", "c1"]);
}

/// lazy children (#1356): the listener adds them when an item is first expanded
unittest {
    auto tree = new TreeItems();
    scope(exit) destroy(tree);
    TreeItem[] asked;
    int childCount = 2;
    int lazyBelowLevel; // children of items above this level are lazy too
    bool expandInListener;
    tree.childrenNeededListener = delegate(TreeItems source, TreeItem item) {
        assert(source is tree && !item.lazyChildren);
        asked ~= item;
        foreach (i; 0 .. childCount) {
            TreeItem child = item.newChild(item.id ~ "_" ~ cast(char)('0' + i), "x"d);
            if (item.level < lazyBelowLevel)
                child.lazyChildren = true;
        }
        if (expandInListener)
            item.expand();
    };
    int contentChanges, rowsChanges;
    TreeItem[] expandNotified;
    tree.contentListener = delegate(TreeItems source) { contentChanges++; };
    tree.rowsChangeListener = delegate(TreeItems source, TreeItem item) { rowsChanges++; };
    tree.expandListener = delegate(TreeItems source, TreeItem item) { expandNotified ~= item; };

    // the first expand fills the item, once
    TreeItem a = tree.newChild("a", "A"d);
    assert(a.expanded && !a.hasChildren);
    contentChanges = 0;
    a.lazyChildren = true;
    assert(a.lazyChildren && a.hasChildren && !a.expanded && a.childCount == 0 && asked.length == 0);
    assert(contentChanges == 1 && expandNotified == [a]); // the expander and the rows change; collapsed
    rowsChanges = 0;
    a.expand();
    assert(asked == [a] && a.childCount == 2 && a.expanded && !a.lazyChildren && rowsChanges == 1);
    a.collapse();
    a.expand();
    assert(asked.length == 1 && a.childCount == 2);
    // reloaded by setting the flag again: the children are removed (no duplicates after the next fill), the item
    // collapsed with a notification, a selection below it cleared; filled again, also through toggleExpand()
    tree.selectItem(a.child(1));
    expandNotified = null;
    a.lazyChildren = true;
    assert(!a.expanded && a.hasChildren && a.childCount == 0 && expandNotified == [a] && tree.selectedItem is null);
    tree.toggleExpand(a);
    assert(asked == [a, a] && a.childCount == 2 && a.expanded && a.child(1).id == "a_1");
    // collapsed already: no notification; the item itself stays selected
    a.collapse();
    tree.selectItem(a);
    expandNotified = null;
    a.lazyChildren = true;
    assert(a.childCount == 0 && expandNotified.length == 0 && tree.selectedItem is a);
    a.expand();
    assert(asked.length == 3 && a.childCount == 2);
    // nothing added: a leaf, expanded
    childCount = 0;
    TreeItem b = tree.newChild("b", "B"d);
    b.lazyChildren = true;
    b.expand();
    assert(asked[$ - 1] is b && !b.hasChildren && b.expanded);
    // a listener that expands the item itself: called once, one change of the rows
    childCount = 1;
    expandInListener = true;
    TreeItem c = tree.newChild("c", "C"d);
    c.lazyChildren = true;
    rowsChanges = 0;
    c.expand();
    assert(asked[$ - 1] is c && asked.length == 5 && c.childCount == 1 && c.expanded && rowsChanges == 1);
    expandInListener = false;
    // not in a tree: stays collapsed and lazy until it is expanded in one
    auto d = new TreeItem("d", "D"d);
    d.lazyChildren = true;
    d.expand();
    assert(d.lazyChildren && !d.expanded && asked.length == 5);
    tree.addChild(d);
    d.expand();
    assert(asked[$ - 1] is d && d.childCount == 1 && d.expanded);
    // the flag cleared before an expand: a leaf at once, and the tree is told
    TreeItem f = tree.newChild("f", "F"d);
    f.lazyChildren = true;
    contentChanges = 0;
    f.lazyChildren = false;
    assert(!f.hasChildren && contentChanges == 1);
    // without a listener: a leaf
    tree.childrenNeededListener = cast(void delegate(TreeItems, TreeItem))null;
    TreeItem e = tree.newChild("e", "E"d);
    e.lazyChildren = true;
    e.expand();
    assert(!e.lazyChildren && !e.hasChildren && e.expanded && asked.length == 6);
    tree.childrenNeededListener = delegate(TreeItems source, TreeItem item) {
        asked ~= item;
        foreach (i; 0 .. childCount) {
            TreeItem child = item.newChild(item.id ~ "_" ~ cast(char)('0' + i), "x"d);
            if (item.level < lazyBelowLevel)
                child.lazyChildren = true;
        }
    };

    // expandAll() skips lazy items below the item, expandAll(true) fills them, also lazy items among new children
    TreeItem p = tree.newChild("p", "P"d);
    TreeItem p1 = p.newChild("p1", "P1"d);
    p1.lazyChildren = true;
    p.collapse();
    p.expandAll();
    assert(p.expanded && !p1.expanded && p1.lazyChildren && asked.length == 6);
    childCount = 2;
    lazyBelowLevel = 3; // p1 (level 2) gets lazy children, they (level 3) get leaves
    p.expandAll(true);
    assert(asked.length == 9 && asked[6] is p1 && p1.expanded && p1.childCount == 2);
    foreach (i; 0 .. 2) {
        TreeItem x = p1.child(i);
        assert(!x.lazyChildren && x.expanded && x.childCount == 2 && !x.child(0).lazyChildren);
    }
    // the item expandAll() is called on is filled as with expand()
    lazyBelowLevel = 0;
    TreeItem q = tree.newChild("q", "Q"d);
    q.lazyChildren = true;
    q.expandAll();
    assert(asked[$ - 1] is q && q.expanded && q.childCount == 2);
}

/// lazy children in widget mode (#1356): the item widgets of the new children appear after the expand
unittest {
    import dlangui.widgets.styles : useTestTheme;
    import dlangui.graphics.fonts : FontManager;
    if (FontManager.instance !is null)
        return; // the test needs its own font manager
    FontManager.instance = new TreeTestFonts.TestFontManager;
    scope(exit) FontManager.instance = null;
    auto _ = useTestTheme();
    auto tree = new TreeWidget("lazy_tree", ScrollBarMode.Invisible, ScrollBarMode.Invisible);
    scope(exit) destroy(tree);
    tree.childrenNeeded = delegate(TreeItems source, TreeItem item) {
        item.newChild("c1", "C1"d);
        item.newChild("c2", "C2"d);
    };
    TreeItem lz = tree.items.newChild("lz", "Lazy"d);
    lz.lazyChildren = true;
    tree.layout(Rect(0, 0, 300, 200));
    assert(tree.contentWidget.childCount == 1);
    TreeItemWidget w = tree.findItemWidget(lz);
    assert(w && w._expander && w._expander.visibility == Visibility.Visible); // an expander before it has children
    // a click on the expander: the row and its expander must survive their own click handler; the rows are
    // recreated in the next layout
    w._expander.click(w._expander);
    assert(lz.expanded && lz.childCount == 2 && tree.contentWidget.isChild(w, false));
    tree.layout(Rect(0, 0, 300, 200));
    assert(tree.contentWidget.childCount == 3 && !tree.contentWidget.isChild(w, false));
    TreeItemWidget w1 = tree.findItemWidget(lz.child(0));
    assert(w1 && w1.visibility == Visibility.Visible);
    // the same for expandAll(), which lays out at its end
    TreeItem lz2 = tree.items.newChild("lz2", "Lazy 2"d);
    lz2.lazyChildren = true;
    tree.layout(Rect(0, 0, 300, 200));
    TreeItemWidget w2 = tree.findItemWidget(lz2);
    assert(w2);
    lz2.expandAll();
    assert(lz2.expanded && lz2.childCount == 2 && tree.contentWidget.isChild(w2, false));
    tree.layout(Rect(0, 0, 300, 200));
    assert(tree.contentWidget.childCount == 6);
}

/// expandAll()/collapseAll() change the whole subtree (also below expanded nodes) and notify the tree once: the
/// expandedChange signal gets each changed item, the tree lays out once after all of them, not per folder (#1336)
unittest {
    import dlangui.widgets.styles : useTestTheme;
    auto _ = useTestTheme();
    static class TestTree : TreeWidget {
        int layouts;
        this() { super("test_tree"); }
        // TreeItemWidget needs fonts, which unittests don't have
        override protected Widget createItemWidget(TreeItem item) { return new Widget(item.id); }
        override void layout(Rect rc) { layouts++; } // count only
        @property bool needsStateUpdate() { return _needUpdateWidgetStates; }
        void clearStateUpdate() { _needUpdateWidgetStates = false; }
        // the rows of the items added, as a real layout recreates them: expanded states lay out at once only when
        // no rows wait to be recreated (#1356)
        void recreateRows() { updateWidgets(); }
    }
    auto tree = new TestTree;
    scope(exit) destroy(tree);
    string[] changes;
    TreeItem nested; // collapsed all by the handler when it gets the first item of a batch
    tree.expandedChange = delegate(TreeItems source, TreeItem item) {
        changes ~= item.id ~ (item.expanded ? "+" : "-");
        if (nested) {
            TreeItem n = nested;
            nested = null;
            n.collapseAll();
        }
    };
    // a > a1 > a11 > a111, a > a2, b; items are expanded when created
    TreeItem a = tree.items.newChild("a", "A"d);
    TreeItem a1 = a.newChild("a1", "A1"d);
    TreeItem a11 = a1.newChild("a11", "A11"d);
    a11.newChild("a111", "A111"d);
    a.newChild("a2", "A2"d);
    tree.items.newChild("b", "B"d);
    a11.collapse(); // collapsed below an expanded node
    tree.recreateRows();
    tree.clearStateUpdate();
    a.expandAll();
    assert(a11.expanded);
    assert(changes == ["a11+"]); // the old code didn't look below expanded nodes
    assert(tree.layouts == 1 && tree.needsStateUpdate); // laid out once, when it returns
    changes = null;
    tree.layouts = 0;
    tree.clearStateUpdate();
    a.collapseAll();
    assert(!a.expanded && !a1.expanded && !a11.expanded);
    assert(changes == ["a-", "a1-", "a11-"]); // leaves have no state to change
    assert(tree.layouts == 1 && tree.needsStateUpdate);
    // nothing to change: no notification
    changes = null;
    tree.layouts = 0;
    tree.clearStateUpdate();
    a.collapseAll();
    assert(changes.length == 0 && !tree.needsStateUpdate && tree.layouts == 0);
    // expandAll() of a node below collapsed ones also expands them, and reports them
    a11.expandAll();
    assert(a11.expanded && a1.expanded && a.expanded);
    assert(changes == ["a11+", "a1+", "a+"]);
    assert(!tree.items.expandedStatesChanging);
    // a collapsed node without children is expanded too
    TreeItem b = tree.items.child(1);
    b.collapse();
    changes = null;
    b.expandAll();
    assert(b.expanded && changes == ["b+"]);
    // a handler that collapses all of another node while it gets the items of a batch: one layout for both
    b.newChild("b1", "B1"d);
    tree.recreateRows();
    a.expandAll();
    nested = b;
    changes = null;
    tree.layouts = 0;
    a.collapseAll();
    assert(changes == ["a-", "b-", "a1-", "a11-"]);
    assert(!b.expanded && tree.layouts == 1 && !tree.items.expandedStatesChanging);
    // a single toggle still lays out at once
    tree.layouts = 0;
    tree.items.toggleExpand(a); // collapsed by the case above
    assert(a.expanded && tree.layouts == 1);
    // collapseAll() keeps a node that can't collapse (the single top level node with noCollapseForSingleTopLevelItem)
    auto items = new TreeItems;
    scope(exit) destroy(items);
    items.noCollapseForSingleTopLevelItem = true;
    TreeItem t = items.newChild("t", "T"d);
    TreeItem t1 = t.newChild("t1", "T1"d);
    t1.newChild("t11", "T11"d);
    t.collapseAll();
    assert(t.expanded && !t1.expanded);
}

/// a row widget builds its overlay icon again only when the icon or the drawn marks change, or after a theme change
/// (#1348: a new overlay at each bind)
unittest {
    static if (BACKEND_GUI) {
        import dlangui.graphics.fonts : FontManager;
        import dlangui.graphics.resources : DrawableCache, _drawableCache;
        import dlangui.widgets.styles : useTestTheme;
        if (FontManager.instance !is null)
            return; // it would leak
        FontManager.instance = new TreeTestFonts.TestFontManager;
        scope(exit) FontManager.instance = null;
        auto _ = useTestTheme();
        DrawableCache savedCache = _drawableCache;
        _drawableCache = new DrawableCache(); // no resources: the ids below give empty drawables
        scope(exit) {
            destroy(_drawableCache);
            _drawableCache = savedCache;
        }
        auto items = new TreeItems;
        scope(exit) destroy(items);
        items.markDefs = [TreeItemMark(1, "test-mark-a", OverlayCorner.BottomRight),
            TreeItemMark(2, "test-mark-b", OverlayCorner.TopRight), TreeItemMark(4, "test-mark-a", OverlayCorner.TopLeft)];
        TreeItem x = items.newChild("x", "X"d, "test-icon");
        TreeItem y = items.newChild("y", "Y"d, "test-icon");
        TreeItem z = items.newChild("z", "Z"d, "test-icon");
        TreeItem other = items.newChild("other", "Other"d, "test-other-icon");
        TreeItem plain = items.newChild("plain", "Plain"d, "test-icon");
        TreeItem noIcon = items.newChild("noIcon", "No icon"d);
        TreeItem corner = items.newChild("corner", "Corner"d, "test-icon");
        corner.marks = 4; // the drawable of mark 1 in another corner
        x.marks = 1;
        y.marks = 1;
        z.marks = 2;
        other.marks = 1;
        auto w = new TreeItemWidget(x);
        scope(exit) destroy(w);
        Drawable shown() { return w._icon.drawable.get; }
        Drawable d = shown();
        assert(cast(OverlayDrawable)d);
        w.bind(y); // the same icon and marks: the same overlay
        assert(shown() is d);
        w.bind(other); // another icon, the same marks
        assert(shown() !is d && cast(OverlayDrawable)shown());
        d = shown();
        w.bind(z); // other marks
        assert(shown() !is d && cast(OverlayDrawable)shown());
        w.bind(x);
        d = shown();
        w.bind(corner); // the same mark drawable in another corner
        assert(shown() !is d && cast(OverlayDrawable)shown());
        d = shown();
        w.onThemeChanged(); // built again with the theme's drawables
        assert(shown() !is d && cast(OverlayDrawable)shown());
        // no marks between two rows with the same overlay: the plain icon, then the overlay again
        w.bind(x);
        w.bind(plain);
        assert(w._icon.drawableId == "test-icon" && !cast(OverlayDrawable)shown());
        w.bind(x);
        assert(cast(OverlayDrawable)shown() && w._icon.drawableId is null);
        // no icon in between: the icon widget is created again, with the overlay
        w.bind(noIcon);
        assert(w._icon is null);
        w.bind(x);
        assert(cast(OverlayDrawable)shown());
    }
}
