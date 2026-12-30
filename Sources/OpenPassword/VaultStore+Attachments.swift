import Foundation
import CryptoKit
import UniformTypeIdentifiers

/// Encrypted file attachments.
/// Each file gets its own random 256-bit key. The key is stored in the item, so the item's
/// vault key protects it. The bytes are sealed with AES-GCM and bound to the attachment ID.
extension VaultStore {
    static let maxAttachmentBytes = 25 * 1024 * 1024

    var attachmentsDir: URL { dataDir.appendingPathComponent("files", isDirectory: true) }

    func attachmentURL(_ id: UUID) -> URL { attachmentsDir.appendingPathComponent(id.uuidString.lowercased() + ".opf") }

    private static func attachmentAAD(_ id: UUID) -> Data { Data("openpassword-file-v1|\(id.uuidString.lowercased())".utf8) }

    enum AttachmentError: LocalizedError {
        case locked, notFound, tooLarge, unreadable, corrupt
        var errorDescription: String? {
            switch self {
            case .locked: return "Unlock the vault first."
            case .notFound: return "This file is not in the vault."
            case .tooLarge: return "Files can be up to 25 MB."
            case .unreadable: return "The file could not be read."
            case .corrupt: return "The stored file is damaged."
            }
        }
    }

    @discardableResult
    func addAttachment(itemID: UUID, fileURL: URL) throws -> ItemAttachment {
        guard isUnlocked, var current = state, let index = current.items.firstIndex(where: { $0.id == itemID }) else { throw AttachmentError.locked }
        let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey])
        if let size = values?.fileSize, size > Self.maxAttachmentBytes { throw AttachmentError.tooLarge }
        guard let data = try? Data(contentsOf: fileURL) else { throw AttachmentError.unreadable }
        guard data.count <= Self.maxAttachmentBytes else { throw AttachmentError.tooLarge }
        let mime = UTType(filenameExtension: fileURL.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        return try storeAttachment(&current, index: index, name: fileURL.lastPathComponent, data: data, mime: mime)
    }

    /// Shared by the file picker, share import and sync. Writes the sealed file, then the item.
    @discardableResult
    func storeAttachment(_ current: inout AppState, index: Int, name: String, data: Data, mime: String, id: UUID = UUID()) throws -> ItemAttachment {
        let keyData = VaultCrypto.randomBytes(32)
        let sealed = try AES.GCM.seal(data, using: SymmetricKey(data: keyData), authenticating: Self.attachmentAAD(id))
        guard let combined = sealed.combined else { throw AttachmentError.corrupt }
        try FileManager.default.createDirectory(at: attachmentsDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let url = attachmentURL(id)
        try combined.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        let attachment = ItemAttachment(id: id, name: Self.safeFileName(name), size: data.count, mime: mime, fileKey: keyData.base64EncodedString(), sha256: VaultCrypto.sha256Hex(data: data))
        var item = current.items[index]
        item.attachments = (item.attachments ?? []) + [attachment]
        item.version += 1
        item.updatedAt = Date()
        item.updatedBy = "human"
        current.items[index] = item
        state = current
        addAudit(.itemUpdated, title: "Attached \(attachment.name)", detail: item.title, vaultID: item.vaultID, itemID: item.id)
        persist()
        return attachment
    }

    func attachmentData(itemID: UUID, attachmentID: UUID) throws -> (ItemAttachment, Data) {
        guard isUnlocked, let item = item(id: itemID), let attachment = item.attachments?.first(where: { $0.id == attachmentID }) else { throw AttachmentError.notFound }
        return (attachment, try Self.openAttachment(attachment, at: attachmentURL(attachmentID)))
    }

    static func openAttachment(_ attachment: ItemAttachment, at url: URL) throws -> Data {
        guard let combined = try? Data(contentsOf: url) else { throw AttachmentError.notFound }
        guard let keyData = Data(base64Encoded: attachment.fileKey),
              let box = try? AES.GCM.SealedBox(combined: combined),
              let data = try? AES.GCM.open(box, using: SymmetricKey(data: keyData), authenticating: attachmentAAD(attachment.id)),
              VaultCrypto.sha256Hex(data: data) == attachment.sha256 else { throw AttachmentError.corrupt }
        return data
    }

    func saveAttachment(itemID: UUID, attachmentID: UUID, to url: URL) throws {
        let (attachment, data) = try attachmentData(itemID: itemID, attachmentID: attachmentID)
        try data.write(to: url, options: .atomic)
        let item = item(id: itemID)
        addAudit(.export, title: "Saved \(attachment.name)", detail: item?.title ?? "", fields: ["attachment"], vaultID: item?.vaultID, itemID: itemID)
        persist()
    }

    func removeAttachment(itemID: UUID, attachmentID: UUID) {
        guard var current = state, let index = current.items.firstIndex(where: { $0.id == itemID }),
              let attachment = current.items[index].attachments?.first(where: { $0.id == attachmentID }) else { return }
        var item = current.items[index]
        item.attachments?.removeAll(where: { $0.id == attachmentID })
        if item.attachments?.isEmpty == true { item.attachments = nil }
        item.version += 1
        item.updatedAt = Date()
        current.items[index] = item
        state = current
        try? FileManager.default.removeItem(at: attachmentURL(attachmentID))
        addAudit(.itemUpdated, title: "Removed \(attachment.name)", detail: item.title, vaultID: item.vaultID, itemID: item.id)
        persist()
    }

    /// Called when items leave the vault for good (purge, empty Trash).
    func deleteAttachmentFiles(of items: [Item]) {
        for item in items {
            for attachment in item.attachments ?? [] { try? FileManager.default.removeItem(at: attachmentURL(attachment.id)) }
        }
    }

    static func safeFileName(_ name: String) -> String {
        let cleaned = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "File" : String(cleaned.prefix(180))
    }
}

extension VaultStore {
    func removePasskey(itemID: UUID, passkeyID: UUID) {
        guard var current = state, let index = current.items.firstIndex(where: { $0.id == itemID }),
              let key = current.items[index].passkeys?.first(where: { $0.id == passkeyID }) else { return }
        var item = current.items[index]
        item.passkeys?.removeAll(where: { $0.id == passkeyID })
        if item.passkeys?.isEmpty == true { item.passkeys = nil }
        item.version += 1
        item.updatedAt = Date()
        current.items[index] = item
        state = current
        addAudit(.itemUpdated, title: "Removed passkey for \(key.rpID)", detail: item.title, vaultID: item.vaultID, itemID: item.id)
        persist()
    }
}
