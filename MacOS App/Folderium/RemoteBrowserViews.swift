import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Quickconnect & Remote Toolbar Bar

struct RemoteQuickconnectBar: View {
    @ObservedObject var connectionManager = RemoteConnectionManager.shared
    @AppStorage("folderium.softDarkThemeEnabled") private var softDarkThemeEnabled: Bool = false

    @State private var host: String = ""
    @State private var username: String = ""
    @State private var password: String = ""
    @State private var portString: String = "21"
    @State private var selectedProtocol: RemoteProtocol = .ftpsExplicit
    @State private var targetPane: ActivePane = .right
    @Binding var showSiteManager: Bool

    let onConnectToPane: (RemoteSiteProfile, String, ActivePane) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button {
                showSiteManager = true
            } label: {
                Label("Site Manager", systemImage: "server.rack")
            }
            .buttonStyle(.borderedProminent)
            .help("Open Site Manager (Saved FTPS / FTP / SFTP servers)")

            if !connectionManager.savedSites.isEmpty {
                Menu {
                    ForEach(connectionManager.savedSites) { site in
                        Menu(site.displayTitle) {
                            Button("Connect in Left Pane") {
                                let pwd = connectionManager.password(for: site)
                                onConnectToPane(site, pwd, .left)
                            }
                            Button("Connect in Right Pane") {
                                let pwd = connectionManager.password(for: site)
                                onConnectToPane(site, pwd, .right)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "chevron.down.circle")
                        .font(.system(size: 14, weight: .medium))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 24, height: 24)
                .help("Quick-connect to a saved site")
            }

            Divider().frame(height: 18)

            Picker("", selection: $selectedProtocol) {
                ForEach(RemoteProtocol.allCases) { proto in
                    Text(proto.shortBadge).tag(proto)
                }
            }
            .labelsHidden()
            .frame(width: 90)
            .onChange(of: selectedProtocol) { _, newProto in
                portString = "\(newProto.defaultPort)"
            }

            TextField("Host (e.g. ftp.example.com)", text: $host)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 160, maxWidth: 220)

            TextField("Username", text: $username)
                .textFieldStyle(.roundedBorder)
                .frame(width: 120)

            SecureField("Password", text: $password)
                .textFieldStyle(.roundedBorder)
                .frame(width: 120)

            TextField("Port", text: $portString)
                .textFieldStyle(.roundedBorder)
                .frame(width: 54)

            Picker("Pane", selection: $targetPane) {
                Text("Right Pane").tag(ActivePane.right)
                Text("Left Pane").tag(ActivePane.left)
            }
            .labelsHidden()
            .frame(width: 105)

            Button {
                quickConnect()
            } label: {
                Label("Quickconnect", systemImage: "bolt.horizontal.fill")
            }
            .buttonStyle(.bordered)
            .disabled(host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            Spacer(minLength: 4)

            Button {
                connectionManager.isTransferQueueVisible.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.arrow.down.circle")
                    Text("Queue (\(connectionManager.transferQueue.count))")
                }
            }
            .buttonStyle(.bordered)

            Button {
                connectionManager.isLogConsoleVisible.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "terminal")
                    Text("FTP/TLS Log")
                }
            }
            .buttonStyle(.bordered)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(FolderiumTheme.controlBackground(isSoftDark: softDarkThemeEnabled))
    }

    private func quickConnect() {
        var cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanHost.lowercased().hasPrefix("ftp://") {
            cleanHost = String(cleanHost.dropFirst(6))
        } else if cleanHost.lowercased().hasPrefix("ftps://") {
            cleanHost = String(cleanHost.dropFirst(7))
            selectedProtocol = .ftpsImplicit
        } else if cleanHost.lowercased().hasPrefix("sftp://") {
            cleanHost = String(cleanHost.dropFirst(7))
            selectedProtocol = .sftp
        }
        if let slashIdx = cleanHost.firstIndex(of: "/") {
            cleanHost = String(cleanHost[..<slashIdx])
        }

        let port = Int(portString) ?? selectedProtocol.defaultPort
        let profile = RemoteSiteProfile(
            name: cleanHost,
            host: cleanHost,
            port: port,
            remoteProtocol: selectedProtocol,
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            initialPath: "/",
            allowInsecureCertificates: true,
            passiveMode: true
        )
        connectionManager.setSessionPassword(password, for: profile.id)
        onConnectToPane(profile, password, targetPane)
    }
}

// MARK: - Site Manager Modal Sheet

struct SiteManagerSheetView: View {
    @ObservedObject var connectionManager = RemoteConnectionManager.shared
    @Environment(\.dismiss) private var dismiss

    @State private var selectedSiteID: UUID?
    @State private var editingSite: RemoteSiteProfile = RemoteSiteProfile(
        name: "New Site",
        host: "",
        port: 21,
        remoteProtocol: .ftpsExplicit,
        username: "",
        initialPath: "/"
    )
    @State private var editingPassword: String = ""
    @State private var targetPane: ActivePane = .right
    @State private var importStatusMessage: String?

