# App Store listing for GarageTracker

Copy each box into App Store Connect exactly. Apple's character limits are in brackets.

## App Information

| Field | Value |
| --- | --- |
| Name [30] | `GarageTracker` (if taken: `GarageTracker: Family & Cars`) |
| Subtitle [30] | `Family map, safety & car care` |
| Primary category | Navigation |
| Secondary category | Utilities |
| Content rights | No, it does not contain, show, or access third-party content |
| Age rating | Answer **No** / **None** to every question → **4+** |
| Bundle ID | `com.thepixlpirate.garagetracker` |
| SKU | `garagetracker-ios` |
| Price | Free (USD 0) |

## Version page

**Promotional text** [170] (you can change this any time without a review)

```
See your family on one map, get SOS and crash alerts, and keep every car in shape. No ads, no subscription, and your location is never sold. Everything is free.
```

**Description** [4000]

```
GarageTracker is a family locator and car care app that keeps your location private. Share where you are with the people you choose through your own iCloud. No ads, no subscription, nothing sold. Every feature is free.

YOUR FAMILY ON ONE MAP
• Everyone in your group on a live map, with their photo, battery and where they are: "Sam · At Home", "Alex · Home in 12 min"
• Make separate groups, like Family and Friends. People only see the others in their groups
• Invite with a link, a QR code or a short code
• Arrive and leave alerts for places like Home, Work and School, and you can mute any place
• Arrival and curfew alerts: "Jordan isn't at School by 8:00"
• Pause sharing or share only your rough area any time
• Apple Watch app: see your group and send an SOS from your wrist

SAFETY
• SOS: tap, and after a 10-second countdown your group gets an alert with where you are. It stays on their map until you say you're safe
• Call 911 or text your emergency contacts from the same screen
• Crash detection asks if you're OK after a hard impact, and alerts your group if you don't answer
• Low battery alerts, and "share my spot before my phone dies"
• Ring a family member's phone to help find it

YOUR GARAGE
• Add a vehicle by typing or scanning its VIN
• Log service, oil changes, tires and repairs with costs and shops
• Reminders by date or mileage, plus registration and insurance renewals
• Safety recall checks
• Fill-ups and MPG, with receipt scanning
• Miles from your drives keep the odometer up to date, so service reminders stay right
• Optional OBD2 plug-in: live data, check-engine codes in plain English, and every drive recorded with its route

PETS AND THINGS
• Pet profiles, and a missing-pet alert for your group
• Remember where you parked

OUR PRIVACY PROMISE
• No ads, ever
• No tracking, analytics or data collection of any kind
• Your location goes only to the people you choose, through your own iCloud. We can't see it
• Choose how long drives are kept, and delete everything with one tap
• No account with us, no subscription. Every feature is free

TRY IT FIRST
Tap "Try the demo" to explore with a made-up family and garage.

Continued use of GPS running in the background can decrease battery life.
```

> Apple expects that last sentence in apps that use background location.

**Keywords** [100]

```
family,locator,location,sharing,gps,sos,crash,safety,car,maintenance,obd2,mpg,oil,drive,teen
```

| Field | Value |
| --- | --- |
| Support URL | `https://github.com/thepixlpirate/GarageTracker/issues` |
| Marketing URL | `https://github.com/thepixlpirate/GarageTracker` |
| Privacy Policy URL | `https://github.com/thepixlpirate/GarageTracker/blob/main/docs/app-store/privacy-policy.md` |
| Copyright | `2027 PixlPirate` |
| Version | `1.0.0` |

**What's New in This Version**: not needed for the first version.

## App Privacy ("nutrition label")

Answer: **"No, we do not collect data from this app."**

Why that's right: Apple counts data as "collected" only when the developer (or companies working
with them) can get to it. GarageTracker keeps data on the phone, in the user's own iCloud (which
the developer can't read), or on a server the user runs themselves. Apple Maps, NHTSA and the
weather lookup are used in the moment and nothing is kept for the developer.

If App Review disagrees, change the answer to: **Precise Location** and **Name**, used for
**App Functionality**, **linked to the user**, **not used for tracking**.

## App Review Information

| Field | Value |
| --- | --- |
| Sign-in required | **No** (turn the switch off). Reviewers can use Demo mode. |
| Contact | Your name, phone number and email |

**Notes** (paste this):

```
GarageTracker is a private family locator and car care app. There is no account with the developer.

QUICK TEST: tap "Try the demo" on the first screen. Demo mode shows a made-up family on the map, a garage, drives, places, pets and a simulated OBD2 plug-in. Nothing is sent anywhere in Demo mode.

REAL USE: groups are shared through the user's own iCloud (CloudKit private database with CKShare). Tap "Get started", then invite someone with a link, QR code or short code. Testing a group needs two iPhones signed in to different Apple Accounts.

BACKGROUND LOCATION (UIBackgroundModes: location): keeps the user's group map up to date, records drives and where the car was parked, and adds drive miles to the car's odometer. Location goes only to the group the user chose, through their own iCloud. Users can pause sharing, share only a rough area, or turn location off in the app.

SAFETY: SOS and crash alerts go to the user's group in the app. The user can call 911 or text their own emergency contacts themselves from the SOS screen; the app never contacts emergency services on its own, and the crash screen says it can't detect every crash.

TIME SENSITIVE NOTIFICATIONS: used only for SOS, crash and arrival/curfew alerts from the user's group.

BLUETOOTH: optional OBD2 plug-ins (Bluetooth LE, ELM327-compatible) for live engine data and check-engine codes, and optional Bluetooth key finders for pets and items. bluetooth-central background mode lets it reconnect when the car starts.

DELETING DATA: Settings > Privacy and security > Delete everything removes all app data from the phone and the user's iCloud and takes them out of every group.

OPTIONAL SERVER: advanced users can connect their own self-hosted, open-source server instead of iCloud (https://github.com/thepixlpirate/GarageTracker). It isn't needed for any feature.

APPLE WATCH: the watch app shows the group's map and people and can send an SOS. It joins by scanning a QR code from the iPhone app.
```

## Screenshots

**iPhone:** upload the **6.9-inch** set (1320 × 2868 pixels). Apple shrinks them for smaller
iPhones, so one set is enough. Up to 10; use this order:

1. Map with the family (1-map)
2. Garage (2-garage)
3. A vehicle page (3-vehicle)
4. Drive (4-drive)
5. Welcome screen (6-welcome)
6. Settings (7-settings)

The GitHub "iPhone app" workflow makes these from Demo mode (see the guide, step 9).

**Apple Watch:** Apple needs at least one watch screenshot because the app includes a watch
app. Take them on your own watch: open GarageTracker on the watch and press the **side button
and Digital Crown together**. (Turn on Screenshots first in the Watch app on your iPhone:
General > Enable Screenshots.) They show up in your iPhone's Photos.
