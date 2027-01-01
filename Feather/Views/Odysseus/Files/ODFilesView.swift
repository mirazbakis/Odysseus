//
//  ODFilesView.swift
//  Odysseus
//
//  The file manager: everything in Odysseus's own folder, including the
//  insides of the apps in your library.
//

import SwiftUI
import QuickLook
import NimbleViews
import UniformTypeIdentifiers

struct ODFilesView: View {
	enum Sort: Int, CaseIterable {
		case name, date, size

		var title: String {
			switch self {
			case .name: return .localized("Name")
			case .date: return .localized("Date")
			case .size: return .localized("Size")
			}
		}
	}

	private enum Editor: Identifiable {
		case text(URL, String)
		case plist(ODPlistDocument)

		var id: String {
			switch self {
			case .text(let url, _): return "text\(url.path)"
			case .plist(let document): return "plist\(document.url.path)"
			}
		}
	}

	private enum Naming {
		case folder, textFile, rename(URL)
	}

	var folder: URL = ODFileActions.root

	@AppStorage("Odysseus.files.sort") private var _sort = Sort.name.rawValue
	@State private var _files: [ODFile]?
	@State private var _search = ""
	@State private var _busy: String?
	@State private var _editor: Editor?
	@State private var _preview: URL?
	@State private var _archive: ODFile?
	@State private var _moving: [URL] = []
	@State private var _deleting: [URL] = []
	@State private var _naming: Naming?
	@State private var _name = ""
	@State private var _isImporting = false
	@State private var _editMode: EditMode = .inactive
	@State private var _selection: Set<URL> = []

	private var _canAdd: Bool { ODFileActions.canAdd(to: folder) }

	private var _shown: [ODFile] {
		(_files ?? [])
			.filter { _search.isEmpty || ODFileActions.title(of: $0.url).localizedCaseInsensitiveContains(_search) }
			.sorted { lhs, rhs in
				if lhs.isFolder != rhs.isFolder { return lhs.isFolder }
				switch Sort(rawValue: _sort) ?? .name {
				case .date where lhs.date != rhs.date: return lhs.date > rhs.date
				case .size where lhs.size != rhs.size: return lhs.size > rhs.size
				default:
					return ODFileActions.title(of: lhs.url).localizedStandardCompare(ODFileActions.title(of: rhs.url)) == .orderedAscending
				}
			}
	}

