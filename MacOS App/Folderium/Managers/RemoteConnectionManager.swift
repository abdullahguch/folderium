import Foundation
import Security
import SwiftUI

// MARK: - Protocol & Site Models

enum RemoteProtocol: String, CaseIterable, Codable, Identifiable {
    case ftpsExplicit = "FTPS (Explicit TLS)"
    case ftpPlain = "FTP (Plain)"
    case ftpsImplicit = "FTPS (Implicit TLS)"
    case sftp = "SFTP (SSH)"

    var id: String { rawValue }

    var shortBadge: String {
        switch self {
        case .ftpsExplicit: return "FTPES"
        case .ftpPlain: return "FTP"
        case .ftpsImplicit: return "FTPS"
        case .sftp: return "SFTP"
        }
    }

    var defaultPort: Int {
        switch self {
        case .ftpsExplicit, .ftpPlain: return 21
        case .ftpsImplicit: return 990
        case .sftp: return 22
        }
    }

    var urlScheme: String {
        switch self {
        case .ftpsExplicit, .ftpPlain: return "ftp"
        case .ftpsImplicit: return "ftps"
        case .sftp: return "sftp"
        }
    }

    var systemIcon: String {
        switch self {
        case .ftpsExplicit, .ftpsImplicit: return "lock.shield.fill"
        case .ftpPlain: return "network"
        case .sftp: return "terminal.fill"
        }
    }
}

struct RemoteSiteProfile: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var host: String
    var port: Int
    var remoteProtocol: RemoteProtocol
    var username: String
    var initialPath: String = "/"
    var allowInsecureCertificates: Bool = true
    var passiveMode: Bool = true
    var sshKeyPath: String = ""

    var displayTitle: String {
        if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return name
        }
        return "\(username.isEmpty ? "anonymous" : username)@\(host):\(port)"
    }
}

struct RemoteFileItem: Identifiable, Hashable {
    var id: String { fullPath }
    let name: String
    let fullPath: String
    let isDirectory: Bool
    let isSymbolicLink: Bool
    let size: Int64
    let modificationDate: Date?
    let permissions: String
    let owner: String
    let group: String

    var sizeString: String {
        if isDirectory { return "--" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var fileExtension: String {
        (name as NSString).pathExtension.lowercased()
    }

    var localizedType: String {
        if isDirectory { return "Remote Folder" }
        if fileExtension.isEmpty { return "Remote File" }
        return "\(fileExtension.uppercased()) File"
    }

    var octalPermissions: String {
        guard permissions.count >= 10 else { return "" }
        let chars = Array(permissions)
        func triad(_ start: Int) -> Int {
            var val = 0
            if chars[start] == "r" { val += 4 }
            if chars[start + 1] == "w" { val += 2 }
            if chars[start + 2] == "x" || chars[start + 2] == "s" || chars[start + 2] == "t" { val += 1 }
            return val
        }
        return "\(triad(1))\(triad(4))\(triad(7))"
    }

    func toSyntheticURL(siteID: UUID) -> URL {
        var components = URLComponents()
        components.scheme = "folderium-remote"
        components.host = siteID.uuidString
        let normalized = fullPath.hasPrefix("/") ? fullPath : "/" + fullPath
        components.path = normalized
        return components.url ?? URL(fileURLWithPath: normalized)
    }
}

// MARK: - Log & Transfer Queue Models

enum RemoteLogKind: String {
    case status = "STATUS"
    case command = "CMD"
    case response = "RESP"
    case tls = "TLS"
    case error = "ERROR"

    var color: Color {
        switch self {
        case .status: return .secondary
        case .command: return .blue
        case .response: return .green
        case .tls: return .purple
        case .error: return .red
        }
    }
}

struct RemoteLogEntry: Identifiable, Hashable {
    let id = UUID()
    let timestamp: Date
    let siteHost: String
    let kind: RemoteLogKind
    let message: String

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var timeString: String {
        Self.formatter.string(from: timestamp)
    }
}

enum TransferDirection: String {
    case upload = "Upload"
    case download = "Download"
    case delete = "Delete"
    case createFolder = "New Folder"
    case rename = "Rename"
    case chmod = "Permissions"

    var icon: String {
        switch self {
        case .upload: return "arrow.up.circle.fill"
        case .download: return "arrow.down.circle.fill"
        case .delete: return "trash.circle.fill"
        case .createFolder: return "folder.badge.plus"
        case .rename: return "pencil.circle.fill"
        case .chmod: return "lock.circle.fill"
        }
    }
}

enum TransferStatus: String {
    case queued = "Queued"
    case inProgress = "Transferring"
    case completed = "Completed"
    case failed = "Failed"
    case cancelled = "Cancelled"
}

struct TransferQueueItem: Identifiable {
    let id: UUID = UUID()
    let site: RemoteSiteProfile
    let direction: TransferDirection
    let localURL: URL
    let remotePath: String
    let fileName: String
    var totalBytes: Int64
    var transferredBytes: Int64 = 0
    var progress: Double = 0
    var status: TransferStatus = .queued
    var errorMessage: String?
    let createdAt: Date = Date()
}

enum RemoteTransferConflictAction: String, CaseIterable, Identifiable {
    case overwrite = "Overwrite"
    case overwriteIfSourceNewer = "Overwrite if source newer"
    case overwriteIfDifferentSize = "Overwrite if different size"
    case overwriteIfDifferentSizeOrSourceNewer = "Overwrite if different size or source newer"
    case rename = "Rename"
    case skip = "Skip"

    var id: String { rawValue }
}

struct RemoteTransferConflictResolution {
    let action: RemoteTransferConflictAction?
    let renamedFileName: String?
    let alwaysUseThisAction: Bool
    let applyToCurrentQueueOnly: Bool
    let applyOnlyToDirection: Bool

    static let cancelled = RemoteTransferConflictResolution(
        action: nil,
        renamedFileName: nil,
        alwaysUseThisAction: false,
        applyToCurrentQueueOnly: false,
        applyOnlyToDirection: true
    )
}

@MainActor
final class RemoteTransferConflictPrompt: Identifiable {
    let id = UUID()
    let direction: TransferDirection
    let sourcePath: String
    let sourceFileName: String
    let sourceIcon: NSImage
    let sourceSize: Int64
    let sourceModifiedDate: Date?
    let targetPath: String
    let targetIcon: NSImage
    let targetSize: Int64
    let targetModifiedDate: Date?

    private var continuation: CheckedContinuation<RemoteTransferConflictResolution, Never>?

    init(
        direction: TransferDirection,
        sourcePath: String,
        sourceFileName: String,
        sourceIcon: NSImage,
        sourceSize: Int64,
        sourceModifiedDate: Date?,
        targetPath: String,
        targetIcon: NSImage,
        targetSize: Int64,
        targetModifiedDate: Date?,
        continuation: CheckedContinuation<RemoteTransferConflictResolution, Never>
    ) {
        self.direction = direction
        self.sourcePath = sourcePath
        self.sourceFileName = sourceFileName
        self.sourceIcon = sourceIcon
        self.sourceSize = sourceSize
        self.sourceModifiedDate = sourceModifiedDate
        self.targetPath = targetPath
        self.targetIcon = targetIcon
        self.targetSize = targetSize
        self.targetModifiedDate = targetModifiedDate
        self.continuation = continuation
    }

    func resolve(with resolution: RemoteTransferConflictResolution) {
        continuation?.resume(returning: resolution)
        continuation = nil
    }
}

// MARK: - Keychain Password Store

enum RemoteKeychainStore {
    private static let service = "com.folderium.remotesites"

    private static func baseQuery(for siteID: UUID, useDataProtection: Bool) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: siteID.uuidString
        ]
        if useDataProtection {
            query[kSecUseDataProtectionKeychain as String] = true
        }
        return query
    }

    static func savePassword(_ password: String, for siteID: UUID) {
        // Clear both Data Protection and legacy keychain entries to avoid stale duplicates.
        SecItemDelete(baseQuery(for: siteID, useDataProtection: true) as CFDictionary)
        SecItemDelete(baseQuery(for: siteID, useDataProtection: false) as CFDictionary)

        guard !password.isEmpty else { return }

        let data = Data(password.utf8)
        var dpAddQuery = baseQuery(for: siteID, useDataProtection: true)
        dpAddQuery[kSecValueData as String] = data
        dpAddQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock

        let dpStatus = SecItemAdd(dpAddQuery as CFDictionary, nil)
        if dpStatus == errSecMissingEntitlement {
            // Ad-hoc signed builds lack Data Protection keychain entitlements; fall back to legacy keychain.
            var legacyAddQuery = baseQuery(for: siteID, useDataProtection: false)
            legacyAddQuery[kSecValueData as String] = data
            SecItemAdd(legacyAddQuery as CFDictionary, nil)
        }
    }

