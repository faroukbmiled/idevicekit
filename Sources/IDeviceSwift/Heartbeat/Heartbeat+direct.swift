//
//  Heartbeat+direct.swift
//  IDeviceKit
//
//  Created by Ryuk
//

import Foundation
import IDevice

// MARK: - Class extension: direct connection
extension HeartbeatManager {
	/// Lockdown pairing file, the VPN uses `pairingFile()` instead
	static public func directPairingFile() -> String {
		URL.applicationSupport.appendingPathComponent("directPairingFile.plist").path
	}

	/// Set while installs skip the VPN
	var directLockdown: DirectLockdown? {
		directLock.lock()
		defer { directLock.unlock() }
		return _directLockdown
	}

	/// Installs skip the VPN from here on, until it's disconnected
	public func connectDirectly(from address: String) throws {
		directLock.lock()
		defer { directLock.unlock() }

		if let current = _directLockdown, current.address == address, current.isAlive { return }
		_directLockdown = nil
		_directLockdown = try DirectLockdown(address: address)
	}

	public func disconnectDirectly() {
		directLock.lock()
		defer { directLock.unlock() }
		_directLockdown = nil
	}
}

// MARK: - Class extension: importing
extension HeartbeatManager {
	/// - Returns: Which connections the file works for
	public static func importPairing(_ data: Data) throws -> (vpn: Bool, direct: Bool) {
		var lockdown: IdevicePairingFile?
		var remote: RpPairingFileHandle?
		data.withUnsafeBytes {
			let bytes = $0.bindMemory(to: UInt8.self).baseAddress
			idevice_error_free(idevice_pairing_file_from_bytes(bytes, UInt(data.count), &lockdown))
			idevice_error_free(rp_pairing_file_from_bytes(bytes, UInt(data.count), &remote))
		}
		defer {
			idevice_pairing_file_free(lockdown)
			rp_pairing_file_free(remote)
		}

		let isRsd = shared.isRsd
		let result = (vpn: isRsd ? remote != nil : lockdown != nil, direct: isRsd && lockdown != nil)
		if result.vpn {
			try data.write(to: URL(fileURLWithPath: pairingFile()), options: .atomic)
		}
		if result.direct {
			try FileManager.default.createDirectory(at: .applicationSupport, withIntermediateDirectories: true)
			try data.write(to: URL(fileURLWithPath: directPairingFile()), options: .atomic)
			shared.disconnectDirectly()
		}
		return result
	}
}

private extension URL {
	static var applicationSupport: URL {
		FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
	}
}
