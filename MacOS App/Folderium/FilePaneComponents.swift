import SwiftUI
import AppKit
import Darwin
import QuickLookThumbnailing
import UniformTypeIdentifiers

final class FileThumbnailLoader {
    static let shared = FileThumbnailLoader()
    private let cache = NSCache<NSString, NSImage>()
    private static let directImageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "gif", "bmp", "tiff", "tif", "webp", "heic", "heif"
    ]
    
    private init() {}
    
    func thumbnail(for url: URL, isDirectory: Bool, size: CGFloat, scale: CGFloat) async -> NSImage {
        await Task.detached(priority: .utility) {
            await FileThumbnailLoader.shared.loadThumbnail(
                for: url,
                isDirectory: isDirectory,
                size: size,
                scale: scale
            )
        }.value
    }
    
    private func loadThumbnail(for url: URL, isDirectory: Bool, size: CGFloat, scale: CGFloat) async -> NSImage {
        let cacheKey = "\(url.path)|\(Int(size))" as NSString
        if let cached = cache.object(forKey: cacheKey) {
            return cached
        }
        
        if isDirectory {
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            let fitted = fittedSquareThumbnail(from: icon, size: size)
            cache.setObject(fitted, forKey: cacheKey)
            return fitted
        }
        
        let fileExtension = url.pathExtension.lowercased()
        if Self.directImageExtensions.contains(fileExtension),
           let image = NSImage(contentsOf: url) {
            let fitted = fittedSquareThumbnail(from: image, size: size)
            cache.setObject(fitted, forKey: cacheKey)
            return fitted
        }
        
        let generated = await generateQuickLookThumbnail(for: url, size: size, scale: scale)
        let fitted = fittedSquareThumbnail(from: generated, size: size)
        cache.setObject(fitted, forKey: cacheKey)
        return fitted
    }
    
    private func fittedSquareThumbnail(from image: NSImage, size: CGFloat) -> NSImage {
        let target = NSSize(width: size, height: size)
        let fitted = NSImage(size: target)
        fitted.lockFocus()
        
        NSColor.clear.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: target)).fill()
        
        let source = image.size
        guard source.width > 0, source.height > 0 else {
            fitted.unlockFocus()
            return image
        }
        
        let scale = max(target.width / source.width, target.height / source.height)
        let drawSize = NSSize(width: source.width * scale, height: source.height * scale)
        let drawOrigin = NSPoint(
            x: (target.width - drawSize.width) / 2,
            y: (target.height - drawSize.height) / 2
        )
        image.draw(
            in: NSRect(origin: drawOrigin, size: drawSize),
            from: NSRect(origin: .zero, size: source),
            operation: .sourceOver,
            fraction: 1.0
        )
        
        fitted.unlockFocus()
        return fitted
    }
    
    private func generateQuickLookThumbnail(for url: URL, size: CGFloat, scale: CGFloat) async -> NSImage {
        await withCheckedContinuation { continuation in
            let request = QLThumbnailGenerator.Request(
                fileAt: url,
                size: CGSize(width: size, height: size),
                scale: scale,
                representationTypes: .thumbnail
            )
            
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
                if let representation {
                    continuation.resume(returning: representation.nsImage)
                } else {
                    continuation.resume(returning: NSWorkspace.shared.icon(forFile: url.path))
                }
            }
        }
    }
}

struct FileThumbnailView: View {
    @AppStorage("folderium.softDarkThemeEnabled") private var softDarkThemeEnabled: Bool = false
    
    let file: FileItem
    let size: CGFloat
    
    @State private var image: NSImage?
    
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(FolderiumTheme.controlBackground(isSoftDark: softDarkThemeEnabled))
            
            Group {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: file.iconName)
                        .font(.system(size: size * 0.34))
                        .foregroundColor(file.iconColor)
                        .symbolRenderingMode(.hierarchical)
                }
            }
            .frame(width: size, height: size)
            .clipped()
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .task(id: "\(file.url.path)-\(Int(size))") {
            let scale = NSScreen.main?.backingScaleFactor ?? 2
            let loaded = await FileThumbnailLoader.shared.thumbnail(
                for: file.url,
                isDirectory: file.isDirectory,
                size: size,
                scale: scale
            )
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}

struct FileGalleryItemView: View {
    @AppStorage("folderium.softDarkThemeEnabled") private var softDarkThemeEnabled: Bool = false
    @AppStorage("folderium.globalFontSize") private var globalFontSize: Double = 12
    @FocusState private var inlineRenameFieldFocused: Bool
    @State private var isDropTargeted: Bool = false
    
    let file: FileItem
    let thumbnailSize: CGFloat
    let isSelected: Bool
    let selectionCount: Int
    let isPartOfSelection: Bool
    let isInlineRenaming: Bool
    @Binding var inlineRenameText: String
    let onSelectWithModifiers: (Bool, Bool) -> Void
    let onDoubleClick: () -> Void
    let onCommitInlineRename: () -> Void
    let onCancelInlineRename: () -> Void
    var onBeginInlineRename: (() -> Void)? = nil
    let onFileOperation: () -> Void
    let onRecordMoveBatch: (_ title: String, _ pairs: [(from: URL, to: URL)]) -> Void
    let canPasteFromClipboard: Bool
    let onPasteIntoFolder: (URL) -> Void
    let onBulkCompress: () -> Void
    let onDropToFolder: (URL?, [NSItemProvider]) -> Bool
    let selectedURLsProvider: () -> [URL]
    let onFocus: () -> Void
    private static let internalDragPrefix = "folderium-internal-drag-v1"
    
    private var labelFont: Font {
        .system(size: CGFloat(max(globalFontSize - (thumbnailSize > 80 ? 1 : 2), 9)))
    }
    
