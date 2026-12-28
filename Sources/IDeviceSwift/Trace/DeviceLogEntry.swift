//
//  DeviceLogEntry.swift
//  IDeviceKit
//
//  Created by Ryuk
//

import Foundation
import IDevice

public struct DeviceLogEntry: Identifiable, Sendable {
	public enum Level: Int, CaseIterable, Comparable, Sendable {
		case debug, info, notice, error, fault

		init(_ value: UInt8) {
			switch value {
			case 1: self = .info
			case 2: self = .debug
			case 10: self = .error
			case 11: self = .fault
			default: self = .notice
			}
		}

		public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
	}

	/// Single lines can be 32 KB
	private static let _maxLength = 8192

	public let id = UUID()
	public let date: Date
	public let level: Level
	public let process: String
	/// Installed apps and their extensions, everything else came with iOS
	public let isApp: Bool
	public let pid: UInt32
	/// What wrote the line, often a framework inside the process
	public let library: String
	public let subsystem: String
	public let category: String
	public let message: String

	init(_ log: OsTraceLog, level: Level, process: String, isApp: Bool) {
		let label = log.label?.pointee
		self.date = Date(timeIntervalSince1970: TimeInterval(log.timestamp))
		self.level = level
		self.process = process
		self.isApp = isApp
		pid = log.pid
		library = Self.name(log.image_name)
		subsystem = label?.subsystem.map { String(cString: $0) } ?? ""
		category = label?.category.map { String(cString: $0) } ?? ""
		message = String((log.message.map { String(cString: $0) } ?? "").prefix(Self._maxLength))
	}

	static func name(_ path: UnsafePointer<CChar>?) -> String {
		guard let path else { return "" }
		return String(cString: strrchr(path, Int32(UInt8(ascii: "/"))).map { UnsafePointer($0 + 1) } ?? path)
	}
}