	var body: some View {
		List(selection: $_selection) {
			Section {
				ForEach(_shown) { file in
					_row(file)
						.listRowBackground(ODTheme.navy)
						.selectionDisabled(ODFileActions.isLocked(file.url))
				}
			} footer: {
				if ODFileActions.isInSignedApp(folder) {
					Text(.localized("This app is already signed. After changing something here, use Sign Again in the Library."))
				}
			}
		}
		.environment(\.editMode, $_editMode)
		.odPageBackground()
		.overlay {
			if _files?.isEmpty == true {
				ODEmptyStateView(
					systemImage: "folder",
					title: .localized("Empty folder"),
					message: .localized("Nothing in here yet.")
				)
				.allowsHitTesting(false)
			}
		}
		.overlay {
			if let _busy {
				VStack(spacing: 12) {
					ProgressView()
					Text(_busy).font(.subheadline)
				}
				.padding(24)
				.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
			}
		}
		.disabled(_busy != nil)
		.navigationTitle(ODFileActions.title(of: folder))
		.navigationBarTitleDisplayMode(.inline)
		.searchable(text: $_search)
		.refreshable { await _load() }
		.task { await _load() }
		.onAppear { Task { await _load() } }
		.toolbar { _toolbar }
		.sheet(item: $_editor, onDismiss: _reload) { editor in
			switch editor {
			case .text(let url, let text): ODTextEditorView(url: url, text: text)
			case .plist(let document): ODPlistEditorView(document: document)
			}
		}
		.quickLookPreview($_preview)
		.sheet(isPresented: Binding(get: { !_moving.isEmpty }, set: { if !$0 { _moving = [] } })) {
			ODFolderPicker(moving: _moving) { target in
				let urls = _moving
				_moving = []
				_run(.localized("Moving…")) { try ODFileActions.move(urls, to: target) }
			}
		}
		.sheet(isPresented: $_isImporting) {
			FileImporterRepresentableView(allowedContentTypes: [.data, .zip], allowsMultipleSelection: true) { urls in
				guard !urls.isEmpty else { return }
				_run(.localized("Importing…")) { try ODFileActions.importFiles(urls, to: folder) }
			}
			.ignoresSafeArea()
		}
		.confirmationDialog(
			_archive?.name ?? "",
			isPresented: Binding(get: { _archive != nil }, set: { if !$0 { _archive = nil } }),
			titleVisibility: .visible,
			presenting: _archive
		) { file in
			if file.isPackage {
				Button(.localized("Add to Library")) { _addToLibrary(file.url) }
			}
			if _canAdd {
				Button(.localized("Unzip")) { _unzip(file.url) }
			}
		}
		.confirmationDialog(
			_deleting.count == 1
				? String.localized("Delete “%@”?", arguments: _deleting[0].lastPathComponent)
				: String.localized("Delete %lld items?", arguments: _deleting.count),
			isPresented: Binding(get: { !_deleting.isEmpty }, set: { if !$0 { _deleting = [] } }),
			titleVisibility: .visible
		) {
			Button(.localized("Delete"), role: .destructive) {
				let urls = _deleting.filter { !ODFileActions.isLocked($0) }
				_run(.localized("Deleting…")) { try urls.forEach(FileManager.default.removeItem) }
			}
		} message: {
			Text(.localized("This can't be undone."))
		}
		.alert(_namingTitle, isPresented: Binding(get: { _naming != nil }, set: { if !$0 { _naming = nil } }), presenting: _naming) { naming in
			TextField(.localized("Name"), text: $_name)
				.textInputAutocapitalization(.never)
				.autocorrectionDisabled()
			Button(.localized("Cancel"), role: .cancel) {}
			Button(.localized("OK")) { _finish(naming) }
		}
	}

	// MARK: Row
	@ViewBuilder
	private func _row(_ file: ODFile) -> some View {
		Group {
			if file.isFolder, !_editMode.isEditing {
				NavigationLink { ODFilesView(folder: file.url) } label: { _label(file) }
			} else if _editMode.isEditing {
				_label(file)
			} else {
				Button { _open(file) } label: { _label(file) }
					.buttonStyle(.plain)
			}
		}
		.contextMenu { if !_editMode.isEditing { _menu(file) } }
		.swipeActions {
			if !ODFileActions.isLocked(file.url) {
				Button(.localized("Delete"), systemImage: "trash") { _deleting = [file.url] }
					.tint(.red)
			}
		}
	}

	private func _label(_ file: ODFile) -> some View {
		HStack(spacing: 14) {
			Image(systemName: file.icon)
				.font(.title3)
				.foregroundStyle(Color.accentColor)
				.frame(width: 30)
			VStack(alignment: .leading, spacing: 2) {
				Text(verbatim: ODFileActions.title(of: file.url))
					.lineLimit(1)
					.truncationMode(.middle)
				Text(verbatim: file.isFolder
					? file.date.formatted(date: .abbreviated, time: .shortened)
					: "\(file.size.formatted(.byteCount(style: .file))) · \(file.date.formatted(date: .abbreviated, time: .shortened))")
					.font(.caption)
					.foregroundStyle(.secondary)
			}
			Spacer(minLength: 0)
			if ODFileActions.isLocked(file.url) {
				Image(systemName: "lock.fill")
					.font(.caption2)
					.foregroundStyle(.tertiary)
			}
		}
		.contentShape(Rectangle())
	}

