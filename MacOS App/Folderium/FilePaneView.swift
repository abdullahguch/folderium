import SwiftUI
import AppKit
import Darwin
import QuickLookThumbnailing
import UniformTypeIdentifiers

struct FilePaneView: View {
    @AppStorage("folderium.softDarkThemeEnabled") private var softDarkThemeEnabled: Bool = false
    @AppStorage("folderium.globalFontSize") private var globalFontSize: Double = 12
    @AppStorage("folderium.filePaneColumnsLayout") private var columnLayoutRaw: String = ""
    @AppStorage private var sortOrderRaw: String
    @AppStorage private var sortDirectionRaw: String
    @AppStorage private var displayModeRaw: String
    @Binding var path: URL
    @Binding var selection: Set<URL>
    @Binding var searchText: String
    @Binding var isSearching: Bool
    let showHiddenFiles: Bool
    let title: String
    let isActive: Bool
    let onOpenInTerminal: () -> Void
    let refreshTrigger: UUID
    let watcherSuppressedDirectoryPaths: Set<String>
    let onSuppressDirectoryWatcher: (URL) -> Void
    let onBulkCompress: () -> Void
    let canNavigateBack: Bool
    let canNavigateForward: Bool
    let onNavigateBack: () -> Void
    let onNavigateForward: () -> Void
    let onNavigateUp: () -> Void
    let canPasteFromClipboard: () -> Bool
    let onPasteIntoPath: (URL?) -> Void
    let onRecordMoveBatch: (_ title: String, _ pairs: [(from: URL, to: URL)]) -> Void
    let onDisplayedURLsChange: ([URL]) -> Void
    let onFocus: () -> Void
    @Binding var scrollToAndEditURL: URL?
    @Binding var scrollToURL: URL?
    
    @State private var files: [FileItem] = []
    @State private var displayedFiles: [FileItem] = []
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var columnOrder: [FileColumn] = FileColumn.defaultOrder
    @State private var hiddenColumns: Set<FileColumn> = []
    @State private var columnWidths: [FileColumn: CGFloat] = FileColumn.defaultWidths
    @State private var resizingColumn: FileColumn?
    @State private var resizeStartWidth: CGFloat?
    @State private var draggedColumn: FileColumn?
    @State private var dragOverColumn: FileColumn?
    @State private var tableWidth: CGFloat = 0
    @State private var isEditingPathBar: Bool = false
    @FocusState private var isPathFieldFocused: Bool
    @State private var pathInput: String = ""
    @State private var searchDebounceTask: Task<Void, Never>?
    @State private var directoryWatcher: DirectoryWatcher?
    @State private var watcherDebounceTask: Task<Void, Never>?
    @State private var inlineRenamingURL: URL?
    @State private var inlineRenameText: String = ""
    @State private var lastPlainClickURL: URL?
    @State private var lastPlainClickTimestamp: Date?
    @State private var keyboardSelectionAnchor: URL?
    @State private var keyboardSelectionFocus: URL?
    @State private var isAdvancedSearchEnabled: Bool = false
    @State private var advancedSearchQuery: String = ""
    @State private var advancedSearchInContents: Bool = false
    @State private var advancedSearchRegex: Bool = false
    @State private var advancedSearchCaseSensitive: Bool = false
    @State private var advancedSearchFileTypes: String = ""
    @State private var advancedSearchResults: [SearchResult] = []
    @State private var advancedSearchIsRunning: Bool = false
    @State private var advancedSearchError: String?
    @State private var advancedSearchTask: Task<Void, Never>?
    @State private var advancedSelectedResult: URL?
    @State private var showDirectoryTree: Bool = true
    @State private var treeHeight: CGFloat = 175
    @State private var treeDragStartHeight: CGFloat?
    private static let internalDragPrefix = "folderium-internal-drag-v1"
    
    private enum DragFileOperation: Equatable {
        case move
        case copy
    }
    
    enum SortOrder: String, CaseIterable {
        case name, type, fileExtension, size, modified, created, permissions
        
        var displayName: String {
            switch self {
            case .name: return "Name"
            case .type: return "Type"
            case .fileExtension: return "Extension"
            case .size: return "Size"
            case .modified: return "Date Modified"
            case .created: return "Date Created"
            case .permissions: return "Permissions"
            }
        }
    }
    
    enum SortDirection: String {
        case ascending, descending
    }
    
    enum DisplayMode: String, CaseIterable {
        case list
        case gallerySmall
        case galleryLarge
        
        var title: String {
            switch self {
            case .list: return "List"
            case .gallerySmall: return "Gallery (Small)"
            case .galleryLarge: return "Gallery (Large)"
            }
        }
        
        var pickerIcon: String {
            switch self {
            case .list: return "list.bullet"
            case .gallerySmall: return "square.grid.2x2"
            case .galleryLarge: return "square.grid.3x3.fill"
            }
        }
        
        var isGallery: Bool {
            self != .list
        }
    }
    
    init(
        paneStorageID: String,
        path: Binding<URL>,
        selection: Binding<Set<URL>>,
        searchText: Binding<String>,
        isSearching: Binding<Bool>,
        showHiddenFiles: Bool,
        title: String,
        isActive: Bool,
        onOpenInTerminal: @escaping () -> Void,
        refreshTrigger: UUID,
        watcherSuppressedDirectoryPaths: Set<String>,
        onSuppressDirectoryWatcher: @escaping (URL) -> Void,
        onBulkCompress: @escaping () -> Void,
        canNavigateBack: Bool,
        canNavigateForward: Bool,
        onNavigateBack: @escaping () -> Void,
        onNavigateForward: @escaping () -> Void,
        onNavigateUp: @escaping () -> Void,
        canPasteFromClipboard: @escaping () -> Bool,
        onPasteIntoPath: @escaping (URL?) -> Void,
        onRecordMoveBatch: @escaping (_ title: String, _ pairs: [(from: URL, to: URL)]) -> Void,
        onDisplayedURLsChange: @escaping ([URL]) -> Void,
        onFocus: @escaping () -> Void,
        scrollToAndEditURL: Binding<URL?> = .constant(nil),
        scrollToURL: Binding<URL?> = .constant(nil)
    ) {
        _sortOrderRaw = AppStorage(wrappedValue: SortOrder.name.rawValue, "folderium.\(paneStorageID).sortOrder")
        _sortDirectionRaw = AppStorage(wrappedValue: SortDirection.ascending.rawValue, "folderium.\(paneStorageID).sortDirection")
        _displayModeRaw = AppStorage(wrappedValue: DisplayMode.list.rawValue, "folderium.\(paneStorageID).displayMode")
        _path = path
        _selection = selection
        _searchText = searchText
        _isSearching = isSearching
        _scrollToAndEditURL = scrollToAndEditURL
        _scrollToURL = scrollToURL
        self.showHiddenFiles = showHiddenFiles
        self.title = title
        self.isActive = isActive
        self.onOpenInTerminal = onOpenInTerminal
        self.refreshTrigger = refreshTrigger
        self.watcherSuppressedDirectoryPaths = watcherSuppressedDirectoryPaths
        self.onSuppressDirectoryWatcher = onSuppressDirectoryWatcher
        self.onBulkCompress = onBulkCompress
        self.canNavigateBack = canNavigateBack
        self.canNavigateForward = canNavigateForward
        self.onNavigateBack = onNavigateBack
        self.onNavigateForward = onNavigateForward
        self.onNavigateUp = onNavigateUp
        self.canPasteFromClipboard = canPasteFromClipboard
        self.onPasteIntoPath = onPasteIntoPath
        self.onRecordMoveBatch = onRecordMoveBatch
        self.onDisplayedURLsChange = onDisplayedURLsChange
        self.onFocus = onFocus
    }
    
    private var sortOrder: SortOrder {
        SortOrder(rawValue: sortOrderRaw) ?? .name
    }
    
    private var sortDirection: SortDirection {
        SortDirection(rawValue: sortDirectionRaw) ?? .ascending
    }
    
    private var displayMode: DisplayMode {
        DisplayMode(rawValue: displayModeRaw) ?? .list
    }
    
    private var galleryThumbnailSize: CGFloat {
        displayMode == .galleryLarge ? 128 : 72
    }
    
    private var galleryGridItems: [GridItem] {
        let cellWidth: CGFloat = displayMode == .galleryLarge ? 156 : 96
        return [GridItem(.adaptive(minimum: cellWidth, maximum: cellWidth), spacing: 12)]
    }

    enum FileColumn: String, CaseIterable, Hashable {
        case name, type, fileExtension, size, modified, created, permissions

