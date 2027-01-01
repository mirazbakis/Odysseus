//
//  ODCatalogStore.swift
//  Odysseus
//
//  Keeps the combined catalog up to date as sources load, and
//  refreshes sources on the schedule set in Settings.
//

import Foundation
import Combine
import SwiftUI
import AltSourceKit

@MainActor
final class ODCatalogStore: ObservableObject {
	static let shared = ODCatalogStore()

	@Published private(set) var catalog = ODCatalog()
	@Published private(set) var isLoading = false

	private var _loads = 0
	private let _viewModel = SourcesViewModel.shared
	private var _cancellables = Set<AnyCancellable>()

	private init() {
		_viewModel.$sources
			.debounce(for: .milliseconds(150), scheduler: RunLoop.main)
			.sink { [weak self] _ in self?.rebuild() }
			.store(in: &_cancellables)

		NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
			.debounce(for: .milliseconds(300), scheduler: RunLoop.main)
			.sink { [weak self] _ in self?._rebuildIfSettingsChanged() }
			.store(in: &_cancellables)
	}

	private var _lastSettingsSignature = ""

	private var _settingsSignature: String {
		let defaults = UserDefaults.standard
		return "\(defaults.bool(forKey: ODPrefs.combineDuplicates))|\(defaults.string(forKey: ODPrefs.discoverHiddenSources) ?? "")"
	}

	private func _rebuildIfSettingsChanged() {
		guard _settingsSignature != _lastSettingsSignature else { return }
		rebuild()
	}

	private var _build: Task<Void, Never>?
	private var _needsBuild = false

	/// Builds the catalog in the background. Sources that arrive meanwhile go
	/// into one more build instead of one each.
	func rebuild() {
		_lastSettingsSignature = _settingsSignature
		_needsBuild = true
		guard _build == nil else { return }
		_build = Task { @MainActor in
			while _needsBuild {
				_needsBuild = false
				let input = _viewModel.sources
					.map { source, repository in
						ODCatalog.Input(
							id: source.identifier ?? source.sourceURL?.absoluteString ?? "",
							name: source.name,
							iconURL: source.iconURL,
							repository: repository
						)
					}
					.sorted { ($0.name ?? "").localizedCaseInsensitiveCompare($1.name ?? "") == .orderedAscending }
				let combine = UserDefaults.standard.bool(forKey: ODPrefs.combineDuplicates)
				let hidden = ODPrefs.hiddenSourceIDs
				catalog = await Task.detached(priority: .userInitiated) {
					ODCatalog.build(from: input, combineDuplicates: combine, hiddenSourceIDs: hidden)
				}.value
			}
			_build = nil
		}
	}

	/// Loads every source. With `force`, re-downloads all of them.
	func load(force: Bool = false) async {
		let sources = Storage.shared.getSources()
		guard !sources.isEmpty else {
			rebuild()
			return
		}
		_loads += 1
		isLoading = true
		await _viewModel.fetchSources(sources, refresh: force)
		if catalog.isEmpty {
			rebuild()
			await _build?.value
		}
		_loads -= 1
		isLoading = _loads > 0
	}

	/// Refreshes when the auto-refresh interval has passed.
	func refreshIfNeeded() async {
		let hours = UserDefaults.standard.integer(forKey: ODPrefs.sourceAutoRefreshHours)
		let last = UserDefaults.standard.double(forKey: ODPrefs.sourcesLastRefresh)
		let due = hours > 0 && Date().timeIntervalSince1970 - last > Double(hours) * 3600
		await load(force: due)
	}
}