	@ViewBuilder
	private func _menu(_ file: ODFile) -> some View {
		let isLocked = ODFileActions.isLocked(file.url)
		if !file.isFolder {
			Button(.localized("Preview"), systemImage: "eye") { _preview = file.url }
			if !isLocked {
				Button(.localized("Edit as Text"), systemImage: "doc.text") { _openText(file.url) }
				if file.kind == .plist {
					Button(.localized("Edit Property List"), systemImage: "list.bullet.rectangle") { _openPlist(file.url) }
				}
			}
		}
		if file.isPackage {
			Button(.localized("Add to Library"), systemImage: "square.stack.3d.up") { _addToLibrary(file.url) }
		}
		if file.kind == .archive, _canAdd {
			Button(.localized("Unzip"), systemImage: "arrow.up.bin") { _unzip(file.url) }
		}
		if file.kind == .app {
			Button(.localized("Package as IPA"), systemImage: "shippingbox") {
				// The library's folders hold one app each, so its package goes to Archives.
				let target = _canAdd ? folder : FileManager.default.archives
				_run(.localized("Packaging…")) { try ODFileActions.package(file.url, to: target) } done: {
					if target != folder {
						UIAlertController.showAlertWithOk(title: .localized("Package as IPA"), message: .localized("Saved in the Archives folder."))
					}
				}
			}
		}
		Divider()
		if !isLocked {
			Button(.localized("Rename"), systemImage: "pencil") {
				_name = file.name
				_naming = .rename(file.url)
			}
			Button(.localized("Move"), systemImage: "folder") { _moving = [file.url] }
			if _canAdd {
				Button(.localized("Duplicate"), systemImage: "plus.square.on.square") {
					_run(.localized("Copying…")) { try ODFileActions.duplicate(file.url) }
				}
				Button(.localized("Compress"), systemImage: "doc.zipper") { _compress([file.url]) }
			}
		}
		if !file.isFolder {
			ShareLink(item: file.url) { Label(.localized("Share"), systemImage: "square.and.arrow.up") }
		}
		if !isLocked {
			Divider()
			Button(.localized("Delete"), systemImage: "trash", role: .destructive) { _deleting = [file.url] }
		}
	}