    var body: some View {
        VStack(spacing: 8) {
            FileThumbnailView(file: file, size: thumbnailSize)
                .frame(width: thumbnailSize, height: thumbnailSize)
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
                }
            
            if isInlineRenaming {
                TextField("", text: $inlineRenameText)
                    .textFieldStyle(.roundedBorder)
                    .font(labelFont)
                    .multilineTextAlignment(.center)
                    .focused($inlineRenameFieldFocused)
                    .onSubmit {
                        onCommitInlineRename()
                    }
                    .onExitCommand {
                        onCancelInlineRename()
                    }
            } else {
                Text(file.name)
                    .font(labelFont)
                    .foregroundColor(.primary)
                    .lineLimit(thumbnailSize > 80 ? 3 : 2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .center)
        .clipped()
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isDropTargeted ? Color.accentColor.opacity(0.22) : (isSelected ? Color.accentColor.opacity(0.18) : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isDropTargeted ? Color.accentColor : Color.clear, lineWidth: 2)
                .allowsHitTesting(false)
        )
        .contentShape(Rectangle())
        .overlay {
            RowMouseCaptureView { event in
                let modifierFlags = event.modifierFlags
                let isCommandPressed = modifierFlags.contains(.command)
                let isShiftPressed = modifierFlags.contains(.shift)
                let shouldPreserveMultiSelection =
                    !isCommandPressed &&
                    !isShiftPressed &&
                    selectionCount > 1 &&
                    isPartOfSelection
                
                if !shouldPreserveMultiSelection {
                    onSelectWithModifiers(isCommandPressed, isShiftPressed)
                }
                onFocus()
                
                if event.clickCount >= 2 {
                    onDoubleClick()
                }
            }
        }
        .onDrop(of: [.fileURL, .plainText], isTargeted: file.isDirectory ? $isDropTargeted : nil) { providers in
            onDropToFolder(file.isDirectory ? file.url : nil, providers)
        }
        .contextMenu {
            FileContextMenu(
                file: file,
                currentSelectionCount: selectionCount,
                onFileOperation: onFileOperation,
                onSelect: {
                    onSelectWithModifiers(false, false)
                },
                onBeginInlineRename: onBeginInlineRename,
                onRecordMoveBatch: onRecordMoveBatch,
                canPasteFromClipboard: canPasteFromClipboard,
                onPasteIntoFolder: onPasteIntoFolder,
                onBulkCompress: onBulkCompress
            )
        }
        .onDrag {
            let draggedURLs = dragSelectionURLs()
            let payload = Self.internalDragPrefix + "\n" + draggedURLs.map(\.path).joined(separator: "\n")
            return NSItemProvider(object: payload as NSString)
        } preview: {
            dragPreview
        }
        .onAppear {
            if isInlineRenaming {
                inlineRenameFieldFocused = true
            }
        }
        .onChange(of: isInlineRenaming) { _, newValue in
            inlineRenameFieldFocused = newValue
        }
    }
    
    private func dragSelectionURLs() -> [URL] {
        if isPartOfSelection, selectionCount > 0 {
            return selectedURLsProvider()
        }
        return [file.url]
    }
    
