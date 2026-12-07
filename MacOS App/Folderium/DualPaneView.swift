import SwiftUI
import AppKit
import Darwin
import QuickLookThumbnailing
import UniformTypeIdentifiers

enum ActivePane {
    case left, right
}

struct QuickLocation: Identifiable {
    let id = UUID()
    let name: String
    let icon: String
    let url: URL
}

struct DualPaneView: View {
    private let defaultQuickAccessWidth: CGFloat = 190
    private let defaultPaneSplitRatio: CGFloat = 0.5
    @AppStorage("folderium.pinnedPaths") private var pinnedPathsRaw: String = ""
    @AppStorage("folderium.leftCurrentPath") private var leftCurrentPathRaw: String = ""
    @AppStorage("folderium.rightCurrentPath") private var rightCurrentPathRaw: String = ""
    @AppStorage("folderium.filePaneColumnsLayout") private var columnLayoutRaw: String = ""
    @AppStorage(ShortcutStore.storageKey) private var shortcutsRaw: String = ""
    @AppStorage("folderium.softDarkThemeEnabled") private var softDarkThemeEnabled: Bool = false
    @AppStorage("folderium.showHiddenFiles") private var showHiddenFiles: Bool = false
    @State private var leftPath: URL = SandboxAccessManager.defaultDirectory
    @State private var rightPath: URL = SandboxAccessManager.defaultDirectory
    @State private var leftSelection: Set<URL> = []
    @State private var rightSelection: Set<URL> = []
    @State private var leftSearchText: String = ""
    @State private var rightSearchText: String = ""
    @State private var leftIsSearching: Bool = false
    @State private var rightIsSearching: Bool = false
    @Binding var showNavigationPane: Bool
    @State private var showDeleteConfirmation: Bool = false
    @State private var filesToDelete: [URL] = []
    @State private var deleteIntent: DeleteIntent = .permanent
    @State private var leftRefreshTrigger: UUID = UUID()
    @State private var rightRefreshTrigger: UUID = UUID()
    @State private var watcherSuppressedDirectoryPaths: Set<String> = []
    @State private var activePane: ActivePane = .left // Track which pane is currently active
    @State private var clipboardCheckTrigger: UUID = UUID() // To check clipboard state
    @State private var isCutOperation: Bool = false // Track if last operation was cut
    @State private var leftBackHistory: [URL] = []
    @State private var leftForwardHistory: [URL] = []
    @State private var rightBackHistory: [URL] = []
    @State private var rightForwardHistory: [URL] = []
    @State private var isNavigatingLeftHistory: Bool = false
    @State private var isNavigatingRightHistory: Bool = false
    @State private var quickAccessWidth: CGFloat = 190
    @State private var paneSplitRatio: CGFloat = 0.5
    @State private var sidebarDragStartWidth: CGFloat?
    @State private var paneSplitDragStartLeftWidth: CGFloat?
    @State private var leftDisplayedURLs: [URL] = []
    @State private var rightDisplayedURLs: [URL] = []
    @State private var shortcutMonitor: Any?
    @State private var hostingWindow: NSWindow?
    @State private var activeShortcutBindings: [ShortcutBinding] = ShortcutStore.defaultBindings
    @State private var pinnedPaths: [String] = []
    @State private var draggedPinnedPath: String?
    @State private var undoStack: [FileMoveBatch] = []
    @State private var redoStack: [FileMoveBatch] = []
    @State private var paneLayoutEpoch: Int = 0
    @State private var showSiteManagerSheet: Bool = false
    @State private var leftRemoteSite: RemoteSiteProfile?
    @State private var rightRemoteSite: RemoteSiteProfile?
    @State private var leftRemotePath: String = "/"
    @State private var rightRemotePath: String = "/"
    @State private var leftRemoteSelection: Set<String> = []
    @State private var rightRemoteSelection: Set<String> = []
    @State private var leftRemotePendingAction: RemotePaneAction?
    @State private var rightRemotePendingAction: RemotePaneAction?
    @State private var leftScrollToAndEditURL: URL?
    @State private var rightScrollToAndEditURL: URL?
    @State private var leftScrollToURL: URL?
    @State private var rightScrollToURL: URL?
    @State private var typeSelectQuery: String = ""
    @State private var typeSelectLastKeyTime: Date = .distantPast
    @State private var keyboardAnchorURL: URL?
    @State private var keyboardFocusURL: URL?
    @State private var leftRemoteDisplayedPaths: [String] = []
    @State private var rightRemoteDisplayedPaths: [String] = []
    @State private var leftRemoteScrollToPath: String?
    @State private var rightRemoteScrollToPath: String?
    @State private var keyboardAnchorRemotePath: String?
    @State private var keyboardFocusRemotePath: String?
    @ObservedObject private var remoteManager = RemoteConnectionManager.shared
    let isSinglePaneMode: Bool
    
    private enum DeleteIntent {
        case trash
        case permanent
    }
    
    private struct FileMoveEntry: Hashable {
        let from: URL
        let to: URL
    }
    
    private struct FileMoveBatch: Identifiable {
        let id = UUID()
        let title: String
        let entries: [FileMoveEntry]
    }
    
    private var activePaneSelection: Set<URL> {
        activePane == .left ? leftSelection : rightSelection
    }

    private var activeRemoteSite: RemoteSiteProfile? {
        activePane == .left ? leftRemoteSite : rightRemoteSite
    }

    private var activeRemoteSelection: Set<String> {
        activePane == .left ? leftRemoteSelection : rightRemoteSelection
    }

    private var activePaneHasSelection: Bool {
        if activeRemoteSite != nil {
            return !activeRemoteSelection.isEmpty
        }
        return !activePaneSelection.isEmpty
    }

    private var activePaneSelectionCount: Int {
        if activeRemoteSite != nil {
            return activeRemoteSelection.count
        }
        return activePaneSelection.count
    }
    
    private var activePanePath: URL {
        activePane == .left ? leftPath : rightPath
    }
    
    private var canCreateFolderInActivePane: Bool {
        if activeRemoteSite != nil {
            return true
        }
        return FileManager.default.isWritableFile(atPath: activePanePath.path)
    }
    
    // Callback to notify parent of selection changes
    var onSelectionChange: ((Set<URL>) -> Void)?
    
    init(
        onSelectionChange: ((Set<URL>) -> Void)? = nil,
        showNavigationPane: Binding<Bool> = .constant(true),
        isSinglePaneMode: Bool = false
    ) {
        self.onSelectionChange = onSelectionChange
        self._showNavigationPane = showNavigationPane
        self.isSinglePaneMode = isSinglePaneMode
    }
    
    private var quickLocations: [QuickLocation] {
        let fileManager = FileManager.default
        let home = URL(fileURLWithPath: NSHomeDirectory())
        
        func firstURL(_ directory: FileManager.SearchPathDirectory) -> URL {
            fileManager.urls(for: directory, in: .userDomainMask).first ?? home
        }
        
        return [
            QuickLocation(name: "Home", icon: "house", url: home),
            QuickLocation(name: "Desktop", icon: "desktopcomputer", url: firstURL(.desktopDirectory)),
            QuickLocation(name: "Documents", icon: "doc.text", url: firstURL(.documentDirectory)),
            QuickLocation(name: "Downloads", icon: "arrow.down.circle", url: firstURL(.downloadsDirectory)),
            QuickLocation(name: "Pictures", icon: "photo", url: firstURL(.picturesDirectory)),
            QuickLocation(name: "Music", icon: "music.note", url: firstURL(.musicDirectory)),
            QuickLocation(name: "Movies", icon: "film", url: firstURL(.moviesDirectory))
        ]
    }
    
