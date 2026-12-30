// Written in the D programming language.

/**
This module contains FileDialog implementation.

Can show dialog for open / save.


Synopsis:

----
import dlangui.dialogs.filedlg;

UIString caption = "Open File"d;
auto dlg = new FileDialog(caption, window, FileDialogFlag.Open);
dlg.show();

----

Copyright: Vadim Lopatin, 2014
License:   Boost License 1.0
Authors:   Vadim Lopatin, coolreader.org@gmail.com
*/
module dlangui.dialogs.filedlg;

import dlangui.core.events;
import dlangui.core.i18n;
import dlangui.core.stdaction;
import dlangui.core.files;
import dlangui.widgets.controls;
import dlangui.widgets.lists;
import dlangui.widgets.popup;
import dlangui.widgets.layouts;
import dlangui.widgets.grid;
import dlangui.widgets.editors;
import dlangui.widgets.menu;
import dlangui.widgets.combobox;
import dlangui.platforms.common.platform;
import dlangui.dialogs.dialog;

private import std.algorithm;
private import std.file;
private import std.path;
private import std.utf : toUTF32;
private import std.string;
private import std.array;
private import std.conv : to;


/// flags for file dialog options
enum FileDialogFlag : uint {
    /// file must exist (use this for open dialog)
    FileMustExist = 0x100,
    /// ask before saving to existing
    ConfirmOverwrite = 0x200,
    /// select directory, not file
    SelectDirectory = 0x400,
    /// show Create Directory button
    EnableCreateDirectory = 0x800,
    /// don't show standard user folders (Desktop, Documents, Downloads, ...) in the places pane
    HideSpecialFolders = 0x1000,
    /// don't show bookmarks (GTK bookmarks, Windows Links folder) in the places pane
    HideBookmarks = 0x2000,
    /// don't show the file system root, drives and mounts in the places pane
    HideDrives = 0x4000,
    /// flags for Open dialog
    Open = FileMustExist | EnableCreateDirectory,
    /// flags for Save dialog
    Save = ConfirmOverwrite | EnableCreateDirectory,

}

/// File dialog action codes
enum FileDialogActions : int {
    ShowInFileManager = 4000,
    CreateDirectory = 4001,
    DeleteFile = 4002,
}

/// filetype filter entry for FileDialog
struct FileFilterEntry {
    UIString label;
    string[] filter;
    bool executableOnly;
    this(UIString displayLabel, string filterList, bool executableOnly = false) {
        label = displayLabel;
        if (filterList.length)
            filter = split(filterList, ";");
        this.executableOnly = executableOnly;
    }
}

/// sorting orders for file dialog items
enum FileListSortOrder {
    NAME,
    NAME_DESC,
    SIZE_DESC,
    SIZE,
    TIMESTAMP_DESC,
    TIMESTAMP,
}

/// File open / save dialog
class FileDialog : Dialog, CustomGridCellAdapter {
    protected FilePathPanel _edPath;
    protected EditLine _edFilename;
    protected ComboBox _cbFilters;
    protected StringGridWidget _fileList;
    protected FileListSortOrder _sortOrder = FileListSortOrder.NAME;
    protected Widget leftPanel;
    protected VerticalLayout rightPanel;
    protected Action _action;

    protected RootEntry[] _roots;
    protected bool _placesSet;
    protected FileFilterEntry[] _filters;
    protected int _filterIndex;
    protected string _path;
    protected string _filename;
    protected DirEntry[] _entries;
    protected bool _isRoot;

    protected bool _isOpenDialog;

    protected bool _showHiddenFiles;
    protected bool _allowMultipleFiles;

    protected string[string] _filetypeIcons;

    this(UIString caption, Window parent, Action action = null, uint fileDialogFlags = DialogFlag.Modal | DialogFlag.Resizable | FileDialogFlag.FileMustExist) {
        super(caption, parent, fileDialogFlags | (Platform.instance.uiDialogDisplayMode & DialogDisplayMode.fileDialogInPopup ? DialogFlag.Popup : 0));
        _isOpenDialog = !(_flags & FileDialogFlag.ConfirmOverwrite);
        if (action is null) {
            if (fileDialogFlags & FileDialogFlag.SelectDirectory)
                action = ACTION_OPEN_DIRECTORY.clone();
            else if (_isOpenDialog)
                action = ACTION_OPEN.clone();
            else
                action = ACTION_SAVE.clone();
        }
        _action = action;
    }

    /// mapping of file extension to icon resource name, e.g. ".txt": "text-plain"
    @property ref string[string] filetypeIcons() { return _filetypeIcons; }

    /// filter list for file type filter combo box
    @property FileFilterEntry[] filters() {
        return _filters;
    }

    /// filter list for file type filter combo box
    @property void filters(FileFilterEntry[] values) {
        _filters = values;
    }

    /// add new filter entry
    void addFilter(FileFilterEntry value) {
        _filters ~= value;
    }

    /// filter index
    @property int filterIndex() {
        return _filterIndex;
    }

    /// filter index
    @property void filterIndex(int index) {
        _filterIndex = index;
    }

    /// the path to the directory whose files should be displayed
    @property string path() {
        return _path;
    }

    @property void path(string s) {
        _path = s;
    }

    /// the name of the file or directory that is currently selected
    @property string filename() {
        return _filename;
    }

    @property void filename(string s) {
        _filename = s;
    }

    /// all the selected filenames
    @property string[] filenames() {
        string[] res;
        res.reserve(_fileList.selection.length);
        int i = 0;
        foreach (val; _fileList.selection) {
            res ~= _entries[val.y];
            ++i;
        }
        return res;
    }

    @property bool showHiddenFiles() {
        return _showHiddenFiles;
    }

    @property void showHiddenFiles(bool b) {
        _showHiddenFiles = b;
    }

    @property bool allowMultipleFiles() {
        return _allowMultipleFiles;
    }

    @property void allowMultipleFiles(bool b) {
        _allowMultipleFiles = b;
    }

    /// return currently selected filter value - array of patterns like ["*.txt", "*.rtf"]
    @property string[] selectedFilter() {
        if (_filterIndex >= 0 && _filterIndex < _filters.length)
            return _filters[_filterIndex].filter;
        return null;
    }

    @property bool executableFilterSelected() {
        if (_filterIndex >= 0 && _filterIndex < _filters.length)
            return _filters[_filterIndex].executableOnly;
        return false;
    }

    protected bool upLevel() {
        return openDirectory(parentDir(_path), _path);
    }

    protected bool reopenDirectory() {
        return openDirectory(_path, null);
    }