	// MARK: Toolbar
	@ToolbarContentBuilder
	private var _toolbar: some ToolbarContent {
		ToolbarItem(placement: .topBarTrailing) {
			if _editMode.isEditing {
				Button(.localized("Done"), action: _endSelecting)
			} else {
				Menu {
					if _canAdd {
						Button(.localized("Import Files"), systemImage: "square.and.arrow.down") { _isImporting = true }
						Button(.localized("New Folder"), systemImage: "folder.badge.plus") {
							_name = ""
							_naming = .folder
						}
						Button(.localized("New Text File"), systemImage: "doc.badge.plus") {
							_name = ".txt"
							_naming = .textFile
						}
						Divider()
					}
					Button(.localized("Select"), systemImage: "checkmark.circle") {
						withAnimation { _editMode = .active }
					}
					Picker(.localized("Sort By"), selection: $_sort) {
						ForEach(Sort.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
					}
					.pickerStyle(.menu)
				} label: {
					Image(systemName: "ellipsis.circle")
				}
				.accessibilityLabel(.localized("More"))
			}
		}
		if _editMode.isEditing {
			ToolbarItem(placement: .topBarTrailing) {
				Menu {
					Button(.localized("Select All"), systemImage: "checkmark.circle") {
						_selection = Set(_shown.map(\.url).filter { !ODFileActions.isLocked($0) })
					}
					if !_selection.isEmpty {
						Divider()
						Button(.localized("Move"), systemImage: "folder") { _moving = _takeSelection() }
						if _canAdd {
							Button(.localized("Compress"), systemImage: "doc.zipper") { _compress(_takeSelection()) }
						}
						Button(.localized("Delete"), systemImage: "trash", role: .destructive) { _deleting = _takeSelection() }
					}
				} label: {
					Image(systemName: "ellipsis.circle")
				}
				.accessibilityLabel(.localized("More"))
			}
		}
	}

	private func _takeSelection() -> [URL] {
		defer { _endSelecting() }
		return Array(_selection)
	}

	private func _endSelecting() {
		withAnimation {
			_editMode = .inactive
			_selection = []
		}
	}

	// MARK: Opening
	private func _open(_ file: ODFile) {
		let isLocked = ODFileActions.isLocked(file.url)
		switch file.kind {
		case .archive: _archive = file
		case .plist where !isLocked: _openPlist(file.url)
		case .text where !isLocked: _openText(file.url)
		default: _preview = file.url
		}
	}

	private func _openText(_ url: URL) {
		do {
			_editor = .text(url, try ODFileActions.readText(url))
		} catch {
			_show(error)
		}
	}

	private func _openPlist(_ url: URL) {
		do {
			_editor = .plist(try ODPlistDocument(url: url))
		} catch {
			_show(error)
		}
	}

	// MARK: Actions
	private var _namingTitle: String {
		switch _naming {
		case .folder: return .localized("New Folder")
		case .textFile: return .localized("New Text File")
		case .rename: return .localized("Rename")
		case nil: return ""
		}
	}

	private func _finish(_ naming: Naming) {
		let name = _name.trimmingCharacters(in: .whitespacesAndNewlines)
		_run(nil) {
			switch naming {
			case .folder:
				try FileManager.default.createDirectory(at: ODFileActions.check(name, in: folder), withIntermediateDirectories: false)
			case .textFile:
				try Data().write(to: ODFileActions.check(name, in: folder))
			case .rename(let url):
				guard name != url.lastPathComponent else { return }
				try ODFileActions.rename(url, to: name)
			}
		}
	}

	private func _unzip(_ url: URL) {
		_run(.localized("Unzipping…")) { try ODFileActions.unzip(url, to: folder) }
	}

	private func _compress(_ urls: [URL]) {
		guard let first = urls.first else { return }
		let name = urls.count == 1 ? first.deletingPathExtension().lastPathComponent : String.localized("Archive")
		_run(.localized("Compressing…")) { try ODFileActions.compress(urls, name: name, to: folder) }
	}

	private func _addToLibrary(_ url: URL) {
		_busy = .localized("Adding to Library…")
		FR.handlePackageFile(url) { error in
			_busy = nil
			if let error { _show(error) } else { ODTheme.success() }
		}
	}

	/// Runs something in the background, then shows what changed.
	private func _run(_ message: String?, _ work: @escaping () throws -> Void, done: (() -> Void)? = nil) {
		_busy = message
		Task { @MainActor in
			let result = await Task.detached(priority: .userInitiated) { Result { try work() } }.value
			_busy = nil
			await _load()
			switch result {
			case .success: done?()
			case .failure(let error): _show(error)
			}
		}
	}

	private func _reload() {
		Task { await _load() }
	}

	private func _load() async {
		let folder = folder
		_files = await Task.detached { ODFileActions.list(folder) }.value
	}

	private func _show(_ error: Error) {
		ODTheme.failure()
		UIAlertController.showAlertWithOk(title: .localized("That didn't work"), message: error.localizedDescription)
	}
}

// MARK: - Choosing a folder
private struct ODFolderPicker: View {
	let moving: [URL]
	let onPick: (URL) -> Void
	@Environment(\.dismiss) private var _dismiss

	var body: some View {
		NavigationStack {
			Level(folder: ODFileActions.root, moving: moving, onPick: onPick)
				.toolbar {
					ToolbarItem(placement: .cancellationAction) {
						Button(.localized("Cancel")) { _dismiss() }
					}
				}
		}
	}

	private struct Level: View {
		let folder: URL
		let moving: [URL]
		let onPick: (URL) -> Void

		var body: some View {
			List(ODFileActions.list(folder).filter { $0.isFolder && !moving.contains($0.url) }.sorted { $0.name < $1.name }) { file in
				NavigationLink {
					Level(folder: file.url, moving: moving, onPick: onPick)
				} label: {
					Label(ODFileActions.title(of: file.url), systemImage: file.icon)
				}
				.listRowBackground(ODTheme.navy)
			}
			.odPageBackground()
			.navigationTitle(ODFileActions.title(of: folder))
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .confirmationAction) {
					Button(.localized("Move Here")) { onPick(folder) }
						.disabled(!ODFileActions.canAdd(to: folder))
				}
			}
		}
	}
}