    static func loadPassword(for siteID: UUID) -> String {
        if let dpPassword = copyPassword(for: siteID, useDataProtection: true) {
            return dpPassword
        }

        guard let legacyPassword = copyPassword(for: siteID, useDataProtection: false) else {
            return ""
        }

        // Migrate legacy keychain item to Data Protection keychain when supported so future reads don't prompt.
        var dpAddQuery = baseQuery(for: siteID, useDataProtection: true)
        dpAddQuery[kSecValueData as String] = Data(legacyPassword.utf8)
        dpAddQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        if SecItemAdd(dpAddQuery as CFDictionary, nil) == errSecSuccess {
            SecItemDelete(baseQuery(for: siteID, useDataProtection: false) as CFDictionary)
        }

        return legacyPassword
    }

    private static func copyPassword(for siteID: UUID, useDataProtection: Bool) -> String? {
        var query = baseQuery(for: siteID, useDataProtection: useDataProtection)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let password = String(data: data, encoding: .utf8) else {
            return nil
        }
        return password
    }

    static func deletePassword(for siteID: UUID) {
        SecItemDelete(baseQuery(for: siteID, useDataProtection: true) as CFDictionary)
        SecItemDelete(baseQuery(for: siteID, useDataProtection: false) as CFDictionary)
    }
}

// MARK: - Remote Connection Manager

@MainActor
final class RemoteConnectionManager: ObservableObject {
    static let shared = RemoteConnectionManager()

    private static let savedSitesKey = "folderium.remoteSites.v1"

    @Published var savedSites: [RemoteSiteProfile] = []
    @Published var logs: [RemoteLogEntry] = []
    @Published var transferQueue: [TransferQueueItem] = []
    @Published var isLogConsoleVisible: Bool = false
    @Published var isTransferQueueVisible: Bool = false
    @Published var pendingTransferConflict: RemoteTransferConflictPrompt?

    // Ephemeral runtime passwords (for Quickconnect or unsaved sessions)
    private var sessionPasswords: [UUID: String] = [:]
    private var activeSites: [UUID: RemoteSiteProfile] = [:]
    private var sessionUploadConflictAction: RemoteTransferConflictAction?
    private var sessionDownloadConflictAction: RemoteTransferConflictAction?
    private var tls12FallbackSiteIDs: Set<UUID> = []

    private struct DirectoryCacheKey: Hashable {
        let siteID: UUID
        let path: String
        let showHidden: Bool
    }

    private var directoryListingCache: [DirectoryCacheKey: (items: [RemoteFileItem], cachedAt: Date)] = [:]
    private static let directoryCacheTTL: TimeInterval = 15
    private static let maxConcurrentTransfers = 3

    private var activeBatchTasks: [UUID: Task<Void, Never>] = [:]
    private var cancelledTransferIDs: Set<UUID> = []

    @TaskLocal private static var currentTransferID: UUID?

    private enum ProcessRegistry {
        private static let lock = NSLock()
        private static var running: [UUID: Process] = [:]

        static func register(_ process: Process, for id: UUID?) {
            guard let id else { return }
            lock.lock()
            running[id] = process
            lock.unlock()
        }

        static func unregister(for id: UUID?) {
            guard let id else { return }
            lock.lock()
            running.removeValue(forKey: id)
            lock.unlock()
        }

        static func terminate(for id: UUID) {
            lock.lock()
            let process = running.removeValue(forKey: id)
            lock.unlock()
            if let process, process.isRunning {
                process.terminate()
            }
        }

        static func terminateAll() {
            lock.lock()
            let processes = Array(running.values)
            running.removeAll()
            lock.unlock()
            for process in processes where process.isRunning {
                process.terminate()
            }
        }
    }

    private struct PendingUploadTask {
        let site: RemoteSiteProfile
        let localURL: URL
        let remoteFilePath: String
        let fileName: String
        let fileSize: Int64
    }

    private struct PendingDownloadTask {
        let site: RemoteSiteProfile
        let remotePath: String
        let destinationURL: URL
        let fileName: String
        let totalBytes: Int64
    }

    private init() {
        loadSavedSites()
    }

    func registerActiveSite(_ site: RemoteSiteProfile) {
        activeSites[site.id] = site
    }

    func site(for id: UUID) -> RemoteSiteProfile? {
        if let active = activeSites[id] {
            return active
        }
        return savedSites.first(where: { $0.id == id })
    }

    // MARK: - Site Persistence

    func loadSavedSites() {
        guard let raw = UserDefaults.standard.string(forKey: Self.savedSitesKey),
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([RemoteSiteProfile].self, from: data) else {
            savedSites = []
            return
        }
        savedSites = decoded
    }

    func saveSite(_ site: RemoteSiteProfile, password: String) {
        if let index = savedSites.firstIndex(where: { $0.id == site.id }) {
            savedSites[index] = site
        } else {
            savedSites.append(site)
        }
        sessionPasswords[site.id] = password
        RemoteKeychainStore.savePassword(password, for: site.id)
        persistSites()
    }

    func deleteSite(_ siteID: UUID) {
        savedSites.removeAll { $0.id == siteID }
        sessionPasswords.removeValue(forKey: siteID)
        RemoteKeychainStore.deletePassword(for: siteID)
        persistSites()
    }

    func setSessionPassword(_ password: String, for siteID: UUID) {
        sessionPasswords[siteID] = password
    }

    func password(for site: RemoteSiteProfile) -> String {
        if let cached = sessionPasswords[site.id] {
            return cached
        }
        let keychain = RemoteKeychainStore.loadPassword(for: site.id)
        sessionPasswords[site.id] = keychain
        return keychain
    }

    private func persistSites() {
        guard let data = try? JSONEncoder().encode(savedSites),
              let json = String(data: data, encoding: .utf8) else { return }
        UserDefaults.standard.set(json, forKey: Self.savedSitesKey)
    }

    // MARK: - FileZilla XML Site Importer

    @discardableResult
    func importFileZillaXML(from fileURL: URL) throws -> [RemoteSiteProfile] {
        let didAccess = fileURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }

        let xmlData = try Data(contentsOf: fileURL)
        let document = try XMLDocument(data: xmlData, options: [.nodePreserveAll])
        let serverNodes = (try? document.nodes(forXPath: "//Server")) ?? []

        var importedSites: [RemoteSiteProfile] = []