    @ViewBuilder
    private var dragPreview: some View {
        let draggedURLs = dragSelectionURLs()
        HStack(spacing: 8) {
            Image(systemName: draggedURLs.count > 1 ? "doc.on.doc.fill" : file.iconName)
                .foregroundColor(draggedURLs.count > 1 ? .blue : file.iconColor)
                .symbolRenderingMode(.hierarchical)
            
            if draggedURLs.count > 1 {
                Text("\(draggedURLs.count) items")
                    .font(.system(size: max(globalFontSize - 1, 11), weight: .semibold))
            } else {
                Text(file.name)
                    .font(.system(size: max(globalFontSize - 1, 11), weight: .semibold))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(FolderiumTheme.controlBackground(isSoftDark: softDarkThemeEnabled))
        .cornerRadius(8)
    }
}

struct FileRowView: View {
    @AppStorage("folderium.softDarkThemeEnabled") private var softDarkThemeEnabled: Bool = false
    @AppStorage("folderium.globalFontSize") private var globalFontSize: Double = 12
    @FocusState private var inlineRenameFieldFocused: Bool
    @State private var isNameTooltipVisible: Bool = false
    @State private var isDropTargeted: Bool = false
    private static let rowDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter
    }()
    
    let file: FileItem
    let isSelected: Bool
    let selectionCount: Int
    let isPartOfSelection: Bool
    let isStriped: Bool
    let isInlineRenaming: Bool
    @Binding var inlineRenameText: String
    let visibleColumns: [FilePaneView.FileColumn]
    let columnWidths: [FilePaneView.FileColumn: CGFloat]
    let resolvedColumnWidths: [FilePaneView.FileColumn: CGFloat]
    let onSelectWithModifiers: (Bool, Bool) -> Void
    let onDoubleClick: () -> Void
    let onCommitInlineRename: () -> Void
    let onCancelInlineRename: () -> Void
    var onBeginInlineRename: (() -> Void)? = nil
    let onFileOperation: () -> Void
    let onRecordMoveBatch: (_ title: String, _ pairs: [(from: URL, to: URL)]) -> Void
    let canPasteFromClipboard: Bool
    let onPasteIntoFolder: (URL) -> Void
    let onBulkCompress: () -> Void
    let onDropToFolder: (URL?, [NSItemProvider]) -> Bool
    let selectedURLsProvider: () -> [URL]
    let onFocus: () -> Void
    private static let internalDragPrefix = "folderium-internal-drag-v1"
    
    private var backgroundColor: Color {
        if isDropTargeted && file.isDirectory {
            return Color.accentColor.opacity(0.22)
        }
        if isSelected {
            return Color.accentColor.opacity(0.3)
        } else if isStriped {
            return FolderiumTheme.stripedRowBackground(isSoftDark: softDarkThemeEnabled)
        } else {
            return Color.clear
        }
    }
    
    var body: some View {
        HStack(spacing: 14) {
            ForEach(visibleColumns, id: \.self) { column in
                columnValueView(for: column)
                    .frame(width: width(for: column), alignment: columnValueAlignment(for: column))
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(backgroundColor)
        .contentShape(Rectangle())
        .clipped()
        .overlay {
            RowMouseCaptureView { event in
                let modifierFlags = event.modifierFlags
                let isCommandPressed = modifierFlags.contains(.command)
                let isShiftPressed = modifierFlags.contains(.shift)
                let shouldPreserveMultiSelection =
                    !isCommandPressed &&
                    !isShiftPressed &&
                    selectionCount > 1 &&
                    isPartOfSelection

                if !shouldPreserveMultiSelection {
                    onSelectWithModifiers(isCommandPressed, isShiftPressed)
                }
                onFocus()

                if event.clickCount >= 2 {
                    onDoubleClick()
                }
            }
        }
        .onDrop(of: [.fileURL, .plainText], isTargeted: file.isDirectory ? $isDropTargeted : nil) { providers in
            // If dropped over a non-folder row, fall back to pane's current path.
            onDropToFolder(file.isDirectory ? file.url : nil, providers)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(isDropTargeted && file.isDirectory ? Color.accentColor : Color.clear, lineWidth: 2)
                .allowsHitTesting(false)
        )
        .contextMenu {
            FileContextMenu(
                file: file, 
                currentSelectionCount: selectionCount,
                onFileOperation: onFileOperation, 
                onSelect: {
                    onSelectWithModifiers(false, false)
                },
                onBeginInlineRename: onBeginInlineRename,
                onRecordMoveBatch: onRecordMoveBatch,
                canPasteFromClipboard: canPasteFromClipboard,
                onPasteIntoFolder: onPasteIntoFolder,
                onBulkCompress: onBulkCompress
            )
        }
        .onDrag {
            let draggedURLs = dragSelectionURLs()
            let payload = Self.internalDragPrefix + "\n" + draggedURLs.map(\.path).joined(separator: "\n")
            return NSItemProvider(object: payload as NSString)
        } preview: {
            dragPreview
        }
        .onAppear {
            if isInlineRenaming {
                inlineRenameFieldFocused = true
            }
        }
        .onChange(of: isInlineRenaming) { _, newValue in
            inlineRenameFieldFocused = newValue
            if newValue {
                isNameTooltipVisible = false
            }
        }
    }
    
    private func formatDate(_ date: Date?) -> String {
        guard let date = date else { return "--" }
        return Self.rowDateFormatter.string(from: date)
    }

    private func width(for column: FilePaneView.FileColumn) -> CGFloat {
        if let resolved = resolvedColumnWidths[column] {
            return resolved
        }
        let defaultWidth = FilePaneView.FileColumn.defaultWidths[column] ?? 120
        return max(columnWidths[column] ?? defaultWidth, column.minWidth)
    }
    
    private func columnValueAlignment(for column: FilePaneView.FileColumn) -> Alignment {
        switch column {
        case .size, .modified, .created:
            return .trailing
        default:
            return .leading
        }
    }

    @ViewBuilder
    private func columnValueView(for column: FilePaneView.FileColumn) -> some View {
        switch column {
        case .name:
            HStack {
                Image(systemName: file.iconName)
                    .foregroundColor(file.iconColor)
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 16)

                if isInlineRenaming {
                    TextField("", text: $inlineRenameText)
                        .textFieldStyle(.roundedBorder)
                        .focused($inlineRenameFieldFocused)
                        .onSubmit {
                            onCommitInlineRename()
                        }
                        .onExitCommand {
                            onCancelInlineRename()
                        }
                } else {
                    Text(file.name)
                        .font(.system(size: CGFloat(globalFontSize)))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .onHover { hovering in
                            isNameTooltipVisible = hovering
                        }
                        .popover(isPresented: $isNameTooltipVisible, arrowEdge: .bottom) {
                            Text(file.url.lastPathComponent)
                                .font(.system(size: max(globalFontSize - 1, 10)))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                        }
                }
            }
        case .type:
            Text(file.localizedType)
                .font(.system(size: CGFloat(globalFontSize)))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        case .fileExtension:
            Text(file.isDirectory ? "--" : (file.fileExtension.isEmpty ? "--" : ".\(file.fileExtension)"))
                .font(.system(size: CGFloat(globalFontSize)))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        case .size:
            Text(file.isDirectory ? "--" : file.sizeString)
                .font(.system(size: CGFloat(globalFontSize)))
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        case .modified:
            Text(formatDate(file.modificationDate))
                .font(.system(size: CGFloat(globalFontSize)))
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        case .created:
            Text(formatDate(file.creationDate))
                .font(.system(size: CGFloat(globalFontSize)))
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        case .permissions:
            Text(file.permissionsDisplay)
                .font(.system(size: CGFloat(max(globalFontSize - 1, 10)), design: .monospaced))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private func dragSelectionURLs() -> [URL] {
        if isPartOfSelection, selectionCount > 0 {
            return selectedURLsProvider()
        }
        return [file.url]
    }

    @ViewBuilder
    private var dragPreview: some View {
        let draggedURLs = dragSelectionURLs()
        HStack(spacing: 8) {
            Image(systemName: draggedURLs.count > 1 ? "doc.on.doc.fill" : file.iconName)
                .foregroundColor(draggedURLs.count > 1 ? .blue : file.iconColor)
                .symbolRenderingMode(.hierarchical)

            if draggedURLs.count > 1 {
                Text("\(draggedURLs.count) items")
                    .font(.system(size: max(globalFontSize - 1, 11), weight: .semibold))
            } else {
                Text(file.name)
                    .font(.system(size: max(globalFontSize - 1, 11), weight: .semibold))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(FolderiumTheme.controlBackground(isSoftDark: softDarkThemeEnabled))
        .cornerRadius(8)
        .shadow(color: .black.opacity(0.18), radius: 4, x: 0, y: 2)
    }
}

struct SearchResultRowView: View {
    @AppStorage("folderium.softDarkThemeEnabled") private var softDarkThemeEnabled: Bool = false
    @AppStorage("folderium.globalFontSize") private var globalFontSize: Double = 12
    let result: SearchResult
    let isSelected: Bool
    let onSelect: () -> Void
    let onOpen: () -> Void
    
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: result.isDirectory ? "folder.fill" : "doc")
                    .foregroundColor(result.isDirectory ? .blue : .secondary)
                    .frame(width: 16)
                
                VStack(alignment: .leading, spacing: 1) {
                    Text(result.name)
                        .font(.system(size: CGFloat(globalFontSize)))
                        .lineLimit(1)
                    
                    Text(result.url.path)
                        .font(.system(size: CGFloat(max(globalFontSize - 2, 10))))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                
                Spacer()
                
                if !result.isDirectory {
                    Text(result.sizeString)
                        .font(.system(size: CGFloat(max(globalFontSize - 2, 10))))
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(isSelected ? Color.accentColor.opacity(0.25) : Color.clear)
            .contentShape(Rectangle())
            .overlay {
                RowMouseCaptureView { event in
                    onSelect()
                    if event.clickCount >= 2 {
                        onOpen()
                    }
                }
            }
            
            Divider()
                .background(FolderiumTheme.separator(isSoftDark: softDarkThemeEnabled))
        }
    }
}

struct RowMouseCaptureView: NSViewRepresentable {
    let onMouseDown: (NSEvent) -> Void

    func makeNSView(context: Context) -> MouseCaptureNSView {
        let view = MouseCaptureNSView()
        view.onMouseDown = onMouseDown
        return view
    }

    func updateNSView(_ nsView: MouseCaptureNSView, context: Context) {
        nsView.onMouseDown = onMouseDown
    }

    final class MouseCaptureNSView: NSView {
        var onMouseDown: ((NSEvent) -> Void)?

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.backgroundColor = NSColor.clear.cgColor
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
            true
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            self
        }

        override func mouseDown(with event: NSEvent) {
            onMouseDown?(event)
        }

        // Let right-click pass through so SwiftUI context menus still work.
        override func rightMouseDown(with event: NSEvent) {
            nextResponder?.rightMouseDown(with: event)
        }
    }
}

// MARK: - Sandbox Access

enum PaneBookmarkKey: String {
    case left, right
}

enum SandboxAccessManager {
    private static let leftBookmarkKey = "folderium.bookmark.left"
    private static let rightBookmarkKey = "folderium.bookmark.right"
    private static let grantedBookmarksKey = "folderium.bookmarks.granted"
    private static var activeScopedURLs: [PaneBookmarkKey: URL] = [:]
    private static var grantedScopedURLs: [String: URL] = [:]
    private static var didRestoreGrantedBookmarks = false
    static let defaultDirectory = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        ?? URL(fileURLWithPath: NSHomeDirectory())
    
    @MainActor
    static func prepareNavigation(to url: URL, for pane: PaneBookmarkKey) -> URL? {
        restoreAllGrantedBookmarksIfNeeded()
        let candidates = navigationCandidates(for: url)
        
        for candidate in candidates where isAccessibleDirectory(candidate) {
            return candidate
        }
        
        if let bookmarkedURL = ensureBookmarkAccess(for: pane) {
            for candidate in candidates where isWithinBookmarkedRoot(candidate, bookmarkedURL: bookmarkedURL) {
                if isAccessibleDirectory(candidate) {
                    return candidate
                }
            }
        }
        
        return requestUserAccess(to: candidates.first ?? url, for: pane)
    }
    
    static func restoreSavedPath(_ savedPathRaw: String, for pane: PaneBookmarkKey) -> URL? {
        guard !savedPathRaw.isEmpty else { return nil }
        let candidate = URL(fileURLWithPath: savedPathRaw)
        return navigationCandidates(for: candidate).first(where: { isAccessibleDirectory($0) })
    }
    
    static func activeScopedURL(for pane: PaneBookmarkKey) -> URL? {
        activeScopedURLs[pane]
    }
    
    static func ensureBookmarkAccess(for pane: PaneBookmarkKey) -> URL? {
        if let activeURL = activeScopedURLs[pane], isAccessibleDirectory(activeURL) {
            return activeURL
        }
        return restoreBookmark(for: pane)
    }
    
    private static func navigationCandidates(for url: URL) -> [URL] {
        let standardized = url.standardizedFileURL
        let resolved = standardized.resolvingSymlinksInPath()
        if resolved == standardized {
            return [standardized]
        }
        return [standardized, resolved]
    }
    
    static func isAccessibleDirectory(_ url: URL) -> Bool {
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              fileManager.isReadableFile(atPath: url.path) else {
            return false
        }
        
        do {
            _ = try fileManager.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
            )
            return true
        } catch {
            return false
        }
    }
    
    private static func isWithinBookmarkedRoot(_ url: URL, bookmarkedURL: URL) -> Bool {
        let target = url.standardizedFileURL.path
        let root = bookmarkedURL.standardizedFileURL.path
        return target == root || target.hasPrefix(root + "/")
    }

    private static func fallbackPromptDirectory() -> URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
    }

    private static func isVolumeRoot(_ url: URL) -> Bool {
        let standardized = url.standardizedFileURL.path
        return standardized == "/" || standardized == "/System/Volumes/Data"
    }
    
    @MainActor
    private static func requestUserAccess(to suggestedURL: URL, for pane: PaneBookmarkKey) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "Open Folder"

        let promptDirectory = isVolumeRoot(suggestedURL) ? fallbackPromptDirectory() : suggestedURL
        panel.directoryURL = promptDirectory
        panel.message = "Choose a folder to open in Folderium."
        
        guard panel.runModal() == .OK, let selectedURL = panel.url else {
            return nil
        }

        guard !isVolumeRoot(selectedURL) else {
            let alert = NSAlert()
            alert.messageText = "Choose a Specific Folder"
            alert.informativeText = "Please choose a specific folder in your Home directory instead of the whole disk."
            alert.addButton(withTitle: "OK")
            alert.alertStyle = .warning
            alert.runModal()
            return nil
        }
        
        guard selectedURL.startAccessingSecurityScopedResource() else {
            showAccessDeniedAlert(for: selectedURL)
            return nil
        }
        
        endActiveAccess(for: pane)
        activeScopedURLs[pane] = selectedURL
        saveBookmark(for: pane, url: selectedURL)
        recordGrantedBookmark(selectedURL)
        
        let candidates = navigationCandidates(for: selectedURL)
        if let accessibleURL = candidates.first(where: { isAccessibleDirectory($0) }) {
            return accessibleURL
        }
        
        showAccessDeniedAlert(for: selectedURL)
        return nil
    }
    
    @MainActor
    private static func showAccessDeniedAlert(for url: URL) {
        let alert = NSAlert()
        alert.messageText = "Cannot Access Folder"
        alert.informativeText = "Folderium does not have permission to open \"\(url.lastPathComponent)\"."
        alert.addButton(withTitle: "OK")
        alert.alertStyle = .warning
        alert.runModal()
    }
    
    static func endActiveAccess(for pane: PaneBookmarkKey) {
        if let scopedURL = activeScopedURLs[pane] {
            if grantedScopedURLs[scopedURL.standardizedFileURL.path] == nil {
                scopedURL.stopAccessingSecurityScopedResource()
            }
            activeScopedURLs[pane] = nil
        }
    }

    private static func recordGrantedBookmark(_ url: URL) {
        let keyPath = url.standardizedFileURL.path
        grantedScopedURLs[keyPath] = url
        guard let data = try? url.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) else { return }
        var stored = UserDefaults.standard.dictionary(forKey: grantedBookmarksKey) as? [String: Data] ?? [:]
        stored[keyPath] = data
        UserDefaults.standard.set(stored, forKey: grantedBookmarksKey)
    }