    protected void locateFileInList(dstring pattern) {
        if (!pattern.length)
            return;
        int selection = _fileList.row;
        if (selection < 0)
            selection = 0;
        int index = -1; // first matched item
        string mask = pattern.toUTF8;
        // search forward from current row to end of list
        for(int i = selection; i < _entries.length; i++) {
            string fname = baseName(_entries[i].name);
            if (fname.startsWith(mask)) {
                index = i;
                break;
            }
        }
        if (index < 0) {
            // search from beginning of list to current position
            for(int i = 0; i < selection && i < _entries.length; i++) {
                string fname = baseName(_entries[i].name);
                if (fname.startsWith(mask)) {
                    index = i;
                    break;
                }
            }
        }
        if (index >= 0) {
            // move selection
            _fileList.selectCell(1, index + 1);
            window.update();
        }
    }

    /// change sort order after clicking on column col
    protected void changeSortOrder(int col) {
        assert(col >= 2 && col <= 4);
        // 2=NAME, 3=SIZE, 4=MODIFIED
        col -= 2;
        int n = col * 2;
        if ((n & 0xFE) == ((cast(int)_sortOrder) & 0xFE)) {
            // invert DESC / ASC if clicked same column as in current sorting order
            _sortOrder = cast(FileListSortOrder)(_sortOrder ^ 1);
        } else {
            _sortOrder = cast(FileListSortOrder)n;
        }
        string selectedItemPath;
        int currentRow = _fileList.row;
        if (currentRow >= 0 && currentRow < _entries.length) {
            selectedItemPath = _entries[currentRow].name;
        }
        updateColumnHeaders();
        sortEntries();
        entriesToCells(selectedItemPath);
        requestLayout();
        if (window)
            window.update();
    }

    /// predicate for sorting items - NAME
    static bool compareItemsByName(ref DirEntry item1, ref DirEntry item2) {
        return ((item1.isDir && !item2.isDir) || ((item1.isDir == item2.isDir) && (item1.name < item2.name)));
    }
    /// predicate for sorting items - NAME DESC
    static bool compareItemsByNameDesc(ref DirEntry item1, ref DirEntry item2) {
        return ((item1.isDir && !item2.isDir) || ((item1.isDir == item2.isDir) && (item1.name > item2.name)));
    }
    /// predicate for sorting items - SIZE
    static bool compareItemsBySize(ref DirEntry item1, ref DirEntry item2) {
        return ((item1.isDir && !item2.isDir)
                || ((item1.isDir && item2.isDir) && (item1.name < item2.name))
                || ((!item1.isDir && !item2.isDir) && (item1.size < item2.size))
                );
    }
    /// predicate for sorting items - SIZE DESC
    static bool compareItemsBySizeDesc(ref DirEntry item1, ref DirEntry item2) {
        return ((item1.isDir && !item2.isDir)
                || ((item1.isDir && item2.isDir) && (item1.name < item2.name))
                || ((!item1.isDir && !item2.isDir) && (item1.size > item2.size))
                );
    }
    /// predicate for sorting items - TIMESTAMP
    static bool compareItemsByTimestamp(ref DirEntry item1, ref DirEntry item2) {
        try {
            return item1.timeLastModified < item2.timeLastModified;
        } catch (Exception e) {
            return false;
        }
    }
    /// predicate for sorting items - TIMESTAMP DESC
    static bool compareItemsByTimestampDesc(ref DirEntry item1, ref DirEntry item2) {
        try {
            return item1.timeLastModified > item2.timeLastModified;
        } catch (Exception e) {
            return false;
        }
    }

    /// sort entries according to _sortOrder
    protected void sortEntries() {
        if (_entries.length < 1)
            return;
        DirEntry[] entriesToSort = _entries[0..$];
        if (_entries.length > 0) {
            string fname = baseName(_entries[0].name);
            if (fname == "..") {
                entriesToSort = _entries[1..$];
            }
        }
        import std.algorithm.sorting : sort;
        switch(_sortOrder) with(FileListSortOrder) {
            default:
            case NAME:
                sort!compareItemsByName(entriesToSort);
                break;
            case NAME_DESC:
                sort!compareItemsByNameDesc(entriesToSort);
                break;
            case SIZE:
                sort!compareItemsBySize(entriesToSort);
                break;
            case SIZE_DESC:
                sort!compareItemsBySizeDesc(entriesToSort);
                break;
            case TIMESTAMP:
                sort!compareItemsByTimestamp(entriesToSort);
                break;
            case TIMESTAMP_DESC:
                sort!compareItemsByTimestampDesc(entriesToSort);
                break;
        }
    }

    protected string formatTimestamp(ref DirEntry f) {
        import std.datetime : SysTime;
        import std.typecons : Nullable;
        Nullable!SysTime ts;
        try {
            ts = f.timeLastModified;
        } catch (Exception e) {
            Log.w(e.msg);
        }
        if (ts.isNull) {
            return "----.--.-- --:--";
        } else {
            return "%04d.%02d.%02d %02d:%02d".format(ts.get.year, ts.get.month, ts.get.day, ts.get.hour, ts.get.minute);
        }
    }

    protected int entriesToCells(string selectedItemPath) {
        _fileList.rows = cast(int)_entries.length;
        int selectionIndex = -1;
        for (int i = 0; i < _entries.length; i++) {
            if (_entries[i].name.equal(selectedItemPath))
                selectionIndex = i;
            string fname = baseName(_entries[i].name);
            string sz;
            string date;
            bool d = _entries[i].isDir;
            _fileList.setCellText(1, i, UIString.fromRaw(toUTF32(fname)));
            if (d) {
                _fileList.setCellText(0, i, UIString.fromRaw("folder"));
                if (fname != "..")
                    date = formatTimestamp(_entries[i]);
            } else {
                string ext = extension(fname);
                string resname;
                if (ext in _filetypeIcons)
                    resname = _filetypeIcons[ext];
                else if (baseName(fname) in _filetypeIcons)
                    resname = _filetypeIcons[baseName(fname)];
                else
                    resname = "text-plain";
                _fileList.setCellText(0, i, UIString.fromRaw(toUTF32(resname)));
                double size = double.nan;
                try {
                    size = _entries[i].size;
                } catch (Exception e) {
                    Log.w(e.msg);
                }
                import std.math : isNaN;
                if (size.isNaN)
                    sz = "--";
                else {
                    import std.format : format;
                    sz = size < 1024 ? to!string(size) ~ " B" :
                    (size < 1024*1024 ? "%.1f".format(size/1024) ~ " KB" :
                     (size < 1024*1024*1024 ? "%.1f".format(size/(1024*1024)) ~ " MB" :
                      "%.1f".format(size/(1024*1024*1024)) ~ " GB"));
                }
                date = formatTimestamp(_entries[i]);
            }
            _fileList.setCellText(2, i, UIString.fromRaw(toUTF32(sz)));
            _fileList.setCellText(3, i, UIString.fromRaw(toUTF32(date)));
        }
        if(_fileList.height > 0)
            _fileList.scrollTo(0, 0);

        autofitGrid();
        if (selectionIndex >= 0)
            _fileList.selectCell(1, selectionIndex + 1, true);
        else if (_entries.length > 0)
            _fileList.selectCell(1, 1, true);
        return selectionIndex;
    }

