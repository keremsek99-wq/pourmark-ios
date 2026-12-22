# PourMark

[![iOS tests](https://github.com/keremsek99-wq/pourmark-ios/actions/workflows/ios-check.yml/badge.svg)](https://github.com/keremsek99-wq/pourmark-ios/actions/workflows/ios-check.yml)

SwiftUI · iPhone · iOS 17+ · 0.8.0 (8)

PourMark combines concrete sections into one estimate. It handles US and metric dimensions, waste allowances, ready-mix minimums, order increments, bag yields and delivery charges.

## Estimate a slab

1. On the opening calculator, select **Slab** and **US**. Replace the example dimensions with a length of 18 ft, width of 9 ft and thickness of 4 in. Set **Extra allowance** to 10%.
2. The slab needs 2 yd³ net. Tap **Continue with 2.2 yd³** to open **Costs**. The quantity includes the allowance and precedes supplier minimums and rounding.
3. Enter **Job name (required to save)**, choose **Ready-mix** and enter **Rate per yd³**. Add delivery or labor as needed. Tap **Quote details** to review the total, then **Save**.

## Resume or price the next job

The **Last saved** card opens the latest valid job made with your own measurements. Select **Add supply rate** to finish pricing or **Review quote** to check the current client total and preview the PDF. The order reflects supplier minimums and rounding or the whole bag count. Search includes the highlighted job. Examples stay in the list.

Choose **New job with these rates** to start a separate estimate with the same units, prices, supplier terms and markup. Check delivery and minimums for the new site. Client and business details, logos, sections, labor, saved bids and revisions stay with the original. **Quick pour** starts fresh after a calculator job is saved, keeping only the unit system.

The calculator and three saved jobs are free, including target pricing, up to 20 revisions per job and both PDF formats. Examples do not count.

Jobs stay on the device. Client PDFs hide internal costs and markup. Check the report type before sharing. Each estimate covers one mix and delivery in USD before tax.

## Try Supplier bids

In **Costs**, tap **Compare supplier bids**. Switch between **Compare before delivery** and **Include delivery** to see why the lower unit price can lead to a higher delivered cost. The example is free. Tap **Continue free** to leave it.

The Pro offer appears once, after the first priced quote is saved. **Continue free** returns to your jobs.

A one-time Pro purchase (USD 19.99) removes the saved job limit and compares up to ten ready-mix offers per job. Applying a bid to the working estimate requires confirmation.

A pending approval stays visible when you close and reopen the offer during the session. If a request was declined, the recheck only looks for existing access. It does not initiate another purchase.

## Run locally

1. Open [PourMark.xcodeproj](PourMark.xcodeproj) in Xcode on macOS. Select the **PourMark** scheme and an iPhone simulator running iOS 17 or later.
2. Press **⌘R** to run or **⌘U** to run the [XCTest suite](Tests).
3. To simulate the one-time purchase, open **Edit Scheme → Run → Options → StoreKit Configuration** and select [Pro.storekit](Pro.storekit). Use **Restore purchases** to check access after relaunch.

For a return visit in an iOS Simulator Debug build, add `--preview-return` under **Edit Scheme → Run → Arguments**. This uses fictional jobs in a temporary folder and leaves your regular jobs untouched. Remove the argument to see your own jobs again.

Open the downloaded [Turkish browser demo](preview/PourMark.html) with JavaScript enabled. It stores data separately from the iOS app.

## App Store review requests

Only the first priced save of a job counts. Quantity-only saves, later revisions of an already priced job and jobs based on examples are excluded. The app checks eligibility when you close the editor.

The [review logic](Sources/ProAccess.swift) requires four completions at least 30 seconds apart and 24 hours since the first. It pauses for 15 minutes in the current session after viewing an offer or interacting with checkout and waits for a quiet moment with no keyboard, modal or purchase in progress. Requests are limited to one per version, at least 120 days apart, and three per rolling year. StoreKit decides whether to show a prompt. TestFlight suppresses it.

## Checks

`--preview-limit` opens the screen where the free edition ends.

Run `python3 tools/check.py` to validate the project and StoreKit settings. Test the browser demo with `node --test tools/*.test.cjs` on Node.js 22+.

On pushes and pull requests to `main`, the [iOS workflow](.github/workflows/ios-check.yml) runs both checks, verifies an unsigned iPhone Release archive and runs XCTest on a simulator. The `PourMark-launch` artifact keeps four screenshots for 14 days. `PourMark.png` shows first launch, `PourMark-return.png` shows a return visit and `PourMark-pro.png` shows the Pro example. To open that screen directly, pass `--preview-pro` to a Debug build in Simulator.

## Release checks and internal testing

Before external testing, verify the app record for `com.keremsekerci.pourmark` and the non-consumable product `com.keremsekerci.pourmark.pro` in App Store Connect. Xcode’s local catalog applies only to Debug launches.

Run the [TestFlight workflow](.github/workflows/testflight.yml) manually on `main`. Restrict the `testflight` environment to `main` with a trusted reviewer before adding these credentials.

| Environment secret | Value |
| --- | --- |
| `IOS_DIST_P12_BASE64` | Apple Distribution certificate and private key as base64-encoded PKCS#12 |
| `IOS_DIST_P12_PASSWORD` | Password for the PKCS#12 file |
| `PROFILE_APP_BASE64` | Base64-encoded App Store provisioning profile for this app and certificate |
| `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8_BASE64` | Team App Store Connect API key ID, issuer ID and base64-encoded private key for upload only |

Use an unused build number. `export-only` verifies the signed archive, exports an IPA and discards it. `upload-internal` sends the build to Apple for internal testing. Check processing and manage testers in App Store Connect. The workflow neither invites testers nor submits to App Review.

**First device check** — Use the three-section example, compare two bids and reopen the original quote PDF. Verify that the client PDF excludes private costs.
