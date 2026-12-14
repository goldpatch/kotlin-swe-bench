# Implement the issue(s) in thunderbird/thunderbird-android:

## Issue: EOY Appeal — Remove First Appeal Data Entries and Reset

The first donation appeal was broken. We replaced the logic but, in an effort not to display any additional appeals to someone who may have seen one years ago, we left it in place with a migration strategy. This may have caused a bug that prevents all donation appeals from displaying.

Fix this by removing the old database entries. This will allow us to potentially show the 2 original appeals and clears the way for the EOY appeal.

If possible, preserve the second appeal. That is, if the user has already seen the second appeal, we don't need to re-show them the first, because we'll know they had already seen it. This could happen for beta users who used the app enough in the past few weeks to see both appeals already.

Also remove logic that requires a minimum activity level. Simplify it to be entirely based on install time.

AC:
- Old data for donation appeal cleared
- Clear the user to see new appeals if they haven't already
- Remove the 30 minute usage time limit, as it sometimes doesn't trigger a recording of the usage time due to a race condition with closing the app
- Update tests to ensure it works with the new logic and the old data is no longer used
- Create a migration strategy to delete the old data from a user's device since we don't want to waste their storage space and won't need that data again

## Issue: EOY Appeal — Add Logic for 3rd Appeal

It's still undecided how long after the second appeal displays that this one should. However, we can add the logic and placeholders to display the third donation appeal after the first two, and after a predefined amount of usage.

AC:
- Logic added to decide whether or not to display a third appeal is created
- Tests are updated to account for this third appeal
- Use the existing appeal design to test it. Adding the newly created design and dialog is out of scope for this ticket

## Issue: EOY Appeal — Create New Design

Add the new design elements and copy for the third donation appeal. Have it display when the logic from the first one is created.

AC:
- New design is added and displays when conditions are met for the third donation appeal

## Issue: RuntimeException in FundingReminder

Google Play Store report for TfA 25.0b2. The donation appeal dialog can crash if triggered as a result of state loss, for example when the device is rotated while a message is open:

```
Caused by java.lang.IllegalStateException: Can not perform this action after onSaveInstanceState
  at androidx.fragment.app.FragmentManager.checkStateLoss (FragmentManager.java:1862)
  at androidx.fragment.app.DialogFragment.show (DialogFragment.java:502)
  at net.thunderbird.feature.funding.common.ui.reminder.FundingReminderDialog.show (FundingReminderDialog.kt:10)
  at net.thunderbird.feature.funding.common.ui.reminder.FundingReminder.showFundingReminderDialog (FundingReminder.kt:145)
  at net.thunderbird.feature.funding.common.ui.reminder.FragmentLifecycleObserver$createFragmentLifecycleCallback$1.onFragmentDetached (FragmentLifecycleObserver.kt:41)
  at androidx.fragment.app.FragmentLifecycleCallbacksDispatcher.dispatchOnFragmentDetached (FragmentLifecycleCallbacksDispatcher.kt:271)
```

## Interface

The tests use these declarations:

- `FundingConfig(reminderReferenceTimestamp: Long?, lastFundingReminderShownTimestamp: Long?, fundingReminderCount: Int?)` replaces the current two-field class; `DEFAULT` keeps every field `null`
- `FundingConfigKeys.REMINDER_REFERENCE_TIMESTAMP: ConfigKey.LongKey` and `FundingConfigKeys.LAST_FUNDING_REMINDER_SHOWN: ConfigKey.LongKey` are new; the current activity-amount key is kept as `FundingConfigKeys.DEPRECATED_LAST_FUNDING_REMINDER_SHOWN_ACTIVITY_AMOUNT`; `FUNDING_REMINDER_COUNT` is unchanged
- `net.thunderbird.app.common.feature.funding.configstore.FundingConfigMigration()` keeps its no-argument constructor and `migrate(currentVersion, newVersion, current)`, returning `ConfigMigrationResult.Migrated(updated, keysToRemove)` or `ConfigMigrationResult.NoOp`
- In `FundingSettings`: `setReminderReferenceTimestamp(timestamp: Long)` and `setReminderShownTimestamp(timestamp: Long)` become `suspend`
- `FundingReminderContract.Dialog.show(fragmentManager: FragmentManager, headerRes: Int?, bodyRes: Int?)`
- `FundingReminder(activityProvider, settings, fragmentObserver, dialog, clock, scope)`: the `activityCounterObserver` parameter is removed; the others keep their names
- `com.fsck.k9.preferences.migration.StorageMigrationTo32(db: SQLiteDatabase, migrationsHelper: StorageMigrationHelper)` with `fun migrateK9FundingRemoval()`
- `net.thunderbird.feature.funding.common.ui.reminder.FragmentLifecycleObserver(targetFragmentTag)` keeps its constructor and `register(fragmentManager) { }`
- The reminder tests stay in the `feature:funding:googleplay` unit-test source set and use its existing fakes (`FakeActivityProvider`, `FakeFragmentLifecycleObserver`, `FakeFundingSettings`); keep those files where they are

## Requirements

- `FundingConfigMigration.migrate` returns `NoOp` when `currentVersion == newVersion` or when `newVersion == 1`; migrating from version 1 or lower to 2 returns `Migrated` whose `updated` config holds reference timestamp `0L`, last-shown timestamp `0L` and count `0` regardless of the stored values (the merged change does not keep the count of users who already saw the second appeal), and whose `keysToRemove` contains the deprecated activity-amount key
- The funding config store reads and writes the reference timestamp, the last-shown timestamp and the count under the three `FundingConfigKeys` above
- `FundingReminder.registerReminder` waits until `settings.isReady()`; when the reference timestamp is `0`, it stores the clock's current time as the reference; appeal `n` (1, 2 or 3) is shown when the shown count equals `n - 1`, the reference timestamp is not `0`, and `base + n × FUNDING_REMINDER_DELAY_MILLIS <= now`, where `base` is the reference timestamp for the first appeal and the shown timestamp for the others; showing an appeal stores `now` as the shown timestamp and increments the count; once the count reaches 3 nothing is registered
- `StorageMigrationTo32.migrateK9FundingRemoval()` removes `fundingReminderReferenceTimestamp`, `fundingReminderShownTimestamp` and `fundingActivityCounterInMillis` from the legacy preferences storage, and `StorageMigrations` runs it for storage versions below 32
- `FragmentLifecycleObserver` invokes the registered callback when a fragment with the target tag is detached and the fragment manager's state has not been saved; not for other tags, and not while the activity is being recreated
