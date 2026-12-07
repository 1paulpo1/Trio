import ApexCore
@testable import ApexKit
import LoopKit
import Testing

@Suite("Apex pump alarms", .serialized) struct ApexPumpAlarmTests {
    @Test("Known alarm codes have their pump names") func knownCodes() {
        #expect(ApexPumpAlarm(code: 3).title == "Apex: button error")
        #expect(ApexPumpAlarm(code: 3).body == "The pump reports a button error. Clear the alarm on the pump.")
        #expect(ApexPumpAlarm(code: 5).title == "Apex: pump battery depleted")
        #expect(ApexPumpAlarm(code: 5).body == "Replace the pump battery now.")
        #expect(ApexPumpAlarm(code: 13).title == "Apex: reservoir empty")
        #expect(ApexPumpAlarm(code: 13).body == "Change the reservoir now.")
        #expect(ApexPumpAlarm(code: 14).title == "Apex: daily limit reached")
        #expect(ApexPumpAlarm(code: 14).body == "The pump's daily insulin limit has been reached. Check the pump.")
    }

    @Test("Unconfirmed codes stay generic") func unknownCodes() {
        for code in [1, 2, 8] {
            let alarm = ApexPumpAlarm(code: code)
            #expect(alarm.title == "Apex: pump alarm (code \(code))")
            #expect(alarm.body == "The pump reports alarm code \(code). Check the pump and clear the alarm.")
            #expect(!alarm.title.localizedCaseInsensitiveContains("occlusion"))
            #expect(!alarm.body.localizedCaseInsensitiveContains("occlusion"))
        }
    }

    @Test("An alarm is issued and retracted under its code") func issueAndRetract() {
        let alerts = ApexAlerts()
        var issued: [LoopKit.Alert] = []
        var retracted: [LoopKit.Alert.Identifier] = []
        alerts.issue = { issued.append($0) }
        alerts.retract = { retracted.append($0) }

        alerts.pumpAlarm(code: 13)

        let identifier = LoopKit.Alert.Identifier(
            managerIdentifier: "ApexTruCare",
            alertIdentifier: "pumpAlarm-13"
        )
        #expect(issued.count == 1)
        #expect(issued[0].identifier == identifier)
        #expect(issued[0].interruptionLevel.rawValue == "critical")
        #expect(issued[0].foregroundContent?.title == "Apex: reservoir empty")

        alerts.dismissPumpAlarm(code: 13)
        #expect(retracted == [identifier])
    }
}

@Suite("Apex pump alarm lifecycle", .serialized) struct ApexPumpAlarmLifecycleTests {
    private final class AlertLog {
        var issued: [LoopKit.Alert] = []
        var retracted: [LoopKit.Alert.Identifier] = []
    }

    private func makeManager(state: ApexManagerState = ApexManagerState()) -> (ApexPumpManager, AlertLog) {
        let manager = ApexPumpManager(state: state)
        manager.settings.update { $0.onboarded = true }
        let log = AlertLog()
        manager.alerts.issue = { log.issued.append($0) }
        manager.alerts.retract = { log.retracted.append($0) }
        return (manager, log)
    }

    private func makeStatus(activeAlarmCodes: [Int]) -> ApexStatusV1 {
        ApexStatusV1(
            activeProfileIndex: 0,
            clockSeconds: 0,
            reservoirUnits: 100,
            deliveredTodayUnits: 0,
            lastStop: nil,
            tbrElapsedMinutes: 0,
            scheduledBasalRate: 0.65,
            suspended: false,
            locked: false,
            tbrActive: false,
            tbrRate: 0,
            tbrMode: 0,
            activeAlarmCodes: activeAlarmCodes,
            tbrDurationMinutes: 0,
            batteryBars: 4
        )
    }

    @Test("Only changes are issued and retracted") func delta() {
        #expect(ApexPumpAlarmDelta.between(old: [13], new: [13]) == .init(issued: [], retracted: []))
        #expect(ApexPumpAlarmDelta.between(old: [], new: [3, 13]) == .init(issued: [3, 13], retracted: []))
        #expect(ApexPumpAlarmDelta.between(old: [3, 13], new: [13]) == .init(issued: [], retracted: [3]))
        #expect(ApexPumpAlarmDelta.between(old: [13], new: [5, 13]) == .init(issued: [5], retracted: []))
    }