        static let defaultOrder: [FileColumn] = [.name, .type, .fileExtension, .size, .modified, .created, .permissions]
        static let defaultHidden: Set<FileColumn> = [.type, .fileExtension, .created, .permissions]
        static let defaultWidths: [FileColumn: CGFloat] = [
            .name: 340,
            .type: 120,
            .fileExtension: 72,
            .size: 76,
            .modified: 126,
            .created: 126,
            .permissions: 132
        ]

        var title: String {
            switch self {
            case .name: return "Name"
            case .type: return "Kind / Type"
            case .fileExtension: return "Extension"
            case .size: return "Size"
            case .modified: return "Date Modified"
            case .created: return "Date Created"
            case .permissions: return "Permissions"
            }
        }

        var minWidth: CGFloat {
            switch self {
            case .name: return 150
            case .type: return 96
            case .fileExtension: return 62
            case .size: return 64
            case .modified: return 114
            case .created: return 114
            case .permissions: return 124
            }
        }
    }

    private struct PersistedColumnsLayout: Codable {
        let order: [String]
        let hidden: [String]
        let widths: [String: Double]
    }

    private var paneBaseFont: Font {
        .system(size: CGFloat(globalFontSize))
    }

    private var paneSmallFont: Font {
        .system(size: CGFloat(max(globalFontSize - 2, 10)))
    }

    private var paneTinyFont: Font {
        .system(size: CGFloat(max(globalFontSize - 3, 9)))
    }
    
        private func compareFiles(first: FileItem, second: FileItem) -> Bool {
            let comparison = getComparisonResult(first: first, second: second)
            return sortDirection == .ascending ? comparison == .orderedAscending : comparison == .orderedDescending
        }
        
        private func getComparisonResult(first: FileItem, second: FileItem) -> ComparisonResult {
            switch sortOrder {
            case .name:
                return first.name.localizedCaseInsensitiveCompare(second.name)
            case .type:
                return first.localizedType.localizedCaseInsensitiveCompare(second.localizedType)
            case .fileExtension:
                return first.fileExtension.localizedCaseInsensitiveCompare(second.fileExtension)
            case .size:
                if first.size < second.size {
                    return .orderedAscending
                } else if first.size > second.size {
                    return .orderedDescending
                } else {
                    return .orderedSame
                }
            case .modified:
                let firstDate = first.modificationDate ?? Date.distantPast
                let secondDate = second.modificationDate ?? Date.distantPast
                return firstDate.compare(secondDate)
            case .created:
                let firstDate = first.creationDate ?? Date.distantPast
                let secondDate = second.creationDate ?? Date.distantPast
                return firstDate.compare(secondDate)
            case .permissions:
                return first.permissionsDisplay.localizedCaseInsensitiveCompare(second.permissionsDisplay)
            }
        }
    
