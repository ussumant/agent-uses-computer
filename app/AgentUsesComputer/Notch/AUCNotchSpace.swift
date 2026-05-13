//
//  AUCNotchSpace.swift
//  AgentUsesComputer
//
//  Adapted from Boring Notch's CGSSpace wrapper.
//  Boring Notch source: https://github.com/TheBoredTeam/boring.notch
//  Original Parrot source is MPL-2.0: https://github.com/avaidyam/Parrot/
//

import AppKit

final class AUCNotchSpace {
    private let identifier: AUCNotchSpaceID

    var windows: Set<NSWindow> = [] {
        didSet {
            let remove = oldValue.subtracting(windows)
            let add = windows.subtracting(oldValue)

            AUC_CGSRemoveWindowsFromSpaces(
                AUC_CGSDefaultConnection(),
                remove.map(\.windowNumber) as NSArray,
                [identifier]
            )
            AUC_CGSAddWindowsToSpaces(
                AUC_CGSDefaultConnection(),
                add.map(\.windowNumber) as NSArray,
                [identifier]
            )
        }
    }

    init(level: Int = Int.max) {
        identifier = AUC_CGSSpaceCreate(AUC_CGSDefaultConnection(), 0x1, nil)
        AUC_CGSSpaceSetAbsoluteLevel(AUC_CGSDefaultConnection(), identifier, level)
        AUC_CGSShowSpaces(AUC_CGSDefaultConnection(), [identifier])
    }

    deinit {
        AUC_CGSHideSpaces(AUC_CGSDefaultConnection(), [identifier])
        AUC_CGSSpaceDestroy(AUC_CGSDefaultConnection(), identifier)
    }
}

@MainActor
final class AUCNotchSpaceManager {
    static let shared = AUCNotchSpaceManager()

    private let space = AUCNotchSpace(level: Int.max)

    private init() {}

    func attach(_ window: NSWindow) {
        space.windows.insert(window)
    }

    func detach(_ window: NSWindow) {
        space.windows.remove(window)
    }
}

private typealias AUCNotchConnectionID = UInt
private typealias AUCNotchSpaceID = UInt64

@_silgen_name("_CGSDefaultConnection")
private func AUC_CGSDefaultConnection() -> AUCNotchConnectionID
@_silgen_name("CGSSpaceCreate")
private func AUC_CGSSpaceCreate(_ cid: AUCNotchConnectionID, _ flag: Int, _ options: NSDictionary?) -> AUCNotchSpaceID
@_silgen_name("CGSSpaceDestroy")
private func AUC_CGSSpaceDestroy(_ cid: AUCNotchConnectionID, _ space: AUCNotchSpaceID)
@_silgen_name("CGSSpaceSetAbsoluteLevel")
private func AUC_CGSSpaceSetAbsoluteLevel(_ cid: AUCNotchConnectionID, _ space: AUCNotchSpaceID, _ level: Int)
@_silgen_name("CGSAddWindowsToSpaces")
private func AUC_CGSAddWindowsToSpaces(_ cid: AUCNotchConnectionID, _ windows: NSArray, _ spaces: NSArray)
@_silgen_name("CGSRemoveWindowsFromSpaces")
private func AUC_CGSRemoveWindowsFromSpaces(_ cid: AUCNotchConnectionID, _ windows: NSArray, _ spaces: NSArray)
@_silgen_name("CGSHideSpaces")
private func AUC_CGSHideSpaces(_ cid: AUCNotchConnectionID, _ spaces: NSArray)
@_silgen_name("CGSShowSpaces")
private func AUC_CGSShowSpaces(_ cid: AUCNotchConnectionID, _ spaces: NSArray)