    private static func restoreAllGrantedBookmarksIfNeeded() {
        guard !didRestoreGrantedBookmarks else { return }
        didRestoreGrantedBookmarks = true
        guard let stored = UserDefaults.standard.dictionary(forKey: grantedBookmarksKey) as? [String: Data] else {
            return
        }
        for (pathKey, data) in stored {
            var isStale = false
            if let url = try? URL(
                resolvingBookmarkData: data,
                options: .withSecurityScope,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ), url.startAccessingSecurityScopedResource() {
                grantedScopedURLs[pathKey] = url
                if isStale {
                    recordGrantedBookmark(url)
                }
            }
        }
    }
    
    static func trackActiveAccess(to url: URL, for pane: PaneBookmarkKey) {
        activeScopedURLs[pane] = url
    }
    
    static func saveBookmark(for pane: PaneBookmarkKey, url: URL) {
        do {
            let data = try url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            UserDefaults.standard.set(data, forKey: bookmarkKey(for: pane))
        } catch {
            print("Failed to save bookmark for \(pane.rawValue): \(error)")
        }
    }
    
    static func restoreBookmark(for pane: PaneBookmarkKey) -> URL? {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey(for: pane)) else {
            return nil
        }
        
        var isStale = false
        do {
            let url = try URL(
                resolvingBookmarkData: data,
                options: .withSecurityScope,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            
            if isStale {
                saveBookmark(for: pane, url: url)
            }
            
            endActiveAccess(for: pane)
            guard url.startAccessingSecurityScopedResource() else {
                print("Failed to access restored bookmark for \(pane.rawValue)")
                return nil
            }
            activeScopedURLs[pane] = url
            
            return url
        } catch {
            print("Failed to restore bookmark for \(pane.rawValue): \(error)")
            return nil
        }
    }
    
    private static func bookmarkKey(for pane: PaneBookmarkKey) -> String {
        switch pane {
        case .left:
            return leftBookmarkKey
        case .right:
            return rightBookmarkKey
        }
    }
}

// MARK: - Data Models

class FileTab: ObservableObject, Identifiable, Equatable {
    let id = UUID()
    @Published var name: String
    @Published var leftPath: URL
    @Published var rightPath: URL
    
    init(
        name: String = "New Tab",
        leftPath: URL = SandboxAccessManager.defaultDirectory,
        rightPath: URL = SandboxAccessManager.defaultDirectory
    ) {
        self.name = name
        self.leftPath = leftPath
        self.rightPath = rightPath
    }
    