        for node in serverNodes {
            guard let element = node as? XMLElement else { continue }

            func childText(_ tag: String) -> String {
                element.elements(forName: tag).first?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            }

            let host = childText("Host")
            guard !host.isEmpty else { continue }

            let port = Int(childText("Port")) ?? 21
            let protoCode = Int(childText("Protocol")) ?? 0
            let user = childText("User")
            let nameTag = childText("Name")
            let elementText = (element.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

            // FileZilla <Server> name can be in <Name> child or trailing text node
            var resolvedName = nameTag
            if resolvedName.isEmpty {
                let directTextNodes = (element.children ?? []).filter { $0.kind == .text }
                let combinedText = directTextNodes
                    .compactMap { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
                resolvedName = combinedText
            }
            if resolvedName.isEmpty && !elementText.isEmpty && element.childCount == 0 {
                resolvedName = elementText
            }

            // Include parent <Folder> hierarchy if present in FileZilla XML
            var folderPrefixes: [String] = []
            var parentCursor = element.parent as? XMLElement
            while let currentParent = parentCursor {
                if currentParent.name == "Folder" {
                    let directFolderName = (currentParent.children ?? [])
                        .filter { $0.kind == .text }
                        .compactMap { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .first(where: { !$0.isEmpty }) ?? ""
                    if !directFolderName.isEmpty {
                        folderPrefixes.insert(directFolderName, at: 0)
                    }
                }
                parentCursor = currentParent.parent as? XMLElement
            }

            let baseTitle = resolvedName.isEmpty ? host : resolvedName
            let displayName = folderPrefixes.isEmpty ? baseTitle : "\(folderPrefixes.joined(separator: " / ")) / \(baseTitle)"

            // FileZilla Protocol mapping:
            // 0 = FTP (Explicit TLS by default, or Plain FTP if Encryption == 2)
            // 1 = SFTP
            // 3 = FTPS (Implicit TLS)
            // 4 = FTPES (Explicit TLS)
            let encryptionCode = Int(childText("Encryption")) ?? 0
            let mappedProtocol: RemoteProtocol
            switch protoCode {
            case 1:
                mappedProtocol = .sftp
            case 3:
                mappedProtocol = .ftpsImplicit
            case 4:
                mappedProtocol = .ftpsExplicit
            default:
                // Protocol 0: FileZilla defaults to "Use explicit FTP over TLS if available", unless Encryption == 2 (Only use plain FTP)
                mappedProtocol = (encryptionCode == 2) ? .ftpPlain : .ftpsExplicit
            }

            // Password decoding (plain text or encoding="base64")
            var decodedPassword = ""
            if let passElem = element.elements(forName: "Pass").first {
                let rawPass = passElem.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let encodingAttr = passElem.attribute(forName: "encoding")?.stringValue?.lowercased() ?? ""
                if encodingAttr == "base64",
                   let data = Data(base64Encoded: rawPass),
                   let str = String(data: data, encoding: .utf8) {
                    decodedPassword = str
                } else if encodingAttr != "crypt" {
                    decodedPassword = rawPass
                }
            }

            // PasvMode: MODE_DEFAULT / MODE_PASSIVE -> true, MODE_ACTIVE -> false
            let pasvRaw = childText("PasvMode").uppercased()
            let isPassive = pasvRaw != "MODE_ACTIVE"

            // RemoteDir decoding
            let remoteDirRaw = childText("RemoteDir")
            let parsedRemoteDir = Self.decodeFileZillaRemoteDir(remoteDirRaw)
            let sshKey = childText("Keyfile")

            let profile = RemoteSiteProfile(
                name: displayName,
                host: host,
                port: port > 0 ? port : mappedProtocol.defaultPort,
                remoteProtocol: mappedProtocol,
                username: user,
                initialPath: parsedRemoteDir,
                allowInsecureCertificates: true,
                passiveMode: isPassive,
                sshKeyPath: sshKey
            )

            saveSite(profile, password: decodedPassword)
            importedSites.append(profile)
        }

        appendLog(
            host: "Site Manager",
            kind: .status,
            message: "Imported \(importedSites.count) site(s) from FileZilla XML (\(fileURL.lastPathComponent))"
        )
        return importedSites
    }

    nonisolated static func decodeFileZillaRemoteDir(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "/" }
        if trimmed.hasPrefix("/") {
            return trimmed
        }

        // FileZilla length-prefixed format: "1 0 11 public_html 2 wp"
        let tokens = trimmed.split(separator: " ").map(String.init)
        guard tokens.count >= 4,
              Int(tokens[0]) != nil,
              Int(tokens[1]) != nil else {
            return "/"
        }

        var segments: [String] = []
        var idx = 2
        while idx + 1 < tokens.count {
            if Int(tokens[idx]) != nil {
                segments.append(tokens[idx + 1])
                idx += 2
            } else {
                break
            }
        }

        guard !segments.isEmpty else { return "/" }
        return "/" + segments.joined(separator: "/")
    }

    // MARK: - Logging

    func appendLog(host: String, kind: RemoteLogKind, message: String) {
        let cleaned = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        let entry = RemoteLogEntry(timestamp: Date(), siteHost: host, kind: kind, message: cleaned)
        logs.append(entry)
        if logs.count > 600 {
            logs.removeFirst(logs.count - 600)
        }
    }

    func clearLogs() {
        logs.removeAll()
    }

    func clearCompletedTransfers() {
        transferQueue.removeAll { $0.status == .completed || $0.status == .failed || $0.status == .cancelled }
    }

    var hasActiveTransfers: Bool {
        transferQueue.contains { $0.status == .inProgress || $0.status == .queued }
    }

    func cancelTransfer(id: UUID) {
        cancelledTransferIDs.insert(id)
        ProcessRegistry.terminate(for: id)
        updateTransferStatus(id: id, status: .cancelled, progress: 0, error: nil)
        if let item = transferQueue.first(where: { $0.id == id }) {
            appendLog(host: item.site.host, kind: .status, message: "Cancelled transfer: \(item.fileName)")
        }
    }

    func stopAllTransfers() {
        for (_, task) in activeBatchTasks {
            task.cancel()
        }
        activeBatchTasks.removeAll()

        for item in transferQueue where item.status == .inProgress || item.status == .queued {
            cancelledTransferIDs.insert(item.id)
        }
        ProcessRegistry.terminateAll()

        if let prompt = pendingTransferConflict {
            pendingTransferConflict = nil
            prompt.resolve(with: .cancelled)
        }

        for index in transferQueue.indices {
            if transferQueue[index].status == .inProgress || transferQueue[index].status == .queued {
                transferQueue[index].status = .cancelled
                transferQueue[index].progress = 0
                transferQueue[index].errorMessage = nil
            }
        }
        appendLog(host: "Queue", kind: .status, message: "Stopped all active transfers")
    }

    // MARK: - Directory Listing (FTPS / FTP / SFTP)

    func invalidateDirectoryCache(siteID: UUID, path: String? = nil) {
        if let path {
            let normalized = Self.normalizeRemotePath(path, isDirectory: true)
            directoryListingCache.removeValue(forKey: DirectoryCacheKey(siteID: siteID, path: normalized, showHidden: true))
            directoryListingCache.removeValue(forKey: DirectoryCacheKey(siteID: siteID, path: normalized, showHidden: false))
        } else {
            directoryListingCache = directoryListingCache.filter { $0.key.siteID != siteID }
        }
    }

    func listDirectory(
        site: RemoteSiteProfile,
        path: String,
        showHidden: Bool,
        forceRefresh: Bool = false
    ) async throws -> [RemoteFileItem] {
        let normalizedPath = Self.normalizeRemotePath(path, isDirectory: true)
        let cacheKey = DirectoryCacheKey(siteID: site.id, path: normalizedPath, showHidden: showHidden)
        if !forceRefresh,
           let cached = directoryListingCache[cacheKey],
           Date().timeIntervalSince(cached.cachedAt) < Self.directoryCacheTTL {
            return cached.items
        }

        let pwd = password(for: site)

        appendLog(
            host: site.host,
            kind: .status,
            message: "Listing \(site.remoteProtocol.shortBadge) \(site.host):\(site.port)\(normalizedPath) (Engine: Apple SecureTransport / libcurl)"
        )

        let listedItems: [RemoteFileItem]
        switch site.remoteProtocol {
        case .ftpsExplicit, .ftpPlain, .ftpsImplicit:
            // Try MLSD first for accurate machine-parsable timestamps/sizes; fallback to LIST -la if server doesn't support MLSD
            do {
                let mlsdOutput = try await runCurlCommand(
                    site: site,
                    password: pwd,
                    remotePath: normalizedPath,
                    customRequest: "MLSD",
                    extraArguments: []
                )
                let parsedMLSD = Self.parseMLSDListing(mlsdOutput, parentPath: normalizedPath, showHidden: showHidden)
                if !parsedMLSD.isEmpty || mlsdOutput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    appendLog(host: site.host, kind: .response, message: "MLSD succeeded (\(parsedMLSD.count) items)")
                    listedItems = parsedMLSD
                    directoryListingCache[cacheKey] = (listedItems, Date())
                    return listedItems
                }
            } catch {
                appendLog(host: site.host, kind: .status, message: "MLSD fallback to LIST: \(error.localizedDescription)")
            }

            let listOutput = try await runCurlCommand(
                site: site,
                password: pwd,
                remotePath: normalizedPath,
                customRequest: showHidden ? "LIST -la" : "LIST",
                extraArguments: []
            )
            let parsedList = Self.parseUnixListing(listOutput, parentPath: normalizedPath, showHidden: showHidden)
            appendLog(host: site.host, kind: .response, message: "LIST succeeded (\(parsedList.count) items)")
            listedItems = parsedList

        case .sftp:
            listedItems = try await listSFTPDirectory(
                site: site,
                password: pwd,
                remotePath: normalizedPath,
                showHidden: showHidden
            )
        }

        directoryListingCache[cacheKey] = (listedItems, Date())
        return listedItems
    }

    // MARK: - Remote File Operations (Create Folder, Rename, Delete, CHMOD)

    private func performTrackedOperation(
        site: RemoteSiteProfile,
        direction: TransferDirection,
        remotePath: String,
        fileName: String,
        work: () async throws -> Void
    ) async throws {
        let queueItem = TransferQueueItem(
            site: site,
            direction: direction,
            localURL: URL(fileURLWithPath: "/"),
            remotePath: remotePath,
            fileName: fileName,
            totalBytes: 0,
            status: .inProgress
        )
        transferQueue.insert(queueItem, at: 0)

        do {
            try await work()
            updateTransferStatus(id: queueItem.id, status: .completed, progress: 1.0, error: nil)
        } catch {
            updateTransferStatus(id: queueItem.id, status: .failed, progress: 0, error: error.localizedDescription)
            throw error
        }
    }

    func createDirectory(site: RemoteSiteProfile, parentPath: String, folderName: String) async throws {
        let targetPath = Self.joinRemotePath(parentPath, child: folderName)
        let pwd = password(for: site)
        appendLog(host: site.host, kind: .command, message: "MKD \(targetPath)")

        try await performTrackedOperation(site: site, direction: .createFolder, remotePath: targetPath, fileName: folderName) {
            if site.remoteProtocol == .sftp {
                try await runSFTPBatchCommand(site: site, password: pwd, command: "mkdir \"\(Self.escapeSFTPPath(targetPath))\"")
            } else {
                _ = try await runCurlCommand(
                    site: site,
                    password: pwd,
                    remotePath: Self.normalizeRemotePath(parentPath, isDirectory: true),
                    customRequest: nil,
                    extraArguments: ["-Q", "MKD \(targetPath)"]
                )
            }
        }
        appendLog(host: site.host, kind: .response, message: "Created directory \(targetPath)")
        invalidateDirectoryCache(siteID: site.id, path: parentPath)
    }