    protected bool openDirectory(string dir, string selectedItemPath) {
        dir = buildNormalizedPath(dir);
        Log.d("FileDialog.openDirectory(", dir, ")");

        auto attrFilter = (showHiddenFiles ? AttrFilter.all : AttrFilter.allVisible) | AttrFilter.special | AttrFilter.parent;
        if (executableFilterSelected()) {
            attrFilter |= AttrFilter.executable;
        }
        if (_action.id == ACTION_OPEN_DIRECTORY.id) {
          attrFilter = AttrFilter.dirs;
          if (showHiddenFiles)
            attrFilter |= AttrFilter.hidden;
        }
        try {
            _entries = listDirectory(dir, attrFilter, selectedFilter());
        } catch(Exception e) {
            Log.e("Cannot list directory " ~ dir, e);
            //import dlangui.dialogs.msgbox;
            //auto msgBox = new MessageBox(UIString.fromId("MESSAGE_ERROR"c), UIString.fromRaw(e.msg.toUTF32), window());
            //msgBox.show();
            //return false;
            // show empty dir if failed to read
        }
        _fileList.rows = 0;
        _path = dir;
        _isRoot = isRoot(dir);
        _edPath.path = _path; //toUTF32(_path);
        entriesToCells(selectedItemPath);
        return true;
    }

    void autofitGrid() {
        _fileList.autoFitColumnWidths();
        //_fileList.setColWidth(1, 0);
        _fileList.fillColumnWidth(1);
    }

    override bool onKeyEvent(KeyEvent event) {
        if (event.action == KeyAction.KeyDown) {
            if (event.keyCode == KeyCode.BACK && event.flags == 0) {
                upLevel();
                return true;
            }
        }
        return super.onKeyEvent(event);
    }

    /// return true for custom drawn cell
    override bool isCustomCell(int col, int row) {
        if ((col == 0 || col == 1) && row >= 0)
            return true;
        return false;
    }

    protected DrawableRef rowIcon(int row) {
        string iconId = toUTF8(_fileList.cellText(0, row));
        DrawableRef res;
        if (iconId.length)
            res = drawableCache.get(overrideCustomDrawableId(iconId)); // the theme may map it, e.g. to a _dark icon (#846)
        return res;
    }

    /// return cell size
    override Point measureCell(int col, int row) {
        if (col == 1) {
            FontRef fnt = _fileList.font;
            dstring txt = _fileList.cellText(col, row);
            Point sz = fnt.textSize(txt);
            if (sz.y < fnt.height)
                sz.y = fnt.height;
            return sz;
        }
        if (WIDGET_STYLE_CONSOLE)
            return Point(0, 0);
        else {
            DrawableRef icon = rowIcon(row);
            if (icon.isNull)
                return Point(0, 0);
            return Point(icon.width + 2.pointsToPixels, icon.height + 2.pointsToPixels);
        }
    }

    /// draw data cell content
    override void drawCell(DrawBuf buf, Rect rc, int col, int row) {
        if (col == 1) {
            if (BACKEND_GUI)
                rc.shrink(2, 1);
            else
                rc.right--;
            FontRef fnt = _fileList.font;
            dstring txt = _fileList.cellText(col, row);
            int offset = WIDGET_STYLE_CONSOLE ? 0 : 1;
            uint cl = _fileList.textColor;
            if (_entries[row].isDir)
                cl = style.customColor("file_dialog_dir_name_color", cl);
            fnt.drawText(buf, rc.left + offset, rc.top + offset, txt, cl);
            return;
        }
        DrawableRef img = rowIcon(row);
        if (!img.isNull) {
            Point sz;
            sz.x = img.width;
            sz.y = img.height;
            applyAlign(rc, sz, Align.HCenter, Align.VCenter);
            uint st = state;
            img.drawTo(buf, rc, st);
        }
    }

    protected ListWidget createRootsList() {
        ListWidget res = new ListWidget("ROOTS_LIST");
        res.styleId = STYLE_LIST_BOX;
        WidgetListAdapter adapter = new WidgetListAdapter();
        foreach(ref RootEntry root; _roots) {
            ImageTextButton btn = new ImageTextButton(null, root.icon, root.label);
            static if (WIDGET_STYLE_CONSOLE) btn.margins = Rect(1, 1, 0, 0);
            btn.orientation = Orientation.Vertical;
            btn.styleId = STYLE_TRANSPARENT_BUTTON_BACKGROUND;
            btn.focusable = false;
            // the label may be truncated: show it in the tooltip too, unless it's just the folder name
            dstring tooltip = root.path.toUTF32;
            if (root.label != baseName(root.path).toUTF32)
                tooltip = root.label ~ " \u2014 "d ~ tooltip;
            btn.tooltipText = tooltip;
            btn.ellipsize = TextEllipsis.End; // long labels don't widen the pane
            adapter.add(btn);
        }
        res.ownAdapter = adapter;
        res.layoutWidth(WRAP_CONTENT).layoutHeight(FILL_PARENT).layoutWeight(0);
        res.maxWidth(WIDGET_STYLE_CONSOLE ? 16 : makePointSize(100));
        res.itemClick = delegate(Widget source, int itemIndex) {
            openDirectory(_roots[itemIndex].path, null);
            res.selectItem(-1);
            return true;
        };
        res.rightClickSelects = false; // the places act as buttons: no selection left by a right click (#1317)
        res.focusable = true;
        debug Log.d("root list styleId=", res.styleId);
        return res;
    }

    /// file list item activated (double clicked or Enter key pressed)
    protected void onItemActivated(int index) {
        DirEntry e = _entries[index];
        if (e.isDir) {
            openDirectory(e.name, _path);
        } else if (e.isFile) {
            string fname = e.name;
            if ((_flags & FileDialogFlag.ConfirmOverwrite) && exists(fname) && isFile(fname)) {
                showConfirmOverwriteQuestion(fname);
                return;
            }
            else {
                Action result = _action;
                result.stringParam = fname;
                close(result);
            }
        }
    }

    /// file list item selected
    protected void onItemSelected(int index) {
        DirEntry e = _entries[index];
        string fname = e.name;
        _edFilename.text = toUTF32(baseName(fname));
        _filename = fname;
    }

    protected void createAndEnterDirectory(string name) {
        string newdir = buildNormalizedPath(_path, name);
        try {
            mkdirRecurse(newdir);
            openDirectory(newdir, null);
        } catch (Exception e) {
            window.showMessageBox(UIString.fromId("CREATE_FOLDER_ERROR_TITLE"c), UIString.fromId("CREATE_FOLDER_ERROR_MESSAGE"c));
        }
    }

