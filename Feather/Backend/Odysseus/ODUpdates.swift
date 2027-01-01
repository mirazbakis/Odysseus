//
//  ODUpdates.swift
//  Odysseus
//
//  Finds newer versions of your signed apps in your sources.
//

import Foundation
import Combine
import CoreData
import AltSourceKit

struct ODAppUpdate: Identifiable {
	/// UUID of the signed app it replaces.
	let id: String
	let name: String
	let currentVersion: String
	let sourceName: String
	let app: ASRepository.App
	let hasExtras: Bool

	var newVersion: String { app.currentVersion ?? "" }
}

@MainActor
final class ODUpdates: ObservableObject {
	static let shared = ODUpdates()

	@Published private(set) var updates: [ODAppUpdate] = []
	private var _cancellables = Set<AnyCancellable>()

	private init() {
		let saved = NotificationCenter.default
			.publisher(for: .NSManagedObjectContextDidSave, object: Storage.shared.context)
			.map { _ in () }
		ODCatalogStore.shared.$catalog.map { _ in () }
			.merge(with: saved, ODAppRecords.shared.$all.map { _ in () })
			.debounce(for: .milliseconds(300), scheduler: RunLoop.main)
			.sink { [weak self] in self?.recalculate() }
			.store(in: &_cancellables)
	}

	func recalculate() {
		let catalog = ODCatalogStore.shared.catalog
		let signed = Storage.shared.signedApps()
		// Only the apps you have, since a catalog can hold tens of thousands.
		let wanted = Set(signed.flatMap { app in
			[ODAppRecords.shared[app.uuid]?.sourceAppID, Self._originalID(of: app)].compactMap { $0?.lowercased() }
		})
		var offers: [String: [ODCatalogOffer]] = [:]
		for offer in wanted.isEmpty ? [] : catalog.apps.flatMap(\.offers) {
			if let id = offer.app.id?.lowercased(), wanted.contains(id) { offers[id, default: []].append(offer) }
		}
		var seen = Set<String>()

		updates = signed.compactMap { app in
			// Newest first, so older copies of the same app are left out.
			guard let uuid = app.uuid, let identifier = app.identifier, seen.insert(identifier).inserted else { return nil }
			let record = ODAppRecords.shared[uuid]

			let offer: ODCatalogOffer?
			let current: String?
			if let sourceID = record?.sourceID, let appID = record?.sourceAppID {
				offer = offers[appID.lowercased()]?.first { $0.sourceID == sourceID }
				current = record?.sourceVersion ?? app.version
			} else {
				// Signed before Odysseus remembered sources.
				offer = offers[(Self._originalID(of: app) ?? identifier).lowercased()]?.first
				current = app.version
			}

			guard
				let offer, let current,
				let new = offer.app.currentVersion,
				offer.app.currentDownloadUrl != nil,
				Self.isNewer(new, than: current)
			else {
				return nil
			}
			return ODAppUpdate(
				id: uuid,
				name: app.name ?? offer.app.currentName,
				currentVersion: current,
				sourceName: offer.sourceName,
				app: offer.app,
				hasExtras: record?.hasExtras ?? false
			)
		}
	}

	/// The bundle ID without the team an Apple ID adds to it.
	private static func _originalID(of app: Signed) -> String? {
		guard
			let identifier = app.identifier,
			let team = ODAppleIDSignedApps.shared.info(for: app.uuid)?.teamID,
			identifier.hasSuffix(".\(team)")
		else {
			return app.identifier
		}
		return String(identifier.dropLast(team.count + 1))
	}

	nonisolated static func isNewer(_ new: String, than current: String) -> Bool {
		func clean(_ version: String) -> String {
			var version = version.trimmingCharacters(in: .whitespaces).lowercased()
			if version.hasPrefix("v") { version.removeFirst() }
			while version.hasSuffix(".0") { version.removeLast(2) }
			return version
		}
		// 1.0 is newer than 1.0-nightly.
		func parts(_ version: String) -> (version: String, isEarly: Bool) {
			let split = version.split(separator: "-", maxSplits: 1)
			return (clean(String(split.first ?? "")), split.count > 1)
		}
		let (new, current) = (parts(new), parts(current))
		switch new.version.compare(current.version, options: .numeric) {
		case .orderedDescending: return true
		case .orderedSame: return current.isEarly && !new.isEarly
		case .orderedAscending: return false
		}
	}

	// MARK: Where a download came from
	/// The source, app and version a downloaded file belongs to.
	static func origin(of url: URL) -> ODAppRecord? {
		for app in ODCatalogStore.shared.catalog.apps {
			for offer in app.offers {
				let version: String?
				if offer.app.currentDownloadUrl == url {
					version = offer.app.currentVersion
				} else if let old = offer.app.versions?.first(where: { $0.downloadURL == url }) {
					version = old.version
				} else {
					continue
				}
				return ODAppRecord(sourceID: offer.sourceID, sourceAppID: offer.app.id, sourceVersion: version)
			}
		}
		return nil
	}
}
