# Implement the issue(s) in thunderbird/thunderbird-android:

## Issue: Donation Appeal — New Database Entries

The new donation appeal will not replace the existing one, but will instead display a set amount of time after the initial introduction donation appeal has been displayed. That means we have to track the time that it has been displayed separately to ensure that we're only showing it once and only after the other one has displayed.

AC:
- Add a database entry for the new funding reminder shown timestamp, likely `secondaryFundingReminderShownTimestamp`, or something less verbose
- Add all accessors and modifiers to the `FundingSettings` classes that use this
- Ensure we can read/write the value to shared preferences

## Issue: Donation Appeal — New Donation Display Logic

The new donation appeal popup should display after 30 minutes of in-app usage after the first one has displayed.
We'll need new logic to define how this works. We'll have to ensure that:

- The first popup has already displayed
- The user has used the app for 30 minutes after it has shown

We can use the existing popup UI for now to build and test this feature.

This should be registered with the current donation popup so we can track it alongside it.

We will also use the newly created secondary donation appeal shown shared preference entry to track if/when this has been displayed

AC:
- New display logic has been created
- Existing popup UI will display after 30 minutes of active usage after the first one has displayed
- A future ticket will create the new UI, this is out of scope for this ticket. We're using the current UI just to create the logic layer while the new UI is being finalized. This will also make testing easier
- Create new tests to ensure we trigger this second alert at the right time.

## Issue: Donation Appeal — Fix Current Implementation

The donation appeal currently doesn't display for most if not all of our users. This was due to a race condition: the funding reminder is initialized in `onCreate()`, before the `ActivityProvider` reliably points to the resumed activity.

However, fixing the race alone is a _quick fix_. The real issue is that while there was a race condition with the activity observer, we also are creating multiple instances of the observer. This makes it impossible to display the next appeal, as the activity counter is being reset. While it might help track a single appeal, it may not work if the activity isn't saved before it's reset again, and resetting it could reset it in the database, as there's no protection to ensure this value can only increment.

The fix for this is multi-fold. We could ensure there's only one instance of the activity observer that is resetting this value. We could also make sure to move this value out of the long-deprecated k9.kt class and into a data store, where we could apply better logic to it, including that the number should only ever be able to increment up.

## Interface

The tests use these declarations:

- `net.thunderbird.feature.funding.api.FundingConfig(lastFundingReminderShownActivityAmount: Long, fundingReminderCount: Int)`: a data class with `companion object { val DEFAULT }` holding `0L` and `0`
- `net.thunderbird.feature.funding.api.FundingConfigKeys`: an object with `val LAST_FUNDING_REMINDER_SHOWN_ACTIVITY_AMOUNT: ConfigKey.LongKey` and `val FUNDING_REMINDER_COUNT: ConfigKey.IntKey`
- `net.thunderbird.feature.funding.api.FundingConfigStore : ConfigStore<FundingConfig>`
- `net.thunderbird.app.common.feature.funding.configstore.DefaultFundingConfigStore(id: ConfigId, provider: ConfigBackendProvider, scope: CoroutineScope)`: a `FundingConfigStore`; the tests read `config` and call `update { }` from `ConfigStore`
- In `FundingSettings`: `fun getLastReminderShownActivityAmount(): Long`, `suspend fun setLastReminderShownActivityAmount(activityInMillis: Long)`, `fun getReminderShownCount(): Int`, `suspend fun setReminderShownCount(count: Int)`, `suspend fun incrementReminderShownCount()`
- `FundingReminder` gains a constructor parameter `scope: CoroutineScope`; the other parameters keep their names
- The `app-common` unit tests use `net.thunderbird.core.configstore.testing.TestConfigBackend`, so `app-common` needs `testImplementation(projects.core.configstore.testing)`

## Requirements

- `DefaultFundingConfigStore` exposes `FundingConfig.DEFAULT` until a value is stored, and `update` receives the stored value or `DEFAULT` when nothing is stored
- `FundingReminder.registerReminder` shows the first reminder only when the shown timestamp is `0`, the reference timestamp plus the 7-day delay has passed, the activity counter has reached the 30-minute minimum, the last-reminder activity amount is `0` and the shown count is `0`
- It shows the second reminder only when the shown timestamp is not `0`, the shown count is `1` and the activity counter has reached the last-reminder activity amount plus the 30-minute minimum
- Whenever a reminder is shown, it writes the current time to the shown timestamp, the current activity counter to the last-reminder activity amount and increments the shown count, launching the suspending writes in the injected `scope`; when no reminder is shown, nothing is written
