// swift-tools-version: 5.9
import PackageDescription

let package = Package(
	name: "IDeviceKit",
	platforms: [
		.iOS(.v15),
		.macOS(.v12),
	],
	products: [
		.library(
			name: "IDevice",
			targets: ["IDevice"]
		),
		.library(
			name: "IDeviceSwift",
			targets: ["IDeviceSwift"]
		),
	],
	targets: [
		.binaryTarget(
			name: "IDevice",
			url: "https://github.com/faroukbmiled/idevicekit/releases/download/v0.1.68-ryuksign-1/idevice-xcframework-v0.1.68-ryuksign-1.zip",
			checksum: "4a9f89828ab5d5ea11d60cc2bb8377a9144ccd6d727f50426c535adf16bee161"
		),
		.target(
			name: "IDeviceSwift",
			dependencies: ["IDevice"]
		),
	]
)
