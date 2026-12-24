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
			url: "https://github.com/faroukbmiled/idevicekit/releases/download/v0.1.68-jktcp-0.1.8/idevice-xcframework-v0.1.68-jktcp-0.1.8.zip",
			checksum: "ff5b9eb33968a9d155abe5c99c7d12d296241a48b95419a2b0013ec0d1b0851a"
		),
		.target(
			name: "IDeviceSwift",
			dependencies: ["IDevice"]
		),
	]
)