    /// calls close with default action; returns true if default action is found and invoked
    override protected bool closeWithDefaultAction() {
        return handleAction(_action);
    }

    /// Custom handling of actions
    override bool handleAction(const Action action) {
        if (action.id == StandardAction.Cancel) {
            super.handleAction(action);
            return true;
        }
        if (action.id == FileDialogActions.ShowInFileManager) {
            Platform.instance.showInFileManager(action.stringParam);
            return true;
        }
        if (action.id == StandardAction.CreateDirectory) {
            // show editor popup
            window.showInputBox(UIString.fromId("CREATE_NEW_FOLDER"c), UIString.fromId("INPUT_NAME_FOR_FOLDER"c), ""d, delegate(dstring s) {
                if (!s.empty)
                    createAndEnterDirectory(toUTF8(s));
            });
            return true;
        }
        if (action.id == StandardAction.Open || action.id == StandardAction.OpenDirectory || action.id == StandardAction.Save) {
            // the file name field is hidden when a directory is selected: the directory shown, also if it has no
            // subdirectories (then the field is empty)
            immutable bool selectsDirectory = action.id == StandardAction.OpenDirectory;
            auto baseFilename = toUTF8(_edFilename.text);
            if (selectsDirectory)
                _filename = _path ~ dirSeparator;
            else
                _filename = selectedFilePath(_path, baseFilename);
            // "name/" means a folder: not saved as a file "name"
            immutable bool folderEntered = !selectsDirectory && baseFilename.length > 0 && isDirSeparator(baseFilename[$ - 1]);

            if (!selectsDirectory && exists(_filename) && isDir(_filename)) {
                // directory name in _edFileName.text but we need file so open directory
                _edFilename.text = ""d; // openDirectory() sets it only if there are files
                openDirectory(_filename, null);
                return true;
            } else if (folderEntered) {
                showNotFoundMessage(_filename ~ dirSeparator);
                return true;
            } else if (baseFilename.length > 0 || selectsDirectory) {
                Action result = _action;
                result.stringParam = _filename;
                // success if either selected dir & has to open dir or if selected file
                if (action.id == StandardAction.OpenDirectory && exists(_filename) && isDir(_filename)) {
                    close(result);
                    return true;
                }
                else if (action.id == StandardAction.Save && !(_flags & FileDialogFlag.FileMustExist)) {
                    // save dialog
                    if ((_flags & FileDialogFlag.ConfirmOverwrite) && exists(_filename) && isFile(_filename)) {
                        showConfirmOverwriteQuestion(_filename);
                        return true;
                    }
                    else {
                        close(result);
                        return true;
                    }
                }
                else if (!(_flags & FileDialogFlag.FileMustExist) || (!selectsDirectory && exists(_filename))) {
                    // open dialog; also a device or a pipe
                    close(result);
                    return true;
                }
                else if (!selectsDirectory) {
                    showNotFoundMessage(_filename);
                    return true;
                }
            }
        }
        return super.handleAction(action);
    }

    /// the file or folder entered doesn't exist: the dialog stays open
    protected void showNotFoundMessage(string path) {
        window.showMessageBox(UIString.fromId("MESSAGE_ERROR"c),
            UIString.fromRaw(format(UIString.fromId("FILE_NOT_FOUND_%s"c).value, path)));
    }

    /// shows question "override file?"
    protected void showConfirmOverwriteQuestion(string fileName) {
        window.showMessageBox(UIString.fromId("CONFIRM_OVERWRITE_TITLE"c).value, format(UIString.fromId("CONFIRM_OVERWRITE_FILE_NAMED_%s_QUESTION"c).value, baseName(fileName)), [ACTION_YES, ACTION_NO], 1, delegate bool(const Action a) {
            if (a.id == StandardAction.Yes) {
                Action result = _action;
                result.stringParam = fileName;
                close(result);
            }
            return true;
        });
    }

    bool onPathSelected(string path) {
        //
        return openDirectory(path, null);
    }

    protected MenuItem getCellPopupMenu(GridWidgetBase source, int col, int row) {
        if (row >= 0 && row < _entries.length) {
            MenuItem item = new MenuItem();
            DirEntry e = _entries[row];
            // show in explorer action
            auto showAction = new Action(FileDialogActions.ShowInFileManager, "ACTION_FILE_SHOW_IN_FILE_MANAGER"c);
            showAction.stringParam = e.name;
            item.add(showAction);
            // create directory action
            if (_flags & FileDialogFlag.EnableCreateDirectory)
                item.add(ACTION_CREATE_DIRECTORY);

            if (e.isDir) {
                //_edFilename.text = ""d;
                //_filename = "";
            } else if (e.isFile) {
                //string fname = e.name;
                //_edFilename.text = toUTF32(baseName(fname));
                //_filename = fname;
            }
            return item;
        }
        return null;
    }

    /**
     * Entries of the places pane on the left.
     *
     * By default (see createDefaultPlaces): home, standard user folders, bookmarks, then the file system root
     * and drives / mounts, depending on the Hide* flags. Change it (remove, reorder, add entries) before
     * the dialog is shown.
     */
    @property RootEntry[] places() {
        if (!_placesSet)
            places = createDefaultPlaces();
        return _roots;
    }
    /// ditto
    @property FileDialog places(RootEntry[] entries) {
        _roots = entries;
        _placesSet = true;
        return this;
    }

    /// creates the default list of places; override to change it
    protected RootEntry[] createDefaultPlaces() {
        RootEntry[] res;
        void add(RootEntry[] entries) {
            foreach (e; entries) {
                bool dup = false;
                foreach (ref r; res)
                    if (r.path == e.path)
                        dup = true;
                if (!dup)
                    res ~= e;
            }
        }
        RootEntry[] roots = getRootPaths();
        RootEntry[] drives;
        foreach (r; roots) {
            if (r.type == RootEntryType.HOME)
                add([r]);
            else
                drives ~= r;
        }
        if (!(_flags & FileDialogFlag.HideSpecialFolders))
            add(getSpecialFolderPaths());
        if (!(_flags & FileDialogFlag.HideBookmarks))
            add(getBookmarkPaths());
        if (!(_flags & FileDialogFlag.HideDrives))
            add(drives);
        return res;
    }

