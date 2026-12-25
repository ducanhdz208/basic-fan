import Foundation
final class MockDriver: FanDriver {
    var begins = 0
    var finishes = 0
    var actions: [FanAction] = []
    var failApply = false
    var failRestore = false
    func begin() throws { begins += 1 }
    func apply(_ action: FanAction) throws {
        actions.append(action)
        if failApply { throw FanFailure(message: "Fan 2 write failed") }
    }
    func finish() throws {
        finishes += 1
        if failRestore { throw FanFailure(message: "restore failed") }
    }
}
@main struct EngineTests {
    static func main() {
        var count = 0
        func check(_ value: Bool, _ description: String) {
            guard value else { fatalError(description) }; count += 1
        }
        let d = MockDriver(); var supply = PowerSupply.ac; var thermal = false; var celsius: Double? = 50
        let e = FanEngine(driver: d, power: { supply }, hot: { thermal }, temperature: { celsius })
        let a = UUID(), b = UUID()
        check(e.update(owner: a, mode: "pluggedIn", percent: 50, suspended: false, now: 0) == "PLUGGED_IN", "AC status")
        check(d.actions.last == .atLeast(rpm: 2000, boost: 0), "Both-fan driver receives the RPM floor")
        check(e.update(owner: b, mode: "automatic", percent: 0, suspended: false, now: 1).hasPrefix("ERROR"), "Second client cannot stop owner")
        e.disconnect(b); check(d.finishes == 0, "Unrelated disconnect does not restore owner's session")
        supply = .battery; e.tick(now: 1)
        check(d.actions.last == .automatic && e.status == "BATTERY", "Unplug restores Automatic")
        supply = .ac; e.tick(now: 2)
        check(d.actions.last == .atLeast(rpm: 2000, boost: 0) && d.begins == 1, "Replug reuses authorized session")
        thermal = true; e.tick(now: 3)
        check(d.actions.last == .automatic && e.status == "THERMAL", "Hot fallback")
        thermal = false
        _ = e.update(owner: a, mode: "pluggedIn", percent: 0, suspended: true, now: 4)
        check(d.actions.last == .automatic && e.status == "PAUSED", "Sleep notification restores")
        _ = e.update(owner: a, mode: "pluggedIn", percent: 0, suspended: false, now: 5)
        check(d.actions.last == .atLeast(rpm: 2000, boost: 0), "Wake resumes")
        e.tick(now: 12)
        check(d.finishes == 1 && e.status == "AUTOMATIC", "Missing heartbeat restores")
        _ = e.update(owner: a, mode: "manual", percent: 60, suspended: false, now: 13)
        check(d.begins == 2 && d.actions.last == .percent(60), "New session after lease expiry")
        e.disconnect(a)
        check(d.finishes == 2 && e.status == "AUTOMATIC", "App quit disconnect restores")
        _ = e.update(owner: a, mode: "pluggedIn", percent: 0, suspended: false, now: 14)
        check(e.update(owner: a, mode: "arbitrary", percent: 0, suspended: false, now: 15).hasPrefix("ERROR"), "Unknown mode rejected")
        check(d.finishes == 3, "Invalid command cancels own active session")
        for invalid in [-1.0, 101, Double.nan, .infinity] {
            check(e.update(owner: a, mode: "manual", percent: invalid, suspended: false, now: 16).hasPrefix("ERROR"), "Invalid percentage rejected")
        }
        d.failApply = true
        check(e.update(owner: a, mode: "manual", percent: 50, suspended: false, now: 17).contains("Fan 2 write failed"), "Hardware error propagated")
        check(d.finishes == 4, "Partial hardware failure restores both fans through driver")
        d.failApply = false
        _ = e.update(owner: a, mode: "manual", percent: 50, suspended: false, now: 18)
        d.failRestore = true; e.disconnect(a)
        check(e.status.hasPrefix("ERROR"), "Failed restoration remains an error")
        let old = d.finishes; e.tick(now: 19)
        check(d.finishes == old + 1, "Cleanup failure retries without a client")
        d.failRestore = false; e.tick(now: 20)
        check(e.status == "AUTOMATIC", "Recovery clears pending cleanup")
        check(!e.requiresService, "Idle helper needs no timer")
        check(e.update(owner: a, mode: "pluggedIn", percent: 50, rpm: 2800, suspended: false, now: 21) == "PLUGGED_IN", "Custom target accepted")
        check(d.actions.last == .atLeast(rpm: 2800, boost: 0), "Custom target reaches driver")
        let beforeHeartbeat = d.actions.count
        _ = e.update(owner: a, mode: "pluggedIn", percent: 50, rpm: 2800, suspended: false, now: 22)
        check(d.actions.count == beforeHeartbeat, "Unchanged heartbeat does not reapply target")
        _ = e.update(owner: a, mode: "pluggedIn", percent: 50, rpm: 3100, suspended: false, now: 23)
        check(d.actions.last == .atLeast(rpm: 3100, boost: 0), "Editing RPM takes effect immediately")
        check(e.requiresService, "Active session keeps watchdog")
        check(e.update(owner: a, mode: "pluggedIn", percent: 50, rpm: .infinity, suspended: false, now: 24).hasPrefix("ERROR"), "Helper rejects nonfinite RPM")
        check(!e.requiresService, "Invalid RPM cancels session and watchdog")
        check(e.update(owner: a, mode: "pluggedIn", percent: 50, rpm: 1540, suspended: false, now: 25) == "PLUGGED_IN", "Cool Mac holds the minimum")
        check(d.actions.last == .atLeast(rpm: 1540, boost: 0), "Cool Mac runs at the floor")
        celsius = 100
        for now in stride(from: 27.0, through: 35, by: 2) {
            _ = e.update(owner: a, mode: "pluggedIn", percent: 50, rpm: 1540, suspended: false, now: now); e.tick(now: now)
        }
        check(d.actions.last == .atLeast(rpm: 1540, boost: 1) && e.status == "PLUGGED_IN_COOLING", "100°C reaches full speed within ten seconds")
        celsius = nil; e.tick(now: 36)
        check(d.actions.last == .automatic && e.status == "NO_TEMPERATURE", "Lost sensors restore Automatic")
        celsius = 100; e.tick(now: 37)
        check(d.actions.last == .atLeast(rpm: 1540, boost: 1), "Recovered hot sensors resume at full speed")
        // Manual ends when the Mac stays hot, and stays off until it is asked for again.
        func manual(_ now: Double) -> String { e.update(owner: a, mode: "manual", percent: 30, suspended: false, now: now) }
        e.disconnect(a); celsius = 50
        check(manual(40) == "MANUAL" && d.actions.last == .percent(30), "Cool manual session")
        celsius = 96; _ = manual(42); e.tick(now: 42)
        check(e.status == "MANUAL", "A short spike keeps manual")
        celsius = 90; _ = manual(44); e.tick(now: 44)
        celsius = 96; _ = manual(46); e.tick(now: 46); _ = manual(48); e.tick(now: 48)
        check(e.status == "MANUAL", "Cooling down restarts the hot timer")
        var finishes = d.finishes; _ = manual(50); e.tick(now: 50)
        check(e.status == "MANUAL_HOT" && d.finishes == finishes + 1 && !e.requiresService, "Sustained heat ends manual and restores Automatic")
        let begins = d.begins
        check(manual(51) == "MANUAL_HOT" && d.begins == begins && !e.requiresService, "The next heartbeat cannot restart manual")
        celsius = 50
        check(manual(52) == "MANUAL" && d.begins == begins + 1, "Manual can be turned on again")
        thermal = true; finishes = d.finishes; e.tick(now: 53)
        check(e.status == "MANUAL_HOT" && d.finishes == finishes + 1, "Thermal pressure ends manual at once")
        thermal = false
        check(e.update(owner: a, mode: "pluggedIn", percent: 0, rpm: 1540, suspended: false, now: 54) == "PLUGGED_IN", "Switching mode after a heat stop works")
        e.disconnect(a); thermal = true
        check(manual(55) == "MANUAL_HOT" && !e.requiresService, "Manual is refused under thermal pressure")
        thermal = false
        check(manual(56) == "MANUAL", "A refusal is reported only once")
        supply = .battery; celsius = nil; e.tick(now: 57)
        check(d.actions.last == .automatic && e.status == "NO_TEMPERATURE", "Manual without sensors is Automatic, on battery too")
        print("\(count) helper lifecycle checks passed. No hardware writes.")
    }
}
