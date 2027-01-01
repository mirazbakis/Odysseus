//
//  ODAppRecords.swift
//  Odysseus
//
//  Remembers, per library app, which source it came from and how it was
//  signed. Updates and Refresh All need both. Kept outside Core Data, so the
//  library's database doesn't have to change.
//

import Foundation

struct ODAppRecord: Codable {
	var sourceID: String?
	var sourceAppID: String?
	/// The version the source listed when the app was downloaded.
	var sourceVersion: String?

	/// How it was signed, without the tweak, icon and entitlement files.
	var options: Options?
	var usesAppleID = false
	/// Signed with tweaks, a custom icon or an entitlements file, which an update can't repeat.
	var hasExtras = false
}

@MainActor
final class ODAppRecords: ObservableObject {
	static let shared = ODAppRecords()

	private let _key = "Odysseus.appRecords"
	@Published private(set) var all: [String: ODAppRecord]

	private init() {
		let data = UserDefaults.standard.data(forKey: _key)
		all = data.flatMap { try? JSONDecoder().decode([String: ODAppRecord].self, from: $0) } ?? [:]
	}

	subscript(uuid: String?) -> ODAppRecord? {
		get { uuid.flatMap { all[$0] } }
		set {
			guard let uuid else { return }
			all[uuid] = newValue
			if let data = try? JSONEncoder().encode(all) {
				UserDefaults.standard.set(data, forKey: _key)
			}
		}
	}
}