    /// override to implement creation of dialog controls
    override void initialize() {
        // remember filename specified by user, file grid initialization can change it
        string defaultFilename = _filename;

        if (!_placesSet)
            places = createDefaultPlaces();

        layoutWidth(FILL_PARENT).layoutHeight(FILL_PARENT).minWidth(WIDGET_STYLE_CONSOLE ? 50 : makePointSize(450)); // 600 px at 100% (#840)
        //minHeight = 400;

        LinearLayout content = new HorizontalLayout("dlgcontent");

        content.layoutWidth(FILL_PARENT).layoutHeight(FILL_PARENT); //.minWidth(400).minHeight(300);


        //leftPanel = new VerticalLayout("places");
        //leftPanel.addChild(createRootsList());
        //leftPanel.layoutHeight(FILL_PARENT).minWidth(WIDGET_STYLE_CONSOLE ? 7 : 40);

        leftPanel = createRootsList();
        leftPanel.minWidth(WIDGET_STYLE_CONSOLE ? 7 : makePointSize(40));

        rightPanel = new VerticalLayout("main");
        rightPanel.layoutHeight(FILL_PARENT).layoutWidth(FILL_PARENT);
        rightPanel.addChild(new TextWidget(null, UIString.fromId("MESSAGE_PATH"c) ~ ":"));

        content.addChild(leftPanel);
        content.addChild(rightPanel);

        _edPath = new FilePathPanel("path");
        _edPath.layoutWidth(FILL_PARENT);
        _edPath.layoutWeight = 0;
        _edPath.onPathSelectionListener = &onPathSelected;
        HorizontalLayout fnlayout = new HorizontalLayout();
        fnlayout.layoutWidth(FILL_PARENT);
        _edFilename = new EditLine("filename");
        _edFilename.layoutWidth(FILL_PARENT);
        _edFilename.setDefaultPopupMenu();
        if (_flags & FileDialogFlag.SelectDirectory) {
            _edFilename.visibility = Visibility.Gone;
        }

        //_edFilename.layoutWeight = 0;
        fnlayout.addChild(_edFilename);
        if (_filters.length) {
            dstring[] filterLabels;
            foreach(f; _filters)
                filterLabels ~= f.label.value;
            _cbFilters = new ComboBox("filter", filterLabels);
            _cbFilters.selectedItemIndex = _filterIndex;
            _cbFilters.itemClick = delegate(Widget source, int itemIndex) {
                _filterIndex = itemIndex;
                reopenDirectory();
                return true;
            };
            _cbFilters.layoutWidth(WRAP_CONTENT);
            _cbFilters.layoutWeight(0);
            //_cbFilters.backgroundColor = 0xFFC0FF;
            fnlayout.addChild(_cbFilters);
            //fnlayout.backgroundColor = 0xFFFFC0;
        }

        _fileList = new StringGridWidget("files");
        _fileList.styleId = STYLE_FILE_DIALOG_GRID;
        _fileList.layoutWidth(FILL_PARENT).layoutHeight(FILL_PARENT);
        _fileList.fullColumnOnLeft(false);
        _fileList.fullRowOnTop(false);
        _fileList.resize(4, 3);
        _fileList.setColTitle(0, UIString.fromRaw(" "));
        updateColumnHeaders();
        _fileList.showRowHeaders = false;
        _fileList.rowSelect = true;
        _fileList.multiSelect = _allowMultipleFiles;
        _fileList.cellPopupMenu = &getCellPopupMenu;
        _fileList.menuItemAction = &handleAction;
        _fileList.minVisibleRows = 10;
        _fileList.minVisibleCols = 4;
        _fileList.headerCellClicked = &onHeaderCellClicked;

        _fileList.keyEvent = delegate(Widget source, KeyEvent event) {
            if (_shortcutHelper.onKeyEvent(event))
                locateFileInList(_shortcutHelper.text);
            return false;
        };

        rightPanel.addChild(_edPath);
        rightPanel.addChild(_fileList);
        rightPanel.addChild(fnlayout);


        addChild(content);
        if (_flags & FileDialogFlag.EnableCreateDirectory) {
            addChild(createButtonsPanel([ACTION_CREATE_DIRECTORY, cast(immutable)_action, ACTION_CANCEL], 1, 1));
        } else {
            addChild(createButtonsPanel([cast(immutable)_action, ACTION_CANCEL], 0, 0));
        }

        _fileList.customCellAdapter = this;
        _fileList.cellActivated = delegate(GridWidgetBase source, int col, int row) {
            onItemActivated(row);
        };
        _fileList.cellSelected = delegate(GridWidgetBase source, int col, int row) {
            onItemSelected(row);
        };

        if (_path.empty || !_path.exists || !_path.isDir) {
            _path = currentDir;
            if (!_path.exists || !_path.isDir)
                _path = homePath;
        }
        openDirectory(_path, _filename);
        _fileList.layoutHeight = FILL_PARENT;

        // set default file name if specified by user
        if (defaultFilename.length != 0)
            _edFilename.text = toUTF32(baseName(defaultFilename));
    }

    /// get sort order suffix for column title
    deprecated("FileDialog shows the sort order with StringGridWidget.setColSortIndicator (#1076)")
    protected UIString appendSortOrderSuffix(UIString columnName, FileListSortOrder arrowUp, FileListSortOrder arrowDown)
    {
        if (_sortOrder == arrowUp)
            return UIString.fromRaw(columnName ~ UIString.fromRaw(" ▲"d));
        if (_sortOrder == arrowDown)
            return UIString.fromRaw(columnName ~ UIString.fromRaw(" ▼"d));
        return columnName;
    }

    /// sort indicator of a column: up for the descending order, down for the ascending one (as before with " ▲"/" ▼")
    protected SortIndicator sortIndicator(FileListSortOrder arrowUp, FileListSortOrder arrowDown) {
        if (_sortOrder == arrowUp)
            return SortIndicator.Up;
        if (_sortOrder == arrowDown)
            return SortIndicator.Down;
        return SortIndicator.None;
    }

    protected void updateColumnHeaders() {
        _fileList.setColTitle(1, UIString.fromId("COL_NAME"c));
        _fileList.setColTitle(2, UIString.fromId("COL_SIZE"c));
        _fileList.setColTitle(3, UIString.fromId("COL_MODIFIED"c));
        _fileList.setColSortIndicator(1, sortIndicator(FileListSortOrder.NAME_DESC, FileListSortOrder.NAME));
        _fileList.setColSortIndicator(2, sortIndicator(FileListSortOrder.SIZE_DESC, FileListSortOrder.SIZE));
        _fileList.setColSortIndicator(3, sortIndicator(FileListSortOrder.TIMESTAMP_DESC, FileListSortOrder.TIMESTAMP));
    }

    protected void onHeaderCellClicked(GridWidgetBase source, int col, int row) {
        debug Log.d("onHeaderCellClicked col=", col, " row=", row);
        if (row == 0 && col >= 2 && col <= 4) {
            // 2=NAME, 3=SIZE, 4=MODIFIED
            changeSortOrder(col);
        }
    }

    protected TextTypingShortcutHelper _shortcutHelper;

    /// Set widget rectangle to specified value and layout widget contents. (Step 2 of two phase layout).
    override void layout(Rect rc) {
        super.layout(rc);
        autofitGrid();
    }


