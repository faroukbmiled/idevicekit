//
//  Heartbeat+checks.swift
//  Feather
//
//  Created by samara on 29.04.2025.
//

import Foundation
import IDevice

// MARK: - Class extension: socket
extension HeartbeatManager {
	/// Check connection to socket/tunnel
	/// - Returns: Tuple for connection status and error message (if any)
	public func checkSocketConnection(timeoutInSeconds: Double = 2.0) -> (isConnected: Bool, error: String?) {
		let code = _connect(to: ipAddress, port: port, timeout: timeoutInSeconds)
		return (code == 0, code == 0 ? nil : String(cString: strerror(code)))
	}

	/// iOS counts a VPN running over mobile data as cellular, and its install services refuse that.
	/// Blocks for up to a few seconds.
	public var isBlockedOnCellular: Bool {
		localPort.map { _connect(to: ipAddress, port: $0) == ECONNREFUSED } ?? false
	}

	/// The port this device's install service listens on, nil when it isn't running.
	var localPort: UInt16? {
		let expected = isRsd ? Self._rsdPort ?? port_rsd : port
		if _connect(to: Self.loopback, port: expected) == 0 { return expected }
		return isRsd ? RSDPortDiscovery.ports().first { _connect(to: Self.loopback, port: $0) == 0 } : nil
	}

	static let loopback = "127.0.0.1"

	/// - Returns: 0 once connected, otherwise the `errno`
	private func _connect(to host: String, port: UInt16, timeout: Double = 1) -> Int32 {
		var address = sockaddr_in()
		address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
		address.sin_family = sa_family_t(AF_INET)
		address.sin_port = port.bigEndian
		guard inet_pton(AF_INET, host, &address.sin_addr) == 1 else { return EINVAL }

		let fd = socket(AF_INET, SOCK_STREAM, 0)
		guard fd >= 0 else { return errno }
		defer { close(fd) }
		return DirectSocket.connect(fd, to: address, timeout: timeout)
	}

	/// Retrieves and reads pairing file (if any)
	/// - Returns: Pointer to pairing file
	func getPairing() -> IdevicePairingFile? {
		guard fileManager.fileExists(atPath: Self.pairingFile()) else {
			return nil
		}
		
		var pairingFile: IdevicePairingFile?
		
		guard idevice_pairing_file_read(Self.pairingFile(), &pairingFile) == nil else {
			return nil
		}
		
		return pairingFile
	}
	
	func getPairingRsd() -> RpPairingFileHandle? {
		guard fileManager.fileExists(atPath: Self.pairingFile()) else {
			return nil
		}
		
		var pairingFile: RpPairingFileHandle?
		
		guard rp_pairing_file_read(Self.pairingFile(), &pairingFile) == nil else {
			return nil
		}
		
		return pairingFile
	}
}