    static func == (lhs: FileTab, rhs: FileTab) -> Bool {
        return lhs.id == rhs.id
    }
}

class TabManager: ObservableObject {
    @Published var tabs: [FileTab] = []
    
    init() {
        // Add initial tab
        addTab()
    }
    
    func addTab() {
        let tab = FileTab()
        tabs.append(tab)
    }
    
    func closeTab(_ id: UUID) {
        tabs.removeAll { $0.id == id }
    }
}

struct FileItem {
    let url: URL
    let name: String
    let isDirectory: Bool
    let isSymbolicLink: Bool
    let size: Int64
    let sizeString: String
    let modificationDate: Date?
    let creationDate: Date?
    let fileExtension: String
    let localizedType: String
    let permissionsDisplay: String
    
    init(url: URL) {
        self.url = url
        self.name = url.lastPathComponent
        self.fileExtension = url.pathExtension.lowercased()
        
        do {
            let resourceValues = try url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey, .isSymbolicLinkKey, .localizedTypeDescriptionKey])
            var detectedIsDirectory = resourceValues.isDirectory ?? false
            let isSymbolicLink = resourceValues.isSymbolicLink ?? false
            
            // Special handling for OneDrive and other cloud storage folders
            // These are often symbolic links or special folders that don't report as directories
            if name.lowercased().contains("onedrive") || 
               name.lowercased().contains("dropbox") || 
               name.lowercased().contains("google drive") ||
               name.lowercased().contains("icloud") {
                
                // Force cloud storage folders to be treated as directories for display purposes
                // but they will be handled specially in double-click
                detectedIsDirectory = true
                print("Cloud storage folder detected: \(name), treating as directory for display")
            }
            
            self.isDirectory = detectedIsDirectory
            self.isSymbolicLink = isSymbolicLink
            self.size = Int64(resourceValues.fileSize ?? 0)
            self.modificationDate = resourceValues.contentModificationDate
            self.creationDate = resourceValues.creationDate
            self.localizedType = resourceValues.localizedTypeDescription ?? Self.defaultTypeName(for: fileExtension, isDirectory: detectedIsDirectory)
            self.permissionsDisplay = Self.formatPosixPermissions(for: url, isDirectory: detectedIsDirectory, isSymbolicLink: isSymbolicLink)
        } catch {
            print("Error getting resource values for \(url): \(error)")
            self.isDirectory = false
            self.isSymbolicLink = false
            self.size = 0
            self.modificationDate = nil
            self.creationDate = nil
            self.localizedType = Self.defaultTypeName(for: fileExtension, isDirectory: false)
            self.permissionsDisplay = "--"
        }
        
        if isDirectory {
            self.sizeString = ""
        } else {
            self.sizeString = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        }
    }
    
    private static func defaultTypeName(for fileExtension: String, isDirectory: Bool) -> String {
        if isDirectory { return "Folder" }
        if fileExtension.isEmpty { return "File" }
        return fileExtension.uppercased() + " File"
    }

    private static func formatPosixPermissions(for url: URL, isDirectory: Bool, isSymbolicLink: Bool) -> String {
        var fileStat = stat()
        guard lstat(url.path, &fileStat) == 0 else {
            return "--"
        }
        let mode = UInt16(fileStat.st_mode) & 0o777
        let octal = String(format: "%03o", mode)
        let prefix = isSymbolicLink ? "l" : (isDirectory ? "d" : "-")
        func triad(_ shift: UInt16) -> String {
            let bits = (mode >> shift) & 0b111
            let r = (bits & 0b100) != 0 ? "r" : "-"
            let w = (bits & 0b010) != 0 ? "w" : "-"
            let x = (bits & 0b001) != 0 ? "x" : "-"
            return r + w + x
        }
        return "\(prefix)\(triad(6))\(triad(3))\(triad(0)) (\(octal))"
    }
    
    var iconName: String {
        if isDirectory {
            return isSymbolicLink ? "folder.badge.plus" : "folder.fill"
        }
        
        switch fileExtension {
        // Images
        case "jpg", "jpeg", "png", "gif", "bmp", "tiff", "tif", "webp", "heic", "heif":
            return "photo"
        case "svg":
            return "photo.artframe"
        
        // Documents
        case "pdf":
            return "doc.richtext"
        case "doc", "docx":
            return "doc.text"
        case "xls", "xlsx":
            return "tablecells"
        case "ppt", "pptx":
            return "rectangle.stack"
        case "txt", "rtf":
            return "doc.plaintext"
        case "md", "markdown":
            return "doc.text"
        
        // Code files
        case "swift":
            return "swift"
        case "py":
            return "p.circle"
        case "js", "jsx":
            return "j.circle"
        case "ts", "tsx":
            return "t.circle"
        case "html", "htm":
            return "globe"
        case "css":
            return "paintbrush"
        case "json":
            return "curlybraces"
        case "xml":
            return "doc.plaintext"
        case "yaml", "yml":
            return "y.circle"
        case "sh", "bash":
            return "terminal"
        case "c", "cpp", "h", "hpp":
            return "c.circle"
        case "java":
            return "j.circle"
        case "php":
            return "p.circle"
        case "rb":
            return "r.circle"
        case "go":
            return "g.circle"
        case "rs":
            return "r.circle"
        
        // Archives
        case "zip", "rar", "7z", "tar", "gz", "bz2", "xz":
            return "archivebox"
        
        // Audio
        case "mp3", "wav", "aac", "flac", "m4a", "ogg":
            return "music.note"
        
        // Video
        case "mp4", "mov", "avi", "mkv", "wmv", "flv", "webm":
            return "video"
        
        // System files
        case "dmg", "pkg", "app":
            return "app"
        case "exe", "msi":
            return "exclamationmark.triangle"
        
        // Default
        default:
            return "doc"
        }
    }
    
    var iconColor: Color {
        if isDirectory {
            return .blue
        }
        
        switch fileExtension {
        // Images
        case "jpg", "jpeg", "png", "gif", "bmp", "tiff", "tif", "webp", "heic", "heif", "svg":
            return .green
        
        // Documents
        case "pdf":
            return .red
        case "doc", "docx", "txt", "rtf", "md", "markdown":
            return .blue
        case "xls", "xlsx":
            return .green
        case "ppt", "pptx":
            return .orange
        
        // Code files
        case "swift", "py", "js", "jsx", "ts", "tsx", "html", "htm", "css", "json", "xml", "yaml", "yml", "sh", "bash", "c", "cpp", "h", "hpp", "java", "php", "rb", "go", "rs":
            return .purple
        
        // Archives
        case "zip", "rar", "7z", "tar", "gz", "bz2", "xz":
            return .brown
        
        // Audio
        case "mp3", "wav", "aac", "flac", "m4a", "ogg":
            return .pink
        
        // Video
        case "mp4", "mov", "avi", "mkv", "wmv", "flv", "webm":
            return .purple
        
        // System files
        case "dmg", "pkg", "app":
            return .blue
        case "exe", "msi":
            return .red
        
        // Default
        default:
            return .secondary
        }
    }
}