    ///// Measure widget according to desired width and height constraints. (Step 1 of two phase layout).
    //override void measure(int parentWidth, int parentHeight) {
    //    super.measure(parentWidth, parentHeight);
    //    for(int i = 0; i < childCount; i++) {
    //        Widget w = child(i);
    //        Log.d("id=", w.id, " measuredHeight=", w.measuredHeight );
    //        for (int j = 0; j < w.childCount; j++) {
    //            Widget w2 = w.child(j);
    //            Log.d("    id=", w2.id, " measuredHeight=", w.measuredHeight );
    //        }
    //    }
    //    Log.d("this id=", id, " measuredHeight=", measuredHeight);
    //}

    override void onShow() {
        _fileList.setFocus();
    }
}

interface OnPathSelectionHandler {
    bool onPathSelected(string path);
}

class FilePathPanelItem : HorizontalLayout {
    protected string _path;
    protected TextWidget _text;
    protected ImageButton _button;
    Listener!OnPathSelectionHandler onPathSelectionListener;
    this(string path) {
        super(null);
        styleId = STYLE_LIST_ITEM;
        _path = path;
        string fname = isRoot(path) ? path : baseName(path);
        _text = new TextWidget(null, toUTF32(fname));
        _text.styleId = STYLE_BUTTON_TRANSPARENT;
        _text.clickable = true;
        _text.click = &onTextClick;
        //_text.backgroundColor = 0xC0FFFF;
        _text.state = State.Parent;
        _button = new ImageButton(null, ATTR_SCROLLBAR_BUTTON_RIGHT);
        _button.styleId = STYLE_BUTTON_TRANSPARENT;
        _button.focusable = false;
        _button.click = &onButtonClick;
        //_button.backgroundColor = 0xC0FFC0;
        _button.state = State.Parent;
        trackHover(true);
        addChild(_text);
        addChild(_button);
        margins(Rect(scaledPixels(3), 0, scaledPixels(3), 0)); // 3 px at 100% (#840)
    }

    private bool onTextClick(Widget src) {
        if (onPathSelectionListener.assigned)
            return onPathSelectionListener(_path);
        return false;
    }
    private bool onButtonClick(Widget src) {
        // show popup menu with subdirs
        DirEntry[] entries;
        try {
            AttrFilter attrFilter = AttrFilter.dirs | AttrFilter.parent;
            entries = listDirectory(_path, attrFilter);
        } catch(Exception e) {
            return false;
        }
        if (entries.length == 0)
            return false;
        MenuItem dirs = new MenuItem();
        int itemId = 25000;
        foreach(ref DirEntry e; entries) {
            string fullPath = e.name;
            string d = baseName(fullPath);
            Action a = new Action(itemId++, toUTF32(d));
            a.stringParam = fullPath;
            MenuItem item = new MenuItem(a);
            item.menuItemAction = delegate(const Action action) {
                if (onPathSelectionListener.assigned)
                    return onPathSelectionListener(action.stringParam);
                return false;
            };
            dirs.add(item);
        }
        PopupMenu menuWidget = new PopupMenu(dirs);
        PopupWidget popup = window.showPopup(menuWidget, this, PopupAlign.Below);
        popup.flags = PopupFlags.CloseOnClickOutside;
        return true;
    }
}

/// Panel with buttons - path segments - for fast navigation to subdirs.
class FilePathPanelButtons : WidgetGroupDefaultDrawing {
    protected string _path;
    Listener!OnPathSelectionHandler onPathSelectionListener;
    protected bool onPathSelected(string path) {
        if (onPathSelectionListener.assigned) {
            return onPathSelectionListener(path);
        }
        return false;
    }
    this(string ID = null) {
        super(ID);
        layoutWidth = FILL_PARENT;
        clickable = true;
    }
    protected void initialize(string path) {
        _path = path;
        removeItems();
        string itemPath = path;
        for (;;) {
            FilePathPanelItem item = new FilePathPanelItem(itemPath);
            item.onPathSelectionListener = &onPathSelected;
            addChild(item);
            if (isRoot(itemPath)) {
                break;
            }
            itemPath = parentDir(itemPath);
        }
    }
    /// Remove current path items.
    ///
    /// initialize() is usually called from a click handler of one of the current items
    /// (FilePathPanelItem.onTextClick), while that item is still handling the mouse event.
    /// Destroying the items immediately crashes on double click (#702), so when the panel
    /// is attached to a window, the items are detached now and destroyed later.
    private void removeItems() {
        Window w = window;
        if (!w) {
            _children.clear();
            return;
        }
        for (int i = 0; i < _children.count; i++) {
            Widget item = _children.get(i);
            item.parent = null;
            w.queueWidgetDestroy(item);
        }
        _children.clear(false);
    }
    /// empty space kept free after the path items in a width (without margins and padding): 1/20 of it, at least 4 and
    /// at most 40 points, or character cells in console builds (#1009)
    protected static int reservedForEmptySpace(int width) {
        static if (WIDGET_STYLE_CONSOLE)
            return clamp(width / 20, 4, 40);
        else
            return clamp(width / 20, 4.pointsToPixels, 40.pointsToPixels);
    }

    /// Measure widget according to desired width and height constraints. (Step 1 of two phase layout).
    override void measure(int parentWidth, int parentHeight) {
        Rect m = margins;
        Rect p = padding;

        // calc size constraints for children
        int pwidth = 0;
        int pheight = 0;
        if (parentWidth != SIZE_UNSPECIFIED)
            pwidth = parentWidth - (m.left + m.right + p.left + p.right);

        if (parentHeight != SIZE_UNSPECIFIED)
            pheight = parentHeight - (m.top + m.bottom + p.top + p.bottom);
        // an unspecified width gives the minimum: the first item and the reserved space; counting all items would
        // make a dialog sized from this measure as wide as the whole path (#1009)
        immutable bool unlimited = parentWidth == SIZE_UNSPECIFIED;

        Point sz;
        sz.x += unlimited ? reservedForEmptySpace(int.max) : reservedForEmptySpace(pwidth);
        // measure children
        bool exceeded = false;
        for (int i = 0; i < _children.count; i++) {
            Widget item = _children.get(i);
            item.measure(unlimited ? SIZE_UNSPECIFIED : pwidth,
                         parentHeight == SIZE_UNSPECIFIED ? SIZE_UNSPECIFIED : pheight);
            if (sz.y < item.measuredHeight)
                sz.y = item.measuredHeight;
            if (unlimited || sz.x + item.measuredWidth > pwidth) {
                exceeded = true;
            }
            if (!exceeded || i == 0) // at least one item must be measured
                sz.x += item.measuredWidth;
        }
        measuredContent(parentWidth, parentHeight, sz.x, sz.y);
    }
    /// Set widget rectangle to specified value and layout widget contents. (Step 2 of two phase layout).
    override void layout(Rect rc) {
        //Log.d("tabControl.layout enter");
        _needLayout = false;
        if (visibility == Visibility.Gone) {
            return;
        }
        _pos = rc;
        applyMargins(rc);
        applyPadding(rc);

        // the same rule as measure(): the items fit in the width without the reserved space (#1009)
        int maxw = max(0, rc.width - reservedForEmptySpace(rc.width));
        int totalw = 0;
        int visibleItems = 0;
        bool exceeded = false;
        // measure and update visibility
        for (int i = 0; i < _children.count; i++) {
            Widget item = _children.get(i);
            item.visibility = Visibility.Visible;
            item.measure(rc.width, rc.height);
            if (totalw + item.measuredWidth > maxw) {
                exceeded = true;
            }
            if (!exceeded || i == 0) { // at least one item must be visible
                totalw += item.measuredWidth;
                visibleItems++;
            } else
                item.visibility = Visibility.Gone;
        }
        // layout visible items
        // backward order
        Rect itemRect = rc;
        for (int i = visibleItems - 1; i >= 0; i--) {
            Widget item = _children.get(i);
            int w = item.measuredWidth;
            if (i == visibleItems - 1 && w > maxw)
                w = maxw;
            itemRect.right = itemRect.left + w;
            item.layout(itemRect);
            itemRect.left += w;
        }

    }


}