    func renameItem(site: RemoteSiteProfile, fromPath: String, toPath: String) async throws {
        let pwd = password(for: site)
        let parentDir = Self.parentRemotePath(of: fromPath)
        let displayName = URL(fileURLWithPath: toPath).lastPathComponent
        appendLog(host: site.host, kind: .command, message: "RNFR \(fromPath) -> RNTO \(toPath)")

        try await performTrackedOperation(site: site, direction: .rename, remotePath: toPath, fileName: displayName) {
            if site.remoteProtocol == .sftp {
                try await runSFTPBatchCommand(
                    site: site,
                    password: pwd,
                    command: "rename \"\(Self.escapeSFTPPath(fromPath))\" \"\(Self.escapeSFTPPath(toPath))\""
                )
            } else {
                _ = try await runCurlCommand(
                    site: site,
                    password: pwd,
                    remotePath: Self.normalizeRemotePath(parentDir, isDirectory: true),
                    customRequest: nil,
                    extraArguments: ["-Q", "RNFR \(fromPath)", "-Q", "RNTO \(toPath)"]
                )
            }
        }
        appendLog(host: site.host, kind: .response, message: "Renamed to \(toPath)")
        invalidateDirectoryCache(siteID: site.id, path: parentDir)
        invalidateDirectoryCache(siteID: site.id, path: Self.parentRemotePath(of: toPath))
    }

    func deleteItem(site: RemoteSiteProfile, item: RemoteFileItem) async throws {
        let pwd = password(for: site)
        let cmd = item.isDirectory ? "RMD" : "DELE"
        appendLog(host: site.host, kind: .command, message: "\(cmd) \(item.fullPath)")

        try await performTrackedOperation(site: site, direction: .delete, remotePath: item.fullPath, fileName: item.name) {
            try await deleteItemRecursively(site: site, item: item, password: pwd)
        }
        appendLog(host: site.host, kind: .response, message: "Deleted \(item.fullPath)")
        invalidateDirectoryCache(siteID: site.id, path: item.isDirectory ? nil : Self.parentRemotePath(of: item.fullPath))
    }

    private func deleteItemRecursively(site: RemoteSiteProfile, item: RemoteFileItem, password pwd: String) async throws {
        if item.isDirectory {
            let children = try await listDirectory(site: site, path: item.fullPath, showHidden: true)
            for child in children {
                try await deleteItemRecursively(site: site, item: child, password: pwd)
            }
        }

        if site.remoteProtocol == .sftp {
            let sftpCmd = item.isDirectory ? "rmdir" : "rm"
            try await runSFTPBatchCommand(
                site: site,
                password: pwd,
                command: "\(sftpCmd) \"\(Self.escapeSFTPPath(item.fullPath))\""
            )
        } else {
            let parentDir = Self.parentRemotePath(of: item.fullPath)
            let cmd = item.isDirectory ? "RMD" : "DELE"
            _ = try await runCurlCommand(
                site: site,
                password: pwd,
                remotePath: Self.normalizeRemotePath(parentDir, isDirectory: true),
                customRequest: nil,
                extraArguments: ["-Q", "\(cmd) \(item.fullPath)"]
            )
        }
    }

    func changePermissions(site: RemoteSiteProfile, remotePath: String, octalMode: String) async throws {
        let pwd = password(for: site)
        let parentDir = Self.parentRemotePath(of: remotePath)
        let cleanMode = octalMode.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = URL(fileURLWithPath: remotePath).lastPathComponent
        appendLog(host: site.host, kind: .command, message: "SITE CHMOD \(cleanMode) \(remotePath)")

        try await performTrackedOperation(site: site, direction: .chmod, remotePath: remotePath, fileName: "\(displayName) (\(cleanMode))") {
            if site.remoteProtocol == .sftp {
                try await runSFTPBatchCommand(
                    site: site,
                    password: pwd,
                    command: "chmod \(cleanMode) \"\(Self.escapeSFTPPath(remotePath))\""
                )
            } else {
                _ = try await runCurlCommand(
                    site: site,
                    password: pwd,
                    remotePath: Self.normalizeRemotePath(parentDir, isDirectory: true),
                    customRequest: nil,
                    extraArguments: ["-Q", "SITE CHMOD \(cleanMode) \(remotePath)"]
                )
            }
        }
        appendLog(host: site.host, kind: .response, message: "Permissions updated to \(cleanMode) for \(remotePath)")
        invalidateDirectoryCache(siteID: site.id, path: parentDir)
    }

    // MARK: - Upload & Download Queue Operations

    func enqueueDownload(
        site: RemoteSiteProfile,
        remoteItem: RemoteFileItem,
        localDestinationFolder: URL,
        onCompletion: (@MainActor () -> Void)? = nil
    ) {
        enqueueDownloads(
            site: site,
            remoteItems: [remoteItem],
            localDestinationFolder: localDestinationFolder,
            onCompletion: onCompletion
        )
    }

    func enqueueDownloads(
        site: RemoteSiteProfile,
        remoteItems: [RemoteFileItem],
        localDestinationFolder: URL,
        onCompletion: (@MainActor () -> Void)? = nil
    ) {
        guard !remoteItems.isEmpty else { return }

        let batchID = UUID()
        let task = Task {
            defer { self.activeBatchTasks.removeValue(forKey: batchID) }
            var queueDefaultAction: RemoteTransferConflictAction? = nil
            var didCancel = false
            var pendingTasks: [PendingDownloadTask] = []

            for remoteItem in remoteItems {
                if didCancel || Task.isCancelled { break }
                await collectDownloadTasks(
                    site: site,
                    remoteItem: remoteItem,
                    localDestinationFolder: localDestinationFolder,
                    queueDefaultAction: &queueDefaultAction,
                    didCancel: &didCancel,
                    pendingTasks: &pendingTasks
                )
            }

            guard !pendingTasks.isEmpty, !Task.isCancelled else { return }

            let downloadedAny = await runConcurrentTransfers(pendingTasks) { task in
                await self.performSingleFileDownload(task)
            }

            if downloadedAny {
                onCompletion?()
            }
        }
        activeBatchTasks[batchID] = task
    }

