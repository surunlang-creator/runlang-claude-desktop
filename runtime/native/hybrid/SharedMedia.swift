import AppKit
import AVFoundation

enum MediaRole: String, CaseIterable {
    case intro, loop

    var title: String { self == .intro ? "开场动画" : "循环背景" }
    var defaultsKey: String { "preset." + rawValue }
}

struct SharedMedia {
    static let codexPreferences = "local.surunlang.baili-codex-glow"
    static let codexApp = URL(fileURLWithPath: "/Applications/Codex · 白璃流光.app")
    static let supportedExtensions: Set<String> = ["mp4", "mov", "m4v"]
    let root: URL

    init(root: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/BailiGlow136/Media", isDirectory: true)) {
        self.root = root
    }

    func folder(_ role: MediaRole) -> URL {
        root.appendingPathComponent(role.rawValue, isDirectory: true)
    }

    func files(_ role: MediaRole) -> [String] {
        let directory = folder(role)
        let children = (try? FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])) ?? []
        return children.filter(Self.isVideoFile).map(\.lastPathComponent).sorted {
            Self.label($0).localizedStandardCompare(Self.label($1)) == .orderedAscending
        }
    }

    func url(_ name: String?, for role: MediaRole) -> URL? {
        guard let name, !name.hasPrefix("."), name == URL(fileURLWithPath: name).lastPathComponent else { return nil }
        let path = folder(role).appendingPathComponent(name)
        return Self.isVideoFile(path) ? path : nil
    }

    static func label(_ name: String) -> String {
        guard name.count > 37, UUID(uuidString: String(name.prefix(36))) != nil,
              name.dropFirst(36).first == "-" else { return name }
        return String(name.dropFirst(37))
    }

    static func isVideoFile(_ url: URL) -> Bool {
        guard supportedExtensions.contains(url.pathExtension.lowercased()),
              let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else { return false }
        return values.isRegularFile == true && values.isSymbolicLink != true
    }

    func add(_ source: URL, as role: MediaRole) throws -> String {
        let values = try source.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard Self.isVideoFile(source), values.isRegularFile == true, let size = values.fileSize,
              size > 0, size <= 120 * 1024 * 1024 else { throw MediaError.invalid }
        let asset = AVURLAsset(url: source)
        guard asset.isPlayable, !asset.tracks(withMediaType: .video).isEmpty,
              asset.duration.seconds.isFinite, asset.duration.seconds > 0 else { throw MediaError.invalid }
        let directory = folder(role)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let stem = String(source.deletingPathExtension().lastPathComponent.prefix(45))
        let fileName = UUID().uuidString + "-" + stem + "." + source.pathExtension.lowercased()
        let staging = directory.appendingPathComponent("." + fileName)
        defer { try? FileManager.default.removeItem(at: staging) }
        try FileManager.default.copyItem(at: source, to: staging)
        try FileManager.default.moveItem(at: staging, to: directory.appendingPathComponent(fileName))
        return fileName
    }

    func codexSelection(_ role: MediaRole) -> String? {
        let app = Self.codexPreferences as CFString
        CFPreferencesAppSynchronize(app)
        return CFPreferencesCopyAppValue(role.defaultsKey as CFString, app) as? String
    }

    func selectCodex(_ name: String, for role: MediaRole) throws {
        let app = Self.codexPreferences as CFString
        CFPreferencesSetAppValue(role.defaultsKey as CFString, name as CFString, app)
        guard CFPreferencesAppSynchronize(app) else { throw MediaError.save }
    }

    enum MediaError: LocalizedError {
        case invalid, save
        var errorDescription: String? {
            switch self {
            case .invalid: return "请选择可播放的 MP4、MOV 或 M4V 视频，大小上限为 120 MB。"
            case .save: return "macOS 未能保存 Codex 的素材选择。"
            }
        }
    }
}
