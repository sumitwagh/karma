import Foundation
import SwiftData
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import Supabase
#if canImport(UIKit)
import UIKit
typealias PlatformImage = UIImage
#else
import AppKit
typealias PlatformImage = NSImage
#endif

/// Pictures: vision-board images and uploaded book covers.
///
/// Each picture has an id. Its bytes are a JPEG file in this app's Application Support folder
/// (iOS data protection: unreadable while the device is locked after restart) and, once signed
/// in, in the account's private Storage bucket "media" at "<user id>/<id>.jpg" — only that user
/// can read it. Records point at the cloud path; other devices download the picture the first
/// time they show it. The web app uses the same layout.
@MainActor
@Observable
final class MediaStore {
    static let shared = MediaStore()

    /// Bumped whenever a file appears or disappears, so views showing pictures refresh.
    private(set) var version = 0
    @ObservationIgnored private let cache = NSCache<NSString, PlatformImage>()
    private var downloading: Set<String> = []
    private var failedDownloads: Set<String> = []

    private static let bucket = "media"
    private static let trashKey = "media.trash"

    @ObservationIgnored private let folder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "KarmaMedia", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        #if os(iOS)
        try? (base as NSURL).setResourceValue(URLFileProtection.completeUntilFirstUserAuthentication, forKey: .fileProtectionKey)
        #endif
        var values = URLResourceValues()
        values.isExcludedFromBackup = true      // the account keeps the copy that matters
        var u = base
        try? u.setResourceValues(values)
        return base
    }()

    func fileURL(_ id: String) -> URL { folder.appending(path: "\(id).jpg") }
    func hasLocal(_ id: String) -> Bool { FileManager.default.fileExists(atPath: fileURL(id).path) }

    // MARK: Preparing a picture

    struct Prepared: Sendable { var data: Data; var width: Int; var height: Int }

    /// Downscale and re-encode as JPEG (orientation applied; location and other metadata dropped).
    nonisolated static func prepare(_ data: Data, maxEdge: Int = 1600) -> Prepared? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.84] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return Prepared(data: out as Data, width: cg.width, height: cg.height)
    }

    // MARK: Local files

    func save(_ data: Data, id: String) {
        try? data.write(to: fileURL(id), options: [.atomic])
        cache.removeObject(forKey: id as NSString)
        version += 1
    }

    func removeLocal(_ id: String) {
        try? FileManager.default.removeItem(at: fileURL(id))
        cache.removeObject(forKey: id as NSString)
        version += 1
    }

    /// Signing out: this device keeps no pictures of the account.
    func removeAllLocal() {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        cache.removeAllObjects()
        UserDefaults.standard.removeObject(forKey: Self.trashKey)
        version += 1
    }

    func image(_ id: String) -> PlatformImage? {
        if let img = cache.object(forKey: id as NSString) { return img }
        guard let data = try? Data(contentsOf: fileURL(id)), let img = PlatformImage(data: data) else { return nil }
        cache.setObject(img, forKey: id as NSString)
        return img
    }

    // MARK: Cloud

    /// Delete a cloud file on the next sync (works offline too).
    func trashCloud(_ path: String?) {
        guard let path, !path.isEmpty else { return }
        var list = UserDefaults.standard.stringArray(forKey: Self.trashKey) ?? []
        if !list.contains(path) { list.append(path) }
        UserDefaults.standard.set(Array(list.suffix(500)), forKey: Self.trashKey)
    }

    /// Upload pictures only on this device, and delete trashed ones. Runs before each sync push.
    func uploadPending(uid: String, context: ModelContext?) async {
        guard let client = Cloud.client, let context else { return }
        let api = client.storage.from(Self.bucket)
        var changed = false
        let images = (try? context.fetch(FetchDescriptor<VisionImage>())) ?? []
        for img in images where img.cloudPath == nil && hasLocal(img.mediaID) {
            guard let data = try? Data(contentsOf: fileURL(img.mediaID)) else { continue }
            let path = "\(uid)/\(img.mediaID).jpg"
            do {
                try await api.upload(path, data: data, options: FileOptions(cacheControl: "31536000", contentType: "image/jpeg", upsert: true))
                img.cloudPath = path
                changed = true
            } catch { break }                       // offline or not allowed: try again next sync
        }
        let books = (try? context.fetch(FetchDescriptor<Book>())) ?? []
        for b in books where b.coverPath == nil {
            guard let id = b.coverID, hasLocal(id), let data = try? Data(contentsOf: fileURL(id)) else { continue }
            let path = "\(uid)/\(id).jpg"
            do {
                try await api.upload(path, data: data, options: FileOptions(cacheControl: "31536000", contentType: "image/jpeg", upsert: true))
                b.coverPath = path
                changed = true
            } catch { break }
        }
        if changed { try? context.save() }

        let trash = UserDefaults.standard.stringArray(forKey: Self.trashKey) ?? []
        let mine = trash.filter { $0.hasPrefix("\(uid)/") }
        if !mine.isEmpty, (try? await api.remove(paths: mine)) != nil {
            UserDefaults.standard.set(trash.filter { !mine.contains($0) }, forKey: Self.trashKey)
        }
    }

    /// Fetch a picture from the account the first time it's shown here.
    func ensureLocal(_ id: String, path: String?) async {
        guard !hasLocal(id), let path, !downloading.contains(id), !failedDownloads.contains(id), let client = Cloud.client else { return }
        downloading.insert(id)
        defer { downloading.remove(id) }
        do {
            let data = try await client.storage.from(Self.bucket).download(path: path)
            save(data, id: id)
        } catch {
            failedDownloads.insert(id)
        }
    }

    func isDownloading(_ id: String) -> Bool { downloading.contains(id) }
}

/// Shows a picture from MediaStore (downloading it if needed), filling its frame.
struct MediaImage: View {
    let id: String?
    let path: String?
    var placeholderIcon = "photo"
    @State private var store = MediaStore.shared

    var body: some View {
        let _ = store.version
        ZStack {
            if let id, let img = store.image(id) {
                #if canImport(UIKit)
                Image(uiImage: img).resizable().scaledToFill()
                #else
                Image(nsImage: img).resizable().scaledToFill()
                #endif
            } else {
                Rectangle().fill(Palette.fill)
                if let id, store.isDownloading(id) {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: path == nil && id != nil ? "icloud.and.arrow.up" : placeholderIcon)
                        .font(.system(size: 18, weight: .medium)).foregroundStyle(Palette.inkTertiary)
                }
            }
        }
        .clipped()
        .task(id: "\(id ?? "")|\(path ?? "")") {
            if let id { await store.ensureLocal(id, path: path) }
        }
    }
}
