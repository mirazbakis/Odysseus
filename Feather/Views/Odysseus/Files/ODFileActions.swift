//
//  ODFileActions.swift
//  Odysseus
//
//  What the file manager can do with a file, and which files it leaves alone.
//

import Foundation
import Zip

struct ODFile: Identifiable, Hashable {
	enum Kind {
		case folder, app, archive, plist, text, other
	}

	let url: URL
	let isFolder: Bool
	let size: Int64
	let date: Date

	var id: URL { url }
	var name: String { url.lastPathComponent }
	private var _extension: String { url.pathExtension.lowercased() }

	var isPackage: Bool { ["ipa", "tipa"].contains(_extension) && !isFolder }

	var kind: Kind {
		if isFolder { return _extension == "app" ? .app : .folder }
		switch _extension {
		case "zip", "ipa", "tipa": return .archive
		case "plist", "entitlements", "xcprivacy", "stringsdict": return .plist
		// Inside built apps these are usually binary plists.
		case "strings": return ODFileActions.isBinaryPlist(url) ? .plist : .text
		case "txt", "md", "json", "xml", "html", "htm", "css", "js", "log", "yml", "yaml", "csv", "sh", "conf", "ini", "c", "h", "m", "swift", "py":
			return .text
		default: return .other
		}
	}

	var icon: String {
		switch kind {
		case .folder: return "folder.fill"
		case .app: return "app.fill"
		case .archive: return isPackage ? "shippingbox.fill" : "doc.zipper"
		case .plist: return "list.bullet.rectangle"
		case .text: return "doc.text"
		case .other: return ["png", "jpg", "jpeg", "heic", "gif", "webp"].contains(_extension) ? "photo" : "doc"
		}
	}
}

enum ODFileError: LocalizedError {
	case badName
	case exists(String)
	case intoItself
	case notText

	var errorDescription: String? {
		switch self {
		case .badName: return .localized("That name can't be used.")
		case .exists(let name): return .localized("“%@” already exists here.", arguments: name)
		case .intoItself: return .localized("A folder can't be moved into itself.")
		case .notText: return .localized("This file isn't text, or it's too big to edit here.")
		}
	}
}

enum ODFileActions {
	static let root = URL.documentsDirectory.standardizedFileURL
	private static let _maxTextSize = 2_000_000

	// MARK: Places
	private static func _path(_ url: URL) -> [String] {
		Array(url.standardizedFileURL.pathComponents.dropFirst(root.pathComponents.count))
	}

	/// The library keeps track of these, so renaming, moving or deleting
	/// them here would break it. Files inside an app can still be changed.
	static func isLocked(_ url: URL) -> Bool {
		let path = _path(url)
		switch path.first {
		case "Certificates": return true
		case "Signed", "Unsigned": return path.count <= 3
		case "Archives": return path.count == 1
		default: return path.isEmpty
		}
	}

	/// New files don't belong directly in the library's own folders.
	static func canAdd(to folder: URL) -> Bool {
		let path = _path(folder)
		switch path.first {
		case "Certificates": return false
		case "Signed", "Unsigned": return path.count >= 3
		default: return true
		}
	}

	static func isInSignedApp(_ url: URL) -> Bool {
		_path(url).first == "Signed"
	}

	/// The app's name for the library's folders, which are named with an ID.
	@MainActor
	static func title(of url: URL) -> String {
		let path = _path(url)
		if path.isEmpty { return .localized("File Manager") }
		if path.count == 2, ["Signed", "Unsigned"].contains(path[0]), let name = Storage.shared.app(uuid: path[1])?.name {
			return name
		}
		return url.lastPathComponent
	}