interface PathSelectedHandler {
    bool onPathSelected(string path);
}

/// The path the user means by `name`, typed while the directory `dir` is shown: a full path stays as it is, `~` is the
/// home directory, other names are in `dir` (#1524)
private string enteredPath(string dir, string name) {
    if (name == "~" || name.startsWith("~/") || name.startsWith("~" ~ dirSeparator))
        name = homePath ~ name[1 .. $];
    version (Windows)
        if (name.length == 2 && name[1] == ':')
            name ~= dirSeparator; // a drive: std.path would append "D:" to `dir`
    version (Posix) {
        import std.algorithm.searching : canFind;
        // ".." after a symbolic link is the parent of the link's target: left to the system
        if (name.pathSplitter.canFind(".."))
            return buildPath(dir, name);
    }
    return buildNormalizedPath(dir, name);
}

/// ditto, for the file name field: a file named `~` can be selected in the list
private string selectedFilePath(string dir, string name) {
    if (name == "~" && exists(buildPath(dir, name)))
        return buildNormalizedPath(dir, name);
    return enteredPath(dir, name);
}

unittest {
    import std.conv : to;
    import std.process : thisProcessID;
    string dir = buildNormalizedPath(tempDir, "dlangui-filedialog-test-" ~ thisProcessID.to!string);
    mkdirRecurse(dir);
    scope (exit) rmdirRecurse(dir);
    assert(selectedFilePath(dir, "~") == buildNormalizedPath(homePath));
    std.file.write(buildPath(dir, "~"), "");
    assert(selectedFilePath(dir, "~") == buildPath(dir, "~"));
    assert(selectedFilePath(dir, "a") == buildPath(dir, "a"));
}

