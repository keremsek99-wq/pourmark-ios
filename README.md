# PourMark

[![iOS tests](https://github.com/keremsek99-wq/pourmark-ios/actions/workflows/ios-check.yml/badge.svg)](https://github.com/keremsek99-wq/pourmark-ios/actions/workflows/ios-check.yml)

SwiftUI · iPhone · iOS 17+ · 0.4.0

PourMark combines concrete sections into one estimate. It handles US and metric dimensions, waste allowances, ready-mix minimums, order increments, bag yields and delivery charges.

## Compare two quotes

1. Select **Try Cedar House · 3 sections**. Open **Quote** and save **R01** at **$1,397.83**.
2. In **Costs**, choose **Price by target margin**. Apply a 20% gross margin to the original cost of $1,215.50. The resulting quote is **$1,519.38**.
3. Save **R02**. Open **Compare revisions** and preview the original R01 client PDF.

Estimates, target pricing, up to 20 revisions per job and both PDF formats are free. **Supplier bids** is the optional Pro feature. Compare up to ten ready-mix offers per job by delivered cost. Applying an offer changes the working estimate only after confirmation.

Jobs stay on the device. Client PDFs show scope and pricing. Internal reports contain private costs and margins. Verify dimensions and supplier terms before ordering. Estimates use USD, exclude tax and cover one mix and delivery at a time.

## Run locally

1. Open [PourMark.xcodeproj](PourMark.xcodeproj) in Xcode on macOS. Select the **PourMark** scheme and an iPhone simulator running iOS 17 or later.
2. Press **⌘R** to run or **⌘U** to run the [XCTest suite](Tests).
3. To test the one-time Pro purchase locally, check **Edit Scheme → Run → Options → StoreKit Configuration** and select [Pro.storekit](Pro.storekit). Use **Restore purchases** to check access after relaunch.

For a separate Turkish browser demo, download [PourMark.html](preview/PourMark.html) and open it in a browser with JavaScript enabled. The demo and the iOS app have independent local data.

## Checks

Run `python3 tools/check.py` to validate the project and purchase configuration. GitHub Actions runs these checks and the XCTest suite on an iPhone simulator for pushes and pull requests to `main`.

With Node.js 22 or newer, run `node --test tools/*.test.cjs` for the browser demo tests. These tests use only built-in Node modules.
