//
//  ODFileEditors.swift
//  Odysseus
//
//  Text and property list editors for the file manager.
//

import SwiftUI

// MARK: - Text
struct ODTextEditorView: View {
	let url: URL
	@State private var _text: String
	@State private var _saved: String

	init(url: URL, text: String) {
		self.url = url
		__text = State(initialValue: text)
		__saved = State(initialValue: text)
	}

	var body: some View {
		NavigationStack {
			TextEditor(text: $_text)
				.font(.system(.footnote, design: .monospaced))
				.autocorrectionDisabled()
				.textInputAutocapitalization(.never)
				.padding(.horizontal, 8)
				.navigationTitle(url.lastPathComponent)
				.navigationBarTitleDisplayMode(.inline)
				.modifier(ODEditorBar(hasChanges: _text != _saved, save: _save))
		}
	}

	private func _save() throws {
		try _text.write(to: url, atomically: true, encoding: .utf8)
		_saved = _text
	}
}

/// Close and Save, asking first when there are changes.
private struct ODEditorBar: ViewModifier {
	let hasChanges: Bool
	let save: () throws -> Void
	@Environment(\.dismiss) private var _dismiss
	@State private var _isConfirming = false

	func body(content: Content) -> some View {
		content
			.interactiveDismissDisabled(hasChanges)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button(.localized("Close")) {
						if hasChanges { _isConfirming = true } else { _dismiss() }
					}
				}
				ToolbarItem(placement: .confirmationAction) {
					Button(.localized("Save")) {
						do {
							try save()
							ODTheme.success()
							_dismiss()
						} catch {
							UIAlertController.showAlertWithOk(title: .localized("Couldn't save"), message: error.localizedDescription)
						}
					}
					.disabled(!hasChanges)
				}
			}
			.confirmationDialog(.localized("Discard your changes?"), isPresented: $_isConfirming, titleVisibility: .visible) {
				Button(.localized("Discard Changes"), role: .destructive) { _dismiss() }
			}
	}
}

// MARK: - Property list
enum ODPlistStep: Hashable {
	case key(String)
	case index(Int)
}

@MainActor
final class ODPlistDocument: ObservableObject {
	let url: URL
	@Published private(set) var root: Any
	@Published private(set) var hasChanges = false
	private let _format: PropertyListSerialization.PropertyListFormat

	init(url: URL) throws {
		var format = PropertyListSerialization.PropertyListFormat.xml
		root = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), options: [], format: &format)
		// The old text format can be read but not written.
		_format = format == .openStep ? .xml : format
		self.url = url
	}

	func save() throws {
		try PropertyListSerialization.data(fromPropertyList: root, format: _format, options: 0).write(to: url, options: .atomic)
		hasChanges = false
	}

	func value(at path: [ODPlistStep]) -> Any? {
		path.reduce(root as Any?) { value, step in
			switch step {
			case .key(let key): return (value as? [String: Any])?[key]
			case .index(let index):
				guard let array = value as? [Any], array.indices.contains(index) else { return nil }
				return array[index]
			}
		}
	}

	/// Puts a value at a path, or removes what's there with nil.
	func set(_ value: Any?, at path: [ODPlistStep]) {
		root = Self._setting(value, at: path[...], in: root) ?? root
		hasChanges = true
	}

	private static func _setting(_ new: Any?, at path: ArraySlice<ODPlistStep>, in value: Any) -> Any? {
		guard let step = path.first else { return new }
		let rest = path.dropFirst()
		switch step {
		case .key(let key):
			guard var dictionary = value as? [String: Any] else { return value }
			dictionary[key] = rest.isEmpty ? new : dictionary[key].flatMap { _setting(new, at: rest, in: $0) }
			return dictionary
		case .index(let index):
			guard var array = value as? [Any] else { return value }
			if rest.isEmpty {
				if let new {
					if index < array.count { array[index] = new } else { array.append(new) }
				} else if array.indices.contains(index) {
					array.remove(at: index)
				}
			} else if array.indices.contains(index), let changed = _setting(new, at: rest, in: array[index]) {
				array[index] = changed
			}
			return array
		}
	}
}

struct ODPlistEditorView: View {
	@StateObject private var _document: ODPlistDocument

	init(document: ODPlistDocument) {
		__document = StateObject(wrappedValue: document)
	}

	var body: some View {
		NavigationStack {
			ODPlistLevelView(document: _document, path: [], title: _document.url.lastPathComponent)
				.modifier(ODEditorBar(hasChanges: _document.hasChanges, save: _document.save))
				.navigationDestination(for: [ODPlistStep].self) { path in
					ODPlistLevelView(document: _document, path: path, title: ODPlistLevelView.name(of: path.last))
				}
		}
	}
}

private struct ODPlistLevelView: View {
	@ObservedObject var document: ODPlistDocument
	let path: [ODPlistStep]
	let title: String

	@State private var _editing: ODPlistStep?
	@State private var _text = ""
	@State private var _isAdding = false
	@State private var _newKey = ""
	@State private var _newValue: Any = ""
	@State private var _search = ""