struct FileContextMenu: View {
    let file: FileItem
    let currentSelectionCount: Int
    let onFileOperation: () -> Void
    let onSelect: () -> Void
    var onBeginInlineRename: (() -> Void)? = nil
    let onRecordMoveBatch: (_ title: String, _ pairs: [(from: URL, to: URL)]) -> Void
    let canPasteFromClipboard: Bool
    let onPasteIntoFolder: (URL) -> Void
    let onBulkCompress: () -> Void
    
    enum ActionType {
        case delete, moveToTrash
    }
    
    private var openWithApplications: [URL] {
        guard !file.isDirectory else { return [] }
        return NSWorkspace.shared
            .urlsForApplications(toOpen: file.url)
            .filter { $0.pathExtension.lowercased() == "app" }
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button("Open") {
                onSelect()
                openFile()
            }
            
            if !file.isDirectory {
                Menu("Open With") {
                    if openWithApplications.isEmpty {
                        Text("No compatible apps found")
                    } else {
                        ForEach(Array(openWithApplications.prefix(12)), id: \.path) { appURL in
                            Button(displayName(for: appURL)) {
                                onSelect()
                                openFile(with: appURL)
                            }
                        }
                    }
                    
                    Divider()
                    
                    Button("Other...") {
                        onSelect()
                        openFileWithOtherAppPicker()
                    }
                }
            }
            
            Button("Open in New Window") {
                openInNewWindow()
            }
            
            Divider()
            
            Button("Cut") {
                cutToClipboard()
            }
            
            Button("Copy") {
                copyToClipboard()
            }
            
            Button("Copy path") {
                copyPaths()
            }
            
            if file.isDirectory {
                Button("Paste Into Folder") {
                    onPasteIntoFolder(file.url)
                }
                .disabled(!canPasteFromClipboard)
            }
            
            Divider()
            
            Button(currentSelectionCount > 1 ? "Compress Selected (\(currentSelectionCount))" : "Compress") {
                if currentSelectionCount > 1 {
                    onBulkCompress()
                } else {
                    compressFile()
                }
            }
            
            let archiveSupport = ArchiveManager.shared.archiveSupportInfo(for: file.url)
            if archiveSupport.isArchive {
                Button(archiveSupport.canExtract
                    ? "Extract (\(archiveSupport.formatLabel) - Supported)"
                    : "Extract (\(archiveSupport.formatLabel) - Unsupported)") {
                    extractFile()
                }
                .disabled(!archiveSupport.canExtract)
            }
            
            Button("Reveal in Finder") {
                revealInFinder()
            }
            
            Divider()
            
            Button("Rename") {
                onSelect()
                if let onBeginInlineRename {
                    onBeginInlineRename()
                } else {
                    renameFile()
                }
            }
            
            Button("Delete") {
                onSelect()
                showNSAlert(for: .moveToTrash)
            }
            
            Button("Delete Permanently") {
                onSelect()
                showNSAlert(for: .delete)
            }
            
            Divider()
            
            Button("Properties") {
                getInfo()
            }
        }
    }
    
    private func showNSAlert(for actionType: ActionType) {
        // Get the current file name from the URL to avoid issues with stale FileItem
        let currentFileName = file.url.lastPathComponent
        
        let alert = NSAlert()
        
        switch actionType {
        case .delete:
            alert.messageText = "Delete Permanently"
            alert.informativeText = "Are you sure you want to permanently delete '\(currentFileName)'? This action cannot be undone."
            alert.addButton(withTitle: "Delete")
        case .moveToTrash:
            alert.messageText = "Move to Trash"
            alert.informativeText = "Are you sure you want to move '\(currentFileName)' to Trash?"
            alert.addButton(withTitle: "Move to Trash")
        }
        
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            performAction(for: actionType)
        }
    }
    
    private func performAction(for actionType: ActionType) {
        switch actionType {
        case .delete:
            deleteFile()
        case .moveToTrash:
            moveToTrash()
        }
    }
    
    private func openFile() {
        NSWorkspace.shared.open(file.url)
    }
    
    private func openInNewWindow() {
        NSWorkspace.shared.open(file.url)
    }
    
    private func openFile(with applicationURL: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open([file.url], withApplicationAt: applicationURL, configuration: configuration) { _, error in
            if let error {
                print("Error opening file with selected app: \(error)")
            }
        }
    }
    
    private func openFileWithOtherAppPicker() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.message = "Choose an application to open this file."
        panel.prompt = "Open"
        
        if panel.runModal() == .OK, let appURL = panel.url {
            openFile(with: appURL)
        }
    }
    
    private func displayName(for appURL: URL) -> String {
        FileManager.default.displayName(atPath: appURL.path)
    }
    
    private func compressFile() {
        Task {
            do {
                let parentDirectory = file.url.deletingLastPathComponent()
                let archiveName = file.name + ".zip"
                let archiveURL = parentDirectory.appendingPathComponent(archiveName)
                
                print("Individual compress: Compressing \(file.name) to \(archiveURL.path)")
                
                try await ArchiveManager.shared.compressFiles([file.url], to: archiveURL, format: .zip)
                
                print("Individual compression completed successfully")
                
                await MainActor.run {
                    onFileOperation() // Refresh the file list
                }
            } catch {
                print("Error compressing file: \(error)")
            }
        }
    }
    
    private func extractFile() {
        Task {
            do {
                let fileManager = FileManager.default
                let parentDirectory = file.url.deletingLastPathComponent()
                let baseName = file.name.replacingOccurrences(of: file.url.pathExtension, with: "").trimmingCharacters(in: CharacterSet(charactersIn: "."))
                
                // Generate a unique folder name to avoid conflicts
                var extractedFolderName = baseName
                var counter = 1
                var extractedFolderURL = parentDirectory.appendingPathComponent(extractedFolderName)
                
                // Check if folder already exists and find a unique name
                while fileManager.fileExists(atPath: extractedFolderURL.path) {
                    extractedFolderName = "\(baseName) (\(counter))"
                    extractedFolderURL = parentDirectory.appendingPathComponent(extractedFolderName)
                    counter += 1
                }
                
                print("Extracting \(file.name) to \(extractedFolderURL.path)")
                
                // Create the extraction directory
                try fileManager.createDirectory(at: extractedFolderURL, withIntermediateDirectories: true)
                print("Created extraction directory: \(extractedFolderURL.path)")
                
                try await ArchiveManager.shared.extractArchive(at: file.url, to: extractedFolderURL)
                print("Extraction completed successfully")
                
                await MainActor.run {
                    onFileOperation() // Refresh the file list
                }
            } catch {
                print("Error extracting file: \(error)")
                await MainActor.run {
                    let alert = NSAlert()
                    alert.messageText = "Extraction Failed"
                    alert.informativeText = error.localizedDescription
                    alert.addButton(withTitle: "OK")
                    alert.alertStyle = .warning
                    alert.runModal()
                }
            }
        }
    }
    
    private func getInfo() {
        // Show file info dialog
        Task {
            do {
                let fileInfo = try await getFileInfo(for: file.url)
                await MainActor.run {
                    showFileInfoDialog(fileInfo: fileInfo)
                }
            } catch {
                print("Error getting file info: \(error)")
            }
        }
    }
    
    private func getFileInfo(for url: URL) async throws -> DetailedFileInfo {
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let resourceValues = try url.resourceValues(forKeys: [
                        .nameKey,
                        .fileSizeKey,
                        .isDirectoryKey,
                        .creationDateKey,
                        .contentModificationDateKey,
                        .contentAccessDateKey,
                        .fileResourceTypeKey,
                        .localizedTypeDescriptionKey,
                        .isHiddenKey,
                        .isReadableKey,
                        .isWritableKey,
                        .isExecutableKey
                    ])
                    
                    let fileInfo = DetailedFileInfo(
                        name: resourceValues.name ?? url.lastPathComponent,
                        path: url.path,
                        size: resourceValues.fileSize ?? 0,
                        isDirectory: resourceValues.isDirectory ?? false,
                        creationDate: resourceValues.creationDate,
                        modificationDate: resourceValues.contentModificationDate,
                        accessDate: resourceValues.contentAccessDate,
                        fileType: resourceValues.fileResourceType?.rawValue ?? "Unknown",
                        localizedType: resourceValues.localizedTypeDescription ?? "Unknown",
                        isHidden: resourceValues.isHidden ?? false,
                        isReadable: resourceValues.isReadable ?? false,
                        isWritable: resourceValues.isWritable ?? false,
                        isExecutable: resourceValues.isExecutable ?? false
                    )
                    
                    continuation.resume(returning: fileInfo)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
    
    private func showFileInfoDialog(fileInfo: DetailedFileInfo) {
        let alert = NSAlert()
        alert.messageText = "File Information"
        alert.informativeText = formatFileInfo(fileInfo)
        alert.addButton(withTitle: "OK")
        alert.alertStyle = .informational
        alert.runModal()
    }
    
    private func formatFileInfo(_ info: DetailedFileInfo) -> String {
        let sizeString = info.isDirectory ? "--" : ByteCountFormatter.string(fromByteCount: Int64(info.size), countStyle: .file)
        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .short
        
        var infoText = "Name: \(info.name)\n"
        infoText += "Path: \(info.path)\n"
        infoText += "Size: \(sizeString)\n"
        infoText += "Kind: \(info.localizedType)\n"
        infoText += "Type: \(info.fileType)\n"
        
        if let creationDate = info.creationDate {
            infoText += "Created: \(dateFormatter.string(from: creationDate))\n"
        }
        if let modificationDate = info.modificationDate {
            infoText += "Modified: \(dateFormatter.string(from: modificationDate))\n"
        }
        if let accessDate = info.accessDate {
            infoText += "Accessed: \(dateFormatter.string(from: accessDate))\n"
        }
        
        infoText += "\nPermissions:\n"
        infoText += "Readable: \(info.isReadable ? "Yes" : "No")\n"
        infoText += "Writable: \(info.isWritable ? "Yes" : "No")\n"
        infoText += "Executable: \(info.isExecutable ? "Yes" : "No")\n"
        infoText += "Hidden: \(info.isHidden ? "Yes" : "No")"
        
        return infoText
    }
    
    private func revealInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([file.url])
    }
    
    private func copyToClipboard() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([file.url as NSURL])
        pasteboard.setString(file.url.path, forType: .string)
    }
    
    private func cutToClipboard() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([file.url as NSURL])
        pasteboard.setString("cut", forType: NSPasteboard.PasteboardType("public.folderium.cut"))
        pasteboard.setString(file.url.path, forType: .string)
    }
    
    private func copyPaths() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(file.url.path, forType: .string)
    }
    
    private func renameFile() {
        // Get the current file name from the URL to avoid issues with stale FileItem
        let currentFileName = file.url.lastPathComponent
        
        // Safety check
        guard !currentFileName.isEmpty else {
            print("Error: currentFileName is empty")
            return
        }
        
        // Show rename dialog
        let alert = NSAlert()
        alert.messageText = "Rename Item"
        alert.informativeText = "Enter new name for '\(currentFileName)':"
        
        let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        textField.stringValue = currentFileName
        textField.selectText(nil)
        
        alert.accessoryView = textField
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .informational
        
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            let newName = textField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            
            if !newName.isEmpty && newName != currentFileName {
                let newURL = file.url.deletingLastPathComponent().appendingPathComponent(newName)
                
                do {
                    try FileManager.default.moveItem(at: file.url, to: newURL)
                    onRecordMoveBatch("Rename", [(from: file.url, to: newURL)])
                    onFileOperation() // Refresh the file list
                } catch {
                    // Show error alert
                    let errorAlert = NSAlert()
                    errorAlert.messageText = "Rename Failed"
                    errorAlert.informativeText = "Could not rename '\(currentFileName)' to '\(newName)': \(error.localizedDescription)"
                    errorAlert.addButton(withTitle: "OK")
                    errorAlert.alertStyle = .warning
                    errorAlert.runModal()
                }
            }
        }
    }
    
    private func moveToTrash() {
        do {
            try FileManager.default.trashItem(at: file.url, resultingItemURL: nil)
            onFileOperation() // Refresh the file list
        } catch {
            print("Error moving to trash: \(error)")
        }
    }
    
    private func deleteFile() {
        do {
            try FileManager.default.removeItem(at: file.url)
            onFileOperation() // Refresh the file list
        } catch {
            print("Error deleting file: \(error)")
        }
    }
}