    let onConnect: (RemoteSiteProfile, String, ActivePane) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "server.rack")
                    .font(.title2)
                    .foregroundColor(.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Site Manager")
                        .font(.headline)
                    Text("Manage FTPS (Explicit/Implicit), FTP, and SFTP servers with macOS Keychain & Apple SecureTransport")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button {
                    promptFileZillaXMLImport()
                } label: {
                    Label("Import FileZilla XML...", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.bordered)
                .help("Import sites from a FileZilla export XML or sitemanager.xml file")

                Button("Close") {
                    dismiss()
                }
                .buttonStyle(.bordered)
            }
            .padding(14)

            Divider()

            HStack(spacing: 0) {
                // Left sidebar: Saved sites list
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Saved Sites")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        Spacer()
                        Button {
                            createNewSite()
                        } label: {
                            Image(systemName: "plus")
                        }
                        .buttonStyle(.bordered)
                        .help("Add new site")
                    }

                    List(selection: $selectedSiteID) {
                        ForEach(connectionManager.savedSites) { site in
                            HStack(spacing: 8) {
                                Image(systemName: site.remoteProtocol.systemIcon)
                                    .foregroundColor(.accentColor)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(site.displayTitle)
                                        .fontWeight(.medium)
                                        .lineLimit(1)
                                    Text("\(site.remoteProtocol.shortBadge) • \(site.host):\(site.port)")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .tag(site.id)
                        }
                    }
                    .listStyle(.bordered)

                    HStack {
                        Button(role: .destructive) {
                            if let id = selectedSiteID {
                                connectionManager.deleteSite(id)
                                selectedSiteID = connectionManager.savedSites.first?.id
                                loadSelectedSite()
                            }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .buttonStyle(.bordered)
                        .disabled(selectedSiteID == nil)

                        Spacer()
                    }

                    if let importStatusMessage {
                        Text(importStatusMessage)
                            .font(.caption2)
                            .foregroundColor(.green)
                            .lineLimit(2)
                    }
                }
                .padding(12)
                .frame(width: 240)

                Divider()

                // Right form: Site configuration
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Connection Details")
                            .font(.subheadline)
                            .fontWeight(.semibold)

                        LabeledContent("Site Name:") {
                            TextField("My Hosting Server", text: $editingSite.name)
                                .textFieldStyle(.roundedBorder)
                        }

                        LabeledContent("Protocol:") {
                            Picker("", selection: $editingSite.remoteProtocol) {
                                ForEach(RemoteProtocol.allCases) { proto in
                                    Text(proto.rawValue).tag(proto)
                                }
                            }
                            .labelsHidden()
                            .onChange(of: editingSite.remoteProtocol) { _, newProto in
                                editingSite.port = newProto.defaultPort
                            }
                        }

                        HStack(spacing: 12) {
                            LabeledContent("Host:") {
                                TextField("ftp.example.com", text: $editingSite.host)
                                    .textFieldStyle(.roundedBorder)
                            }
                            LabeledContent("Port:") {
                                TextField("21", value: $editingSite.port, format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 70)
                            }
                        }

                        LabeledContent("Username:") {
                            TextField("user@domain.com", text: $editingSite.username)
                                .textFieldStyle(.roundedBorder)
                        }

                        LabeledContent("Password:") {
                            SecureField("Saved in macOS Keychain", text: $editingPassword)
                                .textFieldStyle(.roundedBorder)
                        }

                        LabeledContent("Remote Directory:") {
                            TextField("/", text: $editingSite.initialPath)
                                .textFieldStyle(.roundedBorder)
                        }

                        if editingSite.remoteProtocol == .sftp {
                            LabeledContent("SSH Key Path (Optional):") {
                                TextField("~/.ssh/id_ed25519", text: $editingSite.sshKeyPath)
                                    .textFieldStyle(.roundedBorder)
                            }
                        } else {
                            Divider()
                            Text("FTP / TLS Data Channel Options")
                                .font(.subheadline)
                                .fontWeight(.semibold)

                            Toggle("Passive Mode (PASV / EPSV - Recommended for NAT & VPN)", isOn: $editingSite.passiveMode)
                            Toggle("Trust Shared Hosting / Self-Signed TLS Certificates", isOn: $editingSite.allowInsecureCertificates)

                            Text("Uses Apple SecureTransport / LibreSSL instead of GnuTLS to prevent FileZilla -302 (ECONNABORTED) MLSD data channel errors.")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }

                        Divider()

                        HStack {
                            Button("Save Site") {
                                saveCurrentSite()
                            }
                            .buttonStyle(.bordered)
                            .disabled(editingSite.host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                            Spacer()

                            Picker("Open In:", selection: $targetPane) {
                                Text("Left Pane").tag(ActivePane.left)
                                Text("Right Pane").tag(ActivePane.right)
                            }
                            .frame(width: 180)

                            Button("Connect") {
                                saveCurrentSite()
                                onConnect(editingSite, editingPassword, targetPane)
                                dismiss()
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(editingSite.host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .frame(width: 720, height: 480)
        .onAppear {
            if selectedSiteID == nil, let first = connectionManager.savedSites.first {
                selectedSiteID = first.id
            } else {
                loadSelectedSite()
            }
        }
        .onChange(of: selectedSiteID) { _, _ in
            loadSelectedSite()
        }
    }

    private func createNewSite() {
        let newSite = RemoteSiteProfile(
            name: "New FTPS Site",
            host: "",
            port: 21,
            remoteProtocol: .ftpsExplicit,
            username: "",
            initialPath: "/"
        )
        editingSite = newSite
        editingPassword = ""
        selectedSiteID = nil
    }

    private func loadSelectedSite() {
        guard let id = selectedSiteID,
              let found = connectionManager.savedSites.first(where: { $0.id == id }) else { return }
        editingSite = found
        editingPassword = connectionManager.password(for: found)
    }

    private func saveCurrentSite() {
        var cleanSite = editingSite
        cleanSite.host = cleanSite.host.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanSite.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            cleanSite.name = cleanSite.host
        }
        connectionManager.saveSite(cleanSite, password: editingPassword)
        selectedSiteID = cleanSite.id
    }

    private func promptFileZillaXMLImport() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.xml]
        panel.showsHiddenFiles = true
        panel.prompt = "Import"
        panel.message = "Select a FileZilla exported XML file (or ~/.config/filezilla/sitemanager.xml)."

        let defaultFZConfig = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".config/filezilla")
        if FileManager.default.fileExists(atPath: defaultFZConfig.path) {
            panel.directoryURL = defaultFZConfig
        }

        guard panel.runModal() == .OK else { return }

        var totalImported: [RemoteSiteProfile] = []
        var importErrors: [String] = []

        for url in panel.urls {
            do {
                let imported = try connectionManager.importFileZillaXML(from: url)
                totalImported.append(contentsOf: imported)
            } catch {
                importErrors.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }

        if let first = totalImported.first {
            selectedSiteID = first.id
            loadSelectedSite()
        }

        if !totalImported.isEmpty {
            importStatusMessage = "Imported \(totalImported.count) site(s) from FileZilla XML."
        } else if !importErrors.isEmpty {
            let alert = NSAlert()
            alert.messageText = "FileZilla Import Failed"
            alert.informativeText = importErrors.joined(separator: "\n")
            alert.addButton(withTitle: "OK")
            alert.alertStyle = .warning
            alert.runModal()
        } else {
            let alert = NSAlert()
            alert.messageText = "No Sites Found"
            alert.informativeText = "The selected XML file did not contain any FileZilla <Server> entries."
            alert.addButton(withTitle: "OK")
            alert.alertStyle = .informational
            alert.runModal()
        }
    }
}

enum RemotePaneAction: Equatable {
    case createFolder
    case renameSelected
    case deleteSelected
    case selectAll
}

struct RemoteTreeSeed: Equatable {
    let path: String
    let subdirs: [String]
}

// MARK: - Remote File Browser Pane View

struct RemoteFilePaneView: View {
    @ObservedObject var connectionManager = RemoteConnectionManager.shared
    @AppStorage("folderium.softDarkThemeEnabled") private var softDarkThemeEnabled: Bool = false
    @AppStorage("folderium.globalFontSize") private var globalFontSize: Double = 12
    @AppStorage("folderium.filePaneColumnsLayout") private var columnLayoutRaw: String = ""

    let pane: ActivePane
    let site: RemoteSiteProfile
    @Binding var remotePath: String
    @Binding var selection: Set<String>
    let showHiddenFiles: Bool
    let isActive: Bool
    let refreshTrigger: UUID
    let oppositeLocalDirectory: URL
    let onFocus: () -> Void
    let onDisconnect: () -> Void
    let onRefreshOppositeLocalPane: () -> Void
    @Binding var pendingAction: RemotePaneAction?
    @Binding var scrollToPath: String?
    var onDisplayedPathsChange: (([String]) -> Void)? = nil

    @State private var items: [RemoteFileItem] = []
    @State private var displayedItems: [RemoteFileItem] = []
    @State private var searchText: String = ""
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var backHistory: [String] = []
    @State private var forwardHistory: [String] = []
    @State private var isEditingPath: Bool = false
    @State private var pathInput: String = "/"
    @State private var showDirectoryTree: Bool = true
    @State private var treeHeight: CGFloat = 175
    @State private var treeDragStartHeight: CGFloat?
    @State private var sortOrder: FilePaneView.SortOrder = .name
    @State private var sortDirection: FilePaneView.SortDirection = .ascending
    @State private var selectionAnchorPath: String?
    @State private var treeSeedUpdate: RemoteTreeSeed?
    @State private var dropTargetedFolderPath: String?
    @State private var loadTask: Task<Void, Never>?

    private static let internalDragPrefix = "folderium-internal-drag-v1"
    private static let remoteDragPrefix = "folderium-remote-drag-v2"

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            remoteHeaderBanner
            Divider()
            remotePathBar
            Divider()
            if showDirectoryTree {
                RemoteDirectoryTreePanelView(
                    site: site,
                    currentPath: $remotePath,
                    showHiddenFiles: showHiddenFiles,
                    refreshTrigger: refreshTrigger,
                    seedUpdate: treeSeedUpdate,
                    onSelectPath: { selected in
                        navigateTo(selected)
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
            remoteContentView
            remoteStatusBar
        }
        .onAppear {
            pathInput = remotePath
            loadRemoteDirectory()
        }
        .onChange(of: remotePath) { _, newValue in
            pathInput = newValue
            selection.removeAll()
            selectionAnchorPath = nil
            loadRemoteDirectory()
        }
        .onChange(of: refreshTrigger) { _, _ in
            loadRemoteDirectory(forceRefresh: true)
        }
        .onChange(of: showHiddenFiles) { _, _ in
            loadRemoteDirectory()
        }
        .onChange(of: searchText) { _, _ in
            applySearchFilter()
        }
        .onChange(of: sortOrder) { _, _ in
            applySearchFilter()
        }
        .onChange(of: sortDirection) { _, _ in
            applySearchFilter()
        }
        .onChange(of: pendingAction) { _, action in
            guard let action else { return }
            handleExternalAction(action)
            pendingAction = nil
        }
    }

    // MARK: - Top Server Banner

    @ViewBuilder
    private var remoteHeaderBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: site.remoteProtocol.systemIcon)
                .foregroundColor(.green)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(site.displayTitle)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                    Text(site.remoteProtocol.shortBadge)
                        .font(.caption2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.green.opacity(0.2))
                        .cornerRadius(4)
                }
                Text("\(site.username.isEmpty ? "anonymous" : site.username)@\(site.host):\(site.port)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("Filter remote...", text: $searchText)
                    .textFieldStyle(.plain)
                    .frame(width: 110)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(FolderiumTheme.windowBackground(isSoftDark: softDarkThemeEnabled))
            .cornerRadius(5)

            Button {
                promptCreateFolder()
            } label: {
                Image(systemName: "folder.badge.plus")
            }
            .buttonStyle(.bordered)
            .help("Create Remote Folder (MKD)")

            Button {
                loadRemoteDirectory(forceRefresh: true)
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .help("Refresh Remote Directory")

            Button("Disconnect") {
                onDisconnect()
            }
            .buttonStyle(.bordered)
            .help("Switch pane back to local filesystem")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(FolderiumTheme.controlBackground(isSoftDark: softDarkThemeEnabled))
        .onTapGesture { onFocus() }
    }

    // MARK: - Path Navigation Bar

    @ViewBuilder
    private var remotePathBar: some View {
        HStack(spacing: 6) {
            Button {
                navigateBack()
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.bordered)
            .disabled(backHistory.isEmpty)

            Button {
                navigateForward()
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.bordered)
            .disabled(forwardHistory.isEmpty)

            Button {
                navigateUp()
            } label: {
                Image(systemName: "arrow.up")
            }
            .buttonStyle(.bordered)
            .disabled(remotePath == "/")

            if isEditingPath {
                TextField("/public_html", text: $pathInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: CGFloat(globalFontSize), design: .monospaced))
                    .onSubmit {
                        navigateTo(pathInput)
                        isEditingPath = false
                    }
                Button("Go") {
                    navigateTo(pathInput)
                    isEditingPath = false
                }
                .buttonStyle(.bordered)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(pathBreadcrumbs.enumerated()), id: \.offset) { idx, crumb in
                            Button(crumb.label) {
                                navigateTo(crumb.fullPath)
                            }
                            .buttonStyle(.borderless)
                            .foregroundColor(.blue)

                            if idx < pathBreadcrumbs.count - 1 {
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                Button {
                    pathInput = remotePath
                    isEditingPath = true
                } label: {
                    Image(systemName: "square.and.pencil")
                }
                .buttonStyle(.bordered)
                .help("Type remote directory path")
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
            .help(showDirectoryTree ? "Hide Directory Tree" : "Show Directory Tree")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(FolderiumTheme.windowBackground(isSoftDark: softDarkThemeEnabled))
        .onTapGesture { onFocus() }
    }

    // MARK: - File Table

    @ViewBuilder
    private var remoteContentView: some View {
        if isLoading {
            VStack(spacing: 10) {
                ProgressView()
                Text("Connecting to \(site.host) (\(site.remoteProtocol.shortBadge))...")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorMessage {
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 30))
                    .foregroundColor(.orange)
                Text("Remote Connection Error")
                    .font(.headline)
                Text(errorMessage)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                HStack(spacing: 10) {
                    Button("Retry") {
                        loadRemoteDirectory(forceRefresh: true)
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Show FTP/TLS Log") {
                        connectionManager.isLogConsoleVisible = true
                    }
                    .buttonStyle(.bordered)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            GeometryReader { tableGeo in
                ScrollView(.horizontal, showsIndicators: true) {
                    VStack(spacing: 0) {
                        HStack(spacing: 14) {
                            ForEach(remoteVisibleColumns, id: \.self) { column in
                                remoteHeaderCell(for: column)
                            }
                        }
                        .font(.system(size: CGFloat(max(globalFontSize - 1, 10))))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(FolderiumTheme.controlBackground(isSoftDark: softDarkThemeEnabled))

                        Divider()

                        ScrollViewReader { scrollProxy in
                            ScrollView {
                                LazyVStack(spacing: 0) {
                                    ForEach(Array(displayedItems.enumerated()), id: \.element.id) { index, item in
                                        remoteRow(item: item, isStriped: index % 2 == 1)
                                            .id(item.fullPath)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .onChange(of: scrollToPath) { _, targetPath in
                                guard let targetPath else { return }
                                withAnimation(.easeInOut(duration: 0.12)) {
                                    scrollProxy.scrollTo(targetPath, anchor: .center)
                                }
                                scrollToPath = nil
                            }
                            .onDrop(of: [.fileURL, .plainText], isTargeted: nil) { providers in
                                handleDropToRemote(providers: providers, targetRemoteDir: remotePath)
                            }
                            .contextMenu {
                                Button("New Remote Folder...") {
                                    promptCreateFolder()
                                }
                                Button("Refresh") {
                                    loadRemoteDirectory(forceRefresh: true)
                                }
                            }
                        }
                    }
                    .frame(minWidth: max(tableGeo.size.width, 120), alignment: .leading)
                }
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private struct RemoteColumnsLayoutPayload: Codable {
        var order: [String]
        var hidden: [String]
        var widths: [String: Double]
    }

    private var remoteVisibleColumns: [FilePaneView.FileColumn] {
        guard !columnLayoutRaw.isEmpty,
              let data = columnLayoutRaw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(RemoteColumnsLayoutPayload.self, from: data) else {
            return FilePaneView.FileColumn.defaultOrder.filter { !FilePaneView.FileColumn.defaultHidden.contains($0) }
        }
        var order = decoded.order.compactMap(FilePaneView.FileColumn.init(rawValue:))
        for col in FilePaneView.FileColumn.defaultOrder where !order.contains(col) {
            order.append(col)
        }
        let hidden = Set(decoded.hidden.compactMap(FilePaneView.FileColumn.init(rawValue:)))
        return order.filter { !hidden.contains($0) }
    }

    private func remoteFixedColumnWidth(for column: FilePaneView.FileColumn) -> CGFloat? {
        switch column {
        case .name: return nil
        case .type: return 110
        case .fileExtension: return 68
        case .size: return 78
        case .modified, .created: return 126
        case .permissions: return 134
        }
    }

    private func remoteColumnAlignment(for column: FilePaneView.FileColumn) -> Alignment {
        switch column {
        case .size, .modified, .created:
            return .trailing
        default:
            return .leading
        }
    }

    private func sortOrderForRemoteColumn(_ column: FilePaneView.FileColumn) -> FilePaneView.SortOrder {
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

    private func toggleRemoteSort(for column: FilePaneView.FileColumn) {
        let target = sortOrderForRemoteColumn(column)
        if sortOrder == target {
            sortDirection = (sortDirection == .ascending) ? .descending : .ascending
        } else {
            sortOrder = target
            sortDirection = .ascending
        }
    }

    @ViewBuilder
    private func remoteHeaderCell(for column: FilePaneView.FileColumn) -> some View {
        let colSort = sortOrderForRemoteColumn(column)
        let isSorted = sortOrder == colSort
        let isTrailing = column == .size || column == .modified || column == .created

        if let fixedWidth = remoteFixedColumnWidth(for: column) {
            Button {
                onFocus()
                toggleRemoteSort(for: column)
            } label: {
                HStack(spacing: 4) {
                    if isTrailing {
                        Spacer(minLength: 0)
                        if isSorted {
                            Image(systemName: sortDirection == .ascending ? "chevron.up" : "chevron.down")
                                .font(.system(size: CGFloat(max(globalFontSize - 3, 9))))
                        }
                        Text(column.title)
                            .fontWeight(.medium)
                            .lineLimit(1)
                    } else {
                        Text(column.title)
                            .fontWeight(.medium)
                            .lineLimit(1)
                        if isSorted {
                            Image(systemName: sortDirection == .ascending ? "chevron.up" : "chevron.down")
                                .font(.system(size: CGFloat(max(globalFontSize - 3, 9))))
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .buttonStyle(.borderless)
            .foregroundColor(.primary)
            .frame(width: fixedWidth, alignment: remoteColumnAlignment(for: column))
        } else {
            Button {
                onFocus()
                toggleRemoteSort(for: column)
            } label: {
                HStack(spacing: 4) {
                    Text(column.title)
                        .fontWeight(.medium)
                        .lineLimit(1)
                    if isSorted {
                        Image(systemName: sortDirection == .ascending ? "chevron.up" : "chevron.down")
                            .font(.system(size: CGFloat(max(globalFontSize - 3, 9))))
                    }
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.borderless)
            .foregroundColor(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func remoteRowCell(for column: FilePaneView.FileColumn, item: RemoteFileItem) -> some View {
        switch column {
        case .name:
            HStack(spacing: 6) {
                Image(systemName: item.isDirectory ? "folder.fill" : "doc")
                    .foregroundColor(item.isDirectory ? .blue : .secondary)
                    .frame(width: 16)
                Text(item.name)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .type:
            Text(item.localizedType)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 110, alignment: .leading)
        case .fileExtension:
            Text(item.isDirectory ? "--" : (item.fileExtension.isEmpty ? "--" : ".\(item.fileExtension)"))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 68, alignment: .leading)
        case .size:
            Text(item.sizeString)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .frame(width: 78, alignment: .trailing)
        case .modified, .created:
            Text(item.modificationDate.map { Self.dateFormatter.string(from: $0) } ?? "--")
                .foregroundColor(.secondary)
                .lineLimit(1)
                .frame(width: 126, alignment: .trailing)
        case .permissions:
            Text("\(item.permissions) (\(item.octalPermissions))")
                .font(.system(size: CGFloat(max(globalFontSize - 1, 10)), design: .monospaced))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 134, alignment: .leading)
        }
    }

    @ViewBuilder
    private func remoteRow(item: RemoteFileItem, isStriped: Bool) -> some View {
        let isSelected = selection.contains(item.fullPath)
        let activeDownloadItems: [RemoteFileItem] = {
            if isSelected && selection.count > 1 {
                return displayedItems.filter { selection.contains($0.fullPath) }
            }
            return [item]
        }()

        let isDropTarget = item.isDirectory && dropTargetedFolderPath == item.fullPath

        return HStack(spacing: 14) {
            ForEach(remoteVisibleColumns, id: \.self) { column in
                remoteRowCell(for: column, item: item)
            }
        }
        .font(.system(size: CGFloat(globalFontSize)))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            isDropTarget
                ? Color.accentColor.opacity(0.22)
                : (isSelected
                    ? Color.accentColor.opacity(0.3)
                    : (isStriped ? FolderiumTheme.stripedRowBackground(isSoftDark: softDarkThemeEnabled) : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(isDropTarget ? Color.accentColor : Color.clear, lineWidth: 2)
                .allowsHitTesting(false)
        )
        .contentShape(Rectangle())
        .onDrop(
            of: [.fileURL, .plainText],
            isTargeted: item.isDirectory
                ? Binding(
                    get: { dropTargetedFolderPath == item.fullPath },
                    set: { targeted in
                        if targeted {
                            dropTargetedFolderPath = item.fullPath
                        } else if dropTargetedFolderPath == item.fullPath {
                            dropTargetedFolderPath = nil
                        }
                    }
                )
                : nil
        ) { providers in
            handleDropToRemote(providers: providers, targetRemoteDir: item.isDirectory ? item.fullPath : remotePath)
        }
        .overlay {
            RowMouseCaptureView { event in
                let flags = event.modifierFlags
                let isCommand = flags.contains(.command)
                let isShift = flags.contains(.shift)
                let preserveMulti = !isCommand && !isShift && selection.count > 1 && isSelected

                if !preserveMulti {
                    handleRemoteRowClick(item.fullPath, isCommand: isCommand, isShift: isShift)
                }
                onFocus()

                if event.clickCount >= 2 {
                    if item.isDirectory {
                        navigateTo(item.fullPath)
                    } else {
                        downloadToOppositeLocalPane(item)
                    }
                }
            }
        }
        .onDrag {
            let draggedItems = activeDownloadItems
            let encodedLines = draggedItems.map { "\($0.fullPath)\t\($0.isDirectory ? "1" : "0")\t\($0.size)" }
            let payload = ([Self.remoteDragPrefix, site.id.uuidString] + encodedLines).joined(separator: "\n")
            return NSItemProvider(object: payload as NSString)
        } preview: {
            HStack(spacing: 8) {
                Image(systemName: activeDownloadItems.count > 1 ? "doc.on.doc.fill" : (item.isDirectory ? "folder.fill" : "doc"))
                    .foregroundColor(activeDownloadItems.count > 1 ? .blue : (item.isDirectory ? .blue : .secondary))
                Text(activeDownloadItems.count > 1 ? "\(activeDownloadItems.count) items" : item.name)
                    .font(.system(size: max(globalFontSize - 1, 11), weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(FolderiumTheme.controlBackground(isSoftDark: softDarkThemeEnabled))
            .cornerRadius(8)
        }
        .contextMenu {
            if item.isDirectory {
                Button("Open Directory") {
                    navigateTo(item.fullPath)
                }
            }
            Button(activeDownloadItems.count > 1
                ? "Download \(activeDownloadItems.count) Selected Items to \(oppositeLocalDirectory.lastPathComponent)"
                : "Download to Opposite Local Pane (\(oppositeLocalDirectory.lastPathComponent))"
            ) {
                for target in activeDownloadItems {
                    downloadToOppositeLocalPane(target)
                }
            }
            Divider()
            Button("New Folder...") {
                promptCreateFolder()
            }
            Button("Rename...") {
                promptRename(item)
            }
            .disabled(activeDownloadItems.count > 1)
            Button("Permissions (CHMOD)...") {
                promptChmod(item)
            }
            Divider()
            Button("Copy Remote Path") {
                let paths = activeDownloadItems.map(\.fullPath).joined(separator: "\n")
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(paths, forType: .string)
            }
            Divider()
            Button(activeDownloadItems.count > 1 ? "Delete \(activeDownloadItems.count) Selected Items" : "Delete", role: .destructive) {
                promptDeleteMultiple(activeDownloadItems)
            }
        }
    }

    private func handleRemoteRowClick(_ path: String, isCommand: Bool, isShift: Bool) {
        if isCommand {
            if selection.contains(path) {
                selection.remove(path)
            } else {
                selection.insert(path)
            }
            selectionAnchorPath = path
        } else if isShift, let anchor = selectionAnchorPath {
            let ordered = displayedItems.map(\.fullPath)
            if let aIdx = ordered.firstIndex(of: anchor), let tIdx = ordered.firstIndex(of: path) {
                let lo = min(aIdx, tIdx)
                let hi = max(aIdx, tIdx)
                selection = Set(ordered[lo...hi])
            } else {
                selection = [path]
                selectionAnchorPath = path
            }
        } else {
            selection = [path]
            selectionAnchorPath = path
        }
    }

    @ViewBuilder
    private var remoteStatusBar: some View {
        let folders = displayedItems.filter(\.isDirectory).count
        let files = displayedItems.count - folders
        let totalBytes = displayedItems.filter { !$0.isDirectory }.reduce(Int64(0)) { $0 + $1.size }
        HStack {
            Label("\(folders) folders, \(files) files", systemImage: "network")
                .font(.caption)
                .foregroundColor(.secondary)
            Spacer()
            Text(ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file))
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(FolderiumTheme.controlBackground(isSoftDark: softDarkThemeEnabled))
    }

    // MARK: - Actions & Helpers

    private var pathBreadcrumbs: [(label: String, fullPath: String)] {
        var result: [(String, String)] = [("/", "/")]
        let parts = remotePath.split(separator: "/").map(String.init)
        var running = ""
        for part in parts {
            running += "/\(part)"
            result.append((part, running))
        }
        return result
    }

    private func navigateTo(_ newPath: String) {
        let normalized = RemoteConnectionManager.normalizeRemotePath(newPath, isDirectory: false)
        guard normalized != remotePath else { return }
        backHistory.append(remotePath)
        forwardHistory.removeAll()
        remotePath = normalized
    }

    private func navigateBack() {
        guard let prev = backHistory.popLast() else { return }
        forwardHistory.append(remotePath)
        remotePath = prev
    }

    private func navigateForward() {
        guard let next = forwardHistory.popLast() else { return }
        backHistory.append(remotePath)
        remotePath = next
    }

    private func navigateUp() {
        let parent = RemoteConnectionManager.parentRemotePath(of: remotePath)
        navigateTo(parent)
    }

    private func loadRemoteDirectory(forceRefresh: Bool = false) {
        loadTask?.cancel()
        if items.isEmpty {
            isLoading = true
        }
        errorMessage = nil
        let targetPath = RemoteConnectionManager.normalizeRemotePath(remotePath, isDirectory: false)
        loadTask = Task {
            do {
                let fetched = try await connectionManager.listDirectory(
                    site: site,
                    path: targetPath,
                    showHidden: showHiddenFiles,
                    forceRefresh: forceRefresh
                )
                guard !Task.isCancelled else { return }
                let subdirs = fetched.filter(\.isDirectory).map {
                    RemoteConnectionManager.normalizeRemotePath($0.fullPath, isDirectory: false)
                }
                await MainActor.run {
                    guard !Task.isCancelled,
                          RemoteConnectionManager.normalizeRemotePath(self.remotePath, isDirectory: false) == targetPath else { return }
                    self.items = fetched
                    self.applySearchFilter()
                    self.isLoading = false
                    self.treeSeedUpdate = RemoteTreeSeed(path: targetPath, subdirs: subdirs)
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard !Task.isCancelled,
                          RemoteConnectionManager.normalizeRemotePath(self.remotePath, isDirectory: false) == targetPath else { return }
                    self.errorMessage = error.localizedDescription
                    self.isLoading = false
                }
            }
        }
    }

    private func applySearchFilter() {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var filtered = q.isEmpty
            ? items
            : items.filter { $0.name.localizedCaseInsensitiveContains(q) }

        filtered.sort { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory && !rhs.isDirectory
            }
            let cmp: ComparisonResult
            switch sortOrder {
            case .name:
                cmp = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            case .type:
                cmp = lhs.localizedType.localizedCaseInsensitiveCompare(rhs.localizedType)
            case .fileExtension:
                cmp = lhs.fileExtension.localizedCaseInsensitiveCompare(rhs.fileExtension)
            case .size:
                if lhs.size < rhs.size { cmp = .orderedAscending }
                else if lhs.size > rhs.size { cmp = .orderedDescending }
                else { cmp = .orderedSame }
            case .modified, .created:
                let d1 = lhs.modificationDate ?? .distantPast
                let d2 = rhs.modificationDate ?? .distantPast
                cmp = d1.compare(d2)
            case .permissions:
                cmp = lhs.permissions.localizedCaseInsensitiveCompare(rhs.permissions)
            }
            return sortDirection == .ascending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
        }

        displayedItems = filtered
        onDisplayedPathsChange?(filtered.map(\.fullPath))
    }

    private func handleExternalAction(_ action: RemotePaneAction) {
        switch action {
        case .createFolder:
            promptCreateFolder()
        case .renameSelected:
            guard selection.count == 1,
                  let targetPath = selection.first,
                  let item = items.first(where: { $0.fullPath == targetPath }) else { return }
            promptRename(item)
        case .deleteSelected:
            let selectedItems = displayedItems.filter { selection.contains($0.fullPath) }
            guard !selectedItems.isEmpty else { return }
            promptDeleteMultiple(selectedItems)
        case .selectAll:
            selection = Set(displayedItems.map(\.fullPath))
        }
    }

    private func downloadToOppositeLocalPane(_ item: RemoteFileItem) {
        connectionManager.enqueueDownload(
            site: site,
            remoteItem: item,
            localDestinationFolder: oppositeLocalDirectory
        ) {
            onRefreshOppositeLocalPane()
        }
    }

    private func handleDropToRemote(providers: [NSItemProvider], targetRemoteDir: String) -> Bool {
        Task {
            var localURLs: [URL] = []

            for provider in providers {
                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    if let item = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil),
                       let text = (item as? String) ?? (item as? Data).flatMap({ String(data: $0, encoding: .utf8) }) {
                        let lines = text.split(separator: "\n").map(String.init)
                        if lines.first == Self.internalDragPrefix {
                            for path in lines.dropFirst() where !path.isEmpty {
                                localURLs.append(URL(fileURLWithPath: path))
                            }
                            continue
                        }
                    }
                }
                if provider.hasItemConformingToTypeIdentifier("public.file-url") {
                    if let data = try? await provider.loadItem(forTypeIdentifier: "public.file-url", options: nil) as? Data,
                       let url = URL(dataRepresentation: data, relativeTo: nil) {
                        localURLs.append(url)
                    }
                }
            }

            guard !localURLs.isEmpty else { return }
            await MainActor.run {
                let normalizedTarget = RemoteConnectionManager.normalizeRemotePath(targetRemoteDir, isDirectory: true)
                let normalizedCurrent = RemoteConnectionManager.normalizeRemotePath(remotePath, isDirectory: true)
                connectionManager.enqueueUploads(
                    site: site,
                    localURLs: localURLs,
                    remoteDestinationDir: targetRemoteDir,
                    knownRemoteItems: normalizedTarget == normalizedCurrent ? items : nil
                ) {
                    loadRemoteDirectory()
                }
            }
        }
        return true
    }

    private func promptCreateFolder() {
        let alert = NSAlert()
        alert.messageText = "New Remote Folder"
        alert.informativeText = "Create directory inside \(remotePath):"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = "New Folder"
        alert.accessoryView = field
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }

        Task {
            do {
                try await connectionManager.createDirectory(site: site, parentPath: remotePath, folderName: name)
                loadRemoteDirectory()
            } catch {
                showErrorAlert(title: "Create Folder Failed", message: error.localizedDescription)
            }
        }
    }

    private func promptRename(_ item: RemoteFileItem) {
        let alert = NSAlert()
        alert.messageText = "Rename Remote Item"
        alert.informativeText = "Enter new name for '\(item.name)':"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = item.name
        alert.accessoryView = field
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let newName = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty, newName != item.name else { return }

        let parent = RemoteConnectionManager.parentRemotePath(of: item.fullPath)
        let newFullPath = RemoteConnectionManager.joinRemotePath(parent, child: newName)
        Task {
            do {
                try await connectionManager.renameItem(site: site, fromPath: item.fullPath, toPath: newFullPath)
                loadRemoteDirectory()
            } catch {
                showErrorAlert(title: "Rename Failed", message: error.localizedDescription)
            }
        }
    }

    private func promptChmod(_ item: RemoteFileItem) {
        let alert = NSAlert()
        alert.messageText = "Change Permissions (CHMOD)"
        alert.informativeText = "Enter octal permissions for '\(item.name)' (e.g. 755 or 644):"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 160, height: 24))
        field.stringValue = item.octalPermissions.isEmpty ? (item.isDirectory ? "755" : "644") : item.octalPermissions
        alert.accessoryView = field
        alert.addButton(withTitle: "Apply CHMOD")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let mode = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !mode.isEmpty else { return }

        Task {
            do {
                try await connectionManager.changePermissions(site: site, remotePath: item.fullPath, octalMode: mode)
                loadRemoteDirectory()
            } catch {
                showErrorAlert(title: "CHMOD Failed", message: error.localizedDescription)
            }
        }
    }

    private func promptDeleteMultiple(_ targets: [RemoteFileItem]) {
        guard !targets.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = targets.count == 1 ? "Delete Remote Item" : "Delete \(targets.count) Remote Items"
        if targets.count == 1, let first = targets.first {
            alert.informativeText = "Are you sure you want to permanently delete '\(first.name)' from \(site.host)?"
        } else {
            alert.informativeText = "Are you sure you want to permanently delete \(targets.count) selected items from \(site.host)?"
        }
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        Task {
            var errors: [String] = []
            for item in targets {
                do {
                    try await connectionManager.deleteItem(site: site, item: item)
                } catch {
                    errors.append("\(item.name): \(error.localizedDescription)")
                }
            }
            await MainActor.run {
                selection.removeAll()
                loadRemoteDirectory()
                if !errors.isEmpty {
                    showErrorAlert(title: "Delete Partially Failed", message: errors.joined(separator: "\n"))
                }
            }
        }
    }

    private func showErrorAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.alertStyle = .warning
        alert.runModal()
    }
}

// MARK: - Bottom Transfer Queue & FTP/TLS Log Drawer

struct RemoteActivityDrawerView: View {
    @ObservedObject var connectionManager = RemoteConnectionManager.shared
    @AppStorage("folderium.softDarkThemeEnabled") private var softDarkThemeEnabled: Bool = false

    var body: some View {
        if connectionManager.isTransferQueueVisible || connectionManager.isLogConsoleVisible {
            VStack(spacing: 0) {
                Divider()

                HStack(spacing: 16) {
                    if connectionManager.isTransferQueueVisible {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Label("Transfer Queue (\(connectionManager.transferQueue.count))", systemImage: "arrow.up.arrow.down.circle.fill")
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                Spacer()
                                if connectionManager.hasActiveTransfers {
                                    Button {
                                        connectionManager.stopAllTransfers()
                                    } label: {
                                        Label("Stop All", systemImage: "stop.circle.fill")
                                    }
                                    .buttonStyle(.borderless)
                                    .foregroundColor(.red)
                                    .font(.caption2)
                                }
                                Button("Clear Finished") {
                                    connectionManager.clearCompletedTransfers()
                                }
                                .buttonStyle(.borderless)
                                .font(.caption2)
                                Button {
                                    connectionManager.isTransferQueueVisible = false
                                } label: {
                                    Image(systemName: "xmark")
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.horizontal, 10)
                            .padding(.top, 6)

                            Divider()

                            if connectionManager.transferQueue.isEmpty {
                                Text("No active or recent transfers. Drag files between Local and Remote panes to upload/download.")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else {
                                ScrollView {
                                    LazyVStack(spacing: 4) {
                                        ForEach(connectionManager.transferQueue) { item in
                                            HStack(spacing: 8) {
                                                Image(systemName: item.direction.icon)
                                                    .foregroundColor(colorForDirection(item.direction))
                                                Text(item.fileName)
                                                    .font(.caption)
                                                    .fontWeight(.medium)
                                                    .lineLimit(1)
                                                    .frame(width: 150, alignment: .leading)
                                                Text("\(item.site.host)\(item.remotePath)")
                                                    .font(.caption2)
                                                    .foregroundColor(.secondary)
                                                    .lineLimit(1)
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                                if item.status == .inProgress {
                                                    ProgressView()
                                                        .controlSize(.small)
                                                }
                                                Text(item.errorMessage ?? "\(item.direction.rawValue) · \(item.status.rawValue)")
                                                    .font(.caption2)
                                                    .foregroundColor(
                                                        item.status == .failed ? .red :
                                                        (item.status == .completed ? .green :
                                                        (item.status == .cancelled ? .orange : .secondary))
                                                    )
                                                if item.status == .inProgress || item.status == .queued {
                                                    Button {
                                                        connectionManager.cancelTransfer(id: item.id)
                                                    } label: {
                                                        Image(systemName: "xmark.circle.fill")
                                                            .foregroundColor(.secondary)
                                                    }
                                                    .buttonStyle(.borderless)
                                                    .help("Cancel this transfer")
                                                }
                                            }
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 3)
                                        }
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }

                    if connectionManager.isTransferQueueVisible && connectionManager.isLogConsoleVisible {
                        Divider()
                    }

                    if connectionManager.isLogConsoleVisible {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Label("Live FTP / TLS Command Log (SecureTransport)", systemImage: "terminal.fill")
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                Spacer()
                                Button("Clear Log") {
                                    connectionManager.clearLogs()
                                }
                                .buttonStyle(.borderless)
                                .font(.caption2)
                                Button {
                                    connectionManager.isLogConsoleVisible = false
                                } label: {
                                    Image(systemName: "xmark")
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.horizontal, 10)
                            .padding(.top, 6)

                            Divider()

                            if connectionManager.logs.isEmpty {
                                Text("No protocol logs yet. Connect to a server via Quickconnect or Site Manager.")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else {
                                ScrollViewReader { logProxy in
                                    ScrollView {
                                        LazyVStack(alignment: .leading, spacing: 2) {
                                            ForEach(connectionManager.logs.suffix(200)) { entry in
                                                HStack(alignment: .top, spacing: 6) {
                                                    Text(entry.timeString)
                                                        .foregroundColor(.secondary)
                                                    Text("[\(entry.kind.rawValue)]")
                                                        .foregroundColor(entry.kind.color)
                                                        .fontWeight(.semibold)
                                                    Text(entry.message)
                                                        .foregroundColor(.primary)
                                                        .textSelection(.enabled)
                                                }
                                                .font(.system(size: 11, design: .monospaced))
                                                .padding(.horizontal, 10)
                                                .id(entry.id)
                                            }
                                        }
                                        .padding(.vertical, 4)
                                    }
                                    .onAppear {
                                        if let lastID = connectionManager.logs.last?.id {
                                            logProxy.scrollTo(lastID, anchor: .bottom)
                                        }
                                    }
                                    .onChange(of: connectionManager.logs.last?.id) { _, lastID in
                                        if let lastID {
                                            logProxy.scrollTo(lastID, anchor: .bottom)
                                        }
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 155)
                .background(FolderiumTheme.windowBackground(isSoftDark: softDarkThemeEnabled))
            }
        }
    }

    private func colorForDirection(_ direction: TransferDirection) -> Color {
        switch direction {
        case .upload: return .orange
        case .download: return .blue
        case .delete: return .red
        case .createFolder: return .teal
        case .rename: return .purple
        case .chmod: return .indigo
        }
    }
}

// MARK: - FileZilla-Style Directory Tree Views (Local & Remote Upper Quadrants)

struct LocalDirectoryTreePanelView: View {
    @AppStorage("folderium.softDarkThemeEnabled") private var softDarkThemeEnabled: Bool = false
    @AppStorage("folderium.globalFontSize") private var globalFontSize: Double = 12

    @Binding var currentPath: URL
    let showHiddenFiles: Bool
    let refreshTrigger: UUID
    let onSelectDirectory: (URL) -> Void

    @State private var expandedPaths: Set<String> = []
    @State private var childrenCache: [String: [URL]] = [:]

    private static let tccProtectedFolderNames: Set<String> = [
        "Desktop", "Documents", "Downloads", "Music", "Movies", "Pictures", "Library"
    ]

    private var treeRootURL: URL {
        URL(fileURLWithPath: "/")
    }

    private struct FlatTreeNode: Identifiable {
        var id: String { url.path }
        let url: URL
        let name: String
        let depth: Int
        let isExpanded: Bool
        let hasSubdirectories: Bool
    }

    private var flattenedNodes: [FlatTreeNode] {
        var result: [FlatTreeNode] = []
        let root = treeRootURL.standardizedFileURL
        appendNode(url: root, depth: 0, into: &result)
        return result
    }

    private func appendNode(url: URL, depth: Int, into list: inout [FlatTreeNode]) {
        let pathKey = url.path
        let isExp = expandedPaths.contains(pathKey)
        let children = childrenCache[pathKey] ?? []
        let name = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
        list.append(
            FlatTreeNode(
                url: url,
                name: name,
                depth: depth,
                isExpanded: isExp,
                hasSubdirectories: !children.isEmpty || !childrenCache.keys.contains(pathKey)
            )
        )
        if isExp {
            for child in children {
                appendNode(url: child, depth: depth + 1, into: &list)
            }
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(flattenedNodes) { node in
                        let isSelected = node.url.standardizedFileURL.path == currentPath.standardizedFileURL.path
                        HStack(spacing: 4) {
                            Button {
                                toggleExpansion(for: node.url)
                            } label: {
                                Image(systemName: node.isExpanded ? "chevron.down" : "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(.secondary)
                                    .frame(width: 14, height: 14)
                            }
                            .buttonStyle(.plain)

                            Image(systemName: "folder.fill")
                                .foregroundColor(Color(red: 0.95, green: 0.72, blue: 0.18))
                                .font(.system(size: CGFloat(max(globalFontSize, 12))))

                            Text(node.name)
                                .font(.system(size: CGFloat(globalFontSize)))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(isSelected ? Color.accentColor.opacity(0.28) : Color.clear)
                                )

                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, CGFloat(node.depth) * 16 + 8)
                        .padding(.trailing, 12)
                        .padding(.vertical, 1)
                        .contentShape(Rectangle())
                        .id(node.id)
                        .onTapGesture {
                            if !expandedPaths.contains(node.url.path) {
                                expandNode(node.url)
                            }
                            onSelectDirectory(node.url)
                        }
                    }
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
            .background(FolderiumTheme.windowBackground(isSoftDark: softDarkThemeEnabled))
            .onAppear {
                syncAncestorsAndLoad(scrollProxy: proxy)
            }
            .onChange(of: currentPath) { _, _ in
                syncAncestorsAndLoad(scrollProxy: proxy)
            }
            .onChange(of: showHiddenFiles) { _, _ in
                childrenCache.removeAll()
                syncAncestorsAndLoad(scrollProxy: proxy)
            }
            .onChange(of: refreshTrigger) { _, _ in
                loadSubdirectories(for: currentPath.standardizedFileURL)
                loadSubdirectories(for: currentPath.standardizedFileURL.deletingLastPathComponent())
            }
        }
    }

    private func toggleExpansion(for url: URL) {
        let key = url.standardizedFileURL.path
        if expandedPaths.contains(key) {
            expandedPaths.remove(key)
        } else {
            expandNode(url)
        }
    }

    private func expandNode(_ url: URL) {
        let clean = url.standardizedFileURL
        expandedPaths.insert(clean.path)
        loadSubdirectories(for: clean)
    }

    private func syncAncestorsAndLoad(scrollProxy: ScrollViewProxy) {
        let rootPath = treeRootURL.standardizedFileURL.path
        var cursor = currentPath.standardizedFileURL
        var chain: [URL] = []

        while true {
            chain.append(cursor)
            if cursor.path == rootPath || cursor.path == "/" {
                break
            }
            let parent = cursor.deletingLastPathComponent()
            if parent.path == cursor.path { break }
            cursor = parent
        }

        let orderedChain = Array(chain.reversed())

        // Always link every ancestor -> child in childrenCache even if parent folder
        // itself is outside the current Sandbox bookmark, so the full upper hierarchy is visible!
        for i in 0..<(orderedChain.count - 1) {
            let parent = orderedChain[i]
            let child = orderedChain[i + 1]
            var existing = childrenCache[parent.path] ?? []
            if !existing.contains(where: { $0.standardizedFileURL.path == child.path }) {
                existing.append(child)
                existing.sort {
                    $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending
                }
                childrenCache[parent.path] = existing
            }
        }

        // Also seed common user directories under Home (~) without stat/enumerating them
        // so they appear in the tree without triggering macOS TCC permission popups.
        let homeURL = URL(fileURLWithPath: NSHomeDirectory()).standardizedFileURL
        if orderedChain.contains(where: { $0.path == homeURL.path }) {
            var homeChildren = childrenCache[homeURL.path] ?? []
            for name in ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures"] {
                let candidate = homeURL.appendingPathComponent(name)
                if !homeChildren.contains(where: { $0.standardizedFileURL.path == candidate.path }) {
                    homeChildren.append(candidate)
                }
            }
            homeChildren.sort {
                $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending
            }
            childrenCache[homeURL.path] = homeChildren
        }

        for ancestor in orderedChain {
            expandedPaths.insert(ancestor.path)
            loadSubdirectories(for: ancestor)
        }

        let targetID = currentPath.standardizedFileURL.path
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            withAnimation(.easeInOut(duration: 0.15)) {
                scrollProxy.scrollTo(targetID, anchor: .center)
            }
        }
    }

    private func loadSubdirectories(for directoryURL: URL) {
        let key = directoryURL.standardizedFileURL.path
        let homePath = URL(fileURLWithPath: NSHomeDirectory()).standardizedFileURL.path

        // Avoid enumerating "/", "/Users", or the raw Home root directly with resourceValues
        // if not explicitly inside them, to prevent macOS TCC prompts on protected sibling folders.
        if key == "/" || key == "/Users" {
            return
        }
        if key == homePath && currentPath.standardizedFileURL.path != homePath {
            return
        }

        let fm = FileManager.default
        guard fm.isReadableFile(atPath: key) else { return }

        let options: FileManager.DirectoryEnumerationOptions = showHiddenFiles ? [] : [.skipsHiddenFiles]
        guard let contents = try? fm.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil,
            options: options
        ) else {
            return
        }

        var subdirs: [URL] = []
        for url in contents {
            let name = url.lastPathComponent
            if key == homePath && Self.tccProtectedFolderNames.contains(name) {
                subdirs.append(url)
                continue
            }
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                subdirs.append(url)
            }
        }

        // Merge with any ancestor-chain children already in cache
        if let existing = childrenCache[key] {
            for item in existing where !subdirs.contains(where: { $0.standardizedFileURL.path == item.standardizedFileURL.path }) {
                subdirs.append(item)
            }
        }

        subdirs.sort { a, b in
            a.lastPathComponent.localizedCaseInsensitiveCompare(b.lastPathComponent) == .orderedAscending
        }

        childrenCache[key] = subdirs
    }
}

struct RemoteDirectoryTreePanelView: View {
    @ObservedObject var connectionManager = RemoteConnectionManager.shared
    @AppStorage("folderium.softDarkThemeEnabled") private var softDarkThemeEnabled: Bool = false
    @AppStorage("folderium.globalFontSize") private var globalFontSize: Double = 12

    let site: RemoteSiteProfile
    @Binding var currentPath: String
    let showHiddenFiles: Bool
    let refreshTrigger: UUID
    let seedUpdate: RemoteTreeSeed?
    let onSelectPath: (String) -> Void

    @State private var expandedPaths: Set<String> = ["/"]
    @State private var childrenCache: [String: [String]] = [:]
    @State private var fetchedPaths: Set<String> = []
    @State private var loadingPaths: Set<String> = []

    private struct FlatRemoteNode: Identifiable {
        var id: String { fullPath }
        let fullPath: String
        let name: String
        let depth: Int
        let isExpanded: Bool
        let isLoading: Bool
    }

    private var flattenedNodes: [FlatRemoteNode] {
        var list: [FlatRemoteNode] = []
        appendRemoteNode(path: "/", depth: 0, into: &list)
        return list
    }

    private func appendRemoteNode(path: String, depth: Int, into list: inout [FlatRemoteNode]) {
        let isExp = expandedPaths.contains(path)
        let name = path == "/" ? "\(site.host) (/)" : (path as NSString).lastPathComponent
        list.append(
            FlatRemoteNode(
                fullPath: path,
                name: name,
                depth: depth,
                isExpanded: isExp,
                isLoading: loadingPaths.contains(path)
            )
        )
        if isExp {
            let children = childrenCache[path] ?? []
            for child in children {
                appendRemoteNode(path: child, depth: depth + 1, into: &list)
            }
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(flattenedNodes) { node in
                        let isSelected = RemoteConnectionManager.normalizeRemotePath(node.fullPath, isDirectory: false) ==
                            RemoteConnectionManager.normalizeRemotePath(currentPath, isDirectory: false)

                        HStack(spacing: 4) {
                            Button {
                                toggleRemoteExpansion(for: node.fullPath)
                            } label: {
                                if node.isLoading {
                                    ProgressView()
                                        .controlSize(.mini)
                                        .frame(width: 14, height: 14)
                                } else {
                                    Image(systemName: node.isExpanded ? "chevron.down" : "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundColor(.secondary)
                                        .frame(width: 14, height: 14)
                                }
                            }
                            .buttonStyle(.plain)

                            Image(systemName: node.fullPath == "/" ? "server.rack" : "folder.fill")
                                .foregroundColor(node.fullPath == "/" ? .green : Color(red: 0.95, green: 0.72, blue: 0.18))
                                .font(.system(size: CGFloat(max(globalFontSize, 12))))

                            Text(node.name)
                                .font(.system(size: CGFloat(globalFontSize)))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(isSelected ? Color.accentColor.opacity(0.28) : Color.clear)
                                )

                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, CGFloat(node.depth) * 16 + 8)
                        .padding(.trailing, 12)
                        .padding(.vertical, 1)
                        .contentShape(Rectangle())
                        .id(node.id)
                        .onTapGesture {
                            if !expandedPaths.contains(node.fullPath) {
                                expandRemoteNode(node.fullPath)
                            }
                            onSelectPath(node.fullPath)
                        }
                    }
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
            .background(FolderiumTheme.windowBackground(isSoftDark: softDarkThemeEnabled))
            .onAppear {
                syncRemoteAncestors(scrollProxy: proxy)
            }
            .onChange(of: currentPath) { _, _ in
                syncRemoteAncestors(scrollProxy: proxy)
            }
            .onChange(of: refreshTrigger) { _, _ in
                let clean = RemoteConnectionManager.normalizeRemotePath(currentPath, isDirectory: false)
                fetchRemoteSubdirectories(for: clean, forceReload: true)
            }
            .onChange(of: seedUpdate) { _, seed in
                guard let seed else { return }
                let cleanPath = RemoteConnectionManager.normalizeRemotePath(seed.path, isDirectory: false)
                childrenCache[cleanPath] = seed.subdirs.sorted {
                    $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
                }
                fetchedPaths.insert(cleanPath)
            }
        }
    }

    private func toggleRemoteExpansion(for path: String) {
        if expandedPaths.contains(path) {
            expandedPaths.remove(path)
        } else {
            expandRemoteNode(path)
        }
    }

    private func expandRemoteNode(_ path: String) {
        expandedPaths.insert(path)
        fetchRemoteSubdirectories(for: path, forceReload: false)
    }

    private func syncRemoteAncestors(scrollProxy: ScrollViewProxy) {
        let normalized = RemoteConnectionManager.normalizeRemotePath(currentPath, isDirectory: false)
        var chain: [String] = ["/"]
        let components = normalized.split(separator: "/").map(String.init)
        var running = ""
        for comp in components {
            running += "/\(comp)"
            chain.append(running)
        }

        // Ensure ancestor chain appears immediately in tree even before network finishes
        for i in 0..<(chain.count - 1) {
            let parent = chain[i]
            let child = chain[i + 1]
            var existing = childrenCache[parent] ?? []
            if !existing.contains(child) {
                existing.append(child)
                existing.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
                childrenCache[parent] = existing
            }
        }

        for ancestor in chain {
            expandedPaths.insert(ancestor)
            fetchRemoteSubdirectories(for: ancestor, forceReload: false)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            withAnimation(.easeInOut(duration: 0.15)) {
                scrollProxy.scrollTo(normalized, anchor: .center)
            }
        }
    }

    private func fetchRemoteSubdirectories(for path: String, forceReload: Bool) {
        let cleanPath = RemoteConnectionManager.normalizeRemotePath(path, isDirectory: false)
        if !forceReload && fetchedPaths.contains(cleanPath) {
            return
        }
        guard !loadingPaths.contains(cleanPath) else { return }
        loadingPaths.insert(cleanPath)

        Task {
            do {
                let items = try await connectionManager.listDirectory(
                    site: site,
                    path: cleanPath,
                    showHidden: showHiddenFiles
                )
                let dirs = items.filter(\.isDirectory).map {
                    RemoteConnectionManager.normalizeRemotePath($0.fullPath, isDirectory: false)
                }
                await MainActor.run {
                    childrenCache[cleanPath] = dirs.sorted {
                        $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
                    }
                    fetchedPaths.insert(cleanPath)
                    loadingPaths.remove(cleanPath)
                }
            } catch {
                await MainActor.run {
                    loadingPaths.remove(cleanPath)
                }
            }
        }
    }
}

// MARK: - FileZilla-Style Transfer Conflict Dialog

struct RemoteTransferConflictSheetView: View {
    let prompt: RemoteTransferConflictPrompt

    @Environment(\.dismiss) private var dismiss
    @State private var selectedAction: RemoteTransferConflictAction = .overwrite
    @State private var renamedFileName: String = ""
    @State private var alwaysUseThisAction: Bool = false
    @State private var applyToCurrentQueueOnly: Bool = false
    @State private var applyOnlyToDirection: Bool = true

    private static let byteFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd/yyyy hh:mm:ss a"
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Target file already exists")
                .font(.headline)

            Text("The target file already exists.\nPlease choose an action.")
                .font(.subheadline)
                .foregroundColor(.secondary)

            HStack(alignment: .top, spacing: 20) {
                // Left column: Source & Target metadata
                VStack(alignment: .leading, spacing: 16) {
                    fileInfoSection(
                        title: "Source file:",
                        path: prompt.sourcePath,
                        icon: prompt.sourceIcon,
                        size: prompt.sourceSize,
                        modifiedDate: prompt.sourceModifiedDate
                    )

                    fileInfoSection(
                        title: "Target file:",
                        path: prompt.targetPath,
                        icon: prompt.targetIcon,
                        size: prompt.targetSize,
                        modifiedDate: prompt.targetModifiedDate
                    )
                }
                .frame(width: 280, alignment: .leading)

                // Right column: Action radio list & checkboxes
                VStack(alignment: .leading, spacing: 12) {
                    Text("Action:")
                        .font(.subheadline.weight(.medium))

                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(RemoteTransferConflictAction.allCases) { action in
                            Button {
                                selectedAction = action
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: selectedAction == action ? "largecircle.fill.circle" : "circle")
                                        .foregroundColor(selectedAction == action ? .accentColor : .secondary)
                                    Text(action.rawValue)
                                        .foregroundColor(.primary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        if selectedAction == .rename {
                            TextField("New file name", text: $renamedFileName)
                                .textFieldStyle(.roundedBorder)
                                .padding(.leading, 22)
                                .padding(.top, 2)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(NSColor.controlBackgroundColor))
                    .cornerRadius(8)

                    Toggle("Always use this action", isOn: $alwaysUseThisAction)
                        .disabled(selectedAction == .rename)

                    Toggle("Apply to current queue only", isOn: $applyToCurrentQueueOnly)
                        .padding(.leading, 20)
                        .disabled(!alwaysUseThisAction || selectedAction == .rename)

                    Toggle(prompt.direction == .upload ? "Apply only to uploads" : "Apply only to downloads", isOn: $applyOnlyToDirection)
                        .padding(.leading, 20)
                        .disabled(!alwaysUseThisAction || selectedAction == .rename)
                }
                .frame(width: 280, alignment: .leading)
            }

            Divider()

            HStack {
                Spacer()
                Button("Cancel") {
                    finish(with: .cancelled)
                }
                .keyboardShortcut(.cancelAction)

                Button("OK") {
                    let resolution = RemoteTransferConflictResolution(
                        action: selectedAction,
                        renamedFileName: selectedAction == .rename ? renamedFileName : nil,
                        alwaysUseThisAction: alwaysUseThisAction && selectedAction != .rename,
                        applyToCurrentQueueOnly: applyToCurrentQueueOnly,
                        applyOnlyToDirection: applyOnlyToDirection
                    )
                    finish(with: resolution)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(selectedAction == .rename && renamedFileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 620)
        .onAppear {
            renamedFileName = prompt.sourceFileName
        }
    }

    @ViewBuilder
    private func fileInfoSection(
        title: String,
        path: String,
        icon: NSImage,
        size: Int64,
        modifiedDate: Date?
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.medium))

            Text(path)
                .font(.caption)
                .foregroundColor(.primary)
                .lineLimit(3)
                .truncationMode(.middle)

            HStack(spacing: 10) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 2) {
                    Text(formattedBytes(size))
                        .font(.caption)
                    Text(modifiedDate.map { Self.dateFormatter.string(from: $0) } ?? "Unknown modified date")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.top, 2)
        }
    }

    private func formattedBytes(_ bytes: Int64) -> String {
        let formatted = Self.byteFormatter.string(from: NSNumber(value: bytes)) ?? "\(bytes)"
        return "\(formatted) B"
    }

    private func finish(with resolution: RemoteTransferConflictResolution) {
        RemoteConnectionManager.shared.pendingTransferConflict = nil
        prompt.resolve(with: resolution)
        dismiss()
    }
}

