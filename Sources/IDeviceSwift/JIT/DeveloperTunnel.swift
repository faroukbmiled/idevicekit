//
//  DeveloperTunnel.swift
//  IDeviceKit
//
//  Created by Ryuk
//

import Foundation
import IDevice

/// This device's developer services, needs iOS 17.4 and blocks while it works
public final class DeveloperTunnel {
	private let _direct: DirectLockdown?
	private let _adapter: OpaquePointer
	private let _handshake: OpaquePointer

	/// Opens its own tunnel, so rebuilding the one for installs can't cut off a running app
	public init() throws {
		_direct = HeartbeatManager.shared.directLockdown
		(_adapter, _handshake) = try _direct?.openTunnel() ?? HeartbeatManager.shared.openRSDTunnel()
	}

	deinit {
		rsd_handshake_free(_handshake)
		adapter_free(_adapter)
	}

	// MARK: Developer image

	/// Debugging only shows up once Apple's developer image is mounted
	public var hasDeveloperImage: Bool {
		var isAvailable = false
		idevice_error_free(rsd_service_available(_handshake, "com.apple.internal.dt.remote.debugproxy", &isAvailable))
		return isAvailable
	}

	/// The newest devices only take the image as a cryptex, older versions can't mount one
	public static let usesCryptex: Bool = {
		if #available(iOS 27.0, *) { true } else { false }
	}()

	/// Has Apple sign the image for this device, its services need a new tunnel afterwards
	public func mountDeveloperImage(from folder: URL) throws {
		guard Self.usesCryptex else { return try _mountPersonalizedImage(from: folder) }

		var assets: OpaquePointer?
		try IDeviceSwiftError.check(cryptex1_assets_load(folder.path, &assets))
		defer { cryptex1_assets_free(assets) }
		try IDeviceSwiftError.check(cryptexd_install_ddi(_adapter, _handshake, assets, nil))
	}

	private func _mountPersonalizedImage(from folder: URL) throws {
		func file(_ name: String) throws -> [UInt8] {
			Array(try Data(contentsOf: folder.appendingPathComponent(name)))
		}
		let (image, trustCache, manifest) = try (file("Image.dmg"), file("Image.dmg.trustcache"), file("BuildManifest.plist"))
		let chipID = try _chipID()

		var mounter: OpaquePointer?
		try IDeviceSwiftError.check(image_mounter_connect_rsd(_adapter, _handshake, &mounter))
		defer { image_mounter_free(mounter) }
		try IDeviceSwiftError.check(image_mounter_mount_personalized_rsd(
			mounter, _adapter, _handshake,
			image, image.count, trustCache, trustCache.count, manifest, manifest.count,
			nil, chipID
		))
	}

	private func _chipID() throws -> UInt64 {
		var lockdown: OpaquePointer?
		try IDeviceSwiftError.check(lockdownd_connect_rsd(_adapter, _handshake, &lockdown))
		defer { lockdownd_client_free(lockdown) }

		var value: plist_t?
		try IDeviceSwiftError.check(lockdownd_get_value(lockdown, "UniqueChipID", nil, &value))
		defer { plist_free(value) }

		var chipID: UInt64 = 0
		plist_get_uint_val(value, &chipID)
		return chipID
	}

	// MARK: Logs

	func connectLogs() throws -> OpaquePointer? {
		var client: OpaquePointer?
		try IDeviceSwiftError.check(os_trace_relay_connect_rsd(_adapter, _handshake, &client))
		return client
	}

	// MARK: JIT

	/// - Returns: Work that has to keep running until it returns, or the app loses JIT. Nil when it's all done.
	public func openWithJIT(_ bundleID: String) throws -> (() throws -> Void)? {
		var proxy: OpaquePointer?
		try IDeviceSwiftError.check(debug_proxy_connect_rsd(_adapter, _handshake, &proxy))
		let connection = DebugConnection(proxy)
		let debugger = JITDebugger(exchange: connection.exchange)

		try connection.disableAcks()
		try _launch(bundleID, attaching: debugger.attach)

		guard JITDebugger.mustStayAttached else {
			try debugger.detach()
			return nil
		}
		return { try withExtendedLifetime(self) { try debugger.serve() } }
	}

	/// Starts paused, so nothing runs before the debugger is there
	private func _launch(_ bundleID: String, attaching attach: (UInt64) throws -> Void) throws {
		var server: OpaquePointer?
		try IDeviceSwiftError.check(remote_server_connect_rsd(_adapter, _handshake, &server))
		defer { remote_server_free(server) }

		var control: OpaquePointer?
		try IDeviceSwiftError.check(process_control_new(server, &control))
		defer { process_control_free(control) }

		var pid: UInt64 = 0
		try IDeviceSwiftError.check(process_control_launch_app(control, bundleID, nil, 0, nil, 0, true, true, &pid))
		do {
			try attach(pid)
		} catch {
			idevice_error_free(process_control_kill_app(control, pid))
			throw error
		}
	}
}

// MARK: - DebugConnection
private final class DebugConnection {
	private let _proxy: OpaquePointer?

	init(_ proxy: OpaquePointer?) {
		_proxy = proxy
	}

	deinit {
		debug_proxy_free(_proxy)
	}

	func disableAcks() throws {
		_ = try exchange(["QStartNoAckMode"])
		debug_proxy_set_ack_mode(_proxy, 0)
	}

	func exchange(_ packets: [String]) throws -> [String] {
		let data = Array(packets.map(Self._framed).joined().utf8)
		try IDeviceSwiftError.check(debug_proxy_send_raw(_proxy, data, UInt(data.count)))
		return try packets.map { _ in
			var reply: UnsafeMutablePointer<CChar>?
			try IDeviceSwiftError.check(debug_proxy_read_response(_proxy, &reply))
			defer { idevice_string_free(reply) }
			return reply.map { String(cString: $0) } ?? ""
		}
	}

	private static func _framed(_ packet: String) -> String {
		"$\(packet)#" + String(format: "%02x", packet.utf8.reduce(0 as UInt8, &+))
	}
}