struct DetailedFileInfo {
    let name: String
    let path: String
    let size: Int
    let isDirectory: Bool
    let creationDate: Date?
    let modificationDate: Date?
    let accessDate: Date?
    let fileType: String
    let localizedType: String
    let isHidden: Bool
    let isReadable: Bool
    let isWritable: Bool
    let isExecutable: Bool
}

final class DirectoryWatcher {
    private let directoryURL: URL
    private let onChange: () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var fileDescriptor: CInt = -1
    
    init(directoryURL: URL, onChange: @escaping () -> Void) {
        self.directoryURL = directoryURL
        self.onChange = onChange
    }
    
    func start() {
        stop()
        
        fileDescriptor = open(directoryURL.path, O_EVTONLY)
        guard fileDescriptor >= 0 else { return }
        
        let queue = DispatchQueue(label: "folderium.directory-watcher", qos: .utility)
        source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fileDescriptor,
            eventMask: [.write, .delete, .rename, .attrib, .extend, .link, .revoke],
            queue: queue
        )
        
        source?.setEventHandler { [weak self] in
            self?.onChange()
        }
        
        source?.setCancelHandler { [fileDescriptor] in
            if fileDescriptor >= 0 {
                close(fileDescriptor)
            }
        }
        
        source?.resume()
    }
    
    func stop() {
        source?.cancel()
        source = nil
        fileDescriptor = -1
    }
    
    deinit {
        stop()
    }
}

