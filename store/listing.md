# PourMark App Store page (US English, draft)

| Field | Text | Length |
|---|---|---|
| Name | PourMark: Concrete Calculator | 29/30 |
| Subtitle | Ready-mix bids & slab quotes | 28/30 |
| Keywords | cement,yard,footing,column,estimator,contractor,bag,volume,cubic,patio,driveway,stairs,truck,rebar | 98/100 |
| Promotional text | The lowest price per yard is not always the cheapest pour. Compare suppliers with minimum orders and delivery fees included. | 124/170 |
| Category | Business, then Productivity | |
| Copyright | 2026 Kerem Şekerci | |
| Privacy | Data Not Collected | |
| Privacy policy | https://keremsek99-wq.github.io/privacy/pourmark.html | |

## Description

Work out how much concrete to order, what it costs delivered, and what to charge.

PourMark is a concrete calculator and estimate builder for small contractors who price in US dollars. Enter the dimensions, add your rates, and turn the numbers into a client PDF.

FREE
• Slabs, footings, columns, stairs and curbs, in feet and inches or metric
• Up to 50 sections in one order, each with its own allowance
• Ready-mix or bags, with minimum orders, rounding and delivery
• Rebar, forms, labor and markup, or a price from your target margin
• A client PDF with your logo that hides your costs and markup
• An internal PDF for your team
• Quote revisions you can compare
• Three saved jobs

POURMARK PRO
One payment. No subscription.
• Compare up to 10 ready-mix suppliers per job, ranked by delivered cost
• Save as many jobs as you need

PRIVATE
No account, no ads, no tracking. Your jobs and prices stay on your iPhone unless you share them.

GOOD TO KNOW
Quantities and prices are estimates based on the numbers you enter. PourMark does not place orders, check supplier prices or design structures. Confirm the order with your supplier and follow your plans and local code. Tax is not included.

## Screens

| # | Frame | Screen |
|---|---|---|
| 1 | Cheapest yard price? | bids |
| 2 | Know what to order | calculator |
| 3 | Price for your margin | margin |
| 4 | Send a clean quote | pdf |
| 5 | Reuse your rates | job |

`python3 store/render.py <folder>` renders 1320 x 2868 frames from `frames.html`.
Run the `App Store screens` workflow to capture the screens again. Names and prices are fictional.
The sample job is 24 x 16 ft, 4 in thick, 10% allowance: 5.21 yd³ needed.

| Supplier | Rate | Billed | Delivery | Delivered cost |
|---|---|---|---|---|
| North Ready Mix | 145 USD | 6 yd³ | 180 USD | 1,050.00 USD |
| South Concrete | 158 USD | 5.25 yd³ | 0 USD | 829.50 USD |