	static func name(of step: ODPlistStep?) -> String {
		switch step {
		case .key(let key): return key
		case .index(let index): return .localized("Item %lld", arguments: index + 1)
		case nil: return ""
		}
	}

	private var _steps: [ODPlistStep] {
		switch document.value(at: path) {
		case let dictionary as [String: Any]:
			return dictionary.keys
				.filter { _search.isEmpty || $0.localizedCaseInsensitiveContains(_search) }
				.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
				.map(ODPlistStep.key)
		case let array as [Any]:
			return array.indices.map(ODPlistStep.index)
		default:
			return []
		}
	}

	private var _isDictionary: Bool { document.value(at: path) is [String: Any] }

	var body: some View {
		List {
			ForEach(_steps, id: \.self) { step in
				_row(step)
					.listRowBackground(ODTheme.navy)
					.swipeActions {
						Button(.localized("Delete"), role: .destructive) { document.set(nil, at: path + [step]) }
					}
			}
		}
		.odPageBackground()
		.navigationTitle(title)
		.navigationBarTitleDisplayMode(.inline)
		.searchable(text: $_search)
		.toolbar {
			ToolbarItem(placement: .primaryAction) {
				Menu {
					_addButton(.localized("Text"), "textformat", "")
					_addButton(.localized("Number"), "number", 0)
					_addButton(.localized("On or Off"), "switch.2", true)
					_addButton(.localized("List"), "list.bullet", [Any]())
					_addButton(.localized("Dictionary"), "curlybraces", [String: Any]())
				} label: {
					Image(systemName: "plus")
				}
				.accessibilityLabel(.localized("Add"))
			}
		}
		.alert(.localized("New Key"), isPresented: $_isAdding) {
			TextField(.localized("Key"), text: $_newKey)
				.textInputAutocapitalization(.never)
				.autocorrectionDisabled()
			Button(.localized("Cancel"), role: .cancel) {}
			Button(.localized("Add")) {
				let key = _newKey.trimmingCharacters(in: .whitespaces)
				guard !key.isEmpty, document.value(at: path + [.key(key)]) == nil else {
					UIAlertController.showAlertWithOk(title: .localized("New Key"), message: .localized("The key is empty or already used."))
					return
				}
				document.set(_newValue, at: path + [.key(key)])
			}
		}
		.alert(Self.name(of: _editing), isPresented: Binding(get: { _editing != nil }, set: { if !$0 { _editing = nil } }), presenting: _editing) { step in
			TextField(.localized("Value"), text: $_text)
				.textInputAutocapitalization(.never)
				.autocorrectionDisabled()
			Button(.localized("Cancel"), role: .cancel) {}
			Button(.localized("OK")) { _apply(to: step) }
		}
	}

	private func _addButton(_ title: String, _ icon: String, _ value: Any) -> some View {
		Button(title, systemImage: icon) {
			if _isDictionary {
				_newKey = ""
				_newValue = value
				_isAdding = true
			} else {
				document.set(value, at: path + [.index(_steps.count)])
			}
		}
	}

	@ViewBuilder
	private func _row(_ step: ODPlistStep) -> some View {
		let value = document.value(at: path + [step])
		let name = Self.name(of: step)
		if let dictionary = value as? [String: Any] {
			NavigationLink(value: path + [step]) { _label(name, dictionary.count.formatted()) }
		} else if let array = value as? [Any] {
			NavigationLink(value: path + [step]) { _label(name, array.count.formatted()) }
		} else if let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() {
			Toggle(name, isOn: Binding(
				get: { (document.value(at: path + [step]) as? Bool) ?? false },
				set: { document.set($0, at: path + [step]) }
			))
		} else if value is String || value is NSNumber {
			Button {
				_text = "\(value ?? "")"
				_editing = step
			} label: {
				_label(name, "\(value ?? "")")
			}
			.buttonStyle(.plain)
		} else if let date = value as? Date {
			_label(name, date.formatted())
		} else if let data = value as? Data {
			_label(name, Int64(data.count).formatted(.byteCount(style: .file)))
		}
	}

	private func _label(_ name: String, _ detail: String) -> some View {
		VStack(alignment: .leading, spacing: 2) {
			Text(verbatim: name)
			Text(verbatim: detail)
				.font(.footnote)
				.foregroundStyle(.secondary)
				.lineLimit(2)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.contentShape(Rectangle())
	}

	private func _apply(to step: ODPlistStep) {
		if document.value(at: path + [step]) is NSNumber {
			let text = _text.trimmingCharacters(in: .whitespaces)
			if let number = Int(text) {
				document.set(number, at: path + [step])
			} else if let number = Double(text), number.isFinite {
				document.set(number, at: path + [step])
			} else {
				UIAlertController.showAlertWithOk(title: Self.name(of: step), message: .localized("Enter a number."))
			}
		} else {
			document.set(_text, at: path + [step])
		}
	}
}
