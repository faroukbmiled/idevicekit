//
//  DirectLockdown.swift
//  IDeviceKit
//
//  Created by Ryuk
//

import Foundation
import IDevice

/// Opens this device's services from its own Wi-Fi or Personal Hotspot address, without a VPN
final class DirectLockdown {
	let address: String

	private let _pairing: OpaquePointer?
	private let _lock = NSLock()
	private var _isAlive = true

	var isAlive: Bool {
		_lock.lock()
		defer { _lock.unlock() }
		return _isAlive
	}

	init(address: String) throws {
		self.address = address

		var pairing: OpaquePointer?
		try IDeviceSwiftError.check(idevice_pairing_file_read(HeartbeatManager.directPairingFile(), &pairing))
		_pairing = pairing

		try _startHeartbeat()
	}

	deinit {
		idevice_pairing_file_free(_pairing)
	}

	func open(_ name: String, _ connect: (OpaquePointer?) -> UnsafeMutablePointer<IdeviceFfiError>?) throws {
		let lockdownSocket = try DirectSocket(address: address, port: UInt16(LOCKDOWN_PORT))
		var lockdown: OpaquePointer?
		try IDeviceSwiftError.check(lockdownd_new(try _device(on: lockdownSocket), &lockdown))
		defer { lockdownd_client_free(lockdown) }

		var port: UInt16 = 0
		var usesTLS = false
		try IDeviceSwiftError.check(lockdownd_start_session(lockdown, _pairing))
		try IDeviceSwiftError.check(lockdownd_start_service(lockdown, name, &port, &usesTLS))

		let serviceSocket = try DirectSocket(address: address, port: port)
		let service = try _device(on: serviceSocket)
		if usesTLS, let error = idevice_start_session(service, _pairing, false) {
			idevice_free(service)
			try IDeviceSwiftError.check(error)
		}
		// Closing either socket early would lift its time limit
		try withExtendedLifetime((lockdownSocket, serviceSocket)) {
			try IDeviceSwiftError.check(connect(service))
		}
	}

	func openTunnel() throws -> (OpaquePointer, OpaquePointer) {
		var proxy: OpaquePointer?
		try open("com.apple.internal.devicecompute.CoreDeviceProxy") { core_device_proxy_new($0, &proxy) }

		var port: UInt16 = 0
		if let error = core_device_proxy_get_server_rsd_port(proxy, &port) {
			core_device_proxy_free(proxy)
			try IDeviceSwiftError.check(error)
		}

		var adapter: OpaquePointer?
		try IDeviceSwiftError.check(core_device_proxy_create_tcp_adapter(proxy, &adapter))
		do {
			var stream: OpaquePointer?
			var handshake: OpaquePointer?
			try IDeviceSwiftError.check(adapter_connect(adapter, port, &stream))
			try IDeviceSwiftError.check(rsd_handshake_new(stream, &handshake))
			guard let adapter, let handshake else { throw IDeviceSwiftError(message: "Cannot find RSD adapter") }
			return (adapter, handshake)
		} catch {
			adapter_free(adapter)
			throw error
		}
	}

	private func _device(on socket: DirectSocket) throws -> OpaquePointer? {
		var device: OpaquePointer?
		try IDeviceSwiftError.check(idevice_from_fd(socket.descriptor, "IdeviceKit", &device))
		return device
	}

	// MARK: Heartbeat

	/// iOS closes services opened over Wi-Fi when nothing answers its heartbeat
	private func _startHeartbeat() throws {
		var client: OpaquePointer?
		try open("com.apple.mobile.heartbeat") { heartbeat_new($0, &client) }

		let thread = Thread { [weak self, client] in
			defer { heartbeat_client_free(client) }

			var interval: UInt64 = 15
			while self != nil {
				var next: UInt64 = 0
				if let error = heartbeat_get_marco(client, interval + 5, &next) ?? heartbeat_send_polo(client) {
					idevice_error_free(error)
					self?._stop()
					return
				}
				interval = next
			}
		}
		thread.name = "idevice-direct-heartbeat"
		thread.start()
	}

	private func _stop() {
		_lock.lock()
		defer { _lock.unlock() }
		_isAlive = false
	}
}
