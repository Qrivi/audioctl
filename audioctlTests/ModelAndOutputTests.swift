import CoreAudio
import Foundation
import XCTest

final class ModelAndOutputTests: XCTestCase {
  func testDeviceListFiltersUseCapabilities() {
    let input = makeSnapshot(id: 1, isInput: true, isOutput: false)
    let output = makeSnapshot(id: 2, isInput: false, isOutput: true)
    let duplex = makeSnapshot(id: 3, isInput: true, isOutput: true)

    XCTAssertTrue(DeviceListType.all.includes(input))
    XCTAssertTrue(DeviceListType.all.includes(output))
    XCTAssertTrue(DeviceListType.all.includes(duplex))

    XCTAssertTrue(DeviceListType.input.includes(input))
    XCTAssertFalse(DeviceListType.input.includes(output))
    XCTAssertTrue(DeviceListType.input.includes(duplex))

    XCTAssertFalse(DeviceListType.output.includes(input))
    XCTAssertTrue(DeviceListType.output.includes(output))
    XCTAssertTrue(DeviceListType.output.includes(duplex))

    XCTAssertFalse(DeviceListType.duplex.includes(input))
    XCTAssertFalse(DeviceListType.duplex.includes(output))
    XCTAssertTrue(DeviceListType.duplex.includes(duplex))
  }

  func testSnapshotJSONIncludesControlValues() throws {
    let snapshot = makeSnapshot(
      id: 84,
      isInput: false,
      isOutput: true,
      volume: 0.5,
      muted: false,
      balance: 0.25
    )

    let encoded = try OutputWriter(format: .json, quiet: false).encode(snapshot)
    let object = try XCTUnwrap(
      JSONSerialization.jsonObject(with: Data(encoded.utf8)) as? [String: Any]
    )

    XCTAssertEqual(object["id"] as? Int, 84)
    XCTAssertEqual(object["volume"] as? Double, 0.5)
    XCTAssertEqual(object["muted"] as? Bool, false)
    XCTAssertEqual(object["balance"] as? Double, 0.25)
  }

  func testMutationJSONHasStableMachineReadableShape() throws {
    let snapshot = makeSnapshot(id: 84, isInput: false, isOutput: true)
    let response = NumericMutationResponse(
      action: "volume.set",
      device: DeviceReference(snapshot: snapshot),
      value: 0.5
    )

    let encoded = try OutputWriter(format: .json, quiet: false).encode(response)
    let object = try XCTUnwrap(
      JSONSerialization.jsonObject(with: Data(encoded.utf8)) as? [String: Any]
    )
    let device = try XCTUnwrap(object["device"] as? [String: Any])

    XCTAssertEqual(object["status"] as? String, "ok")
    XCTAssertEqual(object["action"] as? String, "volume.set")
    XCTAssertEqual(object["value"] as? Double, 0.5)
    XCTAssertEqual(device["uid"] as? String, "uid-84")
  }

  func testAggregateKindsMapToVirtualKinds() {
    XCTAssertEqual(AggregateKind.aggregate.virtualKind, .aggregate)
    XCTAssertEqual(AggregateKind.multiOutput.virtualKind, .multiOutput)
  }
}

private func makeSnapshot(
  id: AudioDeviceID,
  isInput: Bool,
  isOutput: Bool,
  volume: Double? = nil,
  muted: Bool? = nil,
  balance: Double? = nil
) -> AudioDeviceSnapshot {
  AudioDeviceSnapshot(
    id: id,
    uid: "uid-\(id)",
    name: "Device \(id)",
    isInput: isInput,
    isOutput: isOutput,
    transport: .builtIn,
    virtualKind: nil,
    sampleRate: 48_000,
    volume: volume,
    muted: muted,
    balance: balance,
    capabilities: DeviceCapabilities(
      volume: volume != nil,
      mute: muted != nil,
      balance: balance != nil
    ),
    defaults: DeviceDefaults(input: false, output: false, system: false)
  )
}