struct WindowAccessor: NSViewRepresentable {
    @Binding var window: NSWindow?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            self.window = view.window
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            self.window = nsView.window
        }
    }
}

// MARK: - Empty Area Context Menu

struct EmptyAreaContextMenu: View {
    let currentPath: URL
    let canPasteFromClipboard: Bool
    let onPaste: () -> Void
    let onFileOperation: () -> Void
    var onCreatedItem: ((URL) -> Void)? = nil
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button("New Folder") {
                createNewFolder()
            }
            
            Button("New File") {
                createNewFileWithDialog()
            }
            
            Button("Paste") {
                onPaste()
            }
            .disabled(!canPasteFromClipboard)
            
            Divider()
            
            Button("Refresh") {
                onFileOperation()
            }
            
            Divider()
            
            Button("Reveal in Finder") {
                revealInFinder()
            }
            
            Button("Copy Path") {
                copyFolderPath()
            }
            
            Divider()
            
            Button("Analyze Disk Usage") {
                analyzeDiskUsage()
            }
            
            Divider()
            
            Button("Properties") {
                getInfo()
            }
        }
    }
    
    private func createNewFolder() {
        let folderName = "New Folder"
        var finalName = folderName
        var counter = 1
        
        // Find a unique name
        while FileManager.default.fileExists(atPath: currentPath.appendingPathComponent(finalName).path) {
            finalName = "\(folderName) \(counter)"
            counter += 1
        }
        
        let createdURL = currentPath.appendingPathComponent(finalName)
        do {
            try FileManager.default.createDirectory(
                at: createdURL,
                withIntermediateDirectories: true
            )
            if let onCreatedItem {
                onCreatedItem(createdURL)
            } else {
                onFileOperation()
            }
        } catch {
            print("Error creating folder: \(error)")
        }
    }
    
    private func createNewFile(named fileName: String = "New File.txt") {
        var finalName = fileName
        var counter = 1
        
        // If no extension provided, add .txt
        if !fileName.contains(".") {
            finalName = "\(fileName).txt"
        }
        
        // Find a unique name
        while FileManager.default.fileExists(atPath: currentPath.appendingPathComponent(finalName).path) {
            if let lastDotIndex = fileName.lastIndex(of: ".") {
                let nameWithoutExt = String(fileName[..<lastDotIndex])
                let ext = String(fileName[lastDotIndex...])
                finalName = "\(nameWithoutExt) \(counter)\(ext)"
            } else {
                finalName = "\(fileName) \(counter).txt"
            }
            counter += 1
        }
        
        do {
            try "".write(
                to: currentPath.appendingPathComponent(finalName),
                atomically: true,
                encoding: .utf8
            )
            onFileOperation()
        } catch {
            print("Error creating file: \(error)")
        }
    }
    
    private func createNewFileWithDialog() {
        // Show new file dialog using NSAlert (same approach as rename)
        let alert = NSAlert()
        alert.messageText = "New File"
        alert.informativeText = "Enter the name for the new file:"
        
        let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        textField.stringValue = ""
        textField.placeholderString = "File name (e.g., MyFile.txt)"
        textField.selectText(nil)
        
        alert.accessoryView = textField
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")
        
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            let fileName = textField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !fileName.isEmpty {
                createNewFile(named: fileName)
            }
        }
    }
    
    private func getInfo() {
        // Show folder info
        NSWorkspace.shared.activateFileViewerSelecting([currentPath])
    }
    
    private func revealInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([currentPath])
    }
    
    private func copyFolderPath() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(currentPath.path, forType: .string)
    }
    
    private func analyzeDiskUsage() {
        // Open Disk Utility or show folder size
        Task {
            do {
                let size = try await calculateFolderSize(currentPath)
                await MainActor.run {
                    showDiskUsageAlert(size: size)
                }
            } catch {
                print("Error calculating folder size: \(error)")
            }
        }
    }
    
    private func calculateFolderSize(_ url: URL) async throws -> Int64 {
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var totalSize: Int64 = 0
                
                let fileManager = FileManager.default
                let enumerator = fileManager.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles])
                
                while let fileURL = enumerator?.nextObject() as? URL {
                    do {
                        let resourceValues = try fileURL.resourceValues(forKeys: [.fileSizeKey])
                        totalSize += Int64(resourceValues.fileSize ?? 0)
                    } catch {
                        // Skip files that can't be read
                        continue
                    }
                }
                
                continuation.resume(returning: totalSize)
            }
        }
    }
    
    private func showDiskUsageAlert(size: Int64) {
        let alert = NSAlert()
        alert.messageText = "Disk Usage Analysis"
        alert.informativeText = "Folder: \(currentPath.lastPathComponent)\nSize: \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))"
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

// MARK: - Status Bar View

struct StatusBarView: View {
    @AppStorage("folderium.softDarkThemeEnabled") private var softDarkThemeEnabled: Bool = false
    @AppStorage("folderium.globalFontSize") private var globalFontSize: Double = 12
    let files: [FileItem]
    
    private var folderCount: Int {
        files.filter { $0.isDirectory }.count
    }
    
    private var fileCount: Int {
        files.filter { !$0.isDirectory }.count
    }
    
    private var totalSize: Int64 {
        files.filter { !$0.isDirectory }.reduce(0) { $0 + $1.size }
    }
    
    private var totalSizeString: String {
        ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file)
    }

    private var statusFont: Font {
        .system(size: CGFloat(max(globalFontSize - 2, 10)))
    }
    
    var body: some View {
        VStack(spacing: 0) {
            Divider()
            
            HStack {
                // File and folder counts
                HStack(spacing: 16) {
                    HStack(spacing: 4) {
                        Image(systemName: "folder")
                            .font(statusFont)
                            .foregroundColor(.blue)
                        Text("\(folderCount)")
                            .font(statusFont)
                            .fontWeight(.medium)
                        Text("folders")
                            .font(statusFont)
                            .foregroundColor(.secondary)
                    }
                    
                    HStack(spacing: 4) {
                        Image(systemName: "doc")
                            .font(statusFont)
                            .foregroundColor(.secondary)
                        Text("\(fileCount)")
                            .font(statusFont)
                            .fontWeight(.medium)
                        Text("files")
                            .font(statusFont)
                            .foregroundColor(.secondary)
                    }
                }
                
                Spacer()
                
                // Total size
                HStack(spacing: 4) {
                    Image(systemName: "externaldrive")
                        .font(statusFont)
                        .foregroundColor(.orange)
                    Text(totalSizeString)
                        .font(statusFont)
                        .fontWeight(.medium)
                    Text("total")
                        .font(statusFont)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(FolderiumTheme.controlBackground(isSoftDark: softDarkThemeEnabled))
            
            // Bottom border
            Divider()
        }
    }
}

#Preview {
    DualPaneView()
}
