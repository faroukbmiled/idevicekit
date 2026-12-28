//
//  DeviceLogStream.swift
//  IDeviceKit
//
//  Created by Ryuk
//

import Foundation
import IDevice

/// Everything this device logs, needs iOS 17.4 and blocks while it works
public final class DeviceLogStream {
	private let _receiver: OpaquePointer?
	private let _tunnel: DeveloperTunnel?

	/// Without the VPN there's no tunnel in between, so iOS ends the stream properly even when the app gets killed
	public init() throws {
		var client: OpaquePointer?
		if let direct = HeartbeatManager.shared.directLockdown {
			_tunnel = nil
			try direct.open("com.apple.os_trace_relay") { os_trace_relay_new($0, &client) }
		} else {
			let tunnel = try DeveloperTunnel()
			_tunnel = tunnel
			client = try tunnel.connectLogs()
		}
		var receiver: OpaquePointer?
		try IDeviceSwiftError.check(os_trace_relay_start_trace(client, &receiver, nil))
		_receiver = receiver
	}

	deinit {
		os_trace_relay_receiver_free(_receiver)
	}

	/// - Parameter isWanted: Asked for every line, nil stops
	public func read(isWanted: (DeviceLogEntry.Level, _ process: String, _ isApp: Bool) -> Bool?, onEntry: (DeviceLogEntry) -> Void) throws {
		var failures = 0
		var isRunning = true
		// This thread never gets back to a run loop, which would empty its pool
		while isRunning {
			try autoreleasepool {
				var log: UnsafeMutablePointer<OsTraceLog>?
				do {
					try IDeviceSwiftError.check(os_trace_relay_next(_receiver, &log))
				} catch {
					// Lines of an unknown kind fail on their own, a closed connection keeps failing
					failures += 1
					guard failures < 50 else { throw error }
					return
				}
				guard let log else { return }
				defer { os_trace_relay_free_log(log) }
				failures = 0

				let level = DeviceLogEntry.Level(log.pointee.level)
				let process = DeviceLogEntry.name(log.pointee.filename)
				let isApp = log.pointee.filename.map { strstr($0, "/containers/Bundle/Application/") != nil } ?? false
				guard let isWanted = isWanted(level, process, isApp) else {
					isRunning = false
					return
				}
				if isWanted { onEntry(DeviceLogEntry(log.pointee, level: level, process: process, isApp: isApp)) }
			}
		}
	}
}
