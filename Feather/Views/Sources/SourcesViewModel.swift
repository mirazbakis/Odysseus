//
//  SourcesViewModel.swift
//  Feather
//
//  Created by samara on 30.04.2025.
//

import Foundation
import CryptoKit
import AltSourceKit
import SwiftUI

// MARK: - Class
final class SourcesViewModel: ObservableObject {
	static let shared = SourcesViewModel()
	
	@Published var sources: [AltSource: ASRepository] = [:]
	
	/// Sources being loaded right now.
	@MainActor private var _loading: Set<URL> = []
	/// Sources asked for since launch, including ones that didn't answer.
	@MainActor private var _attempted: Set<URL> = []
	@MainActor private var _tasks: [UUID: Task<Void, Never>] = [:]
	
	@MainActor var isFinished: Bool { _loading.isEmpty }
	
	@MainActor
	func fetchSources(_ sources: FetchedResults<AltSource>, refresh: Bool = false) async {
		await fetchSources(Array(sources), refresh: refresh)
	}
	
	/// Shows the saved copy of every source at once, then refreshes them.
	@MainActor
	func fetchSources(_ sources: [AltSource], refresh: Bool = false) async {
		// Only sources that were removed disappear from the catalog.
		let wanted = Set(sources.map(\.objectID))
		if self.sources.contains(where: { !wanted.contains($0.key.objectID) }) {
			self.sources = self.sources.filter { wanted.contains($0.key.objectID) }
		}
		
		// A slow source never holds up the others, so only skip the ones already on their way.
		let pairs = sources
			.compactMap { source in source.sourceURL.map { (source: source, url: $0) } }
			.filter { !_loading.contains($0.url) && (refresh || !_attempted.contains($0.url)) }
		
		if !pairs.isEmpty {
			let urls = pairs.map(\.url)
			_loading.formUnion(urls)
			_attempted.formUnion(urls)
			let id = UUID()
			_tasks[id] = Task { @MainActor in
				await _refresh(pairs)
				_loading.subtract(urls)
				_tasks[id] = nil
			}
		}
		for task in Array(_tasks.values) { await task.value }
	}
	
	@MainActor
	private func _refresh(_ pairs: [(source: AltSource, url: URL)]) async {
		await _showSaved(pairs.filter { self.sources[$0.source] == nil })
		
		var failures: [AltSource] = []
		let byURL = Dictionary(pairs.map { ($0.url, $0.source) }, uniquingKeysWith: { first, _ in first })
		
		await withTaskGroup(of: (URL, ODSourceCache.Fetched).self) { group in
			var waiting = Array(byURL.keys)
			func startNext() {
				guard let url = waiting.popLast() else { return }
				let isShown = byURL[url].map { self.sources[$0] != nil } ?? false
				group.addTask { (url, await ODSourceCache.fetch(url, isShown: isShown)) }
			}
			for _ in 0..<6 { startNext() }
			
			for await (url, result) in group {
				startNext()
				guard let source = byURL[url], !source.isDeleted else { continue }
				switch result {
				case .new(let repository):
					self.sources[source] = repository
					_update(source, from: repository)
				case .unchanged:
					break
				case .failed:
					failures.append(source)
				}
			}
		}
		
		Storage.shared.saveContext()
		UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: ODPrefs.sourcesLastRefresh)
		_showFetchFailureToast(for: failures)
	}
	
	@MainActor
	private func _showSaved(_ pairs: [(source: AltSource, url: URL)]) async {
		let byURL = Dictionary(pairs.map { ($0.url, $0.source) }, uniquingKeysWith: { first, _ in first })
		await withTaskGroup(of: (URL, ASRepository?).self) { group in
			for url in byURL.keys {
				group.addTask { (url, ODSourceCache.load(url)) }
			}
			// Small sources show up right away, without waiting for the big ones.
			for await (url, repository) in group {
				guard let repository, let source = byURL[url], !source.isDeleted else { continue }
				sources[source] = repository
			}
		}
	}
	
	@MainActor
	private func _update(_ source: AltSource, from repository: ASRepository) {
		if let name = repository.name, source.name != name { source.name = name }
		if let icon = repository.currentIconURL, source.iconURL != icon { source.iconURL = icon }
	}
	
	@MainActor
	private func _showFetchFailureToast(for failures: [AltSource]) {
		guard !failures.isEmpty else {
			return
		}
		
		if failures.count == 1 {
			let source = failures[0]
			let name = source.name ?? source.sourceURL?.host ?? .localized("source")
			SourceFetchErrorToastCenter.shared.show(.localized("Couldn't refresh %@", arguments: name))
		} else {
			SourceFetchErrorToastCenter.shared.show(.localized("%d sources couldn't refresh", arguments: failures.count))
		}
	}
}

// MARK: - Saved sources
/// The last good answer of every source, kept on the device.
enum ODSourceCache {
	enum Fetched: Sendable {
		case new(ASRepository)
		/// The same as the saved copy that is already on screen.
		case unchanged
		case failed
	}
	
	private static let _folder = URL.cachesDirectory.appendingPathComponent("ODSources", isDirectory: true)
	
	private static func _file(for url: URL) -> URL {
		let name = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
		return _folder.appendingPathComponent(name).appendingPathExtension("json")
	}
	
	static func load(_ url: URL) -> ASRepository? {
		guard let data = try? Data(contentsOf: _file(for: url)) else { return nil }
		return try? JSONDecoder().decode(ASRepository.self, from: data)
	}
	
	static func fetch(_ url: URL, isShown: Bool) async -> Fetched {
		// Always asks the server, which answers "not changed" without sending it all again.
		let request = URLRequest(url: url, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 15)
		guard
			let (data, response) = try? await URLSession.shared.data(for: request),
			(response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true
		else {
			return .failed
		}
		
		let file = _file(for: url)
		if isShown, (try? Data(contentsOf: file)) == data { return .unchanged }
		
		guard let repository = try? JSONDecoder().decode(ASRepository.self, from: data) else { return .failed }
		try? FileManager.default.createDirectory(at: _folder, withIntermediateDirectories: true)
		try? data.write(to: file, options: .atomic)
		return .new(repository)
	}
	
	static func remove(_ url: URL?) {
		guard let url else { return }
		try? FileManager.default.removeItem(at: _file(for: url))
	}
	
	static func removeAll() {
		try? FileManager.default.removeItem(at: _folder)
	}
}