unittest {
    version (Windows) {
        assert(enteredPath(`C:\a`, `b.d`) == `C:\a\b.d`);
        assert(enteredPath(`C:\a`, `D:\x\b.d`) == `D:\x\b.d`);
        assert(enteredPath(`C:\a`, `D:`) == `D:\`);
        assert(enteredPath(`C:\a`, `D:/x/b.d`) == `D:\x\b.d`);
        assert(enteredPath(`C:\a`, `\x\b.d`) == `C:\x\b.d`);
        assert(enteredPath(`C:\a`, `\\server\share\b.d`) == `\\server\share\b.d`);
    } else {
        assert(enteredPath("/a", "b.d") == "/a/b.d");
        assert(enteredPath("/", "b.d") == "/b.d");
        assert(enteredPath("/a", "link/../b.d") == "/a/link/../b.d"); // not "/a/b.d"
        assert(enteredPath("/a", "./b..d") == "/a/b..d");
        assert(enteredPath("/a", "/x/b.d") == "/x/b.d");
        assert(enteredPath("/a", "~b") == "/a/~b"); // a file name
    }
    assert(enteredPath("/a", "~") == buildNormalizedPath(homePath));
    assert(enteredPath("/a", "~/b.d") == buildNormalizedPath(homePath, "b.d"));
}

/// Panel - either path segment buttons or text editor line
class FilePathPanel : FrameLayout {
    Listener!OnPathSelectionHandler onPathSelectionListener;
    static const ID_SEGMENTS = "SEGMENTS";
    static const ID_EDITOR = "ED_PATH";
    protected FilePathPanelButtons _segments;
    protected EditLine _edPath;
    protected string _path;
    Signal!PathSelectedHandler pathListener;
    this(string ID = null) {
        super(ID);
        _segments = new FilePathPanelButtons(ID_SEGMENTS);
        _edPath = new EditLine(ID_EDITOR);
        _edPath.layoutWidth = FILL_PARENT;
        _edPath.enterKey = &onEnterKey;
        _edPath.focusChange = &onEditorFocusChanged;
        _segments.click = &onSegmentsClickOutside;
        _segments.onPathSelectionListener = &onPathSelected;
        addChild(_segments);
        addChild(_edPath);
    }

    void setDefaultPopupMenu() {
        _edPath.setDefaultPopupMenu();
    }

    protected bool onEditorFocusChanged(Widget source, bool focused) {
        if (!focused) {
            _edPath.text = toUTF32(_path);
            showChild(ID_SEGMENTS);
        }
        return true;
    }
    protected bool onPathSelected(string path) {
        if (onPathSelectionListener.assigned) {
            if (exists(path))
                return onPathSelectionListener(path);
        }
        return false;
    }
    protected bool onSegmentsClickOutside(Widget w) {
        // switch to editor
        _edPath.text = toUTF32(_path);
        showChild(ID_EDITOR);
        _edPath.setFocus();
        return true;
    }
    protected bool onEnterKey(EditWidgetBase editor) {
        string fn = buildNormalizedPath(enteredPath(_path, toUTF8(_edPath.text)));
        if (exists(fn) && isDir(fn))
            onPathSelected(fn);
        return true;
    }

    @property void path(string value) {
        _segments.initialize(value);
        _edPath.text = toUTF32(value);
        _path = value;
        showChild(ID_SEGMENTS);
    }
    @property string path() {
        return _path;
    }
}

class FileNameEditLine : HorizontalLayout {
    protected EditLine _edFileName;
    protected Button _btn;
    protected string[string] _filetypeIcons;
    protected dstring _caption;
    protected uint _fileDialogFlags = DialogFlag.Modal | DialogFlag.Resizable | FileDialogFlag.FileMustExist | FileDialogFlag.EnableCreateDirectory;
    protected FileFilterEntry[] _filters;
    protected int _filterIndex;

    /// Modified state change listener (e.g. content has been saved, or first time modified after save)
    Signal!ModifiedStateListener modifiedStateChange;
    /// editor content is changed
    Signal!EditableContentChangeListener contentChange;

    @property ref Signal!EditorActionHandler editorAction() {
        return _edFileName.editorAction;
    }

    /// handle Enter key press inside line editor
    @property ref Signal!EnterKeyHandler enterKey() {
        return _edFileName.enterKey;
    }

    void setDefaultPopupMenu() {
        _edFileName.setDefaultPopupMenu();
    }

    this(string ID = null) {
        super(ID);
        _caption = UIString.fromId("TITLE_OPEN_FILE"c).value;
        _edFileName = new EditLine("FileNameEditLine_edFileName");
        _edFileName.minWidth(WIDGET_STYLE_CONSOLE ? 16 : makePointSize(150)); // 200 px at 100% (#840)
        _edFileName.layoutWidth = FILL_PARENT;
        _btn = new Button("FileNameEditLine_btnFile", "..."d);
        _btn.styleId = STYLE_BUTTON_NOMARGINS;
        _btn.layoutWeight = 0;
        _btn.click = delegate(Widget src) {
            FileDialog dlg = new FileDialog(UIString.fromRaw(_caption), window, null, _fileDialogFlags);
            foreach(key, value; _filetypeIcons)
                dlg.filetypeIcons[key] = value;
            dlg.filters = _filters;
            dlg.dialogResult = delegate(Dialog dlg, const Action result) {
                if (result.id == ACTION_OPEN.id || result.id == ACTION_OPEN_DIRECTORY.id) {
                    _edFileName.text = toUTF32(result.stringParam);
                    if (contentChange.assigned)
                        contentChange(_edFileName.content);
                }
            };
            string path = toUTF8(_edFileName.text);
            if (!path.empty) {
                if (exists(path) && isFile(path)) {
                    dlg.path = dirName(path);
                    dlg.filename = baseName(path);
                } else if (exists(path) && isDir(path)) {
                    dlg.path = path;
                }
            }
            dlg.show();
            return true;
        };
        _edFileName.contentChange = delegate(EditableContent content) {
            if (contentChange.assigned)
                contentChange(content);
        };
        _edFileName.modifiedStateChange = delegate(Widget src, bool modified) {
            if (modifiedStateChange.assigned)
                modifiedStateChange(src, modified);
        };
        addChild(_edFileName);
        addChild(_btn);
    }

    @property uint fileDialogFlags() { return _fileDialogFlags; }
    @property void fileDialogFlags(uint f) { _fileDialogFlags = f; }

    @property dstring caption() { return _caption; }
    @property void caption(dstring s) { _caption = s; }

    /// returns widget content text (override to support this)
    override @property dstring text() const { return _edFileName.text; }
    /// sets widget content text (override to support this)
    override @property Widget text(dstring s) { _edFileName.text = s; return this; }
    /// sets widget content text (override to support this)
    override @property Widget text(UIString s) { _edFileName.text = s.value; return this; }

    /// mapping of file extension to icon resource name, e.g. ".txt": "text-plain"
    @property ref string[string] filetypeIcons() { return _filetypeIcons; }

    /// filter list for file type filter combo box
    @property FileFilterEntry[] filters() {
        return _filters;
    }

    /// filter list for file type filter combo box
    @property void filters(FileFilterEntry[] values) {
        _filters = values;
    }

    /// add new filter entry
    void addFilter(FileFilterEntry value) {
        _filters ~= value;
    }

    /// filter index
    @property int filterIndex() {
        return _filterIndex;
    }

    /// filter index
    @property void filterIndex(int index) {
        _filterIndex = index;
    }

    @property bool readOnly() { return _edFileName.readOnly; }
    @property void readOnly(bool f) { _edFileName.readOnly = f; }

    override void layout(Rect rc) {
        super.layout(rc);
        if (visibility == Visibility.Gone)
            return;
        // the edit line frame is inset by its margins, the "..." button has none:
        // give the button the same top and bottom as the edit line frame
        Rect ed = _edFileName.pos;
        Rect m = _edFileName.margins;
        Rect btnRc = _btn.pos;
        btnRc.top = ed.top + m.top;
        btnRc.bottom = ed.bottom - m.bottom;
        if (btnRc.bottom > btnRc.top && btnRc != _btn.pos)
            _btn.layout(btnRc);
    }
}

class DirEditLine : FileNameEditLine {
    this(string ID = null) {
        super(ID);
        _fileDialogFlags = DialogFlag.Modal | DialogFlag.Resizable
            | FileDialogFlag.FileMustExist | FileDialogFlag.SelectDirectory | FileDialogFlag.EnableCreateDirectory;
        _caption = UIString.fromId("ACTION_SELECT_DIRECTORY"c);
    }
}

//import dlangui.widgets.metadata;
//mixin(registerWidgets!(FileNameEditLine, DirEditLine)());

// path items: measure() and layout() reserve the same empty space; an unspecified width gives the minimum (#1009)
static if (!WIDGET_STYLE_CONSOLE) unittest {
    import dlangui.widgets.styles : useTestTheme;
    auto _ = useTestTheme();
    immutable int savedDpi = overrideScreenDPI;
    scope(exit) overrideScreenDPI = savedDpi;
    overrideScreenDPI = BASE_DPI;

    // 1/20 of the width, 4..40 points (5..53 pixels at 96 DPI)
    assert(FilePathPanelButtons.reservedForEmptySpace(1000) == 50);
    assert(FilePathPanelButtons.reservedForEmptySpace(2000) == 53);
    assert(FilePathPanelButtons.reservedForEmptySpace(40) == 5);

    auto panel = new FilePathPanelButtons();
    scope(exit) destroy(panel);
    foreach (i; 0 .. 5) // items of 100 pixels instead of path buttons (no fonts in unittests)
        panel.addChild(new Widget(null).minWidth(100).minHeight(20));
    int visibleItems() {
        int n = 0;
        foreach (i; 0 .. panel.childCount)
            if (panel.child(i).visibility == Visibility.Visible)
                n++;
        return n;
    }
    // unspecified width: the first item, measured without a width limit, and the largest reserved space (before:
    // only the reserved space, the items were measured at width 0)
    panel.measure(SIZE_UNSPECIFIED, SIZE_UNSPECIFIED);
    assert(panel.measuredWidth == 53 + 100);
    // 310 pixels, 15 reserved: 2 items fit, in measure() and layout() (layout() showed 3)
    panel.measure(310, 100);
    panel.layout(Rect(0, 0, 310, 20));
    assert(visibleItems == 2);
}
