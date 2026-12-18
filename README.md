# SleepShift

An iPhone app that moves your wake-up time toward a goal a few minutes at a time, using AlarmKit for real system alarms and SwiftData for history. Requires iOS 26+.

## How it works

1. **Onboarding** asks why you want to change, your usual and goal wake times (earlier *or* later, midnight-safe), how much sleep you need, your pace (5 / 10 / 15 min per day), and how check-ins should work. It ends with a plan preview and asks for alarm and notification permission.
2. **A rolling queue of 7 alarms** is kept with the system at all times. Each alarm has **I'm up** (records when you stopped it) and **Snooze** (re-rings in 9 minutes, counted).
3. **Morning check-in**: after an alarm rings, the home screen (and a notification 20 min later) asks whether you got up: *Up on time*, *Up, but late*, *Slept through*, or *Rest day*, plus how rested you feel.
   - On time → the next alarms move one step closer.
   - Late / slept through → hold the step. Two slept-through mornings in a row ease back one step.
   - Rest day → no change, streak kept.
   - With "Wait for my check-in" off, the plan keeps moving each day unless you report a miss.
   - Mornings left unanswered for 18 hours are logged as "No check-in".
4. **Wind-down reminder** (optional) 30 minutes before the bedtime that gives you your sleep goal before each alarm.
5. **Home** shows the next alarm, suggested bedtime, progress, streak, earliest finish date, how rested you've felt, and the upcoming queue. **Goals & settings** lets you change the goal, pace, sleep need and reminders (progress is kept), pause, or end and start over. **History** lists every morning.

## Widgets

`SleepShiftWidgets` (Home Screen small/medium, Lock Screen inline/circular/rectangular) shows the next alarm and bedtime. Once an alarm rings it switches to a **Check in** state for 18 hours; tapping it opens `sleepshift://checkin`. The app shares a `WidgetSnapshot` (in `Shared/`) through the App Group `group.com.prokopik.SleepShift`. On first device build, let Xcode's automatic signing register the App Group for both targets.

## Code map

- `Models/ShiftPlan.swift`: pure scheduling math (steps, upcoming mornings, bedtimes). Unit-tested in `SleepShiftTests`.
- `Managers/SleepShiftManager.swift`: program lifecycle, alarm queue, check-ins and progression rules.
- `Alarms/AlarmLog.swift`: persisted queue plus what happened while each alarm rang (shared with the alarm button intents).
- `Intents/AlarmIntents.swift`: the I'm up / Snooze buttons.
- `Managers/ReminderScheduler.swift`: check-in and wind-down notifications.

## Testing

- Debug builds have a hammer menu: compressed timing (alarms minutes apart) and "Pretend the next alarm just rang" to exercise check-ins without waiting until morning.
- Real alarm delivery and the lock-screen buttons need a physical device.