    private var mountedVolumes: [QuickLocation] {
        let volumeURLs = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeNameKey],
            options: [.skipHiddenVolumes]
        ) ?? []
        
        return volumeURLs.map { url in
            let name = (try? url.resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? url.lastPathComponent
            return QuickLocation(name: name, icon: "externaldrive", url: url)
        }
    }

    private struct ToolbarColumnsLayout: Codable {
        var order: [String]
        var hidden: [String]
        var widths: [String: Double]
    }

    private var defaultToolbarLayout: ToolbarColumnsLayout {
        ToolbarColumnsLayout(
            order: FilePaneView.FileColumn.defaultOrder.map(\.rawValue),
            hidden: FilePaneView.FileColumn.defaultHidden.map(\.rawValue),
            widths: Dictionary(
                uniqueKeysWithValues: FilePaneView.FileColumn.defaultWidths.map { ($0.key.rawValue, Double($0.value)) }
            )
        )
    }

    private func loadToolbarColumnsLayout() -> ToolbarColumnsLayout {
        guard !columnLayoutRaw.isEmpty, let data = columnLayoutRaw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(ToolbarColumnsLayout.self, from: data) else {
            return defaultToolbarLayout
        }
        return decoded
    }

    private func saveToolbarColumnsLayout(_ layout: ToolbarColumnsLayout) {
        guard let data = try? JSONEncoder().encode(layout) else { return }
        columnLayoutRaw = String(data: data, encoding: .utf8) ?? ""
    }

    private func toolbarColumnHidden(_ column: FilePaneView.FileColumn) -> Bool {
        loadToolbarColumnsLayout().hidden.contains(column.rawValue)
    }

    private func toggleToolbarColumnVisibility(_ column: FilePaneView.FileColumn) {
        var layout = loadToolbarColumnsLayout()
        var hidden = Set(layout.hidden)
        if hidden.contains(column.rawValue) {
            hidden.remove(column.rawValue)
        } else {
            hidden.insert(column.rawValue)
        }
        layout.hidden = Array(hidden)
        saveToolbarColumnsLayout(layout)
    }

    private func resetToolbarColumns() {
        saveToolbarColumnsLayout(defaultToolbarLayout)
    }
    
    private func recentLocations(for pane: ActivePane) -> [QuickLocation] {
        let merged: [URL]
        switch pane {
        case .left:
            merged = (leftBackHistory + leftForwardHistory).reversed()
        case .right:
            merged = (rightBackHistory + rightForwardHistory).reversed()
        }
        var seen = Set<String>()
        var result: [QuickLocation] = []
        
        for url in merged {
            if seen.contains(url.path) { continue }
            seen.insert(url.path)
            result.append(QuickLocation(name: url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent, icon: "clock.arrow.circlepath", url: url))
            if result.count >= 6 { break }
        }
        
        return result
    }
    
    private var pinnedLocations: [QuickLocation] {
        pinnedPaths.compactMap { path in
            guard !path.isEmpty else { return nil }
            let url = URL(fileURLWithPath: path)
            return QuickLocation(
                name: url.lastPathComponent.isEmpty ? path : url.lastPathComponent,
                icon: "pin",
                url: url
            )
        }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            RemoteQuickconnectBar(showSiteManager: $showSiteManagerSheet) { site, password, pane in
                connectRemoteSite(site, password: password, in: pane)
            }
            Divider()
            HStack(spacing: 8) {
                explorerToolbarButton("Copy", systemImage: "doc.on.doc", shortcutHint: toolbarShortcutText(for: .copySelected)) { copySelectedFiles() }
                    .disabled(activePaneSelection.isEmpty)
                explorerToolbarButton("Cut", systemImage: "scissors", shortcutHint: toolbarShortcutText(for: .cutSelected)) { cutSelectedFiles() }
                    .disabled(activePaneSelection.isEmpty)
                explorerToolbarButton("Paste", systemImage: "doc.on.clipboard", shortcutHint: toolbarShortcutText(for: .pasteIntoActivePane)) { pasteFiles() }
                    .disabled(!hasFilesInClipboard())
                    .onChange(of: clipboardCheckTrigger) { _, _ in }
                explorerToolbarButton("New Folder", systemImage: "folder.badge.plus", shortcutHint: toolbarShortcutText(for: .newFolderInActivePane)) {
                    createNewFolderInActivePane()
                }
                .disabled(!canCreateFolderInActivePane)
                explorerToolbarButton("New File", systemImage: "doc.badge.plus") {
                    createNewFileInActivePane()
                }
                .disabled(!canCreateFolderInActivePane || activeRemoteSite != nil)
                
                Divider().frame(height: 18)
                
                explorerToolbarButton("Rename", systemImage: "pencil", shortcutHint: toolbarShortcutText(for: .renameSelected)) { renameSelectedItem() }
                    .disabled(activePaneSelectionCount != 1)
                explorerToolbarButton("Trash", systemImage: "trash", shortcutHint: toolbarShortcutText(for: .deleteSelected)) { trashSelectedFiles() }
                    .disabled(!activePaneHasSelection)
                explorerToolbarButton("Compress", systemImage: "archivebox") { compressSelectedFiles() }
                    .disabled(activePaneSelection.isEmpty || activeRemoteSite != nil)
                explorerToolbarButton("Undo", systemImage: "arrow.uturn.backward", shortcutHint: toolbarShortcutText(for: .undoLastOperation)) { undoLastOperation() }
                    .disabled(undoStack.isEmpty)
                explorerToolbarButton("Redo", systemImage: "arrow.uturn.forward", shortcutHint: toolbarShortcutText(for: .redoLastOperation)) { redoLastOperation() }
                    .disabled(redoStack.isEmpty)

                Divider().frame(height: 18)

                explorerToolbarButton(showHiddenFiles ? "Hide Hidden" : "Show Hidden", systemImage: showHiddenFiles ? "eye.slash" : "eye") {
                    showHiddenFiles.toggle()
                }

                Menu {
                    Section("Show / Hide Columns") {
                        ForEach(FilePaneView.FileColumn.allCases, id: \.self) { column in
                            Toggle(
                                column.title,
                                isOn: Binding(
                                    get: { !toolbarColumnHidden(column) },
                                    set: { isVisible in
                                        let currentlyHidden = toolbarColumnHidden(column)
                                        if isVisible == currentlyHidden {
                                            toggleToolbarColumnVisibility(column)
                                        }
                                    }
                                )
                            )
                            .disabled(column == .name)
                        }
                    }

                    Divider()

                    Button("Reset Columns") {
                        resetToolbarColumns()
                    }
                } label: {
                    Label("Columns", systemImage: "line.3.horizontal.decrease.circle")
                }
                .menuStyle(.borderlessButton)
                
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(FolderiumTheme.controlBackground(isSoftDark: softDarkThemeEnabled))
            
            Divider()
            
            GeometryReader { geometry in
                let totalWidth = max(geometry.size.width, 500)
                let paneSplitterWidth: CGFloat = isSinglePaneMode ? 0 : 6
                let remainingWidth = max(totalWidth - paneSplitterWidth, 300)
                let clampedPaneSplit = min(max(paneSplitRatio, 0.2), 0.8)
                let minPaneWidth: CGFloat = 150
                let leftPaneWidth = min(max(remainingWidth * clampedPaneSplit, minPaneWidth), remainingWidth - minPaneWidth)
                let rightPaneWidth = remainingWidth - leftPaneWidth
                let displayedLeftPaneWidth = isSinglePaneMode ? remainingWidth : leftPaneWidth
                let displayedRightPaneWidth = isSinglePaneMode ? remainingWidth : rightPaneWidth
                let leftSidebarWidth = min(max(quickAccessWidth, 150), displayedLeftPaneWidth * 0.45)
                let rightSidebarWidth = min(max(quickAccessWidth, 150), displayedRightPaneWidth * 0.45)
                let showLeftQuickAccess = showNavigationPane && leftRemoteSite == nil
                let showRightQuickAccess = showNavigationPane && rightRemoteSite == nil
                let leftContentWidth = max(displayedLeftPaneWidth - (showLeftQuickAccess ? (leftSidebarWidth + 6) : 0), 120)
                let rightContentWidth = max(displayedRightPaneWidth - (showRightQuickAccess ? (rightSidebarWidth + 6) : 0), 120)
                
                HStack(spacing: 0) {
                    if !isSinglePaneMode || activePane == .left {
                        HStack(spacing: 0) {
                            if showLeftQuickAccess {
                                quickAccessSidebar(for: .left)
                                    .frame(width: leftSidebarWidth)
                                
                                quickAccessSplitter(
                                    columnWidth: isSinglePaneMode ? remainingWidth : leftPaneWidth,
                                    clampedSidebarWidth: leftSidebarWidth
                                )
                            }
                            
                            VStack(spacing: 0) {
                            if let remoteSite = leftRemoteSite {
                                RemoteFilePaneView(
                                    pane: .left,
                                    site: remoteSite,
                                    remotePath: $leftRemotePath,
                                    selection: $leftRemoteSelection,
                                    showHiddenFiles: showHiddenFiles,
                                    isActive: activePane == .left,
                                    refreshTrigger: leftRefreshTrigger,
                                    oppositeLocalDirectory: rightPath,
                                    onFocus: { activePane = .left },
                                    onDisconnect: { disconnectRemoteSite(in: .left) },
                                    onRefreshOppositeLocalPane: { refreshPane(.right) },
                                    pendingAction: $leftRemotePendingAction,
                                    scrollToPath: $leftRemoteScrollToPath,
                                    onDisplayedPathsChange: { paths in
                                        leftRemoteDisplayedPaths = paths
                                    }
                                )
                                .frame(maxWidth: .infinity)
                            } else {
                            FilePaneView(
                                paneStorageID: "left",
                                path: $leftPath,
                                selection: $leftSelection,
                                searchText: $leftSearchText,
                                isSearching: $leftIsSearching,
                                showHiddenFiles: showHiddenFiles,
                                title: "Left Pane",
                                isActive: activePane == .left,
                                onOpenInTerminal: { openInTerminal(leftPath) },
                                refreshTrigger: leftRefreshTrigger,
                                watcherSuppressedDirectoryPaths: watcherSuppressedDirectoryPaths,
                                onSuppressDirectoryWatcher: suppressDirectoryWatcher,
                                onBulkCompress: compressSelectedFiles,
                                canNavigateBack: !leftBackHistory.isEmpty,
                                canNavigateForward: !leftForwardHistory.isEmpty,
                                onNavigateBack: { navigateBack(in: .left) },
                                onNavigateForward: { navigateForward(in: .left) },
                                onNavigateUp: { navigateUp(in: .left) },
                                canPasteFromClipboard: { hasFilesInClipboard() },
                                onPasteIntoPath: { destination in
                                    activePane = .left
                                    pasteFiles(destinationOverride: destination ?? leftPath)
                                },
                                onRecordMoveBatch: { title, pairs in
                                    recordMovedItemsBatch(title: title, pairs: pairs)
                                },
                                onDisplayedURLsChange: { urls in
                                    leftDisplayedURLs = urls
                                },
                                onFocus: {
                                    activePane = .left
                                },
                                scrollToAndEditURL: $leftScrollToAndEditURL,
                                scrollToURL: $leftScrollToURL
                            )
                            .frame(maxWidth: .infinity)
                            .onChange(of: leftSelection) { _, _ in
                                onSelectionChange?(leftSelection)
                            }
                            .onChange(of: leftPath) { oldValue, newValue in
                                recordHistoryIfNeeded(for: .left, oldValue: oldValue, newValue: newValue)
                                leftCurrentPathRaw = newValue.path
                            }
                            }
                            
                            }
                            .frame(width: leftContentWidth, alignment: .leading)
                            .clipped()
                        }
                        .id("left-pane-\(paneLayoutEpoch)")
                        .frame(width: displayedLeftPaneWidth, alignment: .leading)
                        .clipped()
                        .overlay(
                            RoundedRectangle(cornerRadius: 0)
                                .stroke(activePane == .left ? Color.accentColor : Color.clear, lineWidth: 1.5)
                                .allowsHitTesting(false)
                        )
                    }
                    
                    if !isSinglePaneMode {
                        Rectangle()
                            .fill(FolderiumTheme.separator(isSoftDark: softDarkThemeEnabled))
                            .frame(width: 6)
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 2)
                                    .onChanged { value in
                                        let usableWidth = remainingWidth
                                        if paneSplitDragStartLeftWidth == nil {
                                            paneSplitDragStartLeftWidth = leftPaneWidth
                                        }
                                        let base = paneSplitDragStartLeftWidth ?? leftPaneWidth
                                        let proposedLeft = base + value.translation.width
                                        let clampedLeft = min(max(proposedLeft, 150), usableWidth - 150)
                                        paneSplitRatio = clampedLeft / usableWidth
                                    }
                                    .onEnded { _ in
                                        paneSplitDragStartLeftWidth = nil
                                    }
                            )
                            .onTapGesture(count: 2) {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    paneSplitRatio = defaultPaneSplitRatio
                                }
                            }
                    }
                    
                    if !isSinglePaneMode || activePane == .right {
                        HStack(spacing: 0) {
                            if showRightQuickAccess {
                                quickAccessSidebar(for: .right)
                                    .frame(width: rightSidebarWidth)
                                
                                quickAccessSplitter(
                                    columnWidth: isSinglePaneMode ? remainingWidth : rightPaneWidth,
                                    clampedSidebarWidth: rightSidebarWidth
                                )
                            }
                            
                            VStack(spacing: 0) {
                            if let remoteSite = rightRemoteSite {
                                RemoteFilePaneView(
                                    pane: .right,
                                    site: remoteSite,
                                    remotePath: $rightRemotePath,
                                    selection: $rightRemoteSelection,
                                    showHiddenFiles: showHiddenFiles,
                                    isActive: activePane == .right,
                                    refreshTrigger: rightRefreshTrigger,
                                    oppositeLocalDirectory: leftPath,
                                    onFocus: { activePane = .right },
                                    onDisconnect: { disconnectRemoteSite(in: .right) },
                                    onRefreshOppositeLocalPane: { refreshPane(.left) },
                                    pendingAction: $rightRemotePendingAction,
                                    scrollToPath: $rightRemoteScrollToPath,
                                    onDisplayedPathsChange: { paths in
                                        rightRemoteDisplayedPaths = paths
                                    }
                                )
                                .frame(maxWidth: .infinity)
                            } else {
                            FilePaneView(
                                paneStorageID: "right",
                                path: $rightPath,
                                selection: $rightSelection,
                                searchText: $rightSearchText,
                                isSearching: $rightIsSearching,
                                showHiddenFiles: showHiddenFiles,
                                title: "Right Pane",
                                isActive: activePane == .right,
                                onOpenInTerminal: { openInTerminal(rightPath) },
                                refreshTrigger: rightRefreshTrigger,
                                watcherSuppressedDirectoryPaths: watcherSuppressedDirectoryPaths,
                                onSuppressDirectoryWatcher: suppressDirectoryWatcher,
                                onBulkCompress: compressSelectedFiles,
                                canNavigateBack: !rightBackHistory.isEmpty,
                                canNavigateForward: !rightForwardHistory.isEmpty,
                                onNavigateBack: { navigateBack(in: .right) },
                                onNavigateForward: { navigateForward(in: .right) },
                                onNavigateUp: { navigateUp(in: .right) },
                                canPasteFromClipboard: { hasFilesInClipboard() },
                                onPasteIntoPath: { destination in
                                    activePane = .right
                                    pasteFiles(destinationOverride: destination ?? rightPath)
                                },
                                onRecordMoveBatch: { title, pairs in
                                    recordMovedItemsBatch(title: title, pairs: pairs)
                                },
                                onDisplayedURLsChange: { urls in
                                    rightDisplayedURLs = urls
                                },
                                onFocus: {
                                    activePane = .right
                                },
                                scrollToAndEditURL: $rightScrollToAndEditURL,
                                scrollToURL: $rightScrollToURL
                            )
                            .frame(maxWidth: .infinity)
                            .onChange(of: rightSelection) { _, _ in
                                onSelectionChange?(rightSelection)
                            }
                            .onChange(of: rightPath) { oldValue, newValue in
                                recordHistoryIfNeeded(for: .right, oldValue: oldValue, newValue: newValue)
                                rightCurrentPathRaw = newValue.path
                            }
                            }
                            
                            }
                            .frame(width: rightContentWidth, alignment: .leading)
                            .clipped()
                        }
                        .id("right-pane-\(paneLayoutEpoch)")
                        .frame(width: displayedRightPaneWidth, alignment: .leading)
                        .clipped()
                        .overlay(
                            RoundedRectangle(cornerRadius: 0)
                                .stroke(activePane == .right ? Color.accentColor : Color.clear, lineWidth: 1.5)
                                .allowsHitTesting(false)
                        )
                    }
                }
                .clipped()
            }

            RemoteActivityDrawerView()
        }
        .background(FolderiumTheme.windowBackground(isSoftDark: softDarkThemeEnabled))
        .background(WindowAccessor(window: $hostingWindow).frame(width: 0, height: 0))
        .sheet(isPresented: $showSiteManagerSheet) {
            SiteManagerSheetView { site, password, pane in
                connectRemoteSite(site, password: password, in: pane)
            }
        }
        .sheet(item: $remoteManager.pendingTransferConflict) { prompt in
            RemoteTransferConflictSheetView(prompt: prompt)
        }
        .alert(deleteIntent == .trash ? "Move to Trash" : "Delete Files", isPresented: $showDeleteConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button(deleteIntent == .trash ? "Move to Trash" : "Delete", role: .destructive) {
                performSelectedDelete()
            }
        } message: {
            if filesToDelete.count == 1 {
                if deleteIntent == .trash {
                    Text("Move '\(filesToDelete.first?.lastPathComponent ?? "")' to Trash?")
                } else {
                    Text("Are you sure you want to permanently delete '\(filesToDelete.first?.lastPathComponent ?? "")'? This action cannot be undone.")
                }
            } else {
                if deleteIntent == .trash {
                    Text("Move \(filesToDelete.count) selected items to Trash?")
                } else {
                    Text("Are you sure you want to permanently delete \(filesToDelete.count) files? This action cannot be undone.")
                }
            }
        }
        .onAppear {
            let leftRestored = restorePaneOnLaunch(
                pane: .left,
                savedPathRaw: leftCurrentPathRaw
            ) { url in
                leftPath = url
            }
            let rightRestored = restorePaneOnLaunch(
                pane: .right,
                savedPathRaw: rightCurrentPathRaw
            ) { url in
                rightPath = url
            }
            
            if !leftRestored && !rightRestored {
                promptForInitialDownloadsAccess()
            }
            pinnedPaths = sanitizePinnedPaths(from: pinnedPathsRaw)
            persistPinnedPaths()
            activeShortcutBindings = ShortcutStore.load(from: shortcutsRaw)
            startShortcutMonitor()
        }
        .onDisappear {
            leftCurrentPathRaw = leftPath.path
            rightCurrentPathRaw = rightPath.path
            stopShortcutMonitor()
        }
        .onChange(of: shortcutsRaw) { _, _ in
            activeShortcutBindings = ShortcutStore.load(from: shortcutsRaw)
            // Reload monitor so updated shortcut bindings apply immediately.
            restartShortcutMonitor()
        }
        .onChange(of: pinnedPaths) { _, _ in
            persistPinnedPaths()
        }
        .onChange(of: pinnedPathsRaw) { _, newValue in
            let sanitized = sanitizePinnedPaths(from: newValue)
            if sanitized != pinnedPaths {
                pinnedPaths = sanitized
            }
        }
        .onChange(of: isSinglePaneMode) { _, _ in
            // Returning from preview mode should restore balanced dual-pane layout.
            if !isSinglePaneMode {
                paneSplitRatio = defaultPaneSplitRatio
            }
            paneLayoutEpoch += 1
            refreshBothPanes()
        }
        .onChange(of: showNavigationPane) { _, _ in
            // Apply the same stable-reset approach as preview toggling.
            paneLayoutEpoch += 1
            refreshBothPanes()
        }
    }
    
    @ViewBuilder
    private func quickAccessSplitter(columnWidth: CGFloat, clampedSidebarWidth: CGFloat) -> some View {
        Rectangle()
            .fill(FolderiumTheme.separator(isSoftDark: softDarkThemeEnabled))
            .frame(width: 6)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        if sidebarDragStartWidth == nil {
                            sidebarDragStartWidth = clampedSidebarWidth
                        }
                        let base = sidebarDragStartWidth ?? clampedSidebarWidth
                        let proposed = base + value.translation.width
                        quickAccessWidth = min(max(proposed, 150), columnWidth * 0.45)
                    }
                    .onEnded { _ in
                        sidebarDragStartWidth = nil
                    }
            )
            .onTapGesture(count: 2) {
                withAnimation(.easeInOut(duration: 0.15)) {
                    quickAccessWidth = defaultQuickAccessWidth
                }
            }
    }
    
    @ViewBuilder
    private func quickAccessSidebar(for pane: ActivePane) -> some View {
        let paneRecentLocations = recentLocations(for: pane)
        
        VStack(alignment: .leading, spacing: 0) {
            Text("Quick Access")
                .font(.headline)
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 6)
            
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(quickLocations) { location in
                        Button {
                            navigateToLocation(location.url, in: pane)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: location.icon)
                                    .foregroundColor(.accentColor)
                                    .frame(width: 18, alignment: .center)
                                Text(location.name)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    
                    Divider().padding(.vertical, 6)
                    
                    if !paneRecentLocations.isEmpty {
                        Text("Recent")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.bottom, 4)
                        
                        ForEach(paneRecentLocations) { location in
                            Button {
                                navigateToLocation(location.url, in: pane)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: location.icon)
                                        .foregroundColor(.accentColor)
                                        .frame(width: 18, alignment: .center)
                                    Text(location.name)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        
                        Divider().padding(.vertical, 6)
                    }
                    
                    if !pinnedLocations.isEmpty {
                        Text("Pinned")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.bottom, 4)
                        
                        ForEach(pinnedLocations, id: \.url.path) { location in
                            Button {
                                navigateToLocation(location.url, in: pane)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: location.icon)
                                        .foregroundColor(.accentColor)
                                        .frame(width: 18, alignment: .center)
                                    Text(location.name)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Unpin") {
                                    unpinLocation(location.url)
                                }
                            }
                            .onDrag {
                                draggedPinnedPath = location.url.path
                                return NSItemProvider(object: location.url.path as NSString)
                            }
                            .onDrop(of: [UTType.plainText], delegate: PinnedLocationDropDelegate(
                                targetPath: location.url.path,
                                pinnedPaths: $pinnedPaths,
                                draggedPath: $draggedPinnedPath
                            ))
                        }
                        
                        Divider().padding(.vertical, 6)
                    }
                    
                    if !mountedVolumes.isEmpty {
                        Text("Drives")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.bottom, 4)
                        
                        ForEach(mountedVolumes) { location in
                            HStack(spacing: 8) {
                                Button {
                                    navigateToLocation(location.url, in: pane)
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: location.icon)
                                            .foregroundColor(.accentColor)
                                            .frame(width: 18, alignment: .center)
                                        Text(location.name)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    unmountVolume(location.url)
                                } label: {
                                    Image(systemName: "eject.fill")
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.borderless)
                                .help("Unmount \(location.name)")
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                        }
                        
                        Divider().padding(.vertical, 6)
                    }

                    Button {
                        showSiteManagerSheet = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "server.rack")
                                .foregroundColor(.accentColor)
                                .frame(width: 18, alignment: .center)
                            Text("Site Manager...")
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        pinActiveFolder(in: pane)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "pin")
                                .foregroundColor(.accentColor)
                                .frame(width: 18, alignment: .center)
                            Text("Pin Active Folder")
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    
                    Button {
                        selectFolder(for: pane)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "folder.badge.plus")
                                .foregroundColor(.accentColor)
                                .frame(width: 18, alignment: .center)
                            Text("Choose Folder...")
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 8)
            }
            
            Spacer(minLength: 0)
        }
        .background(FolderiumTheme.windowBackground(isSoftDark: softDarkThemeEnabled))
        .contentShape(Rectangle())
        .simultaneousGesture(
            TapGesture().onEnded {
                activePane = pane
            }
        )
    }
    
    @ViewBuilder
    private func explorerToolbarButton(
        _ title: String,
        systemImage: String,
        shortcutHint: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                    if let shortcutHint, !shortcutHint.isEmpty {
                        Text(shortcutHint)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .buttonStyle(.bordered)
    }

    private func toolbarShortcutText(for action: ShortcutAction) -> String {
        guard let binding = activeShortcutBindings.first(where: { $0.action == action && $0.isEnabled }),
              let normalized = ShortcutParser.normalizedCombo(binding.combo) else {
            return ""
        }

        return normalized
            .split(separator: "+")
            .map { token in
                switch token {
                case "cmd": return "Cmd"
                case "shift": return "Shift"
                case "opt": return "Opt"
                case "ctrl": return "Ctrl"
                case "fn": return "Fn"
                default: return token.uppercased()
                }
            }
            .joined(separator: "+")
    }
    
    private func openInTerminal(_ directory: URL) {
        guard let terminalURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            showTerminalUnavailableAlert(for: directory)
            return
        }
        
        let configuration = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open([directory], withApplicationAt: terminalURL, configuration: configuration) { _, error in
            if let error {
                print("Failed to open Terminal for directory \(directory.path): \(error.localizedDescription)")
                DispatchQueue.main.async {
                    self.showTerminalUnavailableAlert(for: directory)
                }
            }
        }
    }
    
    private func showTerminalUnavailableAlert(for directory: URL) {
        let alert = NSAlert()
        alert.messageText = "Unable to Open Terminal"
        alert.informativeText = "Folderium could not open Terminal for \"\(directory.lastPathComponent)\"."
        alert.addButton(withTitle: "OK")
        alert.alertStyle = .warning
        alert.runModal()
    }

    private func selectFolder(for pane: ActivePane) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Open Folder"
        panel.message = "Choose a folder to grant Folderium access."
        
        if panel.runModal() == .OK, let selectedURL = panel.url {
            SandboxAccessManager.endActiveAccess(for: paneBookmarkKey(for: pane))
            let didAccess = selectedURL.startAccessingSecurityScopedResource()
            guard didAccess else {
                print("Failed to access security-scoped resource: \(selectedURL.path)")
                return
            }
            SandboxAccessManager.trackActiveAccess(to: selectedURL, for: paneBookmarkKey(for: pane))
            
            switch pane {
            case .left:
                leftRemoteSite = nil
                leftPath = selectedURL
                leftCurrentPathRaw = selectedURL.path
                SandboxAccessManager.saveBookmark(for: .left, url: selectedURL)
            case .right:
                rightRemoteSite = nil
                rightPath = selectedURL
                rightCurrentPathRaw = selectedURL.path
                SandboxAccessManager.saveBookmark(for: .right, url: selectedURL)
            }
        }
    }

    private func restorePaneOnLaunch(
        pane: ActivePane,
        savedPathRaw: String,
        assignPath: (URL) -> Void
    ) -> Bool {
        let bookmarkKey = paneBookmarkKey(for: pane)
        _ = SandboxAccessManager.restoreBookmark(for: bookmarkKey)
        
        if let savedPath = SandboxAccessManager.restoreSavedPath(savedPathRaw, for: bookmarkKey) {
            assignPath(savedPath)
            return true
        }
        
        if let bookmarkRoot = SandboxAccessManager.activeScopedURL(for: bookmarkKey),
           SandboxAccessManager.isAccessibleDirectory(bookmarkRoot) {
            assignPath(bookmarkRoot)
            return true
        }
        
        let defaultDirectory = SandboxAccessManager.defaultDirectory
        if SandboxAccessManager.isAccessibleDirectory(defaultDirectory) {
            assignPath(defaultDirectory)
            return true
        }
        
        return false
    }

    private func promptForInitialDownloadsAccess() {
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())

        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = downloads
        panel.prompt = "Allow Access"
        panel.message = "Grant Folderium access to your Downloads folder."

        guard panel.runModal() == .OK, let selectedURL = panel.url else { return }
        SandboxAccessManager.endActiveAccess(for: .left)
        SandboxAccessManager.endActiveAccess(for: .right)
        guard selectedURL.startAccessingSecurityScopedResource() else {
            print("Failed to access initial startup folder: \(selectedURL.path)")
            return
        }
        SandboxAccessManager.trackActiveAccess(to: selectedURL, for: .left)
        SandboxAccessManager.trackActiveAccess(to: selectedURL, for: .right)

        leftPath = selectedURL
        rightPath = selectedURL
        leftCurrentPathRaw = selectedURL.path
        rightCurrentPathRaw = selectedURL.path
        SandboxAccessManager.saveBookmark(for: .left, url: selectedURL)
        SandboxAccessManager.saveBookmark(for: .right, url: selectedURL)
    }

    private func recordHistoryIfNeeded(for pane: ActivePane, oldValue: URL, newValue: URL) {
        guard oldValue != newValue else { return }
        
        switch pane {
        case .left:
            if isNavigatingLeftHistory {
                isNavigatingLeftHistory = false
                return
            }
            leftBackHistory.append(oldValue)
            leftForwardHistory.removeAll()
        case .right:
            if isNavigatingRightHistory {
                isNavigatingRightHistory = false
                return
            }
            rightBackHistory.append(oldValue)
            rightForwardHistory.removeAll()
        }
    }
    
    @MainActor
    private func navigateToLocation(_ url: URL, in pane: ActivePane) {
        guard let accessibleURL = SandboxAccessManager.prepareNavigation(
            to: url,
            for: paneBookmarkKey(for: pane)
        ) else {
            return
        }
        
        switch pane {
        case .left:
            leftRemoteSite = nil
            leftPath = accessibleURL
        case .right:
            rightRemoteSite = nil
            rightPath = accessibleURL
        }
    }

    private func connectRemoteSite(_ site: RemoteSiteProfile, password: String, in pane: ActivePane) {
        remoteManager.registerActiveSite(site)
        remoteManager.setSessionPassword(password, for: site.id)
        remoteManager.isLogConsoleVisible = true
        let initialPath = RemoteConnectionManager.normalizeRemotePath(site.initialPath, isDirectory: false)
        switch pane {
        case .left:
            leftRemotePath = initialPath
            leftRemoteSelection.removeAll()
            leftRemoteSite = site
            activePane = .left
        case .right:
            rightRemotePath = initialPath
            rightRemoteSelection.removeAll()
            rightRemoteSite = site
            activePane = .right
        }
    }

    private func disconnectRemoteSite(in pane: ActivePane) {
        switch pane {
        case .left:
            leftRemoteSite = nil
            leftRemoteSelection.removeAll()
        case .right:
            rightRemoteSite = nil
            rightRemoteSelection.removeAll()
        }
    }
    
    private func paneBookmarkKey(for pane: ActivePane) -> PaneBookmarkKey {
        pane == .left ? .left : .right
    }
    
    private func pinActiveFolder(in pane: ActivePane) {
        let current = (pane == .left ? leftPath : rightPath).path
        guard !current.isEmpty else { return }
        if !pinnedPaths.contains(current) {
            pinnedPaths.append(current)
        }
        persistPinnedPaths()
    }
    
    private func unpinLocation(_ url: URL) {
        pinnedPaths.removeAll { $0 == url.path }
        persistPinnedPaths()
    }
    
    private func persistPinnedPaths() {
        let sanitized = sanitizePinnedPaths(pinnedPaths)
        if sanitized != pinnedPaths {
            pinnedPaths = sanitized
            return
        }
        let encoded = sanitized.joined(separator: "\n")
        if pinnedPathsRaw != encoded {
            pinnedPathsRaw = encoded
        }
    }
    
    private func sanitizePinnedPaths(from rawValue: String) -> [String] {
        sanitizePinnedPaths(rawValue.split(separator: "\n").map(String.init))
    }
    
    private func sanitizePinnedPaths(_ paths: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for path in paths {
            let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !seen.contains(trimmed) else { continue }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: trimmed, isDirectory: &isDirectory),
                  isDirectory.boolValue,
                  FileManager.default.isReadableFile(atPath: trimmed) else {
                continue
            }
            seen.insert(trimmed)
            result.append(trimmed)
        }
        return result
    }

    private func unmountVolume(_ url: URL) {
        Task {
            do {
                try await FileManager.default.unmountVolume(at: url, options: [])
                await MainActor.run {
                    refreshBothPanes()
                }
            } catch {
                await MainActor.run {
                    let alert = NSAlert()
                    alert.messageText = "Unable to Unmount Drive"
                    alert.informativeText = "Could not unmount '\(url.lastPathComponent)': \(error.localizedDescription)"
                    alert.addButton(withTitle: "OK")
                    alert.alertStyle = .warning
                    alert.runModal()
                }
            }
        }
    }
    
    private func navigateBack(in pane: ActivePane) {
        switch pane {
        case .left:
            guard let previous = leftBackHistory.popLast() else { return }
            isNavigatingLeftHistory = true
            leftForwardHistory.append(leftPath)
            leftPath = previous
        case .right:
            guard let previous = rightBackHistory.popLast() else { return }
            isNavigatingRightHistory = true
            rightForwardHistory.append(rightPath)
            rightPath = previous
        }
    }
    
    private func navigateForward(in pane: ActivePane) {
        switch pane {
        case .left:
            guard let next = leftForwardHistory.popLast() else { return }
            isNavigatingLeftHistory = true
            leftBackHistory.append(leftPath)
            leftPath = next
        case .right:
            guard let next = rightForwardHistory.popLast() else { return }
            isNavigatingRightHistory = true
            rightBackHistory.append(rightPath)
            rightPath = next
        }
    }
    
    private func navigateUp(in pane: ActivePane) {
        switch pane {
        case .left:
            let parent = leftPath.deletingLastPathComponent()
            guard parent.path != leftPath.path else { return }
            leftPath = parent
        case .right:
            let parent = rightPath.deletingLastPathComponent()
            guard parent.path != rightPath.path else { return }
            rightPath = parent
        }
    }
    
    private func dispatchRemoteAction(_ action: RemotePaneAction) {
        if activePane == .left {
            leftRemotePendingAction = action
        } else {
            rightRemotePendingAction = action
        }
    }

    private func renameSelectedItem() {
        if activeRemoteSite != nil {
            dispatchRemoteAction(.renameSelected)
            return
        }
        let selection = activePane == .left ? leftSelection : rightSelection
        guard selection.count == 1, let selectedURL = selection.first else { return }
        if activePane == .left {
            leftScrollToAndEditURL = selectedURL
        } else {
            rightScrollToAndEditURL = selectedURL
        }
    }
    
    private func copySelectedFiles() {
            let selectedFiles = Array(activePaneSelection)
            print("Copy selected called with \(selectedFiles.count) files from \(activePane == .left ? "left" : "right") pane")
            
            if !selectedFiles.isEmpty {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                
                // Add file URLs to pasteboard
                let fileURLs = selectedFiles.map { $0 as NSURL }
                let success = pasteboard.writeObjects(fileURLs)
                
                print("Files copied to clipboard: \(selectedFiles.map { $0.lastPathComponent })")
                print("Clipboard write success: \(success)")
                
                // Also add as file paths for compatibility
                let filePaths = selectedFiles.map { $0.path }
                pasteboard.setString(filePaths.joined(separator: "\n"), forType: .string)
                print("Also added file paths to clipboard")
                
                // Mark as copy operation
                isCutOperation = false
                
                // Trigger clipboard state update
                clipboardCheckTrigger = UUID()
            } else {
                print("No files selected for copying")
            }
        }
        
        private func cutSelectedFiles() {
            let selectedFiles = Array(activePaneSelection)
            print("Cut selected called with \(selectedFiles.count) files from \(activePane == .left ? "left" : "right") pane")
            
            if !selectedFiles.isEmpty {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                
                // Add file URLs to pasteboard
                let fileURLs = selectedFiles.map { $0 as NSURL }
                let success = pasteboard.writeObjects(fileURLs)
                
                // Mark as cut operation using a custom pasteboard type
                pasteboard.setString("cut", forType: NSPasteboard.PasteboardType("public.folderium.cut"))
                
                print("Files cut to clipboard: \(selectedFiles.map { $0.lastPathComponent })")
                print("Clipboard write success: \(success)")
                
                // Also add as file paths for compatibility
                let filePaths = selectedFiles.map { $0.path }
                pasteboard.setString(filePaths.joined(separator: "\n"), forType: .string)
                print("Also added file paths to clipboard")
                
                // Mark as cut operation
                isCutOperation = true
                
                // Trigger clipboard state update
                clipboardCheckTrigger = UUID()
            } else {
                print("No files selected for cutting")
            }
        }
        
        private func pasteFiles(destinationOverride: URL? = nil) {
            let pasteboard = NSPasteboard.general
            
            print("Paste called - checking clipboard contents")
            
            // Check if there are file URLs in the clipboard
            if let fileURLs = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [NSURL] {
                let urls = fileURLs.compactMap { $0 as URL }
                print("Found \(urls.count) file URLs in clipboard")
                
                if !urls.isEmpty {
                    // Determine target directory (explicit destination or active pane)
                    let targetDirectory = destinationOverride ?? (activePane == .left ? leftPath : rightPath)
                    
                    print("Pasting \(urls.count) files to \(targetDirectory.path)")
                    
                    Task {
                        do {
                            var movedPairs: [(from: URL, to: URL)] = []
                            for url in urls {
                                let destinationURL = targetDirectory.appendingPathComponent(url.lastPathComponent)
                                let finalDestinationURL = resolveConflictDestination(
                                    sourceURL: url,
                                    destinationURL: destinationURL,
                                    in: targetDirectory
                                )
                                guard let finalDestinationURL else { continue }
                                
                                if isCutOperation {
                                    // Move file
                                    try FileManager.default.moveItem(at: url, to: finalDestinationURL)
                                    movedPairs.append((from: url, to: finalDestinationURL))
                                    print("Moved: \(url.lastPathComponent) to \(finalDestinationURL.lastPathComponent)")
                                } else {
                                    // Copy file
                                    try FileManager.default.copyItem(at: url, to: finalDestinationURL)
                                    print("Copied: \(url.lastPathComponent) to \(finalDestinationURL.lastPathComponent)")
                                }
                            }
                            
                            await MainActor.run {
                                refreshBothPanes()
                                if isCutOperation, !movedPairs.isEmpty {
                                    recordMovedItemsBatch(title: "Move via Paste", pairs: movedPairs)
                                }
                                
                                // Reset cut operation after paste
                                isCutOperation = false
                            }
                            
                            print("Paste operation completed successfully")
                        } catch {
                            print("Error pasting files: \(error)")
                        }
                    }
                } else {
                    print("No files found in clipboard")
                }
            } else {
                print("No file URLs found in clipboard")
                
                // Try to read as file paths as fallback
                if let filePaths = pasteboard.string(forType: .string) {
                    print("Found file paths in clipboard: \(filePaths)")
                    // This is a fallback - we could implement file path parsing here
                }
            }
        }
        
        private func hasFilesInClipboard() -> Bool {
            let pasteboard = NSPasteboard.general
            
            // Check if there are file URLs in the clipboard
            if let fileURLs = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [NSURL] {
                let hasFiles = !fileURLs.isEmpty
                print("hasFilesInClipboard: \(hasFiles) (\(fileURLs.count) files)")
                return hasFiles
            }
            
            // Also check for file paths as fallback
            if let filePaths = pasteboard.string(forType: .string), !filePaths.isEmpty {
                print("hasFilesInClipboard: found file paths in clipboard")
                return true
            }
            
            print("hasFilesInClipboard: no files found")
            return false
        }
        
        private func getUniqueDestinationURL(for url: URL, in directory: URL) -> URL {
            let fileManager = FileManager.default
            var destinationURL = url
            
            // If file doesn't exist, return original URL
            if !fileManager.fileExists(atPath: destinationURL.path) {
                return destinationURL
            }
            
            // File exists, create a unique name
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
        
        private enum ConflictChoice {
            case replace
            case skip
            case keepBoth
        }
        
        private func resolveConflictDestination(sourceURL: URL, destinationURL: URL, in directory: URL) -> URL? {
            guard FileManager.default.fileExists(atPath: destinationURL.path) else {
                return destinationURL
            }
            
            let choice = askConflictChoice(sourceURL: sourceURL, destinationURL: destinationURL)
            switch choice {
            case .skip:
                return nil
            case .keepBoth:
                return getUniqueDestinationURL(for: destinationURL, in: directory)
            case .replace:
                do {
                    try FileManager.default.removeItem(at: destinationURL)
                    return destinationURL
                } catch {
                    print("Failed to replace destination \(destinationURL.path): \(error)")
                    return nil
                }
            }
        }
        
        @MainActor
        private func askConflictChoice(sourceURL: URL, destinationURL: URL) -> ConflictChoice {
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
        
        
        
        private func compressSelectedFiles() {
            let selectedFiles = Array(activePaneSelection)
            print("Bulk compress called with \(selectedFiles.count) files from \(activePane == .left ? "left" : "right") pane")
            print("Left selection: \(leftSelection.count) files")
            print("Right selection: \(rightSelection.count) files")
            
            if !selectedFiles.isEmpty {
                Task {
                    do {
                        // Create a unique archive name based on the first file
                        let firstFile = selectedFiles.first!
                        let parentDirectory = firstFile.deletingLastPathComponent()
                        let archiveName = "Compressed_\(Date().timeIntervalSince1970).zip"
                        let archiveURL = parentDirectory.appendingPathComponent(archiveName)
                        
                        print("Compressing \(selectedFiles.count) files to \(archiveURL.path)")
                        for (index, file) in selectedFiles.enumerated() {
                            print("  File \(index + 1): \(file.lastPathComponent)")
                        }
                        
                        try await ArchiveManager.shared.compressFiles(selectedFiles, to: archiveURL, format: .zip)
                        
                        print("Bulk compression completed successfully")
                        
                        await MainActor.run {
                            refreshBothPanes()
                        }
                    } catch {
                        print("Error compressing files: \(error)")
                    }
                }
            } else {
                print("No files selected for compression")
            }
        }
    
    private func trashSelectedFiles() {
        if activeRemoteSite != nil {
            dispatchRemoteAction(.deleteSelected)
            return
        }
        deleteIntent = .trash
        filesToDelete = Array(activePaneSelection)
        if !filesToDelete.isEmpty {
            showDeleteConfirmation = true
        }
    }
    
    private func deleteSelectedFilesPermanently() {
        if activeRemoteSite != nil {
            dispatchRemoteAction(.deleteSelected)
            return
        }
        deleteIntent = .permanent
        filesToDelete = Array(activePaneSelection)
        if !filesToDelete.isEmpty {
            showDeleteConfirmation = true
        }
    }
    
    private func performSelectedDelete() {
        for fileURL in filesToDelete {
            do {
                switch deleteIntent {
                case .trash:
                    try FileManager.default.trashItem(at: fileURL, resultingItemURL: nil)
                case .permanent:
                    try FileManager.default.removeItem(at: fileURL)
                }
            } catch {
                print("Error deleting file \(fileURL.lastPathComponent): \(error)")
            }
        }
        
        // Clear selection in active pane only (operations are scoped to active pane).
        if activePane == .left {
            leftSelection.removeAll()
            onSelectionChange?(leftSelection)
        } else {
            rightSelection.removeAll()
            onSelectionChange?(rightSelection)
        }
        
        refreshPane(activePane)
    }
    
    private func refreshPane(_ pane: ActivePane) {
        switch pane {
        case .left:
            leftRefreshTrigger = UUID()
        case .right:
            rightRefreshTrigger = UUID()
        }
    }
    
    private func refreshBothPanes() {
        leftRefreshTrigger = UUID()
        rightRefreshTrigger = UUID()
    }
    
    private func suppressDirectoryWatcher(for directoryURL: URL) {
        let directoryPath = directoryURL.standardizedFileURL.path
        watcherSuppressedDirectoryPaths.insert(directoryPath)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            _ = watcherSuppressedDirectoryPaths.remove(directoryPath)
        }
    }
    
    private func recordMovedItemsBatch(title: String, pairs: [(from: URL, to: URL)]) {
        let entries = pairs
            .filter { $0.from != $0.to }
            .map { FileMoveEntry(from: $0.from, to: $0.to) }
        guard !entries.isEmpty else { return }
        undoStack.append(FileMoveBatch(title: title, entries: entries))
        redoStack.removeAll()
    }
    
    private func undoLastOperation() {
        guard let batch = undoStack.popLast() else { return }
        Task {
            var reversedPairs: [(from: URL, to: URL)] = []
            for entry in batch.entries.reversed() {
                do {
                    try FileManager.default.moveItem(at: entry.to, to: entry.from)
                    reversedPairs.append((from: entry.to, to: entry.from))
                } catch {
                    print("Undo failed for \(entry.to.lastPathComponent): \(error)")
                }
            }
            
            await MainActor.run {
                if !reversedPairs.isEmpty {
                    redoStack.append(batch)
                    refreshBothPanes()
                } else {
                    // Keep user action recoverable even if filesystem state changed unexpectedly.
                    undoStack.append(batch)
                }
            }
        }
    }
    
    private func redoLastOperation() {
        guard let batch = redoStack.popLast() else { return }
        Task {
            var reappliedPairs: [(from: URL, to: URL)] = []
            for entry in batch.entries {
                do {
                    try FileManager.default.moveItem(at: entry.from, to: entry.to)
                    reappliedPairs.append((from: entry.from, to: entry.to))
                } catch {
                    print("Redo failed for \(entry.from.lastPathComponent): \(error)")
                }
            }
            
            await MainActor.run {
                if !reappliedPairs.isEmpty {
                    undoStack.append(batch)
                    refreshBothPanes()
                } else {
                    // Keep user action recoverable even if filesystem state changed unexpectedly.
                    redoStack.append(batch)
                }
            }
        }
    }

    private func restartShortcutMonitor() {
        stopShortcutMonitor()
        startShortcutMonitor()
    }

    private func startShortcutMonitor() {
        guard shortcutMonitor == nil else { return }

        shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard hostingWindow?.isKeyWindow == true else {
                return event
            }

            guard let eventCombo = ShortcutParser.comboFromEvent(event) else {
                if handleArrowKeyNavigation(event) || handleTypeSelectKey(event) {
                    return nil
                }
                return event
            }

            guard let binding = activeShortcutBindings.first(where: {
                $0.isEnabled && ShortcutParser.normalizedCombo($0.combo) == eventCombo
            }) else {
                if handleArrowKeyNavigation(event) || handleTypeSelectKey(event) {
                    return nil
                }
                return event
            }

            if let responder = NSApp.keyWindow?.firstResponder as? NSTextView,
               responder.isEditable {
                if !event.modifierFlags.contains(.command) {
                    return event
                }
                if shouldBypassShortcutInEditableContext(binding.action) {
                    return event
                }
            }

            performShortcutAction(binding.action)
            return nil
        }
    }

    private func stopShortcutMonitor() {
        if let monitor = shortcutMonitor {
            NSEvent.removeMonitor(monitor)
            shortcutMonitor = nil
        }
    }

    private func handleArrowKeyNavigation(_ event: NSEvent) -> Bool {
        guard hostingWindow?.attachedSheet == nil else { return false }

        // 125 = Down Arrow, 126 = Up Arrow
        let delta: Int
        switch event.keyCode {
        case 125: delta = 1
        case 126: delta = -1
        default: return false
        }

        if let responder = NSApp.keyWindow?.firstResponder as? NSTextView,
           responder.isEditable {
            return false
        }

        let disallowedModifiers: NSEvent.ModifierFlags = [.command, .control, .option]
        guard event.modifierFlags.intersection(disallowedModifiers).isEmpty else {
            return false
        }

        let isShiftPressed = event.modifierFlags.contains(.shift)

        if activeRemoteSite != nil {
            let orderedPaths = activePane == .left ? leftRemoteDisplayedPaths : rightRemoteDisplayedPaths
            guard !orderedPaths.isEmpty else { return false }

            let currentSelection = activeRemoteSelection
            let fallbackCurrent: String = {
                if let focus = keyboardFocusRemotePath, orderedPaths.contains(focus), currentSelection.contains(focus) {
                    return focus
                }
                if let selected = orderedPaths.first(where: { currentSelection.contains($0) }) {
                    return selected
                }
                return delta > 0 ? orderedPaths.first! : orderedPaths.last!
            }()

            let nextPath: String
            let newSelection: Set<String>

            if let currentIndex = orderedPaths.firstIndex(of: fallbackCurrent) {
                let nextIndex = min(max(currentIndex + delta, 0), orderedPaths.count - 1)
                nextPath = orderedPaths[nextIndex]

                if isShiftPressed {
                    let anchor = (keyboardAnchorRemotePath.flatMap { orderedPaths.contains($0) ? $0 : nil }) ?? fallbackCurrent
                    if let anchorIndex = orderedPaths.firstIndex(of: anchor) {
                        let startIndex = min(anchorIndex, nextIndex)
                        let endIndex = max(anchorIndex, nextIndex)
                        newSelection = Set(orderedPaths[startIndex...endIndex])
                        keyboardAnchorRemotePath = anchor
                    } else {
                        newSelection = [nextPath]
                        keyboardAnchorRemotePath = nextPath
                    }
                } else {
                    newSelection = [nextPath]
                    keyboardAnchorRemotePath = nextPath
                }
            } else {
                nextPath = delta > 0 ? orderedPaths.first! : orderedPaths.last!
                newSelection = [nextPath]
                keyboardAnchorRemotePath = nextPath
            }

            keyboardFocusRemotePath = nextPath

            if activePane == .left {
                leftRemoteSelection = newSelection
                leftRemoteScrollToPath = nextPath
            } else {
                rightRemoteSelection = newSelection
                rightRemoteScrollToPath = nextPath
            }
            return true
        }

        let orderedURLs = activePane == .left ? leftDisplayedURLs : rightDisplayedURLs
        guard !orderedURLs.isEmpty else { return false }

        let currentSelection = activePaneSelection

        let fallbackCurrent: URL = {
            if let focus = keyboardFocusURL, orderedURLs.contains(focus), currentSelection.contains(focus) {
                return focus
            }
            if let selected = orderedURLs.first(where: { currentSelection.contains($0) }) {
                return selected
            }
            return delta > 0 ? orderedURLs.first! : orderedURLs.last!
        }()

        let nextURL: URL
        let newSelection: Set<URL>

        if let currentIndex = orderedURLs.firstIndex(of: fallbackCurrent) {
            let nextIndex = min(max(currentIndex + delta, 0), orderedURLs.count - 1)
            nextURL = orderedURLs[nextIndex]

            if isShiftPressed {
                let anchor = (keyboardAnchorURL.flatMap { orderedURLs.contains($0) ? $0 : nil }) ?? fallbackCurrent
                if let anchorIndex = orderedURLs.firstIndex(of: anchor) {
                    let startIndex = min(anchorIndex, nextIndex)
                    let endIndex = max(anchorIndex, nextIndex)
                    newSelection = Set(orderedURLs[startIndex...endIndex])
                    keyboardAnchorURL = anchor
                } else {
                    newSelection = [nextURL]
                    keyboardAnchorURL = nextURL
                }
            } else {
                newSelection = [nextURL]
                keyboardAnchorURL = nextURL
            }
        } else {
            nextURL = delta > 0 ? orderedURLs.first! : orderedURLs.last!
            newSelection = [nextURL]
            keyboardAnchorURL = nextURL
        }

        keyboardFocusURL = nextURL

        if activePane == .left {
            leftSelection = newSelection
            onSelectionChange?(leftSelection)
            leftScrollToURL = nextURL
        } else {
            rightSelection = newSelection
            onSelectionChange?(rightSelection)
            rightScrollToURL = nextURL
        }
        return true
    }

    private func handleTypeSelectKey(_ event: NSEvent) -> Bool {
        guard hostingWindow?.attachedSheet == nil else { return false }

        if let responder = NSApp.keyWindow?.firstResponder as? NSTextView,
           responder.isEditable {
            return false
        }

        let disallowedModifiers: NSEvent.ModifierFlags = [.command, .control, .option]
        guard event.modifierFlags.intersection(disallowedModifiers).isEmpty else {
            return false
        }

        guard let chars = event.charactersIgnoringModifiers,
              chars.count == 1,
              let scalar = chars.unicodeScalars.first,
              CharacterSet.alphanumerics.contains(scalar) || CharacterSet.punctuationCharacters.contains(scalar) else {
            return false
        }

        let keyChar = chars.lowercased()
        let now = Date()
        let isWithinTimeout = now.timeIntervalSince(typeSelectLastKeyTime) <= 0.7
        typeSelectLastKeyTime = now

        func matchesName(_ name: String, prefix: String) -> Bool {
            name.range(of: prefix, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
        }

        if activeRemoteSite != nil {
            let orderedPaths = activePane == .left ? leftRemoteDisplayedPaths : rightRemoteDisplayedPaths
            guard !orderedPaths.isEmpty else { return false }

            let currentPath = activeRemoteSelection.first
            let currentIndex = currentPath.flatMap { orderedPaths.firstIndex(of: $0) }

            func nextRemoteMatch(prefix: String, startAfterCurrent: Bool) -> String? {
                if startAfterCurrent, let currentIndex {
                    let tail = orderedPaths[(currentIndex + 1)...]
                    if let found = tail.first(where: { matchesName(($0 as NSString).lastPathComponent, prefix: prefix) }) {
                        return found
                    }
                    return orderedPaths[...currentIndex].first(where: { matchesName(($0 as NSString).lastPathComponent, prefix: prefix) })
                }
                return orderedPaths.first(where: { matchesName(($0 as NSString).lastPathComponent, prefix: prefix) })
            }

            let matchedPath: String?
            if isWithinTimeout && !typeSelectQuery.isEmpty && typeSelectQuery != keyChar {
                let combined = typeSelectQuery + keyChar
                if let combinedMatch = nextRemoteMatch(prefix: combined, startAfterCurrent: false) {
                    typeSelectQuery = combined
                    matchedPath = combinedMatch
                } else {
                    typeSelectQuery = keyChar
                    let alreadyOnPrefix = currentPath.map { matchesName(($0 as NSString).lastPathComponent, prefix: keyChar) } ?? false
                    matchedPath = nextRemoteMatch(prefix: keyChar, startAfterCurrent: alreadyOnPrefix)
                }
            } else {
                typeSelectQuery = keyChar
                let alreadyOnPrefix = currentPath.map { matchesName(($0 as NSString).lastPathComponent, prefix: keyChar) } ?? false
                matchedPath = nextRemoteMatch(prefix: keyChar, startAfterCurrent: alreadyOnPrefix)
            }

            guard let targetPath = matchedPath else { return false }
            keyboardAnchorRemotePath = targetPath
            keyboardFocusRemotePath = targetPath

            if activePane == .left {
                leftRemoteSelection = [targetPath]
                leftRemoteScrollToPath = targetPath
            } else {
                rightRemoteSelection = [targetPath]
                rightRemoteScrollToPath = targetPath
            }
            return true
        }

        let orderedURLs = activePane == .left ? leftDisplayedURLs : rightDisplayedURLs
        guard !orderedURLs.isEmpty else { return false }

        let currentSelectedURL = activePaneSelection.first
        let currentIndex = currentSelectedURL.flatMap { orderedURLs.firstIndex(of: $0) }

        func matches(_ url: URL, prefix: String) -> Bool {
            matchesName(url.lastPathComponent, prefix: prefix)
        }

        func nextMatch(prefix: String, startAfterCurrent: Bool) -> URL? {
            if startAfterCurrent, let currentIndex {
                let tail = orderedURLs[(currentIndex + 1)...]
                if let foundInTail = tail.first(where: { matches($0, prefix: prefix) }) {
                    return foundInTail
                }
                let head = orderedURLs[...currentIndex]
                return head.first(where: { matches($0, prefix: prefix) })
            }
            return orderedURLs.first(where: { matches($0, prefix: prefix) })
        }

        let matchedURL: URL?
        if isWithinTimeout && !typeSelectQuery.isEmpty && typeSelectQuery != keyChar {
            let combined = typeSelectQuery + keyChar
            if let combinedMatch = nextMatch(prefix: combined, startAfterCurrent: false) {
                typeSelectQuery = combined
                matchedURL = combinedMatch
            } else {
                typeSelectQuery = keyChar
                let alreadyOnPrefix = currentSelectedURL.map { matches($0, prefix: keyChar) } ?? false
                matchedURL = nextMatch(prefix: keyChar, startAfterCurrent: alreadyOnPrefix)
            }
        } else {
            typeSelectQuery = keyChar
            let alreadyOnPrefix = currentSelectedURL.map { matches($0, prefix: keyChar) } ?? false
            matchedURL = nextMatch(prefix: keyChar, startAfterCurrent: alreadyOnPrefix)
        }

        guard let targetURL = matchedURL else { return false }

        keyboardAnchorURL = targetURL
        keyboardFocusURL = targetURL

        if activePane == .left {
            leftSelection = [targetURL]
            onSelectionChange?(leftSelection)
            leftScrollToURL = targetURL
        } else {
            rightSelection = [targetURL]
            onSelectionChange?(rightSelection)
            rightScrollToURL = targetURL
        }
        return true
    }

    private func performShortcutAction(_ action: ShortcutAction) {
        switch action {
        case .newWindow:
            (NSApp.delegate as? AppDelegate)?.openNewWindow()
        case .selectAllInActivePane:
            selectAllInActivePane()
        case .newFolderInActivePane:
            createNewFolderInActivePane()
        case .renameSelected:
            renameSelectedItem()
        case .copySelected:
            copySelectedFiles()
        case .cutSelected:
            cutSelectedFiles()
        case .pasteIntoActivePane:
            pasteFiles()
        case .deleteSelected:
            trashSelectedFiles()
        case .deleteSelectedPermanently:
            deleteSelectedFilesPermanently()
        case .undoLastOperation:
            undoLastOperation()
        case .redoLastOperation:
            redoLastOperation()
        case .compressSelected:
            compressSelectedFiles()
        case .refreshActivePane:
            refreshPane(activePane)
        case .openTerminalActivePane:
            openInTerminal(activePane == .left ? leftPath : rightPath)
        case .navigateBackActivePane:
            navigateBack(in: activePane)
        case .navigateForwardActivePane:
            navigateForward(in: activePane)
        case .navigateUpActivePane:
            navigateUp(in: activePane)
        }
    }
    
    private func shouldBypassShortcutInEditableContext(_ action: ShortcutAction) -> Bool {
        switch action {
        case .copySelected,
             .cutSelected,
             .pasteIntoActivePane,
             .undoLastOperation,
             .redoLastOperation:
            return true
        default:
            return false
        }
    }
    
    private func selectAllInActivePane() {
        if activeRemoteSite != nil {
            dispatchRemoteAction(.selectAll)
            return
        }
        let urls = activePane == .left ? leftDisplayedURLs : rightDisplayedURLs
        let selected = Set(urls)
        if activePane == .left {
            leftSelection = selected
            onSelectionChange?(leftSelection)
        } else {
            rightSelection = selected
            onSelectionChange?(rightSelection)
        }
    }
    
    private func createNewFolderInActivePane() {
        if activeRemoteSite != nil {
            dispatchRemoteAction(.createFolder)
            return
        }
        let targetDirectory = activePane == .left ? leftPath : rightPath
        let baseName = "New Folder"
        var candidateName = baseName
        var counter = 1
        
        while FileManager.default.fileExists(atPath: targetDirectory.appendingPathComponent(candidateName).path) {
            candidateName = "\(baseName) \(counter)"
            counter += 1
        }
        
        let newFolderURL = targetDirectory.appendingPathComponent(candidateName)
        do {
            try FileManager.default.createDirectory(at: newFolderURL, withIntermediateDirectories: false)
            suppressDirectoryWatcher(for: targetDirectory)
            if activePane == .left {
                leftSelection = [newFolderURL]
                onSelectionChange?(leftSelection)
                leftScrollToAndEditURL = newFolderURL
            } else {
                rightSelection = [newFolderURL]
                onSelectionChange?(rightSelection)
                rightScrollToAndEditURL = newFolderURL
            }
        } catch {
            print("Error creating folder in active pane: \(error)")
        }
    }

    private func createNewFileInActivePane() {
        guard activeRemoteSite == nil else { return }
        let targetDirectory = activePane == .left ? leftPath : rightPath
        let baseName = "New File"
        let ext = "txt"
        var candidateName = "\(baseName).\(ext)"
        var counter = 1

        while FileManager.default.fileExists(atPath: targetDirectory.appendingPathComponent(candidateName).path) {
            candidateName = "\(baseName) \(counter).\(ext)"
            counter += 1
        }

        let newFileURL = targetDirectory.appendingPathComponent(candidateName)
        do {
            try "".write(to: newFileURL, atomically: true, encoding: .utf8)
            suppressDirectoryWatcher(for: targetDirectory)
            if activePane == .left {
                leftSelection = [newFileURL]
                onSelectionChange?(leftSelection)
                leftScrollToAndEditURL = newFileURL
            } else {
                rightSelection = [newFileURL]
                onSelectionChange?(rightSelection)
                rightScrollToAndEditURL = newFileURL
            }
        } catch {
            print("Error creating file in active pane: \(error)")
        }
    }
}

