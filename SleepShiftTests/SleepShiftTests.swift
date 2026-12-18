import Testing
import Foundation
@testable import SleepShift

@MainActor
struct ShiftPlanTests {
    var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }

    func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    @Test func earlierShiftSteps() {
        let plan = ShiftPlan(startMinute: 7 * 60 + 30, targetMinute: 6 * 60, stepMinutes: 10)
        #expect(plan.delta == -90)
        #expect(plan.isEarlier)
        #expect(plan.totalSteps == 9)
        #expect(plan.wakeMinute(forStep: 1) == 7 * 60 + 20)
        #expect(plan.wakeMinute(forStep: 9) == 6 * 60)
        #expect(plan.wakeMinute(forStep: 20) == 6 * 60) // clamps at target
    }

    @Test func lastStepIsPartial() {
        let plan = ShiftPlan(startMinute: 7 * 60, targetMinute: 6 * 60 + 35, stepMinutes: 10)
        #expect(plan.totalSteps == 3)
        #expect(plan.wakeMinute(forStep: 3) == 6 * 60 + 35)
    }

    @Test func laterShiftAcrossMidnight() {
        let plan = ShiftPlan(startMinute: 23 * 60 + 50, targetMinute: 0 * 60 + 20, stepMinutes: 15)
        #expect(plan.delta == 30)
        #expect(!plan.isEarlier)
        #expect(plan.wakeMinute(forStep: 1) == 5)
    }

    @Test func bedtimeWrapsToPreviousEvening() {
        let plan = ShiftPlan(startMinute: 6 * 60, targetMinute: 5 * 60, stepMinutes: 10, sleepMinutes: 480)
        #expect(plan.bedtimeMinute(forStep: 1) == 21 * 60 + 50)
    }

    @Test func upcomingMorningsHoldOrAdvance() {
        let plan = ShiftPlan(startMinute: 7 * 60, targetMinute: 6 * 60, stepMinutes: 10)
        let now = date(2026, 12, 18, 22, 0)

        let held = plan.upcomingMornings(from: now, currentStep: 2, count: 3, holdStep: true, calendar: calendar)
        #expect(held.map(\.step) == [2, 2, 2])
        #expect(held[0].date == date(2026, 12, 19, 6, 40))
        #expect(held[2].date == date(2026, 12, 21, 6, 40))

        let moving = plan.upcomingMornings(from: now, currentStep: 5, count: 4, holdStep: false, calendar: calendar)
        #expect(moving.map(\.step) == [5, 6, 6, 6])
        #expect(moving[0].date == date(2026, 12, 19, 6, 10))
        #expect(moving[1].date == date(2026, 12, 20, 6, 0))
    }

    @Test func firstMorningIsTodayIfStillAhead() {
        let plan = ShiftPlan(startMinute: 7 * 60, targetMinute: 6 * 60, stepMinutes: 10)
        let now = date(2026, 12, 18, 5, 0)
        let first = plan.upcomingMornings(from: now, currentStep: 1, count: 1, holdStep: true, calendar: calendar)
        #expect(first[0].date == date(2026, 12, 18, 6, 50))
    }

    @Test func dstSpringForwardKeepsWallClock() {
        let plan = ShiftPlan(startMinute: 7 * 60, targetMinute: 6 * 60, stepMinutes: 10)
        let now = date(2027, 3, 13, 22, 0) // DST starts Mar 14 2027 in New York
        let mornings = plan.upcomingMornings(from: now, currentStep: 1, count: 2, holdStep: true, calendar: calendar)
        #expect(mornings[0].date == date(2027, 3, 14, 6, 50))
        #expect(mornings[1].date == date(2027, 3, 15, 6, 50))
    }

    @Test func rebasedPlanStartsOnTodaysTime() {
        let earlier = ShiftPlan.rebased(currentMinute: 7 * 60 + 10, targetMinute: 5 * 60 + 30, stepMinutes: 15)
        #expect(earlier.wakeMinute(forStep: 1) == 7 * 60 + 10)
        #expect(earlier.wakeMinute(forStep: earlier.totalSteps) == 5 * 60 + 30)

        let later = ShiftPlan.rebased(currentMinute: 6 * 60, targetMinute: 7 * 60, stepMinutes: 10)
        #expect(later.wakeMinute(forStep: 1) == 6 * 60)
        #expect(later.wakeMinute(forStep: 2) == 6 * 60 + 10)
    }

    @Test func widgetSnapshotSwitchesToCheckInAfterAlarm() {
        let alarm = date(2026, 12, 19, 7, 10)
        var snap = WidgetSnapshot.empty
        snap.hasProgram = true
        snap.upcoming = [alarm, date(2026, 12, 20, 7, 10)]
        #expect(snap.checkInDue(at: date(2026, 12, 19, 7, 0)) == nil)
        #expect(snap.checkInDue(at: date(2026, 12, 19, 7, 30)) == alarm)
        #expect(snap.nextAlarm(after: date(2026, 12, 19, 7, 30)) == date(2026, 12, 20, 7, 10))
        #expect(snap.checkInDue(at: date(2026, 12, 20, 2, 0)) == nil) // window closed
    }
}
