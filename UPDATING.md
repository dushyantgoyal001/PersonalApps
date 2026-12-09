# Updating the apps on your iPhone

Apps are signed with a free Apple account. Each install stops working after 7 days. The timer in each app shows the time left. Reinstall before it reaches zero.

**Never delete the app from the phone first.** Deleting erases its data. Installing over the old app keeps the data.

## What you need

- A Mac with Xcode and `xcodegen` installed.
- The iPhone connected by cable, unlocked, with Developer Mode on.
- Your phone's device id. Run `xcrun devicectl list devices` and copy the id of your iPhone. The examples below use `DEVICE_ID`.

## Option 1: Manual

### Habits

```
cd Habits
xcodegen generate
xcodebuild -project Habits.xcodeproj -scheme Habits -destination 'id=DEVICE_ID' -derivedDataPath /tmp/habits-dev -allowProvisioningUpdates build
xcrun devicectl device install app --device DEVICE_ID /tmp/habits-dev/Build/Products/Debug-iphoneos/Habits.app
xcrun devicectl device process launch --device DEVICE_ID com.dushyant.habits
```

### Fitness

```
cd FitnessTracker
xcodegen generate
xcodebuild -project FitnessTracker.xcodeproj -scheme FitnessTracker -destination 'id=DEVICE_ID' -derivedDataPath /tmp/fitness-dev -allowProvisioningUpdates build
xcrun devicectl device install app --device DEVICE_ID /tmp/fitness-dev/Build/Products/Debug-iphoneos/FitnessTracker.app
xcrun devicectl device process launch --device DEVICE_ID com.dushyant.fitness
```

Launch fails with "Locked" if the phone is locked. The install still works.

### Check the new expiry

After building, run this on the built app. The date should be about 7 days away:

```
security cms -D -i /tmp/fitness-dev/Build/Products/Debug-iphoneos/FitnessTracker.app/embedded.mobileprovision | plutil -extract ExpirationDate raw -
```

If the date is not about 7 days away, Xcode reused an old signing profile. Move the app's profiles out of `~/Library/Developer/Xcode/UserData/Provisioning Profiles/` and build again. Xcode makes a fresh one. Move them, don't delete them, so you can put them back.

### Habits on the Mac

```
cd Habits
xcodebuild -project Habits.xcodeproj -scheme Habits -destination 'platform=macOS' -derivedDataPath /tmp/habits-mac -allowProvisioningUpdates build
pkill -x Habits; rm -rf /Applications/Habits.app
cp -R /tmp/habits-mac/Build/Products/Debug/Habits.app /Applications/ && open /Applications/Habits.app
```

## Option 2: Ask an LLM (Claude Code or similar)

Open the repo folder in your coding assistant and paste this:

> Reinstall the Habits and Fitness apps on my connected iPhone. Follow UPDATING.md. Install over the old app and do not delete it, because that erases my data. After building, check that the profile expiry is about 7 days away. If it is not, move the old profile out of Xcode's Provisioning Profiles folder and rebuild. Tell me the new expiry date when done.

To also change the app, add what you want, for example: "Then add X to the Today screen, rebuild and reinstall."

## Notes

- Do this every 6 days or so. Do not wait for the timer to reach zero.
- Habits and Fitness each have their own timer and their own expiry.
- If the build asks you to sign in or trust something, open Xcode once, sign in to your Apple account under Settings → Accounts, then run the commands again.
- On the phone, if you see "Untrusted Developer", go to Settings → General → VPN & Device Management and trust your account.
