import ApexCore
@testable import ApexKit
import Foundation
import LoopKit
import Testing
@testable import Trio

@Suite("Apex reservoir on the home screen", .serialized) struct ApexReservoirTests {
    private func makeManager(onboarded: Bool) -> ApexPumpManager {
        let manager = ApexPumpManager(state: ApexManagerState())
        if onboarded {
            manager.settings.update { $0.onboarded = true }
        }
        return manager
    }

    private func makeStatus(reservoirUnits: Double) -> ApexStatusV1 {
        ApexStatusV1(
            activeProfileIndex: 0,
            clockSeconds: 0,
            reservoirUnits: reservoirUnits,
            deliveredTodayUnits: 0,
            lastStop: nil,
            tbrElapsedMinutes: 0,
            scheduledBasalRate: 0.65,
            suspended: false,
            locked: false,
            tbrActive: false,
            tbrRate: 0,
            tbrMode: 0,
            activeAlarmCodes: [],
            tbrDurationMinutes: 0,
            batteryBars: 4
        )
    }

    @Test("No reservoir until a pump is paired") func noPump() {
        let pump: PumpManager = makeManager(onboarded: false)
        #expect(pump.currentReservoir == nil)
    }

    @Test("No reservoir before the first status") func noStatus() {
        let pump: PumpManager = makeManager(onboarded: true)
        #expect(pump.currentReservoir == nil)
    }

    @Test("A reported reservoir reaches the home bridge") func reportedReservoir() {
        let manager = makeManager(onboarded: true)
        manager.driver.pumpState.applyStatus(makeStatus(reservoirUnits: 161.9), raw: [], readAtMs: 1000)
        let pump: PumpManager = manager
        #expect(pump.currentReservoir == Decimal(161.9))
    }

    @Test("An empty reservoir is zero, not unknown") func emptyReservoir() {
        let manager = makeManager(onboarded: true)
        manager.driver.pumpState.applyStatus(makeStatus(reservoirUnits: 0), raw: [], readAtMs: 1000)
        let pump: PumpManager = manager
        #expect(pump.currentReservoir == Decimal(0))
    }

    @Test("A removed pump has no reservoir") func removedPump() {
        let manager = makeManager(onboarded: true)
        manager.driver.pumpState.applyStatus(makeStatus(reservoirUnits: 100), raw: [], readAtMs: 1000)
        manager.forgetPump()
        let pump: PumpManager = manager
        #expect(pump.currentReservoir == nil)
    }
}