    private func collectDownloadTasks(
        site: RemoteSiteProfile,
        remoteItem: RemoteFileItem,
        localDestinationFolder: URL,
        queueDefaultAction: inout RemoteTransferConflictAction?,
        didCancel: inout Bool,
        pendingTasks: inout [PendingDownloadTask]
    ) async {
        var targetFileName = remoteItem.name
        var destinationURL = localDestinationFolder.appendingPathComponent(targetFileName)

        if remoteItem.isDirectory {
            do {
                try FileManager.default.createDirectory(at: destinationURL, withIntermediateDirectories: true)
                let children = try await listDirectory(site: site, path: remoteItem.fullPath, showHidden: true)
                for child in children {
                    if didCancel { break }
                    await collectDownloadTasks(
                        site: site,
                        remoteItem: child,
                        localDestinationFolder: destinationURL,
                        queueDefaultAction: &queueDefaultAction,
                        didCancel: &didCancel,
                        pendingTasks: &pendingTasks
                    )
                }
            } catch {
                appendLog(host: site.host, kind: .error, message: "Download failed (\(remoteItem.name)): \(error.localizedDescription)")
            }
            return
        }

        if FileManager.default.fileExists(atPath: destinationURL.path) {
            let localValues = try? destinationURL.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let targetSize = localValues?.fileSize.map(Int64.init) ?? 0
            let targetDate = localValues?.contentModificationDate

            let chosenAction: RemoteTransferConflictAction
            var renamedName: String? = nil

            if let presetAction = queueDefaultAction ?? sessionDownloadConflictAction {
                chosenAction = presetAction
            } else {
                let sourceExt = (remoteItem.fullPath as NSString).pathExtension
                let resolution = await promptTransferConflict(
                    direction: .download,
                    sourcePath: remoteItem.fullPath,
                    sourceFileName: remoteItem.name,
                    sourceIcon: NSWorkspace.shared.icon(forFileType: sourceExt),
                    sourceSize: max(remoteItem.size, 0),
                    sourceModifiedDate: remoteItem.modificationDate,
                    targetPath: destinationURL.path,
                    targetIcon: NSWorkspace.shared.icon(forFile: destinationURL.path),
                    targetSize: targetSize,
                    targetModifiedDate: targetDate
                )

                guard let action = resolution.action else {
                    didCancel = true
                    appendLog(host: site.host, kind: .status, message: "Download cancelled at \(targetFileName)")
                    return
                }

                chosenAction = action
                renamedName = resolution.renamedFileName

                if resolution.alwaysUseThisAction, chosenAction != .rename {
                    if resolution.applyToCurrentQueueOnly {
                        queueDefaultAction = action
                    } else if resolution.applyOnlyToDirection {
                        sessionDownloadConflictAction = action
                    } else {
                        sessionDownloadConflictAction = action
                        sessionUploadConflictAction = action
                    }
                }
            }

            switch chosenAction {
            case .skip:
                appendLog(host: site.host, kind: .status, message: "Skipped existing file: \(targetFileName)")
                return
            case .overwrite:
                break
            case .overwriteIfSourceNewer, .overwriteIfDifferentSize, .overwriteIfDifferentSizeOrSourceNewer:
                if !Self.shouldOverwrite(
                    action: chosenAction,
                    sourceSize: max(remoteItem.size, 0),
                    sourceDate: remoteItem.modificationDate,
                    targetSize: targetSize,
                    targetDate: targetDate
                ) {
                    appendLog(host: site.host, kind: .status, message: "Skipped (\(chosenAction.rawValue)): \(targetFileName)")
                    return
                }
            case .rename:
                let candidate = (renamedName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let fallback = Self.uniqueLocalFileName(for: targetFileName, in: localDestinationFolder)
                targetFileName = candidate.isEmpty ? fallback : candidate
                destinationURL = localDestinationFolder.appendingPathComponent(targetFileName)
            }
        }

        pendingTasks.append(
            PendingDownloadTask(
                site: site,
                remotePath: remoteItem.fullPath,
                destinationURL: destinationURL,
                fileName: targetFileName,
                totalBytes: max(remoteItem.size, 0)
            )
        )
    }

    private func performSingleFileDownload(_ task: PendingDownloadTask) async -> Bool {
        if Task.isCancelled { return false }
        let queueItem = TransferQueueItem(
            site: task.site,
            direction: .download,
            localURL: task.destinationURL,
            remotePath: task.remotePath,
            fileName: task.fileName,
            totalBytes: task.totalBytes,
            status: .inProgress
        )
        let itemID = queueItem.id
        transferQueue.insert(queueItem, at: 0)
        isTransferQueueVisible = true

        appendLog(host: task.site.host, kind: .command, message: "RETR \(task.remotePath) -> \(task.destinationURL.path)")

        do {
            try await Self.$currentTransferID.withValue(itemID) {
                try await performDownloadFile(site: task.site, remotePath: task.remotePath, localDestinationURL: task.destinationURL)
            }
            if Task.isCancelled || cancelledTransferIDs.contains(itemID) {
                updateTransferStatus(id: itemID, status: .cancelled, progress: 0, error: nil)
                return false
            }
            updateTransferStatus(id: itemID, status: .completed, progress: 1.0, error: nil)
            appendLog(host: task.site.host, kind: .response, message: "Download complete: \(task.fileName)")
            return true
        } catch {
            if Task.isCancelled || cancelledTransferIDs.contains(itemID) {
                updateTransferStatus(id: itemID, status: .cancelled, progress: 0, error: nil)
            } else {
                updateTransferStatus(id: itemID, status: .failed, progress: 0, error: error.localizedDescription)
                appendLog(host: task.site.host, kind: .error, message: "Download failed (\(task.fileName)): \(error.localizedDescription)")
            }
            return false
        }
    }

    private func runConcurrentTransfers<T>(_ items: [T], operation: @escaping (T) async -> Bool) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            var nextIndex = 0
            var anySucceeded = false

            let initialCount = min(Self.maxConcurrentTransfers, items.count)
            while nextIndex < initialCount {
                let item = items[nextIndex]
                nextIndex += 1
                group.addTask {
                    await operation(item)
                }
            }

            while let succeeded = await group.next() {
                if succeeded {
                    anySucceeded = true
                }
                if nextIndex < items.count {
                    let item = items[nextIndex]
                    nextIndex += 1
                    group.addTask {
                        await operation(item)
                    }
                }
            }

            return anySucceeded
        }
    }

    func enqueueUpload(
        site: RemoteSiteProfile,
        localURL: URL,
        remoteDestinationDir: String,
        onCompletion: (@MainActor () -> Void)? = nil
    ) {
        enqueueUploads(
            site: site,
            localURLs: [localURL],
            remoteDestinationDir: remoteDestinationDir,
            knownRemoteItems: nil,
            onCompletion: onCompletion
        )
    }

    func enqueueUploads(
        site: RemoteSiteProfile,
        localURLs: [URL],
        remoteDestinationDir: String,
        knownRemoteItems: [RemoteFileItem]? = nil,
        onCompletion: (@MainActor () -> Void)? = nil
    ) {
        guard !localURLs.isEmpty else { return }

        let batchID = UUID()
        let task = Task {
            defer { self.activeBatchTasks.removeValue(forKey: batchID) }
            var directoryCache: [String: [RemoteFileItem]] = [:]
            let normalizedRootDir = Self.normalizeRemotePath(remoteDestinationDir, isDirectory: true)
            if let knownRemoteItems {
                directoryCache[normalizedRootDir] = knownRemoteItems
            }

            var queueDefaultAction: RemoteTransferConflictAction? = nil
            var didCancel = false
            var createdAnyFolder = false
            var pendingTasks: [PendingUploadTask] = []

            for localURL in localURLs {
                if didCancel || Task.isCancelled { break }
                let folderCreated = await collectUploadTasks(
                    site: site,
                    localURL: localURL,
                    remoteDestinationDir: normalizedRootDir,
                    directoryCache: &directoryCache,
                    queueDefaultAction: &queueDefaultAction,
                    didCancel: &didCancel,
                    pendingTasks: &pendingTasks
                )
                if folderCreated {
                    createdAnyFolder = true
                }
            }

            if Task.isCancelled {
                if createdAnyFolder { onCompletion?() }
                return
            }

            let uploadedAny = await runConcurrentTransfers(pendingTasks) { task in
                await self.performSingleFileUpload(
                    site: task.site,
                    localURL: task.localURL,
                    remoteFilePath: task.remoteFilePath,
                    fileName: task.fileName,
                    fileSize: task.fileSize
                )
            }

            if uploadedAny || createdAnyFolder {
                onCompletion?()
            }
        }
        activeBatchTasks[batchID] = task
    }

    private func collectUploadTasks(
        site: RemoteSiteProfile,
        localURL: URL,
        remoteDestinationDir: String,
        directoryCache: inout [String: [RemoteFileItem]],
        queueDefaultAction: inout RemoteTransferConflictAction?,
        didCancel: inout Bool,
        pendingTasks: inout [PendingUploadTask]
    ) async -> Bool {
        let resourceValues = try? localURL.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey])
        let isDir = resourceValues?.isDirectory ?? false
        let fileSize = resourceValues?.fileSize.map(Int64.init) ?? 0
        let sourceModifiedDate = resourceValues?.contentModificationDate

        let didAccess = localURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                localURL.stopAccessingSecurityScopedResource()
            }
        }

        let normalizedDir = Self.normalizeRemotePath(remoteDestinationDir, isDirectory: true)
        if directoryCache[normalizedDir] == nil {
            directoryCache[normalizedDir] = (try? await listDirectory(site: site, path: normalizedDir, showHidden: true)) ?? []
        }

        if isDir {
            let folderName = localURL.lastPathComponent
            let remoteDirPath = Self.joinRemotePath(normalizedDir, child: folderName)
            let alreadyExists = directoryCache[normalizedDir]?.contains(where: { $0.isDirectory && $0.name == folderName }) ?? false
            var createdAny = false

            if !alreadyExists {
                do {
                    try await createDirectory(site: site, parentPath: normalizedDir, folderName: folderName)
                    directoryCache[Self.normalizeRemotePath(remoteDirPath, isDirectory: true)] = []
                    createdAny = true
                } catch {
                    appendLog(host: site.host, kind: .error, message: "Create folder failed (\(folderName)): \(error.localizedDescription)")
                    return false
                }
            }

            let children = (try? FileManager.default.contentsOfDirectory(at: localURL, includingPropertiesForKeys: nil)) ?? []
            for child in children {
                if didCancel { break }
                let childCreated = await collectUploadTasks(
                    site: site,
                    localURL: child,
                    remoteDestinationDir: remoteDirPath,
                    directoryCache: &directoryCache,
                    queueDefaultAction: &queueDefaultAction,
                    didCancel: &didCancel,
                    pendingTasks: &pendingTasks
                )
                if childCreated {
                    createdAny = true
                }
            }
            return createdAny
        }

        var targetFileName = localURL.lastPathComponent
        var remoteTarget = Self.joinRemotePath(normalizedDir, child: targetFileName)

        if let existing = directoryCache[normalizedDir]?.first(where: { !$0.isDirectory && $0.name == targetFileName }) {
            let chosenAction: RemoteTransferConflictAction
            var renamedName: String? = nil

            if let presetAction = queueDefaultAction ?? sessionUploadConflictAction {
                chosenAction = presetAction
            } else {
                let targetExt = (remoteTarget as NSString).pathExtension
                let resolution = await promptTransferConflict(
                    direction: .upload,
                    sourcePath: localURL.path,
                    sourceFileName: localURL.lastPathComponent,
                    sourceIcon: NSWorkspace.shared.icon(forFile: localURL.path),
                    sourceSize: fileSize,
                    sourceModifiedDate: sourceModifiedDate,
                    targetPath: remoteTarget,
                    targetIcon: NSWorkspace.shared.icon(forFileType: targetExt),
                    targetSize: existing.size,
                    targetModifiedDate: existing.modificationDate
                )

                guard let action = resolution.action else {
                    didCancel = true
                    appendLog(host: site.host, kind: .status, message: "Upload cancelled at \(targetFileName)")
                    return false
                }

                chosenAction = action
                renamedName = resolution.renamedFileName

                if resolution.alwaysUseThisAction, chosenAction != .rename {
                    if resolution.applyToCurrentQueueOnly {
                        queueDefaultAction = action
                    } else if resolution.applyOnlyToDirection {
                        sessionUploadConflictAction = action
                    } else {
                        sessionUploadConflictAction = action
                        sessionDownloadConflictAction = action
                    }
                }
            }

            switch chosenAction {
            case .skip:
                appendLog(host: site.host, kind: .status, message: "Skipped existing file: \(targetFileName)")
                return false
            case .overwrite:
                break
            case .overwriteIfSourceNewer, .overwriteIfDifferentSize, .overwriteIfDifferentSizeOrSourceNewer:
                if !Self.shouldOverwrite(
                    action: chosenAction,
                    sourceSize: fileSize,
                    sourceDate: sourceModifiedDate,
                    targetSize: existing.size,
                    targetDate: existing.modificationDate
                ) {
                    appendLog(host: site.host, kind: .status, message: "Skipped (\(chosenAction.rawValue)): \(targetFileName)")
                    return false
                }
            case .rename:
                let candidate = (renamedName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let fallback = Self.uniqueRemoteFileName(for: targetFileName, existingItems: directoryCache[normalizedDir] ?? [])
                targetFileName = candidate.isEmpty ? fallback : candidate
                remoteTarget = Self.joinRemotePath(normalizedDir, child: targetFileName)
            }
        }

        pendingTasks.append(
            PendingUploadTask(
                site: site,
                localURL: localURL,
                remoteFilePath: remoteTarget,
                fileName: targetFileName,
                fileSize: fileSize
            )
        )
        return false
    }

    private func performSingleFileUpload(
        site: RemoteSiteProfile,
        localURL: URL,
        remoteFilePath: String,
        fileName: String,
        fileSize: Int64
    ) async -> Bool {
        if Task.isCancelled { return false }
        let didAccess = localURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                localURL.stopAccessingSecurityScopedResource()
            }
        }

        let queueItem = TransferQueueItem(
            site: site,
            direction: .upload,
            localURL: localURL,
            remotePath: remoteFilePath,
            fileName: fileName,
            totalBytes: fileSize,
            status: .inProgress
        )
        let itemID = queueItem.id
        transferQueue.insert(queueItem, at: 0)
        isTransferQueueVisible = true

        appendLog(host: site.host, kind: .command, message: "STOR \(fileName) -> \(remoteFilePath)")

        do {
            try await Self.$currentTransferID.withValue(itemID) {
                try await performUploadFile(site: site, localURL: localURL, remoteFilePath: remoteFilePath)
            }
            if Task.isCancelled || cancelledTransferIDs.contains(itemID) {
                updateTransferStatus(id: itemID, status: .cancelled, progress: 0, error: nil)
                return false
            }
            updateTransferStatus(id: itemID, status: .completed, progress: 1.0, error: nil)
            appendLog(host: site.host, kind: .response, message: "Upload complete: \(fileName)")
            invalidateDirectoryCache(siteID: site.id, path: Self.parentRemotePath(of: remoteFilePath))
            return true
        } catch {
            if Task.isCancelled || cancelledTransferIDs.contains(itemID) {
                updateTransferStatus(id: itemID, status: .cancelled, progress: 0, error: nil)
            } else {
                updateTransferStatus(id: itemID, status: .failed, progress: 0, error: error.localizedDescription)
                appendLog(host: site.host, kind: .error, message: "Upload failed (\(fileName)): \(error.localizedDescription)")
            }
            return false
        }
    }

    private func promptTransferConflict(
        direction: TransferDirection,
        sourcePath: String,
        sourceFileName: String,
        sourceIcon: NSImage,
        sourceSize: Int64,
        sourceModifiedDate: Date?,
        targetPath: String,
        targetIcon: NSImage,
        targetSize: Int64,
        targetModifiedDate: Date?
    ) async -> RemoteTransferConflictResolution {
        while pendingTransferConflict != nil {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return await withCheckedContinuation { continuation in
            let prompt = RemoteTransferConflictPrompt(
                direction: direction,
                sourcePath: sourcePath,
                sourceFileName: sourceFileName,
                sourceIcon: sourceIcon,
                sourceSize: sourceSize,
                sourceModifiedDate: sourceModifiedDate,
                targetPath: targetPath,
                targetIcon: targetIcon,
                targetSize: targetSize,
                targetModifiedDate: targetModifiedDate,
                continuation: continuation
            )
            pendingTransferConflict = prompt
        }
    }

    private static func shouldOverwrite(
        action: RemoteTransferConflictAction,
        sourceSize: Int64,
        sourceDate: Date?,
        targetSize: Int64,
        targetDate: Date?
    ) -> Bool {
        let isSourceNewer: Bool = {
            guard let sourceDate else { return false }
            guard let targetDate else { return true }
            return sourceDate.timeIntervalSince(targetDate) > 1.0
        }()

        switch action {
        case .overwrite:
            return true
        case .overwriteIfSourceNewer:
            return isSourceNewer
        case .overwriteIfDifferentSize:
            return sourceSize != targetSize
        case .overwriteIfDifferentSizeOrSourceNewer:
            return sourceSize != targetSize || isSourceNewer
        case .rename, .skip:
            return false
        }
    }

    private static func uniqueLocalFileName(for fileName: String, in directory: URL) -> String {
        let nsName = fileName as NSString
        let ext = nsName.pathExtension
        let stem = ext.isEmpty ? fileName : nsName.deletingPathExtension
        var counter = 1
        while true {
            let candidate = ext.isEmpty ? "\(stem) (\(counter))" : "\(stem) (\(counter)).\(ext)"
            if !FileManager.default.fileExists(atPath: directory.appendingPathComponent(candidate).path) {
                return candidate
            }
            counter += 1
        }
    }

    private static func uniqueRemoteFileName(for fileName: String, existingItems: [RemoteFileItem]) -> String {
        let existingNames = Set(existingItems.map(\.name))
        if !existingNames.contains(fileName) {
            return fileName
        }
        let nsName = fileName as NSString
        let ext = nsName.pathExtension
        let stem = ext.isEmpty ? fileName : nsName.deletingPathExtension
        var counter = 1
        while true {
            let candidate = ext.isEmpty ? "\(stem) (\(counter))" : "\(stem) (\(counter)).\(ext)"
            if !existingNames.contains(candidate) {
                return candidate
            }
            counter += 1
        }
    }

    private func updateTransferStatus(id: UUID, status: TransferStatus, progress: Double, error: String?) {
        guard let index = transferQueue.firstIndex(where: { $0.id == id }) else { return }
        transferQueue[index].status = status
        transferQueue[index].progress = progress
        if status == .completed {
            transferQueue[index].transferredBytes = transferQueue[index].totalBytes
        }
        transferQueue[index].errorMessage = error
    }

    private func performDownloadFile(site: RemoteSiteProfile, remotePath: String, localDestinationURL: URL) async throws {
        let pwd = password(for: site)
        if site.remoteProtocol == .sftp {
            try await runSFTPBatchCommand(
                site: site,
                password: pwd,
                command: "get \"\(Self.escapeSFTPPath(remotePath))\" \"\(Self.escapeSFTPPath(localDestinationURL.path))\""
            )
        } else {
            _ = try await runCurlCommand(
                site: site,
                password: pwd,
                remotePath: Self.normalizeRemotePath(remotePath, isDirectory: false),
                customRequest: nil,
                extraArguments: ["-o", localDestinationURL.path]
            )
        }
    }

    private func performUploadFile(site: RemoteSiteProfile, localURL: URL, remoteFilePath: String) async throws {
        let pwd = password(for: site)
        if site.remoteProtocol == .sftp {
            try await runSFTPBatchCommand(
                site: site,
                password: pwd,
                command: "put \"\(Self.escapeSFTPPath(localURL.path))\" \"\(Self.escapeSFTPPath(remoteFilePath))\""
            )
        } else {
            _ = try await runCurlCommand(
                site: site,
                password: pwd,
                remotePath: Self.normalizeRemotePath(remoteFilePath, isDirectory: false),
                customRequest: nil,
                extraArguments: ["--ftp-create-dirs", "-T", localURL.path]
            )
        }
    }

    // MARK: - Core SecureTransport / curl Engine (Resolves FileZilla GnuTLS -302 bug)

    private func runCurlCommand(
        site: RemoteSiteProfile,
        password: String,
        remotePath: String,
        customRequest: String?,
        extraArguments: [String],
        forceTLS12: Bool = false,
        connectionRetryCount: Int = 0
    ) async throws -> String {
        let urlString = Self.buildCurlURL(site: site, remotePath: remotePath)
        var args: [String] = [
            "-sS",
            "-v",
            "--connect-timeout", "15",
            "--max-time", "120"
        ]

        // Passive vs Active mode
        if site.passiveMode {
            args.append("--ftp-pasv")
        } else {
            args += ["--ftp-port", "-"]
        }

        // TLS / Encryption handling via macOS SecureTransport
        let isFTPS = site.remoteProtocol == .ftpsExplicit || site.remoteProtocol == .ftpsImplicit
        let shouldForceTLS12 = isFTPS && (forceTLS12 || tls12FallbackSiteIDs.contains(site.id))
        switch site.remoteProtocol {
        case .ftpsExplicit:
            args.append("--ssl-reqd")
            if shouldForceTLS12 {
                args += ["--tlsv1.2", "--tls-max", "1.2"]
            }
            if site.allowInsecureCertificates {
                args.append("-k")
            }
        case .ftpsImplicit:
            args.append("--ssl-reqd")
            if shouldForceTLS12 {
                args += ["--tlsv1.2", "--tls-max", "1.2"]
            }
            if site.allowInsecureCertificates {
                args.append("-k")
            }
        case .ftpPlain:
            break
        case .sftp:
            if site.allowInsecureCertificates {
                args.append("-k")
            }
        }

        let user = site.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "anonymous" : site.username
        let escapedUser = user.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let escapedPass = password.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let curlConfigData = Data("user = \"\(escapedUser):\(escapedPass)\"\n".utf8)
        args += ["-K", "-"]

        if let customRequest, !customRequest.isEmpty {
            args += ["-X", customRequest]
        }

        args += extraArguments
        args.append(urlString)

        let (stdout, stderr, exitCode) = try await Self.executeProcess(
            executable: "/usr/bin/curl",
            arguments: args,
            standardInputData: curlConfigData
        )

        parseAndRecordVerboseCurlLogs(host: site.host, stderr: stderr)

        if exitCode != 0 {
            let isDataChannelTLSError = isFTPS && !shouldForceTLS12 && (
                stderr.contains("426") ||
                stderr.contains("Data connection closed") ||
                exitCode == 18 ||
                exitCode == 56 ||
                exitCode == 35
            )
            if isDataChannelTLSError {
                tls12FallbackSiteIDs.insert(site.id)
                appendLog(
                    host: site.host,
                    kind: .tls,
                    message: "Retrying with TLS 1.2 (--tlsv1.2 --tls-max 1.2) after FTPS data channel error"
                )
                return try await runCurlCommand(
                    site: site,
                    password: password,
                    remotePath: remotePath,
                    customRequest: customRequest,
                    extraArguments: extraArguments,
                    forceTLS12: true,
                    connectionRetryCount: connectionRetryCount
                )
            }

            if connectionRetryCount == 0 && stderr.contains("421") {
                appendLog(host: site.host, kind: .status, message: "Server busy (421); retrying shortly...")
                try? await Task.sleep(nanoseconds: 800_000_000)
                return try await runCurlCommand(
                    site: site,
                    password: password,
                    remotePath: remotePath,
                    customRequest: customRequest,
                    extraArguments: extraArguments,
                    forceTLS12: forceTLS12,
                    connectionRetryCount: 1
                )
            }

            let cleanErr = Self.extractReadableCurlError(stderr: stderr, exitCode: exitCode)
            appendLog(host: site.host, kind: .error, message: cleanErr)
            throw NSError(
                domain: "FolderiumRemoteError",
                code: Int(exitCode),
                userInfo: [NSLocalizedDescriptionKey: cleanErr]
            )
        }

        return stdout
    }

    private func parseAndRecordVerboseCurlLogs(host: String, stderr: String) {
        for rawLine in stderr.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            // Redact password from PASS command
            if line.hasPrefix("> PASS ") {
                appendLog(host: host, kind: .command, message: "> PASS ********")
                continue
            }

            if line.hasPrefix("> ") {
                appendLog(host: host, kind: .command, message: line)
            } else if line.hasPrefix("< ") {
                appendLog(host: host, kind: .response, message: line)
            } else if line.contains("SSL") || line.contains("TLS") || line.contains("cipher") || line.contains("certificate") {
                appendLog(host: host, kind: .tls, message: line.replacingOccurrences(of: "* ", with: ""))
            }
        }
    }

    // MARK: - SFTP (OpenSSH / sftp Engine)

    private func listSFTPDirectory(
        site: RemoteSiteProfile,
        password: String,
        remotePath: String,
        showHidden: Bool
    ) async throws -> [RemoteFileItem] {
        // First try curl sftp:// if supported, otherwise use macOS /usr/bin/sftp
        let lsFlag = showHidden ? "ls -la" : "ls -l"
        let output = try await runSFTPBatchOutput(
            site: site,
            password: password,
            command: "\(lsFlag) \"\(Self.escapeSFTPPath(remotePath))\""
        )
        let parsed = Self.parseUnixListing(output, parentPath: remotePath, showHidden: showHidden)
        appendLog(host: site.host, kind: .response, message: "SFTP directory loaded (\(parsed.count) items)")
        return parsed
    }

    private func runSFTPBatchCommand(
        site: RemoteSiteProfile,
        password: String,
        command: String
    ) async throws {
        _ = try await runSFTPBatchOutput(site: site, password: password, command: command)
    }

    private func runSFTPBatchOutput(
        site: RemoteSiteProfile,
        password: String,
        command: String
    ) async throws -> String {
        let tempDir = FileManager.default.temporaryDirectory
        let batchURL = tempDir.appendingPathComponent("folderium_sftp_\(UUID().uuidString).batch")

        defer {
            try? FileManager.default.removeItem(at: batchURL)
        }

        try (command + "\n").write(to: batchURL, atomically: true, encoding: .utf8)

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? tempDir
        let folderiumDir = appSupport.appendingPathComponent("Folderium", isDirectory: true)
        try? FileManager.default.createDirectory(at: folderiumDir, withIntermediateDirectories: true)
        let knownHostsURL = folderiumDir.appendingPathComponent("known_hosts")

        var args: [String] = [
            "-P", "\(site.port)",
            "-o", "ConnectTimeout=15",
            "-o", "BatchMode=no",
            "-o", "StrictHostKeyChecking=accept-new",
            "-o", "UserKnownHostsFile=\"\(knownHostsURL.path)\"",
            "-b", batchURL.path
        ]

        let expandedKey = (site.sshKeyPath as NSString).expandingTildeInPath
        if !site.sshKeyPath.isEmpty && FileManager.default.fileExists(atPath: expandedKey) {
            args += ["-i", expandedKey]
        }

        let user = site.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? NSUserName() : site.username
        args.append("\(user)@\(site.host)")

        let askPassExecutable = Bundle.main.executablePath ?? "/usr/bin/true"
        let env: [String: String] = [
            "SSH_ASKPASS": askPassExecutable,
            "SSH_ASKPASS_REQUIRE": "force",
            "DISPLAY": "folderium:0",
            "FOLDERIUM_ASKPASS_MODE": "1",
            "FOLDERIUM_SFTP_PASSWORD": password
        ]

        appendLog(host: site.host, kind: .command, message: "sftp> \(command)")

        let (stdout, stderr, exitCode) = try await Self.executeProcess(
            executable: "/usr/bin/sftp",
            arguments: args,
            additionalEnvironment: env
        )

        if exitCode != 0 {
            let errText = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            let msg = errText.isEmpty ? "SFTP command failed with code \(exitCode)" : errText
            appendLog(host: site.host, kind: .error, message: msg)
            throw NSError(domain: "FolderiumSFTPError", code: Int(exitCode), userInfo: [NSLocalizedDescriptionKey: msg])
        }

        return stdout
    }

    // MARK: - Process Runner

    nonisolated private static func executeProcess(
        executable: String,
        arguments: [String],
        additionalEnvironment: [String: String] = [:],
        standardInputData: Data? = nil
    ) async throws -> (stdout: String, stderr: String, exitCode: Int32) {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: executable)
                    process.arguments = arguments

                    if !additionalEnvironment.isEmpty {
                        var env = ProcessInfo.processInfo.environment
                        for (k, v) in additionalEnvironment {
                            env[k] = v
                        }
                        process.environment = env
                    }

                    let outPipe = Pipe()
                    let errPipe = Pipe()
                    var inPipe: Pipe? = nil
                    if standardInputData != nil {
                        let pipe = Pipe()
                        process.standardInput = pipe
                        inPipe = pipe
                    } else {
                        process.standardInput = FileHandle.nullDevice
                    }
                    process.standardOutput = outPipe
                    process.standardError = errPipe

                    let transferID = Self.currentTransferID
                    try process.run()
                    ProcessRegistry.register(process, for: transferID)
                    defer { ProcessRegistry.unregister(for: transferID) }

                    if let standardInputData, let inPipe {
                        inPipe.fileHandleForWriting.write(standardInputData)
                        try? inPipe.fileHandleForWriting.close()
                    }

                    var outData = Data()
                    var errData = Data()
                    let readGroup = DispatchGroup()

                    readGroup.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                        readGroup.leave()
                    }

                    readGroup.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                        readGroup.leave()
                    }

                    readGroup.wait()
                    process.waitUntilExit()

                    let stdout = String(data: outData, encoding: .utf8) ?? String(decoding: outData, as: UTF8.self)
                    let stderr = String(data: errData, encoding: .utf8) ?? String(decoding: errData, as: UTF8.self)

                    continuation.resume(returning: (stdout, stderr, process.terminationStatus))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - Output Parsers (MLSD & Unix LIST)

    nonisolated static func parseMLSDListing(_ output: String, parentPath: String, showHidden: Bool) -> [RemoteFileItem] {
        var items: [RemoteFileItem] = []
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.timeZone = TimeZone(secondsFromGMT: 0)
        dateFormatter.dateFormat = "yyyyMMddHHmmss"

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            guard let spaceIndex = line.firstIndex(of: " ") else { continue }

            let factsPart = String(line[..<spaceIndex])
            let namePart = String(line[line.index(after: spaceIndex)...]).trimmingCharacters(in: .whitespaces)

            guard namePart != "." && namePart != ".." && !namePart.isEmpty else { continue }
            if !showHidden && namePart.hasPrefix(".") { continue }

            var facts: [String: String] = [:]
            for token in factsPart.split(separator: ";") {
                let pair = token.split(separator: "=", maxSplits: 1).map(String.init)
                if pair.count == 2 {
                    facts[pair[0].lowercased()] = pair[1]
                }
            }

            // Must have at least type or size fact to be valid MLSD
            guard facts["type"] != nil || facts["size"] != nil || facts["modify"] != nil else {
                continue
            }

            let typeVal = (facts["type"] ?? "").lowercased()
            if typeVal == "cdir" || typeVal == "pdir" { continue }

            let isDir = typeVal == "dir"
            let isSymlink = typeVal.contains("os.unix=symlink") || typeVal == "symlink"
            let size = Int64(facts["size"] ?? facts["sizd"] ?? "0") ?? 0

            var modDate: Date? = nil
            if let modifyRaw = facts["modify"] {
                let prefix14 = String(modifyRaw.prefix(14))
                modDate = dateFormatter.date(from: prefix14)
            }

            let unixMode = facts["unix.mode"] ?? (isDir ? "0755" : "0644")
            let permissions = Self.symbolicPermissions(fromOctal: unixMode, isDirectory: isDir)
            let owner = facts["unix.owner"] ?? facts["unix.uid"] ?? ""
            let group = facts["unix.group"] ?? facts["unix.gid"] ?? ""

            let fullPath = joinRemotePath(parentPath, child: namePart)

            items.append(
                RemoteFileItem(
                    name: namePart,
                    fullPath: fullPath,
                    isDirectory: isDir,
                    isSymbolicLink: isSymlink,
                    size: size,
                    modificationDate: modDate,
                    permissions: permissions,
                    owner: owner,
                    group: group
                )
            )
        }

        return sortRemoteItems(items)
    }

    nonisolated static func parseUnixListing(_ output: String, parentPath: String, showHidden: Bool) -> [RemoteFileItem] {
        var items: [RemoteFileItem] = []

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if line.lowercased().hasPrefix("total ") || line.hasPrefix("sftp>") { continue }

            // Standard Unix ls -l line starts with permissions like drwxr-xr-x or -rw-r--r--
            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard tokens.count >= 9 else { continue }

            let perm = tokens[0]
            guard let firstChar = perm.first, "dl-cbps".contains(firstChar), perm.count >= 10 else {
                continue
            }

            let isDir = firstChar == "d"
            let isSymlink = firstChar == "l"
            let owner = tokens[2]
            let group = tokens[3]
            let size = Int64(tokens[4]) ?? 0

            let dateTokens = Array(tokens[5...7]).joined(separator: " ")
            let modDate = parseUnixDate(dateTokens)

            // Reconstruct filename preserving spaces after the 8th token
            guard let namePart = extractUnixFileName(from: line) else { continue }
            let cleanName: String
            if isSymlink, let arrowRange = namePart.range(of: " -> ") {
                cleanName = String(namePart[..<arrowRange.lowerBound])
            } else {
                cleanName = namePart
            }

            let baseName = (cleanName as NSString).lastPathComponent
            guard baseName != "." && baseName != ".." && !baseName.isEmpty else { continue }
            if !showHidden && baseName.hasPrefix(".") { continue }

            let fullPath = joinRemotePath(parentPath, child: baseName)
            items.append(
                RemoteFileItem(
                    name: baseName,
                    fullPath: fullPath,
                    isDirectory: isDir || isSymlink,
                    isSymbolicLink: isSymlink,
                    size: size,
                    modificationDate: modDate,
                    permissions: String(perm.prefix(10)),
                    owner: owner,
                    group: group
                )
            )
        }

        return sortRemoteItems(items)
    }

    nonisolated private static func extractUnixFileName(from line: String) -> String? {
        // Skip first 8 whitespace-separated columns
        var index = line.startIndex
        for _ in 0..<8 {
            while index < line.endIndex && (line[index] == " " || line[index] == "\t") {
                index = line.index(after: index)
            }
            while index < line.endIndex && line[index] != " " && line[index] != "\t" {
                index = line.index(after: index)
            }
        }
        while index < line.endIndex && (line[index] == " " || line[index] == "\t") {
            index = line.index(after: index)
        }
        guard index < line.endIndex else { return nil }
        return String(line[index...])
    }

    nonisolated private static func parseUnixDate(_ raw: String) -> Date? {
        let currentYear = Calendar.current.component(.year, from: Date())
        let f1 = DateFormatter()
        f1.locale = Locale(identifier: "en_US_POSIX")
        f1.dateFormat = "MMM d HH:mm yyyy"
        if let d = f1.date(from: "\(raw) \(currentYear)") {
            return d
        }
        let f2 = DateFormatter()
        f2.locale = Locale(identifier: "en_US_POSIX")
        f2.dateFormat = "MMM d yyyy"
        return f2.date(from: raw)
    }

    nonisolated private static func symbolicPermissions(fromOctal octal: String, isDirectory: Bool) -> String {
        let digits = octal.suffix(3)
        var result = isDirectory ? "d" : "-"
        for char in digits {
            let val = Int(String(char)) ?? 0
            result += (val & 4) != 0 ? "r" : "-"
            result += (val & 2) != 0 ? "w" : "-"
            result += (val & 1) != 0 ? "x" : "-"
        }
        while result.count < 10 {
            result += "-"
        }
        return result
    }

    nonisolated private static func sortRemoteItems(_ items: [RemoteFileItem]) -> [RemoteFileItem] {
        items.sorted { a, b in
            if a.isDirectory != b.isDirectory {
                return a.isDirectory && !b.isDirectory
            }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    // MARK: - Path & URL Helpers

    nonisolated static func normalizeRemotePath(_ path: String, isDirectory: Bool) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        var normalized = trimmed.isEmpty ? "/" : trimmed
        if !normalized.hasPrefix("/") {
            normalized = "/" + normalized
        }
        if isDirectory && !normalized.hasSuffix("/") {
            normalized += "/"
        } else if !isDirectory && normalized.count > 1 && normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        return normalized
    }

    nonisolated static func joinRemotePath(_ parent: String, child: String) -> String {
        let cleanParent = normalizeRemotePath(parent, isDirectory: false)
        let cleanChild = child.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if cleanChild.isEmpty { return cleanParent }
        if cleanParent == "/" { return "/\(cleanChild)" }
        return "\(cleanParent)/\(cleanChild)"
    }

    nonisolated static func parentRemotePath(of path: String) -> String {
        let clean = normalizeRemotePath(path, isDirectory: false)
        guard clean != "/" else { return "/" }
        let parent = (clean as NSString).deletingLastPathComponent
        return parent.isEmpty ? "/" : parent
    }

    nonisolated private static func escapeSFTPPath(_ path: String) -> String {
        path.replacingOccurrences(of: "\"", with: "\\\"")
    }

    nonisolated private static func buildCurlURL(site: RemoteSiteProfile, remotePath: String) -> String {
        let allowed = CharacterSet.urlPathAllowed
        let encodedPath = remotePath
            .split(separator: "/", omittingEmptySubsequences: false)
            .map { $0.addingPercentEncoding(withAllowedCharacters: allowed) ?? String($0) }
            .joined(separator: "/")

        let finalPath = encodedPath.hasPrefix("/") ? encodedPath : "/" + encodedPath
        return "\(site.remoteProtocol.urlScheme)://\(site.host):\(site.port)\(finalPath)"
    }

    nonisolated private static func extractReadableCurlError(stderr: String, exitCode: Int32) -> String {
        let lines = stderr.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.hasPrefix("curl:") || $0.hasPrefix("< 5") || $0.hasPrefix("< 4") }

        if let last = lines.last {
            return last
        }
        return "Remote connection failed (code \(exitCode)). Check host, credentials, or protocol."
    }
}