	static func list(_ folder: URL) -> [ODFile] {
		let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
		let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: .skipsHiddenFiles)) ?? []
		return urls.map { url in
			let values = try? url.resourceValues(forKeys: Set(keys))
			return ODFile(
				url: url.standardizedFileURL,
				isFolder: values?.isDirectory ?? false,
				size: Int64(values?.fileSize ?? 0),
				date: values?.contentModificationDate ?? .distantPast
			)
		}
	}

	// MARK: Names
	static func check(_ name: String, in folder: URL) throws -> URL {
		let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), name.utf8.count <= 255 else { throw ODFileError.badName }
		let url = folder.appendingPathComponent(name)
		guard !FileManager.default.fileExists(atPath: url.path) else { throw ODFileError.exists(name) }
		return url
	}

	/// "Name 2.txt" when "Name.txt" is taken.
	static func freeURL(for name: String, in folder: URL) -> URL {
		let base = (name as NSString).deletingPathExtension
		let ext = (name as NSString).pathExtension
		var url = folder.appendingPathComponent(name)
		var number = 2
		while FileManager.default.fileExists(atPath: url.path) {
			url = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)")
			number += 1
		}
		return url
	}

	// MARK: Actions
	static func rename(_ url: URL, to name: String) throws {
		let folder = url.deletingLastPathComponent()
		// Only the capitals changed: the file is in its own way.
		if name != url.lastPathComponent, name.lowercased() == url.lastPathComponent.lowercased() {
			let step = folder.appendingPathComponent(UUID().uuidString)
			try FileManager.default.moveItem(at: url, to: step)
			try FileManager.default.moveItem(at: step, to: folder.appendingPathComponent(name))
			return
		}
		try FileManager.default.moveItem(at: url, to: check(name, in: folder))
	}

	static func move(_ urls: [URL], to folder: URL) throws {
		let target = folder.standardizedFileURL.path + "/"
		for url in urls where url.deletingLastPathComponent().standardizedFileURL != folder.standardizedFileURL {
			guard !target.hasPrefix(url.standardizedFileURL.path + "/") else { throw ODFileError.intoItself }
			try FileManager.default.moveItem(at: url, to: freeURL(for: url.lastPathComponent, in: folder))
		}
	}

	static func duplicate(_ url: URL) throws {
		try FileManager.default.copyItem(at: url, to: freeURL(for: url.lastPathComponent, in: url.deletingLastPathComponent()))
	}

	static func importFiles(_ urls: [URL], to folder: URL) throws {
		for url in urls {
			try FileManager.default.copyItem(at: url, to: freeURL(for: url.lastPathComponent, in: folder))
		}
	}

	/// Unzips next to the archive, in a folder with its name.
	static func unzip(_ url: URL, to folder: URL) throws {
		let ext = url.pathExtension.lowercased()
		if ext != "zip" { Zip.addCustomFileExtension(ext) }
		let destination = freeURL(for: url.deletingPathExtension().lastPathComponent, in: folder)
		do {
			try Zip.unzipFile(url, destination: destination, overwrite: false, password: nil)
		} catch {
			try? FileManager.default.removeItem(at: destination)
			throw error
		}
	}

	static func compress(_ urls: [URL], name: String, to folder: URL) throws {
		let work = try _workFolder()
		defer { try? FileManager.default.removeItem(at: work) }
		let zip = work.appendingPathComponent("Archive.zip")
		try Zip.zipFiles(paths: urls, zipFilePath: zip, password: nil, compression: .DefaultCompression, progress: nil)
		try FileManager.default.moveItem(at: zip, to: freeURL(for: "\(name).zip", in: folder))
	}

	/// Puts an .app in a Payload folder and zips it as an .ipa.
	static func package(_ app: URL, to folder: URL) throws {
		let work = try _workFolder()
		defer { try? FileManager.default.removeItem(at: work) }
		let payload = work.appendingPathComponent("Payload")
		try FileManager.default.createDirectory(at: payload, withIntermediateDirectories: true)
		try FileManager.default.copyItem(at: app, to: payload.appendingPathComponent(app.lastPathComponent))
		let zip = work.appendingPathComponent("Archive.zip")
		try Zip.zipFiles(paths: [payload], zipFilePath: zip, password: nil, compression: .DefaultCompression, progress: nil)
		try FileManager.default.moveItem(at: zip, to: freeURL(for: "\(app.deletingPathExtension().lastPathComponent).ipa", in: folder))
	}

	private static func _workFolder() throws -> URL {
		let url = FileManager.default.temporaryDirectory.appendingPathComponent("ODFiles_\(UUID().uuidString)")
		try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
		return url
	}

	// MARK: Reading
	static func isBinaryPlist(_ url: URL) -> Bool {
		guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
		defer { try? handle.close() }
		return (try? handle.read(upToCount: 6)) == Data("bplist".utf8)
	}

	static func readText(_ url: URL) throws -> String {
		let size = (try url.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
		guard size <= _maxTextSize else { throw ODFileError.notText }
		let data = try Data(contentsOf: url)
		if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]), let text = String(data: data, encoding: .utf16) {
			return text
		}
		guard let text = String(data: data, encoding: .utf8) else { throw ODFileError.notText }
		return text
	}
}
