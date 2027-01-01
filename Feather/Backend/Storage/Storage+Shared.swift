//
//  Storage+Shared.swift
//  Feather
//
//  Created by samara on 17.04.2025.
//

import CoreData

// MARK: - Class extension: Apps (Shared)
extension Storage {
	func getUuidDirectory(for app: AppInfoPresentable) -> URL? {
		guard let uuid = app.uuid else { return nil }
		return app.isSigned
			? FileManager.default.signed(uuid)
			: FileManager.default.unsigned(uuid)
	}
	
	func getAppDirectory(for app: AppInfoPresentable) -> URL? {
		guard let url = getUuidDirectory(for: app) else { return nil }
		return FileManager.default.getPath(in: url, for: "app")
	}
	
	func deleteApp(for app: AppInfoPresentable) {
		do {
			if let url = getUuidDirectory(for: app) {
				try? FileManager.default.removeItem(at: url)
			}
			let uuid = app.uuid
			if let object = app as? NSManagedObject {
				context.delete(object)
			}
			saveContext()
			
			Task { @MainActor in
				ODAppRecords.shared[uuid] = nil
				if let uuid, ODAppleIDSignedApps.shared.info(for: uuid) != nil {
					ODAppleIDSignedApps.shared.set(nil, for: uuid)
					ODExpiryReminderScheduler.reschedule()
				}
			}
		}
	}
	
	/// Signed apps, newest first.
	func signedApps() -> [Signed] {
		let request: NSFetchRequest<Signed> = Signed.fetchRequest()
		request.sortDescriptors = [NSSortDescriptor(keyPath: \Signed.date, ascending: false)]
		return (try? context.fetch(request)) ?? []
	}
	
	func app(uuid: String) -> AppInfoPresentable? {
		let predicate = NSPredicate(format: "uuid == %@", uuid)
		let signed: NSFetchRequest<Signed> = Signed.fetchRequest()
		signed.predicate = predicate
		if let app = try? context.fetch(signed).first { return app }
		let imported: NSFetchRequest<Imported> = Imported.fetchRequest()
		imported.predicate = predicate
		return try? context.fetch(imported).first
	}
	
	func getCertificate(from app: AppInfoPresentable) -> CertificatePair? {
		if let signed = app as? Signed {
			return signed.certificate
		}
		return nil
	}
}

// MARK: - Helpers
struct AnyApp: Identifiable {
	let base: AppInfoPresentable
	var archive: Bool = false
	
	var id: String {
		base.uuid ?? UUID().uuidString
	}
}

protocol AppInfoPresentable {
	var name: String? { get }
	var version: String? { get }
	var identifier: String? { get }
	var date: Date? { get }
	var icon: String? { get }
	var uuid: String? { get }
	var isSigned: Bool { get }
	
}

extension Signed: AppInfoPresentable {
	var isSigned: Bool { true }
}

extension Imported: AppInfoPresentable {
	var isSigned: Bool { false }
}
