//
//  JITDebugger.swift
//  IDeviceKit
//
//  Created by Ryuk
//

import Foundation

/// Prepares executable memory through debugserver for apps that ask with a `brk`
struct JITDebugger {
	/// Sends all packets at once and returns their replies in order
	let exchange: ([String]) throws -> [String]

	private static let _pageSize: UInt64 = 0x4000
	private static let _maxRegion: UInt64 = 1 << 33

	/// Since iOS 26, A15 and M2 or newer only run code from memory a debugger prepared
	static let mustStayAttached: Bool = {
		guard #available(iOS 26.0, macOS 26.0, *) else { return false }
		var family: UInt32 = 0
		var size = MemoryLayout<UInt32>.size
		sysctlbyname("hw.cpufamily", &family, &size, nil, 0)
		// A12, A13, and A14 with M1
		return ![0x07d3_4b9f, 0x4625_04d2, 0x1b58_8bb3].contains(family)
	}()

	func attach(to pid: UInt64) throws {
		// Emulators handle these themselves, and stopping for each one is slow
		_ = try _send("QSetIgnoredExceptions:EXC_BAD_ACCESS|EXC_BAD_INSTRUCTION|EXC_ARITHMETIC")
		let reply = try _send("vAttach;" + String(pid, radix: 16))
		guard reply.hasPrefix("T") else { throw IDeviceSwiftError(message: "Couldn't attach to the app (\(reply))") }
	}

	func detach() throws {
		_ = try _send("D")
	}

	func serve() throws {
		var reply = try _send("c")
		while let stop = Stop(reply) {
			guard let request = try _request(at: stop) else {
				reply = try _send("vCont;C\(stop.signal):\(stop.thread);c")
				continue
			}

			_ = try _send("P20=\((stop.pc + 4).packetHex);thread:\(stop.thread);")
			switch request {
			case .detach:
				return try detach()
			case .prepare(let isLast):
				let address = try _prepare(stop[0], size: stop[1])
				_ = try _send("P0=\(address.packetHex);thread:\(stop.thread);")
				if isLast { return try detach() }
			case .unknown:
				break
			}
			reply = try _send("c")
		}
	}

	private func _send(_ packet: String) throws -> String {
		try exchange([packet]).first ?? ""
	}

	// MARK: Requests

	private enum Request {
		case detach, prepare(isLast: Bool), unknown
	}

	private func _request(at stop: Stop) throws -> Request? {
		guard
			stop.signal == "05",
			let instruction = UInt32(try _send("m\(String(stop.pc, radix: 16)),4"), radix: 16)?.byteSwapped,
			instruction & 0xffe0_001f == 0xd420_0000
		else { return nil }

		switch (instruction >> 5 & 0xffff, stop[16]) {
		case (0xf00d, 0): return .detach
		case (0xf00d, 1): return .prepare(isLast: false)
		case (0xf00d, _): return .unknown
		case (0x69, _): return .prepare(isLast: true)
		default: return nil
		}
	}

	private func _prepare(_ requested: UInt64, size: UInt64) throws -> UInt64 {
		guard (1...Self._maxRegion).contains(size) else { return 0 }
		let address = requested != 0 ? requested : UInt64(try _send("_M\(String(size, radix: 16)),rx"), radix: 16) ?? 0
		guard address != 0, !address.addingReportingOverflow(size).overflow else { return 0 }

		// A debugger writing to a page is what makes it executable
		var writes = stride(from: address & ~(Self._pageSize - 1), to: address + size, by: Int(Self._pageSize))
			.lazy.map { "M\(String($0, radix: 16)),1:00" }[...]
		while !writes.isEmpty {
			guard try exchange(Array(writes.prefix(256))).allSatisfy({ $0 == "OK" }) else { return 0 }
			writes = writes.dropFirst(256)
		}
		return address
	}
}

// MARK: - Stop
private struct Stop {
	let signal: String
	let thread: String
	private let _registers: [Int: UInt64]

	var pc: UInt64 { self[0x20] }
	subscript(_ register: Int) -> UInt64 { _registers[register] ?? 0 }

	/// Looks like `T05thread:1c03;00:a0ff000000000000;…`, anything else means the app is gone
	init?(_ reply: String) {
		guard reply.hasPrefix("T") else { return nil }
		let body = reply.dropFirst()
		signal = String(body.prefix(2))

		var thread: String?
		var registers: [Int: UInt64] = [:]
		for field in body.dropFirst(2).split(separator: ";") {
			let pair = field.split(separator: ":", maxSplits: 1)
			guard pair.count == 2 else { continue }
			if pair[0] == "thread" {
				thread = String(pair[1])
			} else if pair[0].count == 2, let register = Int(pair[0], radix: 16) {
				registers[register] = UInt64(pair[1], radix: 16)?.byteSwapped
			}
		}
		guard let thread else { return nil }
		self.thread = thread
		_registers = registers
	}
}

private extension UInt64 {
	/// Registers travel little endian
	var packetHex: String { String(format: "%016llx", byteSwapped) }
}
