# Getting GarageTracker onto the App Store

Plain steps, in order. Everything you copy and paste (store text, review notes) is in
[listing.md](listing.md). The privacy policy is [privacy-policy.md](privacy-policy.md).

Think of it like opening a shop: the **developer account** is your business license, **App
Store Connect** is the shop front, **Xcode** packs the boxes and ships them, and **Apple's
review** is the inspector who checks the shop before it opens.

**Time it takes:** about an afternoon of clicking spread over a few days, plus 1 to 3 days for
Apple's review.

---

## What you need

- Your **MacBook** with the latest **Xcode** (free, from the Mac App Store).
- An **Apple Developer Program** membership: $99 a year.
- Your **iPhone** (and Apple Watch, for its screenshots).
- A **second iPhone** with a different Apple Account, to test groups (a family member's is fine).

---

## Step 1: Join the Apple Developer Program

1. Go to <https://developer.apple.com/programs/enroll/> and sign in with your Apple Account.
2. Choose **Individual**. Your own name shows as the seller on the App Store. (An Organization
   shows a company name, but needs a D-U-N-S number and takes longer.)
3. Pay the $99. Approval usually takes a day or two; you'll get an email.
4. Find your **Team ID**: <https://developer.apple.com/account> → **Membership details**. It's 10
   letters and numbers.
5. **Send me the Team ID.** I'll put it in the project so signing works.

## Step 2: Get the project onto your Mac

Once (in the Terminal app):

```sh
brew install xcodegen
git clone https://github.com/thepixlpirate/GarageTracker.git
cd GarageTracker/ios
xcodegen
open GarageTracker.xcodeproj
```

Later, to get my newest changes: `cd GarageTracker && git pull && cd ios && xcodegen`, then open
the project again.

## Step 3: Let Xcode set up signing and iCloud

1. In Xcode, click **GarageTracker** (blue icon) at the top of the left list.
2. For each of the targets **GarageTracker**, **GarageTrackerWidgets** and
   **GarageTrackerWatch**: open **Signing & Capabilities**, tick **Automatically manage
   signing**, and pick your team.
3. Xcode registers everything with Apple for you: the app id, the iCloud container
   (`iCloud.com.thepixlpirate.garagetracker`), the app group for widgets, and notifications. If a
   red error says something isn't registered, click **Try Again**.

## Step 4: Run it on your iPhone and set up iCloud (important)

iCloud has two copies: a **practice** copy (Development) used when you run from Xcode, and a
**real** copy (Production) used by TestFlight and the App Store. The real copy starts empty, so
we have to copy the setup over once, or groups won't work for anyone.

1. Plug in your iPhone, pick it at the top of Xcode, and press **▶ Run**. (First time: on the
   iPhone, turn on **Settings → Privacy & Security → Developer Mode**.)
2. In the app, use every iCloud feature once so iCloud learns about it:
   - Tap **Get started**, make a group, and **invite** someone (get the link and the short code).
   - Join from the second iPhone (run it from Xcode on that phone too).
   - Add a **place**, send a real **SOS** (warn the other person first) and tap "I'm safe", mark a **pet missing**
     and found, **ring** the other phone, and pair your **Apple Watch** with its QR code.
3. Go to <https://icloud.developer.apple.com> → **CloudKit Database** → pick
   `iCloud.com.thepixlpirate.garagetracker`.
4. Click **Deploy Schema Changes…** → **Deploy**. That copies the setup to the real copy. It
   doesn't copy anyone's data.

Do step 4 again any time I tell you an update added a new kind of iCloud record.

### Adding a new kind of record by hand

If you don't run the app from Xcode, add new kinds of record yourself in the **Development**
copy, then do step 4. In the CloudKit Console, open **Schema** → **Record Types** → **+**, type the
name, then add each field with **+** and its type:

**CarItem** (shared vehicles: "Who can see this")
- `kind`: String
- `fp`: String
- `data`: Encrypted Bytes
- `thumb`: Encrypted Bytes

**CarShare** (the note that opens a shared vehicle on someone's phone)
- `for`: String
- `fromName`: String
- `at`: Date/Time
- `car`: Encrypted String
- `url`: Encrypted String

Save each one, then **Deploy Schema Changes…** → **Deploy**.

## Step 5: Create the app in App Store Connect

1. Go to <https://appstoreconnect.apple.com> → **Apps** → **+** → **New App**.
2. Fill in:
   - Platforms: **iOS**
   - Name: **GarageTracker** (if taken: `GarageTracker: Family & Cars`)
   - Primary language: **English (U.S.)**
   - Bundle ID: **com.thepixlpirate.garagetracker**
   - SKU: **garagetracker-ios**
   - User access: **Full Access**
3. Click **Create**.

## Step 6: Upload the app from Xcode

1. At the top of Xcode pick **Any iOS Device (arm64)** instead of your phone.
2. Menu **Product → Archive**. It takes a few minutes, then the **Organizer** window opens.
3. Click **Distribute App → App Store Connect → Distribute**. Xcode handles the certificates.
4. Wait for an email that the build finished processing (10 to 30 minutes).

Every upload needs a higher build number. I raise it for you with each update.

## Step 7: Test it with TestFlight first

1. In App Store Connect open the app → **TestFlight**.
2. Under **Internal Testing** click **+**, make a group called `Family`, add yourself.
3. Install the **TestFlight** app on your iPhone and accept the invite.
4. Use it for a few days: groups, invites, SOS, places, the watch, battery life.
5. To add family members who aren't on your developer account, use **External Testing**
   (Apple does a quick check first, about a day). This is also the best real test that iCloud
   works between different people.

## Step 8: Fill in the store page

In App Store Connect, open the app and copy everything from [listing.md](listing.md):

1. **App Information**: subtitle, categories, content rights, age rating.
2. **Pricing and Availability**: **Free**; pick countries (or all).
3. **App Privacy**: paste the privacy policy URL, then **Get Started → No, we do not collect
   data**, then **Publish**.
4. **iOS App → 1.0 Prepare for Submission**:
   - Screenshots (Step 9).
   - Promotional text, description, keywords, support URL, marketing URL, copyright.
   - **Build**: click **+** and pick the build you uploaded.
   - **App Review Information**: turn **Sign-in required** off, add your contact info, paste
     the review notes.
   - **Version Release**: "Manually release this version" lets you pick the launch day.

## Step 9: Screenshots

**iPhone:**
1. On GitHub: **Actions → iPhone app → Run workflow → Run workflow**.
2. When it's done (about 30 minutes), open the run and download **screenshots** at the bottom.
3. Unzip, and drag them into **iPhone 6.9" Display** in the order listed in listing.md.

**Apple Watch** (needed because the app has a watch app):
1. In the **Watch** app on your iPhone: **General → Enable Screenshots** on.
2. Open GarageTracker on the watch and press the **side button and Digital Crown** together.
3. The pictures land in your iPhone's Photos. Upload 2 or 3 under **Apple Watch**.

## Step 10: Submit

Click **Add for Review**, then **Submit for Review**. Apple usually answers in 1 to 3 days.

If they reject it, the message names a rule. The usual ones for an app like this:

| What Apple says | What it means | What to do |
| --- | --- | --- |
| **2.1 Information Needed** | They couldn't test something | Point them to **Try the demo**. For groups, say it needs two Apple Accounts and offer a video. |
| **2.5.4 / 5.1.1 Background location** | They want to see why it's needed | Reply with the location paragraph from the review notes. If they want a video, screen-record your group's map updating while the other phone drives. |
| **5.1.1(v) Account deletion** | They want a way to delete data | Point them to **Settings → Privacy and security → Delete everything**. |
| **5.1.2 Data use** | Questions about the privacy label | Reply that data stays on the phone or in the user's own iCloud, which the developer can't access. |
| **4.5.4 Notifications** | They question Time Sensitive alerts | Reply that they're only used for SOS, crash, and arrival/curfew alerts. |

Answer in **App Store Connect → Resolution Center**. You only upload again if they ask for a
change (send it to me and I'll fix it).

## Extra: let SOS and crash alerts sound on silent (Critical Alerts)

The app's "Bypass Focus and silent mode" switch needs Apple's **Critical Alerts** permission.
Without it, SOS and crash alerts still break through Focus (Time Sensitive), but not the mute
switch.

1. Ask Apple: <https://developer.apple.com/contact/request/notifications-critical-alerts-entitlement/>
   Say: "GarageTracker is a family safety app. Only SOS and possible-crash alerts from a user's own
   group use critical alerts, and users opt in with a switch. All other alerts are normal."
2. When Apple approves it, tell me. I'll add the permission to the app (adding it before approval
   stops the app from building for the App Store).

## Step 11: Launch, then updates

- Once approved, click **Release This Version**.
- For an update: I push the changes and raise the version number. You `git pull`, run
  `xcodegen`, **Archive → Distribute** (Step 6), then in App Store Connect click **+** next to
  **iOS App**, write "What's New", pick the build, and submit.

## Later: upload from GitHub automatically

Once everything works, GitHub can do Step 6 for you on every release. It needs an **App Store
Connect API key** (App Store Connect → Users and Access → Integrations). Tell me when you want
it and I'll set it up.
