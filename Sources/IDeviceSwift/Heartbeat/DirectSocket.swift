//
//  DirectSocket.swift
//  IDeviceKit
//
//  Created by Ryuk
//

import Foundation

final class DirectSocket {
	let descriptor: Int32

	/// Nothing in the handshakes gives up by itself
	private static let _handshakeLimit: TimeInterval = 10

	/// - Parameter address: This device's own address on Wi-Fi or Personal Hotspot
	init(address: String, port: UInt16) throws {
		descriptor = socket(AF_INET6, SOCK_STREAM, 0)
		guard descriptor >= 0 else { throw Self._error(errno) }

		// lo0 over IPv6 gets past the sandbox, a Wi-Fi source address gets past lockdownd
		_set(IPPROTO_IPV6, IPV6_V6ONLY, 0)
		_set(IPPROTO_IPV6, IPV6_BOUND_IF, Int32(if_nametoindex("lo0")))
		_set(SOL_SOCKET, SO_NOSIGPIPE, 1)

		let source = Self._mapped(address, port: 0)
		let isBound = withUnsafePointer(to: source) {
			$0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
				bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in6>.size)) == 0
			}
		}
		guard isBound else { throw Self._error(errno) }

		let code = Self.connect(descriptor, to: Self._mapped(address, port: port), timeout: 3)
		guard code == 0 else { throw Self._error(code) }

		DispatchQueue.global().asyncAfter(deadline: .now() + Self._handshakeLimit) { [weak self] in
			if let self { shutdown(self.descriptor, SHUT_RDWR) }
		}
	}

	deinit {
		if descriptor >= 0 { close(descriptor) }
	}

	// MARK: Socket

	private static func _mapped(_ address: String, port: UInt16) -> sockaddr_in6 {
		var mapped = sockaddr_in6()
		mapped.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
		mapped.sin6_family = sa_family_t(AF_INET6)
		mapped.sin6_port = port.bigEndian
		inet_pton(AF_INET6, "::ffff:\(address)", &mapped.sin6_addr)
		return mapped
	}

	private func _set(_ level: Int32, _ option: Int32, _ value: Int32) {
		var value = value
		setsockopt(descriptor, level, option, &value, socklen_t(MemoryLayout<Int32>.size))
	}

	/// - Returns: 0 once connected, otherwise the `errno`
	static func connect<Address>(_ descriptor: Int32, to address: Address, timeout: Double) -> Int32 {
		guard fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL, 0) | O_NONBLOCK) != -1 else { return errno }

		let result = withUnsafePointer(to: address) {
			$0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
				Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<Address>.size))
			}
		}
		if result == 0 { return 0 }
		guard errno == EINPROGRESS else { return errno }

		var pending = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
		guard poll(&pending, 1, Int32(timeout * 1000)) > 0 else { return ETIMEDOUT }

		var code: Int32 = 0
		var length = socklen_t(MemoryLayout<Int32>.size)
		guard getsockopt(descriptor, SOL_SOCKET, SO_ERROR, &code, &length) == 0 else { return errno }
		return code
	}

	private static func _error(_ code: Int32) -> IDeviceSwiftError {
		IDeviceSwiftError(code, message: String(cString: strerror(code)))
	}
}
