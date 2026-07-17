//
//  OmniBLEPumpManager+PodLoan.swift
//  OmniBLE
//
//  PODLOAN — the pod-loan ("Sport Mode" watch handoff) feature's OmniBLE
//  surface, ringfenced in this one file wherever Swift allows.
//
//  WHAT THIS IS: the phone can deliberately LEND its pod to an Apple Watch
//  running a standalone loop. Lending means the phone stops bidding for the
//  pod's BLE connection (so the watch holds it uncontested) without touching
//  pod state, pairing, or keys; reclaiming re-arms the standing connection.
//  The release survives relaunches (persisted flag) so a phone reboot mid-loan
//  cannot steal the pod back from the watch.
//
//  COMPLETE FOOTPRINT — audit the whole feature with:  grep -rn "PODLOAN" .
//   • This file — the PumpConnectionLendable conformance and all behavior.
//   • OmniBLEPumpManager.swift — setState and podComms promoted
//     private→internal so this file can mutate state and drive the BLE
//     layer; the init-time restore of a persisted release. All tagged PODLOAN.
//   • OmniBLEPumpManagerState.swift — podState setter promoted
//     private(set)→internal(set) for the C5 record truncation. Tagged.
//   • OmniBLEPumpManagerState.swift — the persisted `podConnectionReleased`
//     flag (declaration, default, decode, encode, debug line). Tagged.
//   • PumpManager/PodComms.swift — releaseConnection()/rearmConnection():
//     the BLE-layer disarm/re-arm of the standing auto-connect. Tagged.
//   • Bluetooth/BluetoothManager.swift — updateConnections() materializes and
//     scans for auto-connect IDs (re-)added while powered on, which a reclaim
//     needs. Tagged.
//   • (LoopKit fork) DeviceManager/PumpManager.swift — declares the
//     PumpConnectionLendable protocol the Loop app talks to.
//
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//

import Foundation
import LoopKit

// MARK: - PumpConnectionLendable (PODLOAN)

extension OmniBLEPumpManager: PumpConnectionLendable {

    /// True while the pod's connection is deliberately released (on loan).
    public var isConnectionReleased: Bool {
        return state.podConnectionReleased
    }

    /// Deliberately stop bidding for the pod's BLE connection so another
    /// controller (the watch) can hold it uncontested. Pod state, pairing and
    /// keys are untouched; persisted across relaunches. Reverse: reclaimConnection().
    public func releaseConnection() {
        let handedOverAt = Date()
        setState { (state) in
            state.podConnectionReleased = true
            // C5 (loan-boundary accounting): close this phone's RECORD of a
            // running temp basal at the handover stamp. The pod keeps
            // physically running the temp until the watch's first command
            // supersedes it — that gap window is deliberately unjournaled and
            // is covered by the hand-back odometer audit (positive deviations
            // entered into IOB, negative logged; the safe direction either
            // way). Without this truncation the mutable dose entry finalizes
            // at its full programmed extent and OVERLAPS the watch journal's
            // entries for the same wall-clock window — double-counting the
            // deviation (a pre-workout zero-temp, the common state at
            // handoff, was double-subtracted from IOB).
            if let tempBasal = state.podState?.unfinalizedTempBasal, !tempBasal.isFinished(at: handedOverAt) {
                state.podState?.unfinalizedTempBasal?.cancel(at: handedOverAt)
            }
        }
        podComms.releaseConnection()
    }

    /// Resume bidding for the pod's BLE connection after a loan ends. The
    /// standing connect re-arms; the session re-establishes on next contact and
    /// the next status poll resynchronizes state.
    public func reclaimConnection() {
        setState { (state) in
            state.podConnectionReleased = false
        }
        podComms.rearmConnection()
    }
}