    @Test("A repeated status does not duplicate an alert") func repeatedStatus() {
        let (manager, log) = makeManager()
        manager.driver.pumpState.applyStatus(makeStatus(activeAlarmCodes: [13]), raw: [], readAtMs: 1000)
        manager.driver.pumpState.applyStatus(makeStatus(activeAlarmCodes: [13]), raw: [], readAtMs: 2000)
        #expect(log.issued.map(\.identifier.alertIdentifier) == ["pumpAlarm-13"])
        #expect(manager.settings.state.activePumpAlarmCodes == [13])
    }

    @Test("A relaunch keeps an unchanged alarm without reissuing it") func relaunchKeepsActiveAlarm() {
        var state = ApexManagerState()
        state.activePumpAlarmCodes = [13]
        let restored = ApexManagerState(rawState: state.rawState)!
        #expect(restored.activePumpAlarmCodes == [13])
        let (manager, log) = makeManager(state: restored)
        manager.driver.pumpState.applyStatus(makeStatus(activeAlarmCodes: [13]), raw: [], readAtMs: 1000)
        #expect(log.issued.isEmpty)
        #expect(log.retracted.isEmpty)
        #expect(manager.settings.state.activePumpAlarmCodes == [13])
    }

    @Test("A relaunch retracts an alarm that cleared while stopped") func relaunchRetractsClearedAlarm() {
        var state = ApexManagerState()
        state.activePumpAlarmCodes = [13]
        let restored = ApexManagerState(rawState: state.rawState)!
        let (manager, log) = makeManager(state: restored)
        manager.driver.pumpState.applyStatus(makeStatus(activeAlarmCodes: []), raw: [], readAtMs: 1000)
        #expect(log.issued.isEmpty)
        #expect(log.retracted.map(\.alertIdentifier) == ["pumpAlarm-13"])
        #expect(manager.settings.state.activePumpAlarmCodes == [])
    }

    @Test("A cleared alarm is retracted") func clearedAlarm() {
        let (manager, log) = makeManager()
        manager.driver.pumpState.applyStatus(makeStatus(activeAlarmCodes: [13]), raw: [], readAtMs: 1000)
        manager.driver.pumpState.applyStatus(makeStatus(activeAlarmCodes: []), raw: [], readAtMs: 2000)
        #expect(log.issued.map(\.identifier.alertIdentifier) == ["pumpAlarm-13"])
        #expect(log.retracted.map(\.alertIdentifier) == ["pumpAlarm-13"])
    }

    @Test("A reappearing alarm is issued again") func reappearingAlarm() {
        let (manager, log) = makeManager()
        manager.driver.pumpState.applyStatus(makeStatus(activeAlarmCodes: [13]), raw: [], readAtMs: 1000)
        manager.driver.pumpState.applyStatus(makeStatus(activeAlarmCodes: []), raw: [], readAtMs: 2000)
        manager.driver.pumpState.applyStatus(makeStatus(activeAlarmCodes: [13]), raw: [], readAtMs: 3000)
        #expect(log.issued.map(\.identifier.alertIdentifier) == ["pumpAlarm-13", "pumpAlarm-13"])
    }

    @Test("Forgetting the pump clears onboarding and ignores a later status") func forgottenPump() {
        let (manager, log) = makeManager()
        manager.driver.pumpState.applyStatus(makeStatus(activeAlarmCodes: [5]), raw: [], readAtMs: 1000)
        manager.forgetPump()
        #expect(!manager.isOnboarded)
        #expect(manager.settings.state.activePumpAlarmCodes == [])
        #expect(log.retracted.map(\.alertIdentifier) == ["pumpAlarm-5"])

        manager.driver.pumpState.applyStatus(makeStatus(activeAlarmCodes: [5]), raw: [], readAtMs: 2000)
        #expect(log.issued.map(\.identifier.alertIdentifier) == ["pumpAlarm-5"])
        #expect(log.retracted.map(\.alertIdentifier) == ["pumpAlarm-5"])
    }
}
