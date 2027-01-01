//
//  UTType+ipa.swift
//  Feather
//
//  Created by samara on 11.04.2025.
//

import UniformTypeIdentifiers

extension UTType {
	static var dylib: UTType = .init(filenameExtension: "dylib", conformingTo: .data)!
	static var deb: UTType = .init(filenameExtension: "deb", conformingTo: .data)!
	static var ipa: UTType = .init(importedAs: "com.apple.itunes.ipa", conformingTo: .zip)
	static var tipa: UTType = .init(filenameExtension: "tipa", conformingTo: .data)!
	static var entitlements: UTType = .init(filenameExtension: "entitlements", conformingTo: .data)!
	static var p12: UTType = .pkcs12
	static var mobileProvision: UTType = .init(filenameExtension: "mobileprovision", conformingTo: .data)!

	// An extension alone can give a made-up type that doesn't match the file,
	// which then shows greyed out. So every picker lists several types.
	static let ipaFiles: [UTType] = [.ipa, .tipa] + _types(for: ["ipa", "tipa"]) + [.zip, .data]
	static let tweakFiles: [UTType] = [.dylib, .deb] + _types(for: ["dylib", "deb"]) + [.zip, .data]
	static let p12Files: [UTType] = [.pkcs12] + _types(for: ["p12", "pfx"]) + [.data]
	static let provisionFiles: [UTType] = [.mobileProvision] + _types(for: ["mobileprovision"]) + [.data]

	private static func _types(for extensions: [String]) -> [UTType] {
		extensions.flatMap { ext in
			[UTType(filenameExtension: ext), UTType(filenameExtension: ext, conformingTo: .data)].compactMap { $0 }
		}
	}
}