    var body: some View {
        VStack(spacing: 0) {
            searchBarView
            Divider()
            pathBarView
            if showDirectoryTree {
                LocalDirectoryTreePanelView(
                    currentPath: $path,
                    showHiddenFiles: showHiddenFiles,
                    refreshTrigger: refreshTrigger,
                    onSelectDirectory: { selectedURL in
                        onFocus()
                        path = selectedURL
                    }
                )
                .frame(height: treeHeight)

                Rectangle()
                    .fill(FolderiumTheme.separator(isSoftDark: softDarkThemeEnabled))
                    .frame(height: 5)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { value in
                                if treeDragStartHeight == nil {
                                    treeDragStartHeight = treeHeight
                                }
                                let base = treeDragStartHeight ?? treeHeight
                                treeHeight = min(max(base + value.translation.height, 95), 360)
                            }
                            .onEnded { _ in
                                treeDragStartHeight = nil
                            }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            treeHeight = 175
                        }
                    }
            }
            fileListView
        }
        .background(
            GeometryReader { geometry in
                Color.clear
                    .onAppear {
                        tableWidth = geometry.size.width
                    }
                    .onChange(of: geometry.size.width) { _, newWidth in
                        tableWidth = newWidth
                    }
            }
        )
        .clipped()
        .onAppear {
            pathInput = path.path
            loadColumnLayout()
            loadFiles()
            startDirectoryWatcher()
        }
        .onChange(of: path) { _, _ in
            // Clear selection when path changes
            selection = []
            keyboardSelectionAnchor = nil
            keyboardSelectionFocus = nil
            advancedSelectedResult = nil
            if isAdvancedSearchEnabled {
                advancedSearchResults = []
                advancedSearchError = nil
            }
            pathInput = path.path
            cancelInlineRename()
            loadFiles()
            startDirectoryWatcher()
        }
        .onChange(of: searchText) { _, _ in
            searchDebounceTask?.cancel()
            searchDebounceTask = Task {
                try? await Task.sleep(nanoseconds: 120_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    applyFiltersAndSorting()
                }
            }
        }
        .onChange(of: refreshTrigger) { _, _ in
            loadFiles(showSpinner: false)
        }
        .onChange(of: showHiddenFiles) { _, _ in
            loadFiles(showSpinner: false)
        }
        .onChange(of: sortOrderRaw) { _, _ in
            applyFiltersAndSorting()
        }
        .onChange(of: sortDirectionRaw) { _, _ in
            applyFiltersAndSorting()
        }
        .onChange(of: isAdvancedSearchEnabled) { _, _ in
            publishVisibleURLsForShortcuts()
        }
        .onChange(of: advancedSearchResults) { _, _ in
            if isAdvancedSearchEnabled {
                publishVisibleURLsForShortcuts()
            }
        }
        .onChange(of: columnLayoutRaw) { _, _ in
            loadColumnLayout()
        }
        .onKeyPress(.downArrow) {
            moveSelectionByArrow(delta: 1)
            return .handled
        }
        .onKeyPress(.upArrow) {
            moveSelectionByArrow(delta: -1)
            return .handled
        }
        .onDisappear {
            stopDirectoryWatcher()
            searchDebounceTask?.cancel()
            watcherDebounceTask?.cancel()
            advancedSearchTask?.cancel()
        }
    }
    
    @ViewBuilder
    private var searchBarView: some View {
        HStack(spacing: 8) {
            searchFieldView
                .frame(minWidth: 0, maxWidth: .infinity)
            terminalButtonView
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(FolderiumTheme.windowBackground(isSoftDark: softDarkThemeEnabled))
        .onTapGesture {
            onFocus()
        }
    }
    
    @ViewBuilder
    private var searchFieldView: some View {
        let activeSearchBinding = Binding<String>(
            get: { isAdvancedSearchEnabled ? advancedSearchQuery : searchText },
            set: { newValue in
                if isAdvancedSearchEnabled {
                    advancedSearchQuery = newValue
                } else {
                    searchText = newValue
                }
            }
        )
        
        HStack {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.secondary)
            
            TextField(
                isAdvancedSearchEnabled ? "Advanced search in \(path.lastPathComponent.isEmpty ? title.lowercased() : path.lastPathComponent)..." : "Search in \(title.lowercased())...",
                text: activeSearchBinding,
                onEditingChanged: { isEditing in
                if isEditing {
                    onFocus()
                }
            })
                .textFieldStyle(.plain)
                .frame(minWidth: 0, maxWidth: .infinity)
                .onSubmit {
                    if isAdvancedSearchEnabled {
                        runAdvancedSearch()
                    } else {
                        performSearch()
                    }
                }
                .onChange(of: activeSearchBinding.wrappedValue) { _, _ in
                    onFocus()
                }
            
            Button(isAdvancedSearchEnabled ? "Basic" : "Advanced") {
                isAdvancedSearchEnabled.toggle()
                if isAdvancedSearchEnabled {
                    advancedSearchQuery = searchText
                    advancedSearchResults = []
                    advancedSearchError = nil
                } else {
                    advancedSearchTask?.cancel()
                    advancedSearchIsRunning = false
                }
            }
            .buttonStyle(.borderless)
            .fixedSize(horizontal: true, vertical: false)
            
            if !(isAdvancedSearchEnabled ? advancedSearchQuery : searchText).isEmpty {
                Button("Clear") {
                    if isAdvancedSearchEnabled {
                        advancedSearchQuery = ""
                        advancedSearchResults = []
                        advancedSearchError = nil
                        advancedSelectedResult = nil
                    } else {
                        searchText = ""
                        isSearching = false
                    }
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(FolderiumTheme.controlBackground(isSoftDark: softDarkThemeEnabled))
        .cornerRadius(6)
        .onTapGesture {
            onFocus()
        }
    }
    
    @ViewBuilder
    private var terminalButtonView: some View {
        Button("Open in Terminal") {
            onOpenInTerminal()
        }
        .buttonStyle(.bordered)
        .onTapGesture {
            onFocus()
        }
    }
    
    @ViewBuilder
    private var pathBarView: some View {
        HStack(spacing: 8) {
            Button {
                onNavigateBack()
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.bordered)
            .disabled(!canNavigateBack)
            
            Button {
                onNavigateForward()
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.bordered)
            .disabled(!canNavigateForward)
            
            Button {
                onNavigateUp()
            } label: {
                Image(systemName: "arrow.up")
            }
            .buttonStyle(.bordered)
            
            if isEditingPathBar {
                TextField("Enter path", text: $pathInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: CGFloat(globalFontSize), design: .monospaced))
                    .focused($isPathFieldFocused)
                    .onSubmit {
                        if commitPathInput() {
                            isEditingPathBar = false
                        }
                    }
                
                Button {
                    if commitPathInput() {
                        isEditingPathBar = false
                    }
                } label: {
                    Image(systemName: "checkmark")
                }
                .buttonStyle(.bordered)
                
                Button {
                    pathInput = path.path
                    isEditingPathBar = false
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.bordered)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(pathComponents.enumerated()), id: \.offset) { index, component in
                            Button(component) {
                                navigateToPath(at: index)
                            }
                            .buttonStyle(.borderless)
                            .foregroundColor(.blue)
                            
                            if index < pathComponents.count - 1 {
                                Image(systemName: "chevron.right")
                                    .font(paneTinyFont)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity)
                
                Button {
                    pathInput = path.path
                    isEditingPathBar = true
                    DispatchQueue.main.async {
                        isPathFieldFocused = true
                    }
                } label: {
                    Image(systemName: "square.and.pencil")
                }
                .buttonStyle(.bordered)
                .fixedSize(horizontal: true, vertical: false)
                .help("Edit full path")
            }

            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    showDirectoryTree.toggle()
                }
            } label: {
                Image(systemName: "list.bullet.indent")
                    .foregroundColor(showDirectoryTree ? .accentColor : .primary)
            }
            .buttonStyle(.bordered)
            .fixedSize(horizontal: true, vertical: false)
            .help(showDirectoryTree ? "Hide Directory Tree" : "Show Directory Tree")
            
            viewModePicker
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(FolderiumTheme.controlBackground(isSoftDark: softDarkThemeEnabled))
        .onTapGesture {
            onFocus()
        }
        
        Divider()
    }
    
    @ViewBuilder
    private var viewModePicker: some View {
        Menu {
            ForEach(DisplayMode.allCases, id: \.self) { mode in
                Button {
                    displayModeRaw = mode.rawValue
                } label: {
                    HStack {
                        if displayMode == mode {
                            Image(systemName: "checkmark")
                        }
                        Label(mode.title, systemImage: mode.pickerIcon)
                    }
                }
            }
        } label: {
            Image(systemName: displayMode.pickerIcon)
        }
        .buttonStyle(.bordered)
        .help("View mode")
    }
    
    @ViewBuilder
    private var fileListView: some View {
        if isAdvancedSearchEnabled {
            advancedSearchResultsView
        } else if isLoading {
            loadingView
        } else if let errorMessage = errorMessage {
            errorView(errorMessage)
        } else if displayMode.isGallery {
            fileGallery
        } else {
            fileTable
        }
    }
    
    @ViewBuilder
    private var loadingView: some View {
        VStack {
            ProgressView()
            Text("Loading...")
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    @ViewBuilder
    private func errorView(_ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 32))
                .foregroundColor(.orange)
            Text("Error")
                .font(.headline)
            Text(message)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            if message.contains("No permission") {
                Button("Grant Folder Access...") {
                    let key: PaneBookmarkKey = title == "Left Pane" ? .left : .right
                    if let accessibleURL = SandboxAccessManager.prepareNavigation(to: path, for: key) {
                        path = accessibleURL
                        loadFiles()
                    }
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    @ViewBuilder
    private var advancedSearchResultsView: some View {
        VStack(spacing: 0) {
            advancedSearchControls
            Divider()
            
            if advancedSearchIsRunning {
                VStack {
                    ProgressView()
                    Text("Searching...")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let advancedSearchError {
                errorView(advancedSearchError)
            } else if advancedSearchResults.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 26))
                        .foregroundColor(.secondary)
                    Text("No search results")
                        .foregroundColor(.secondary)
                    Text("Try a different query or toggle content search.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(advancedSearchResults) { result in
                            SearchResultRowView(
                                result: result,
                                isSelected: advancedSelectedResult == result.url,
                                onSelect: {
                                    advancedSelectedResult = result.url
                                },
                                onOpen: {
                                    openSearchResult(result)
                                }
                            )
                        }
                    }
                }
            }
            
            HStack {
                Text("\(advancedSearchResults.count) result(s)")
                    .font(paneTinyFont)
                    .foregroundColor(.secondary)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(FolderiumTheme.controlBackground(isSoftDark: softDarkThemeEnabled))
        }
    }
    
    @ViewBuilder
    private var advancedSearchControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Toggle("Contents", isOn: $advancedSearchInContents)
                Toggle("Regex", isOn: $advancedSearchRegex)
                Toggle("Case Sensitive", isOn: $advancedSearchCaseSensitive)
                Spacer()
            }
            .font(paneTinyFont)
            
            HStack(spacing: 8) {
                TextField("File types (csv,txt,swift)", text: $advancedSearchFileTypes)
                    .textFieldStyle(.roundedBorder)
                    .font(paneTinyFont)
                
                Button("Search") {
                    runAdvancedSearch()
                }
                .buttonStyle(.borderedProminent)
                .disabled(advancedSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(FolderiumTheme.windowBackground(isSoftDark: softDarkThemeEnabled))
    }
    
    @ViewBuilder
    private var fileTable: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: true) {
                VStack(spacing: 0) {
                    tableHeader
                    Divider()
                    tableContent
                }
                .frame(minWidth: max(tableWidth, 120), alignment: .leading)
            }
            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
            statusBar
        }
    }
    
    @ViewBuilder
    private var fileGallery: some View {
        VStack(spacing: 0) {
            galleryHeader
            Divider()
            galleryContent
            statusBar
        }
    }
    
    @ViewBuilder
    private var galleryHeader: some View {
        HStack(spacing: 8) {
            Text("Sorted by \(sortOrder.displayName)")
                .font(paneTinyFont)
                .foregroundColor(.secondary)
            
            Image(systemName: sortDirection == .ascending ? "chevron.up" : "chevron.down")
                .font(paneTinyFont)
                .foregroundColor(.secondary)
            
            Spacer()
            
            Menu {
                ForEach(SortOrder.allCases, id: \.self) { order in
                    Button {
                        sortBy(order)
                    } label: {
                        HStack {
                            if sortOrder == order {
                                Image(systemName: "checkmark")
                            }
                            Text(order.displayName)
                        }
                    }
                }
            } label: {
                Label("Sort", systemImage: "arrow.up.arrow.down")
            }
            .menuStyle(.borderlessButton)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(FolderiumTheme.controlBackground(isSoftDark: softDarkThemeEnabled))
    }
    
    @ViewBuilder
    private var galleryContent: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                LazyVGrid(columns: galleryGridItems, spacing: 12) {
                    ForEach(displayedFiles, id: \.url) { file in
                        FileGalleryItemView(
                            file: file,
                            thumbnailSize: galleryThumbnailSize,
                            isSelected: selection.contains(file.url),
                            selectionCount: selection.count,
                            isPartOfSelection: selection.contains(file.url),
                            isInlineRenaming: inlineRenamingURL == file.url,
                            inlineRenameText: Binding(
                                get: { inlineRenameText },
                                set: { inlineRenameText = $0 }
                            ),
                            onSelectWithModifiers: { isCommand, isShift in
                                handleRowClick(file.url, isCommandPressed: isCommand, isShiftPressed: isShift)
                            },
                            onDoubleClick: { handleDoubleClick(file) },
                            onCommitInlineRename: commitInlineRename,
                            onCancelInlineRename: cancelInlineRename,
                            onBeginInlineRename: {
                                beginInlineRename(for: file.url)
                            },
                            onFileOperation: {
                                loadFiles(showSpinner: false)
                            },
                            onRecordMoveBatch: onRecordMoveBatch,
                            canPasteFromClipboard: canPasteFromClipboard(),
                            onPasteIntoFolder: { folderURL in
                                onPasteIntoPath(folderURL)
                            },
                            onBulkCompress: onBulkCompress,
                            onDropToFolder: { folderURL, providers in
                                handleDrop(providers: providers, destinationFolder: folderURL)
                            },
                            selectedURLsProvider: {
                                Array(selection).sorted { $0.path < $1.path }
                            },
                            onFocus: onFocus
                        )
                        .id(file.url)
                    }
                }
                .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onChange(of: scrollToAndEditURL) { _, targetURL in
                guard let targetURL else { return }
                handleScrollToAndInlineEdit(targetURL, scrollProxy: scrollProxy)
            }
            .onChange(of: scrollToURL) { _, targetURL in
                guard let targetURL else { return }
                withAnimation(.easeInOut(duration: 0.12)) {
                    scrollProxy.scrollTo(targetURL, anchor: .center)
                }
                scrollToURL = nil
            }
            .onDrop(of: [.fileURL, .plainText], isTargeted: nil) { providers in
                handleDrop(providers: providers, destinationFolder: nil)
            }
            .contentShape(Rectangle())
            .simultaneousGesture(
                TapGesture().onEnded {
                    onFocus()
                }
            )
            .contextMenu {
                EmptyAreaContextMenu(
                    currentPath: path,
                    canPasteFromClipboard: canPasteFromClipboard(),
                    onPaste: {
                        onPasteIntoPath(nil)
                    },
                    onFileOperation: {
                        loadFiles(showSpinner: false)
                    },
                    onCreatedItem: { createdURL in
                        scrollToAndEditURL = createdURL
                    }
                )
            }
        }
    }
    
    @ViewBuilder
    private var tableHeader: some View {
        HStack(spacing: 0) {
            ForEach(Array(visibleColumns.enumerated()), id: \.element) { _, column in
                columnHeaderButton(for: column)
                    .frame(width: effectiveColumnWidth(for: column), alignment: columnHeaderAlignment(for: column))
                columnResizeHandle(for: column)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(FolderiumTheme.controlBackground(isSoftDark: softDarkThemeEnabled))
    }

    private var visibleColumns: [FileColumn] {
        columnOrder.filter { !hiddenColumns.contains($0) }
    }

    private func columnWidth(for column: FileColumn) -> CGFloat {
        let base = columnWidths[column] ?? FileColumn.defaultWidths[column] ?? 120
        return max(base, column.minWidth)
    }

    private func effectiveColumnWidth(for column: FileColumn) -> CGFloat {
        resolvedColumnWidths()[column] ?? columnWidth(for: column)
    }

    private func availableWidthForColumns() -> CGFloat {
        guard tableWidth > 0 else {
            // During layout transitions (e.g. toggling navigation/preview), tableWidth can
            // be temporarily zero. Returning a huge value here causes oversized columns that
            // visually clip from pane edges. Keep this bounded to minimum viable width.
            let minVisibleWidth = visibleColumns.reduce(CGFloat(0)) { partial, column in
                partial + column.minWidth
            }
            return max(minVisibleWidth, 120)
        }
        let separators = CGFloat(max(visibleColumns.count - 1, 0)) * 14
        let reservedHorizontalPadding: CGFloat = 24 // 12 left + 12 right
        return max(tableWidth - reservedHorizontalPadding - separators, 120)
    }

    private func maxAllowedWidth(for column: FileColumn) -> CGFloat {
        let otherVisible = visibleColumns.filter { $0 != column }
        let otherMinWidths = otherVisible.reduce(CGFloat(0)) { $0 + $1.minWidth }
        let maxForCurrent = availableWidthForColumns() - otherMinWidths
        return max(column.minWidth, maxForCurrent)
    }

    private func resolvedColumnWidths() -> [FileColumn: CGFloat] {
        guard !visibleColumns.isEmpty else { return [:] }

        let available = availableWidthForColumns()
        var resolved: [FileColumn: CGFloat] = [:]
        for column in visibleColumns {
            resolved[column] = columnWidth(for: column)
        }

        var total = visibleColumns.reduce(CGFloat(0)) { $0 + (resolved[$1] ?? 0) }

        if total > available, visibleColumns.contains(.name) {
            let currentName = resolved[.name] ?? FileColumn.name.minWidth
            let reducible = max(currentName - FileColumn.name.minWidth, 0)
            let reduction = min(reducible, total - available)
            resolved[.name] = currentName - reduction
            total -= reduction
        }

        if total < available {
            let fillColumn = visibleColumns.contains(.name) ? FileColumn.name : visibleColumns.first!
            resolved[fillColumn, default: fillColumn.minWidth] += (available - total)
        }

        return resolved
    }

    private func sortOrder(for column: FileColumn) -> SortOrder {
        switch column {
        case .name: return .name
        case .type: return .type
        case .fileExtension: return .fileExtension
        case .size: return .size
        case .modified: return .modified
        case .created: return .created
        case .permissions: return .permissions
        }
    }
    
    private func columnHeaderAlignment(for column: FileColumn) -> Alignment {
        switch column {
        case .size, .modified, .created:
            return .trailing
        default:
            return .leading
        }
    }

    @ViewBuilder
    private func columnHeaderButton(for column: FileColumn) -> some View {
        let isTrailing = column == .size || column == .modified || column == .created
        
        Button(action: { sortBy(sortOrder(for: column)) }) {
            HStack(spacing: 4) {
                if isTrailing {
                    Spacer(minLength: 0)
                    
                    if sortOrder == sortOrder(for: column) {
                        Image(systemName: sortDirection == .ascending ? "chevron.up" : "chevron.down")
                            .font(paneTinyFont)
                    }
                    
                    Text(column.title)
                        .font(paneSmallFont)
                        .fontWeight(.medium)
                        .lineLimit(1)
                } else {
                    Text(column.title)
                        .font(paneSmallFont)
                        .fontWeight(.medium)
                        .lineLimit(1)
                    
                    if sortOrder == sortOrder(for: column) {
                        Image(systemName: sortDirection == .ascending ? "chevron.up" : "chevron.down")
                            .font(paneTinyFont)
                    }
                    
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, alignment: isTrailing ? .trailing : .leading)
            .padding(.leading, 4)
            .padding(.trailing, isTrailing ? 0 : 4)
        }
        .buttonStyle(.borderless)
        .foregroundColor(.primary)
        .contentShape(Rectangle())
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(dragOverColumn == column ? Color.accentColor.opacity(0.18) : Color.clear)
        )
        .onDrag {
            draggedColumn = column
            return NSItemProvider(object: column.rawValue as NSString)
        }
        .onDrop(of: [UTType.plainText], delegate: ColumnReorderDropDelegate(
            target: column,
            order: $columnOrder,
            dragged: $draggedColumn,
            dragOver: $dragOverColumn,
            onSave: saveColumnLayout
        ))
        .onTapGesture {
            onFocus()
        }
    }

    @ViewBuilder
    private func columnResizeHandle(for column: FileColumn) -> some View {
        ZStack {
            Rectangle()
                .fill(resizingColumn == column ? Color.accentColor.opacity(0.65) : FolderiumTheme.separator(isSoftDark: softDarkThemeEnabled))
                .frame(width: 1, height: 16)
        }
        .frame(width: 14, height: 18)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering {
                NSCursor.resizeLeftRight.push()
            } else {
                NSCursor.pop()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    if resizingColumn == nil {
                        resizingColumn = column
                        resizeStartWidth = effectiveColumnWidth(for: column)
                    }

                    guard resizingColumn == column else { return }
                    let start = resizeStartWidth ?? effectiveColumnWidth(for: column)
                    let proposed = start + value.translation.width
                    let clamped = min(max(proposed, column.minWidth), 900)
                    columnWidths[column] = clamped
                }
                .onEnded { _ in
                    resizingColumn = nil
                    resizeStartWidth = nil
                    saveColumnLayout()
                }
        )
        .onTapGesture(count: 2) {
            columnWidths[column] = FileColumn.defaultWidths[column] ?? columnWidth(for: column)
            saveColumnLayout()
        }
    }
    
    @ViewBuilder
    private var tableContent: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(displayedFiles.enumerated()), id: \.element.url) { index, file in
                        FileRowView(
                            file: file,
                            isSelected: selection.contains(file.url),
                            selectionCount: selection.count,
                            isPartOfSelection: selection.contains(file.url),
                            isStriped: index % 2 == 1,
                            isInlineRenaming: inlineRenamingURL == file.url,
                            inlineRenameText: Binding(
                                get: { inlineRenameText },
                                set: { inlineRenameText = $0 }
                            ),
                            visibleColumns: visibleColumns,
                            columnWidths: columnWidths,
                            resolvedColumnWidths: resolvedColumnWidths(),
                            onSelectWithModifiers: { isCommand, isShift in
                                handleRowClick(file.url, isCommandPressed: isCommand, isShiftPressed: isShift)
                            },
                            onDoubleClick: { handleDoubleClick(file) },
                            onCommitInlineRename: commitInlineRename,
                            onCancelInlineRename: cancelInlineRename,
                            onBeginInlineRename: {
                                beginInlineRename(for: file.url)
                            },
                            onFileOperation: {
                                loadFiles(showSpinner: false)
                            },
                            onRecordMoveBatch: onRecordMoveBatch,
                            canPasteFromClipboard: canPasteFromClipboard(),
                            onPasteIntoFolder: { folderURL in
                                onPasteIntoPath(folderURL)
                            },
                            onBulkCompress: onBulkCompress,
                            onDropToFolder: { folderURL, providers in
                                handleDrop(providers: providers, destinationFolder: folderURL)
                            },
                            selectedURLsProvider: {
                                Array(selection).sorted { $0.path < $1.path }
                            },
                            onFocus: onFocus
                        )
                        .id(file.url)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onChange(of: scrollToAndEditURL) { _, targetURL in
                guard let targetURL else { return }
                handleScrollToAndInlineEdit(targetURL, scrollProxy: scrollProxy)
            }
            .onChange(of: scrollToURL) { _, targetURL in
                guard let targetURL else { return }
                withAnimation(.easeInOut(duration: 0.12)) {
                    scrollProxy.scrollTo(targetURL, anchor: .center)
                }
                scrollToURL = nil
            }
            .onDrop(of: [.fileURL, .plainText], isTargeted: nil) { providers in
                handleDrop(providers: providers, destinationFolder: nil)
            }
            .contentShape(Rectangle())
            .clipped()
            // Keep pane focus behavior without stealing first-click selection from rows.
            .simultaneousGesture(
                TapGesture().onEnded {
                    onFocus()
                }
            )
            .contextMenu {
                EmptyAreaContextMenu(
                    currentPath: path,
                    canPasteFromClipboard: canPasteFromClipboard(),
                    onPaste: {
                        onPasteIntoPath(nil)
                    },
                    onFileOperation: {
                        loadFiles(showSpinner: false)
                    },
                    onCreatedItem: { createdURL in
                        scrollToAndEditURL = createdURL
                    }
                )
            }
        }
    }
    
    @ViewBuilder
    private var statusBar: some View {
        StatusBarView(files: displayedFiles)
    }
    
    private var pathComponents: [String] {
        var components: [String] = []
        var currentPath = path
        
        while currentPath.path != "/" {
            components.insert(currentPath.lastPathComponent, at: 0)
            currentPath = currentPath.deletingLastPathComponent()
        }
        components.insert("/", at: 0)
        
        return components
    }
    
    private func navigateToPath(at index: Int) {
        guard index >= 0 && index < pathComponents.count else { return }
        
        if index == 0 {
            // Root directory
            path = URL(fileURLWithPath: "/")
        } else {
            // Build path up to the selected index from root
            var newPath = URL(fileURLWithPath: "/")
            for i in 1...index {
                newPath = newPath.appendingPathComponent(pathComponents[i])
            }
            path = newPath
        }
    }
    
    private func sortBy(_ order: SortOrder) {
        if sortOrder == order {
            sortDirectionRaw = (sortDirection == .ascending ? SortDirection.descending : SortDirection.ascending).rawValue
        } else {
            sortOrderRaw = order.rawValue
            sortDirectionRaw = SortDirection.ascending.rawValue
        }
    }

    private func toggleColumnVisibility(_ column: FileColumn) {
        if hiddenColumns.contains(column) {
            hiddenColumns.remove(column)
        } else {
            hiddenColumns.insert(column)
        }
        saveColumnLayout()
    }

    private func resetColumnsToDefault() {
        columnOrder = FileColumn.defaultOrder
        hiddenColumns = FileColumn.defaultHidden
        columnWidths = FileColumn.defaultWidths
        saveColumnLayout()
    }

    private func loadColumnLayout() {
        guard !columnLayoutRaw.isEmpty, let data = columnLayoutRaw.data(using: .utf8) else {
            columnOrder = FileColumn.defaultOrder
            hiddenColumns = FileColumn.defaultHidden
            columnWidths = FileColumn.defaultWidths
            return
        }

        guard let persisted = try? JSONDecoder().decode(PersistedColumnsLayout.self, from: data) else {
            columnOrder = FileColumn.defaultOrder
            hiddenColumns = FileColumn.defaultHidden
            columnWidths = FileColumn.defaultWidths
            return
        }

        var decodedOrder = persisted.order.compactMap(FileColumn.init(rawValue:))
        for column in FileColumn.defaultOrder where !decodedOrder.contains(column) {
            decodedOrder.append(column)
        }
        columnOrder = decodedOrder

        hiddenColumns = Set(persisted.hidden.compactMap(FileColumn.init(rawValue:)))

        var newWidths = FileColumn.defaultWidths
        for (key, width) in persisted.widths {
            if let column = FileColumn(rawValue: key) {
                newWidths[column] = max(CGFloat(width), column.minWidth)
            }
        }
        columnWidths = newWidths
    }

    private func saveColumnLayout() {
        let persisted = PersistedColumnsLayout(
            order: columnOrder.map(\.rawValue),
            hidden: hiddenColumns.map(\.rawValue),
            widths: Dictionary(uniqueKeysWithValues: columnWidths.map { ($0.key.rawValue, Double($0.value)) })
        )
        guard let data = try? JSONEncoder().encode(persisted) else { return }
        columnLayoutRaw = String(data: data, encoding: .utf8) ?? ""
    }
    
    private func toggleSelectionWithModifier(_ url: URL, isCommandPressed: Bool, isShiftPressed: Bool) {
        if isCommandPressed {
            // Command+click - toggle item in selection
            if selection.contains(url) {
                selection.remove(url)
            } else {
                selection.insert(url)
            }
        } else if isShiftPressed {
            // Shift+click - select range
            selectRange(to: url)
        } else {
            // Single click - clear and select only this item
            selection = [url]
        }
    }

    private func handleRowClick(_ url: URL, isCommandPressed: Bool, isShiftPressed: Bool) {
        let wasSingleSelected = selection.count == 1 && selection.contains(url)

        if inlineRenamingURL != nil && inlineRenamingURL != url {
            cancelInlineRename()
        }

        toggleSelectionWithModifier(url, isCommandPressed: isCommandPressed, isShiftPressed: isShiftPressed)
        keyboardSelectionFocus = url
        if !isCommandPressed && !isShiftPressed {
            keyboardSelectionAnchor = url
        } else if isShiftPressed, keyboardSelectionAnchor == nil {
            keyboardSelectionAnchor = url
        }

        guard !isCommandPressed, !isShiftPressed else {
            lastPlainClickURL = nil
            lastPlainClickTimestamp = nil
            return
        }

        guard wasSingleSelected else {
            lastPlainClickURL = url
            lastPlainClickTimestamp = Date()
            return
        }

        let now = Date()
        let interval = now.timeIntervalSince(lastPlainClickTimestamp ?? .distantPast)
        let minSlowSecondClickInterval: TimeInterval = 0.45
        let maxSlowSecondClickInterval: TimeInterval = 2.0

        if lastPlainClickURL == url,
           interval >= minSlowSecondClickInterval,
           interval <= maxSlowSecondClickInterval {
            beginInlineRename(for: url)
            lastPlainClickURL = nil
            lastPlainClickTimestamp = nil
        } else {
            lastPlainClickURL = url
            lastPlainClickTimestamp = now
        }
    }

    private func beginInlineRename(for url: URL) {
        inlineRenamingURL = url
        inlineRenameText = url.lastPathComponent
    }

    private func commitInlineRename() {
        guard let sourceURL = inlineRenamingURL else { return }
        let newName = inlineRenameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty else {
            cancelInlineRename()
            return
        }

        let destinationURL = sourceURL.deletingLastPathComponent().appendingPathComponent(newName)
        guard destinationURL != sourceURL else {
            cancelInlineRename()
            return
        }

        do {
            try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
            onRecordMoveBatch("Rename", [(from: sourceURL, to: destinationURL)])
            onSuppressDirectoryWatcher(sourceURL.deletingLastPathComponent())
            applyRenameInPlace(from: sourceURL, to: destinationURL)
            cancelInlineRename()
        } catch {
            let alert = NSAlert()
            alert.messageText = "Rename Failed"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "OK")
            alert.alertStyle = .warning
            alert.runModal()
            cancelInlineRename()
        }
    }

    private func cancelInlineRename() {
        inlineRenamingURL = nil
        inlineRenameText = ""
    }
    
    private func applyRenameInPlace(from sourceURL: URL, to destinationURL: URL) {
        if let index = files.firstIndex(where: { $0.url == sourceURL }) {
            files[index] = FileItem(url: destinationURL)
        }
        selection = Set(selection.map { $0 == sourceURL ? destinationURL : $0 })
        if keyboardSelectionAnchor == sourceURL {
            keyboardSelectionAnchor = destinationURL
        }
        if keyboardSelectionFocus == sourceURL {
            keyboardSelectionFocus = destinationURL
        }
        applyFiltersAndSorting()
    }

    private func handleScrollToAndInlineEdit(_ targetURL: URL, scrollProxy: ScrollViewProxy) {
        let standardizedTarget = targetURL.standardizedFileURL
        if !files.contains(where: { $0.url.standardizedFileURL == standardizedTarget }),
           FileManager.default.fileExists(atPath: standardizedTarget.path) {
            files.append(FileItem(url: targetURL))
            applyFiltersAndSorting()
        }

        selection = [targetURL]
        keyboardSelectionAnchor = targetURL
        keyboardSelectionFocus = targetURL
        beginInlineRename(for: targetURL)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            withAnimation(.easeInOut(duration: 0.15)) {
                scrollProxy.scrollTo(targetURL, anchor: .center)
            }
            scrollToAndEditURL = nil
        }
    }
    
    private func selectRange(to url: URL) {
        guard let anchorURL = keyboardSelectionAnchor ?? selection.first else {
            selection = [url]
            keyboardSelectionAnchor = url
            keyboardSelectionFocus = url
            return
        }
        
        // Get all files in current directory
        let allFiles = files.map { $0.url }
        guard let firstIndex = allFiles.firstIndex(of: anchorURL),
              let lastIndex = allFiles.firstIndex(of: url) else {
            selection = [url]
            keyboardSelectionAnchor = url
            keyboardSelectionFocus = url
            return
        }
        
        // Select range from first to last
        let startIndex = min(firstIndex, lastIndex)
        let endIndex = max(firstIndex, lastIndex)
        let range = allFiles[startIndex...endIndex]
        selection = Set(range)
        keyboardSelectionAnchor = anchorURL
        keyboardSelectionFocus = url
    }
    
    private func handleDoubleClick(_ file: FileItem) {
        print("Double-clicked on: \(file.name), isDirectory: \(file.isDirectory), URL: \(file.url)")
        
        if file.isDirectory {
            let fileManager = FileManager.default
            var destinationURL = file.url
            
            if file.isSymbolicLink {
                do {
                    let resolvedPath = try fileManager.destinationOfSymbolicLink(atPath: file.url.path)
                    destinationURL = URL(fileURLWithPath: resolvedPath).standardizedFileURL
                } catch {
                    print("Could not resolve symbolic link for \(file.name): \(error)")
                }
            } else if file.name.lowercased().contains("onedrive") ||
                        file.name.lowercased().contains("dropbox") ||
                        file.name.lowercased().contains("google drive") ||
                        file.name.lowercased().contains("icloud") {
                do {
                    let resolvedPath = try fileManager.destinationOfSymbolicLink(atPath: file.url.path)
                    destinationURL = URL(fileURLWithPath: resolvedPath).standardizedFileURL
                } catch {
                    print("Could not resolve symbolic link for cloud storage folder \(file.name): \(error)")
                }
            }
            
            let key: PaneBookmarkKey = title == "Left Pane" ? .left : .right
            if !SandboxAccessManager.isAccessibleDirectory(destinationURL) {
                guard let accessibleURL = SandboxAccessManager.prepareNavigation(to: destinationURL, for: key) else {
                    return
                }
                destinationURL = accessibleURL
            }
            selection = []
            path = destinationURL
            print("Navigating to directory: \(destinationURL)")
        } else {
            // Open file with default application
            print("Opening file with default application: \(file.url)")
            NSWorkspace.shared.open(file.url)
        }
    }
    
    private func loadFiles(showSpinner: Bool = true) {
        if showSpinner && files.isEmpty {
            isLoading = true
        }
        errorMessage = nil
        
        print("Loading files from: \(path)")
        
        Task {
            do {
                let fileManager = FileManager.default
                
                // Check if the path is accessible before trying to list contents
                var isDir: ObjCBool = false
                if !fileManager.fileExists(atPath: path.path, isDirectory: &isDir) {
                    throw NSError(domain: "FolderiumError", code: 1, userInfo: [NSLocalizedDescriptionKey: "Path does not exist: \(path.path)"])
                }
                
                if !isDir.boolValue {
                    throw NSError(domain: "FolderiumError", code: 2, userInfo: [NSLocalizedDescriptionKey: "Path is not a directory: \(path.path)"])
                }
                
                // Check if we have permission to read the directory
                if !fileManager.isReadableFile(atPath: path.path) {
                    throw NSError(domain: "FolderiumError", code: 3, userInfo: [NSLocalizedDescriptionKey: "No permission to read directory: \(path.path)"])
                }
                
                let contents = try fileManager.contentsOfDirectory(
                    at: path,
                    includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .creationDateKey],
                    options: showHiddenFiles ? [] : [.skipsHiddenFiles]
                )
                
                let fileItems = contents.map { url in
                    FileItem(url: url)
                }.sorted { first, second in
                    if first.isDirectory && !second.isDirectory {
                        return true
                    } else if !first.isDirectory && second.isDirectory {
                        return false
                    } else {
                        return first.name.localizedCaseInsensitiveCompare(second.name) == .orderedAscending
                    }
                }
                
                await MainActor.run {
                    self.files = fileItems
                    self.applyFiltersAndSorting()
                    self.isLoading = false
                    // Clear selection of files that no longer exist
                    self.selection = self.selection.filter { url in
                        fileItems.contains { $0.url == url }
                    }
                }
            } catch {
                print("Error loading files from \(path): \(error)")
                print("Error details: \(error.localizedDescription)")
                
                await MainActor.run {
                    self.errorMessage = "Cannot access folder: \(error.localizedDescription)"
                    self.isLoading = false
                }
            }
        }
    }
    
    private func performSearch() {
        applyFiltersAndSorting()
    }
    
    private func runAdvancedSearch() {
        let query = advancedSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            advancedSearchResults = []
            advancedSearchError = nil
            return
        }
        
        advancedSearchTask?.cancel()
        advancedSearchIsRunning = true
        advancedSearchError = nil
        advancedSearchResults = []
        advancedSelectedResult = nil
        
        let options = SearchOptions(
            searchType: advancedSearchRegex ? .regex : .contains,
            caseSensitive: advancedSearchCaseSensitive,
            maxResults: 1000,
            includeHidden: showHiddenFiles
        )
        
        let fileTypes = advancedSearchFileTypes
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        
        advancedSearchTask = Task {
            do {
                let results: [SearchResult]
                if advancedSearchInContents {
                    results = try await SearchManager.shared.runContentSearch(
                        query: query,
                        in: path,
                        fileTypes: fileTypes,
                        options: options
                    )
                } else {
                    results = try await SearchManager.shared.runLocalSearch(
                        query: query,
                        in: path,
                        options: options
                    )
                }
                
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    advancedSearchResults = results.sorted {
                        $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                    }
                    advancedSearchIsRunning = false
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    advancedSearchError = error.localizedDescription
                    advancedSearchIsRunning = false
                }
            }
        }
    }
    
    private func openSearchResult(_ result: SearchResult) {
        onFocus()
        if result.isDirectory {
            path = result.url
            selection = []
            advancedSelectedResult = result.url
            return
        }
        
        path = result.url.deletingLastPathComponent()
        selection = [result.url]
        keyboardSelectionAnchor = result.url
        keyboardSelectionFocus = result.url
        advancedSelectedResult = result.url
    }
    
    private func applyFiltersAndSorting() {
        var result = files
        let searchTerm = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        
        if !searchTerm.isEmpty {
            result = result.filter { file in
                matchesSearch(file: file, query: searchTerm)
            }
        }
        
        result.sort { first, second in
            compareFiles(first: first, second: second)
        }
        
        displayedFiles = result
        publishVisibleURLsForShortcuts()
    }
    
    private func publishVisibleURLsForShortcuts() {
        if isAdvancedSearchEnabled {
            onDisplayedURLsChange(advancedSearchResults.map(\.url))
        } else {
            onDisplayedURLsChange(displayedFiles.map(\.url))
        }
    }
    
    private func moveSelectionByArrow(delta: Int) {
        guard !displayedFiles.isEmpty else { return }
        
        let orderedURLs = displayedFiles.map(\.url)
        let isShiftPressed = NSEvent.modifierFlags.contains(.shift)

        let fallbackCurrent: URL = {
            if let focus = keyboardSelectionFocus {
                return focus
            }
            if let selected = selection.first {
                return selected
            }
            return delta > 0 ? orderedURLs.first! : orderedURLs.last!
        }()

        guard let currentIndex = orderedURLs.firstIndex(of: fallbackCurrent) else {
            let initial = delta > 0 ? orderedURLs.first! : orderedURLs.last!
            selection = [initial]
            keyboardSelectionAnchor = initial
            keyboardSelectionFocus = initial
            onFocus()
            return
        }

        let nextIndex = min(max(currentIndex + delta, 0), orderedURLs.count - 1)
        let nextURL = orderedURLs[nextIndex]

        if isShiftPressed {
            let anchor = keyboardSelectionAnchor ?? fallbackCurrent
            if let anchorIndex = orderedURLs.firstIndex(of: anchor) {
                let startIndex = min(anchorIndex, nextIndex)
                let endIndex = max(anchorIndex, nextIndex)
                selection = Set(orderedURLs[startIndex...endIndex])
                keyboardSelectionAnchor = anchor
                keyboardSelectionFocus = nextURL
            } else {
                selection = [nextURL]
                keyboardSelectionAnchor = nextURL
                keyboardSelectionFocus = nextURL
            }
        } else {
            selection = [nextURL]
            keyboardSelectionAnchor = nextURL
            keyboardSelectionFocus = nextURL
        }
        
        onFocus()
    }
    
    private func startDirectoryWatcher() {
        stopDirectoryWatcher()
        
        directoryWatcher = DirectoryWatcher(directoryURL: path) {
            Task { @MainActor in
                scheduleFilesystemRefresh()
            }
        }
        directoryWatcher?.start()
    }
    
    private func stopDirectoryWatcher() {
        directoryWatcher?.stop()
        directoryWatcher = nil
    }
    
    private func scheduleFilesystemRefresh() {
        guard !watcherSuppressedDirectoryPaths.contains(path.standardizedFileURL.path) else {
            return
        }
        
        watcherDebounceTask?.cancel()
        watcherDebounceTask = Task {
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard !watcherSuppressedDirectoryPaths.contains(path.standardizedFileURL.path) else {
                    return
                }
                loadFiles(showSpinner: false)
            }
        }
    }
    
    private func matchesSearch(file: FileItem, query: String) -> Bool {
        let parts = query.split(separator: " ").map(String.init)
        var nameTerms: [String] = []
        var extFilter: String?
        var typeFilter: String?
        var minSize: Int64?
        var maxSize: Int64?
        
        for part in parts {
            let lowered = part.lowercased()
            if lowered.hasPrefix("ext:") {
                extFilter = String(lowered.dropFirst(4))
            } else if lowered.hasPrefix("type:") {
                typeFilter = String(lowered.dropFirst(5))
            } else if lowered.hasPrefix("size>") {
                if let value = Int64(lowered.dropFirst(5)) { minSize = value * 1024 }
            } else if lowered.hasPrefix("size<") {
                if let value = Int64(lowered.dropFirst(5)) { maxSize = value * 1024 }
            } else {
                nameTerms.append(part)
            }
        }
        
        if let extFilter, !file.fileExtension.lowercased().contains(extFilter) {
            return false
        }
        
        if let typeFilter, !file.localizedType.lowercased().contains(typeFilter) {
            return false
        }
        
        if let minSize, file.size < minSize {
            return false
        }
        
        if let maxSize, file.size > maxSize {
            return false
        }
        
        if nameTerms.isEmpty {
            return true
        }
        
        return nameTerms.allSatisfy { term in
            file.name.localizedCaseInsensitiveContains(term)
        }
    }
    
    private func commitPathInput() -> Bool {
        let trimmedPath = pathInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPath.isEmpty else {
            pathInput = path.path
            return false
        }
        
        let expandedPath = (trimmedPath as NSString).expandingTildeInPath
        let resolvedURL: URL
        
        if expandedPath.hasPrefix("/") {
            resolvedURL = URL(fileURLWithPath: expandedPath)
        } else {
            resolvedURL = path.appendingPathComponent(expandedPath)
        }
        
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: resolvedURL.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            errorMessage = "Path is not a readable folder: \(resolvedURL.path)"
            return false
        }
        
        path = resolvedURL
        errorMessage = nil
        return true
    }
    
    private func handleDrop(providers: [NSItemProvider], destinationFolder: URL?) -> Bool {
        print("Drop received with \(providers.count) providers")
        let destinationURL = destinationFolder ?? path
        
        Task {
            var sourceURLs = Set<URL>()
            var hasInternalPayload = false
            
            for provider in providers {
                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    do {
                        let item = try await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil)
                        if let text = plainText(from: item) {
                            let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                            if lines.first == "folderium-remote-drag-v2",
                               lines.count >= 3,
                               let siteID = UUID(uuidString: lines[1]) {
                                var remoteItems: [RemoteFileItem] = []
                                for rowLine in lines.dropFirst(2) where !rowLine.isEmpty {
                                    let parts = rowLine.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                                    guard parts.count >= 3 else { continue }
                                    let rPath = parts[0]
                                    let isDir = parts[1] == "1"
                                    let size = Int64(parts[2]) ?? 0
                                    remoteItems.append(
                                        RemoteFileItem(
                                            name: (rPath as NSString).lastPathComponent,
                                            fullPath: rPath,
                                            isDirectory: isDir,
                                            isSymbolicLink: false,
                                            size: size,
                                            modificationDate: nil,
                                            permissions: "",
                                            owner: "",
                                            group: ""
                                        )
                                    )
                                }
                                if !remoteItems.isEmpty {
                                    await MainActor.run {
                                        if let site = RemoteConnectionManager.shared.site(for: siteID) {
                                            RemoteConnectionManager.shared.enqueueDownloads(
                                                site: site,
                                                remoteItems: remoteItems,
                                                localDestinationFolder: destinationURL
                                            ) {
                                                loadFiles(showSpinner: false)
                                            }
                                        }
                                    }
                                    continue
                                }
                            }
                            if lines.first == "folderium-remote-drag-v1",
                               lines.count >= 5,
                               let siteID = UUID(uuidString: lines[1]) {
                                let remotePath = lines[2]
                                let isDir = lines[3] == "1"
                                let size = Int64(lines[4]) ?? 0
                                let remoteItem = RemoteFileItem(
                                    name: (remotePath as NSString).lastPathComponent,
                                    fullPath: remotePath,
                                    isDirectory: isDir,
                                    isSymbolicLink: false,
                                    size: size,
                                    modificationDate: nil,
                                    permissions: "",
                                    owner: "",
                                    group: ""
                                )
                                await MainActor.run {
                                    if let site = RemoteConnectionManager.shared.site(for: siteID) {
                                        RemoteConnectionManager.shared.enqueueDownload(
                                            site: site,
                                            remoteItem: remoteItem,
                                            localDestinationFolder: destinationURL
                                        ) {
                                            loadFiles()
                                        }
                                    }
                                }
                                continue
                            }
                            if let decodedURLs = decodeInternalDragPayload(text) {
                                decodedURLs.forEach { sourceURLs.insert($0) }
                                hasInternalPayload = true
                                continue
                            }
                        }
                    } catch {
                        print("Error loading plain-text drop payload: \(error)")
                    }
                }
                
                if provider.hasItemConformingToTypeIdentifier("public.file-url") {
                    do {
                        if let data = try await provider.loadItem(forTypeIdentifier: "public.file-url", options: nil) as? Data,
                           let url = URL(dataRepresentation: data, relativeTo: nil) {
                            sourceURLs.insert(url)
                            print("Found file URL: \(url.lastPathComponent)")
                        }
                    } catch {
                        print("Error loading file URL: \(error)")
                    }
                }
            }
            
            if !sourceURLs.isEmpty {
                await MainActor.run {
                    let optionPressed = NSEvent.modifierFlags.contains(.option)
                    // Internal drags default to move; external file drags default to copy.
                    let operation: DragFileOperation
                    if optionPressed {
                        operation = hasInternalPayload ? .copy : .move
                    } else {
                        operation = hasInternalPayload ? .move : .copy
                    }
                    performDropOperation(
                        sourceURLs: Array(sourceURLs),
                        destinationFolder: destinationURL,
                        operation: operation
                    )
                }
            }
        }
        
        return true
    }

    private func plainText(from item: NSSecureCoding) -> String? {
        if let string = item as? String {
            return string
        }
        if let attributed = item as? NSAttributedString {
            return attributed.string
        }
        if let data = item as? Data {
            return String(data: data, encoding: .utf8)
        }
        return nil
    }

    private func decodeInternalDragPayload(_ text: String) -> [URL]? {
        let lines = text.split(separator: "\n").map(String.init)
        guard lines.first == Self.internalDragPrefix else { return nil }
        let paths = lines.dropFirst().filter { !$0.isEmpty }
        guard !paths.isEmpty else { return [] }
        return paths.map { URL(fileURLWithPath: $0) }
    }
    
    private func performDropOperation(sourceURLs: [URL], destinationFolder: URL, operation: DragFileOperation) {
        print("Performing \(operation == .move ? "move" : "copy") operation with \(sourceURLs.count) files to \(destinationFolder.path)")
        
        Task {
            do {
                var movedPairs: [(from: URL, to: URL)] = []
                for sourceURL in sourceURLs {
                    let destinationURL = destinationFolder.appendingPathComponent(sourceURL.lastPathComponent)
                    
                    // Prevent invalid no-op/self/descendant moves.
                    var isDirectory: ObjCBool = false
                    if FileManager.default.fileExists(atPath: sourceURL.path, isDirectory: &isDirectory) {
                        if destinationURL.path == sourceURL.path {
                            print("Skipping no-op move for \(sourceURL.lastPathComponent)")
                            continue
                        }
                        if isDirectory.boolValue && destinationURL.path.hasPrefix(sourceURL.path + "/") {
                            print("Skipping invalid move into descendant for \(sourceURL.lastPathComponent)")
                            continue
                        }
                    }
                    
                    guard let finalDestinationURL = await resolveDropConflict(sourceURL: sourceURL, destinationURL: destinationURL) else {
                        continue
                    }
                    
                    switch operation {
                    case .move:
                        try FileManager.default.moveItem(at: sourceURL, to: finalDestinationURL)
                        movedPairs.append((from: sourceURL, to: finalDestinationURL))
                        print("Moved: \(sourceURL.lastPathComponent) to \(finalDestinationURL.lastPathComponent)")
                    case .copy:
                        try FileManager.default.copyItem(at: sourceURL, to: finalDestinationURL)
                        print("Copied: \(sourceURL.lastPathComponent) to \(finalDestinationURL.lastPathComponent)")
                    }
                }
                
                await MainActor.run {
                    onSuppressDirectoryWatcher(destinationFolder)
                    loadFiles()
                    if operation == .move, !movedPairs.isEmpty {
                        onRecordMoveBatch("Move via Drag and Drop", movedPairs)
                    }
                }
                
                print("Drop operation completed successfully")
            } catch {
                print("Error during drop operation: \(error)")
            }
        }
    }
    
    private func getUniqueDestinationURL(for url: URL) -> URL {
        let fileManager = FileManager.default
        var destinationURL = url
        
        // If file doesn't exist, return original URL
        if !fileManager.fileExists(atPath: destinationURL.path) {
            return destinationURL
        }
        
        // File exists, create a unique name
        let directory = url.deletingLastPathComponent()
        let filename = url.deletingPathExtension().lastPathComponent
        let fileExtension = url.pathExtension
        var counter = 1
        
        repeat {
            let newFilename: String
            if fileExtension.isEmpty {
                newFilename = "\(filename) (\(counter))"
            } else {
                newFilename = "\(filename) (\(counter)).\(fileExtension)"
            }
            destinationURL = directory.appendingPathComponent(newFilename)
            counter += 1
        } while fileManager.fileExists(atPath: destinationURL.path)
        
        print("File conflict resolved: \(url.lastPathComponent) -> \(destinationURL.lastPathComponent)")
        return destinationURL
    }
    
    private enum DropConflictChoice {
        case replace
        case skip
        case keepBoth
    }
    
    private func resolveDropConflict(sourceURL: URL, destinationURL: URL) async -> URL? {
        guard FileManager.default.fileExists(atPath: destinationURL.path) else {
            return destinationURL
        }
        
        let choice = await askDropConflictChoice(sourceURL: sourceURL, destinationURL: destinationURL)
        switch choice {
        case .skip:
            return nil
        case .keepBoth:
            return getUniqueDestinationURL(for: destinationURL)
        case .replace:
            do {
                try FileManager.default.removeItem(at: destinationURL)
                return destinationURL
            } catch {
                print("Failed to replace dropped file destination: \(error)")
                return nil
            }
        }
    }
    
    @MainActor
    private func askDropConflictChoice(sourceURL: URL, destinationURL: URL) async -> DropConflictChoice {
        let alert = NSAlert()
        alert.messageText = "File Conflict"
        alert.informativeText = "'\(destinationURL.lastPathComponent)' already exists.\nChoose how to continue."
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Keep Both")
        alert.addButton(withTitle: "Skip")
        alert.alertStyle = .warning
        
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return .replace
        case .alertSecondButtonReturn:
            return .keepBoth
        default:
            return .skip
        }
    }
    
    private func createDragPreview() -> AnyView {
        if selection.count == 1 {
            guard let selectedURL = selection.first,
                  let file = files.first(where: { $0.url == selectedURL }) else {
                // Fallback if file is not found in current files list
                return AnyView(
                    HStack {
                        Image(systemName: "doc")
                            .foregroundColor(.secondary)
                        Text("File")
                            .font(paneBaseFont)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(FolderiumTheme.controlBackground(isSoftDark: softDarkThemeEnabled))
                    .cornerRadius(4)
                    .shadow(radius: 2)
                )
            }
            
            return AnyView(
                HStack {
                    Image(systemName: file.iconName)
                        .foregroundColor(file.iconColor)
                        .symbolRenderingMode(.hierarchical)
                    Text(file.name)
                        .font(paneBaseFont)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(FolderiumTheme.controlBackground(isSoftDark: softDarkThemeEnabled))
                .cornerRadius(4)
                .shadow(radius: 2)
            )
        } else {
            return AnyView(
                HStack {
                    Image(systemName: "doc.on.doc")
                        .foregroundColor(.blue)
                    Text("\(selection.count) items")
                        .font(paneBaseFont)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(FolderiumTheme.controlBackground(isSoftDark: softDarkThemeEnabled))
                .cornerRadius(4)
                .shadow(radius: 2)
            )
        }
    }
}

private struct ColumnReorderDropDelegate: DropDelegate {
    let target: FilePaneView.FileColumn
    @Binding var order: [FilePaneView.FileColumn]
    @Binding var dragged: FilePaneView.FileColumn?
    @Binding var dragOver: FilePaneView.FileColumn?
    let onSave: () -> Void

    func dropEntered(info: DropInfo) {
        guard let dragged, dragged != target,
              let from = order.firstIndex(of: dragged),
              let to = order.firstIndex(of: target) else { return }

        dragOver = target

        if order[to] != dragged {
            withAnimation(.easeInOut(duration: 0.12)) {
                order.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
            }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if dragOver == target {
            dragOver = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        let didDrop = dragged != nil
        dragged = nil
        dragOver = nil
        if didDrop {
            onSave()
        }
        return didDrop
    }
}

struct PinnedLocationDropDelegate: DropDelegate {
    let targetPath: String
    @Binding var pinnedPaths: [String]
    @Binding var draggedPath: String?

    func dropEntered(info: DropInfo) {
        guard let draggedPath,
              draggedPath != targetPath,
              let fromIndex = pinnedPaths.firstIndex(of: draggedPath),
              let toIndex = pinnedPaths.firstIndex(of: targetPath) else { return }

        if pinnedPaths[toIndex] != draggedPath {
            withAnimation(.easeInOut(duration: 0.12)) {
                pinnedPaths.move(fromOffsets: IndexSet(integer: fromIndex), toOffset: toIndex > fromIndex ? toIndex + 1 : toIndex)
            }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        let dropped = draggedPath != nil
        draggedPath = nil
        return dropped
    }

    func dropExited(info: DropInfo) {}
}

