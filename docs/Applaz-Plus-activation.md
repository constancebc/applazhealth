# Applaz Plus activation

App Store name: **Applaz - Goals Delivered**. Subtitle: **Reach your goals**.
The iPhone home-screen display name remains Applaz. The existing three-bar logo shape is retained; its pigment is black.

## App Store Connect

1. Complete Paid Apps agreements, banking and tax information. Create an auto-renewable subscription in a subscription group, product ID `299`, duration **one week**, US price **$2.99**. If there are existing subscribers, review their subscription group before creating another group; this implementation preserves verified legacy ad-free access without granting AI credits.
2. Add an introductory offer: **one week free**, available to eligible customers. Apple determines eligibility. Users must confirm an actual subscription purchase through Apple to start the trial. Dismissing the welcome screen grants no credits.
3. Add localized subscription name and description, review screenshot, review account and notes. Complete App Privacy disclosures for Firebase account/private notebook storage and selected content sent to OpenAI. Publish an accurate app privacy policy URL; use Apple's standard EULA unless supplying custom terms. The in-app AI privacy screen describes selected content and offers consent/revocation.
4. In Users and Access → Integrations, create an App Store Server API key; securely retain issuer ID, key ID and private `.p8` key. Find the numeric App Store app ID. Never put private keys in the iOS app or Git.
5. Test purchase, trial eligibility, pending/canceled purchase, restore, expiration, refund/revocation and account ownership with StoreKit sandbox/TestFlight before review. Subscription review and approval are required before production availability. The paywall stays disabled until backend readiness is enabled.

## Firebase / OpenAI

The existing project remains **applaz-32772**, bundle **com.applaz**. Existing Realtime Database users/notes and photo uploader remain in place.

1. In this Firebase project create a **separate named Firestore database `applaz-wellness`**. Deploy `functions/wellness/firestore.rules` to that database only: all direct client reads and writes are denied. Do not replace the existing default database or its rules. Cloud Functions access this private database with the Admin SDK and authenticated Firebase UID.
2. Use Node 22; run `npm ci`, `npm test` and `npm run lint` in `functions`. Set secret values with Firebase CLI: `OPENAI_API_KEY`, `APPLE_IAP_PRIVATE_KEY`, `APPLE_IAP_KEY_ID`, `APPLE_IAP_ISSUER_ID`. The OpenAI project needs Responses API access to `gpt-5.6-luna`, a billing method and spending alerts. Keep all secrets out of Git.
3. Set environment `APPLE_APP_ID` to the numeric ID for the app. Verified sandbox purchases are available to any signed-in account; no test UID allowlist is required. Sandbox has a lifetime cap of 10 real AI credits per original purchase, so accelerated renewals cannot produce unlimited paid API calls.
4. Deploy only new functions initially: `wellnessStatus`, `wellnessSync`, `wellnessChatSync`, `wellnessConsent`, `subscriptionAccess`, `wellnessAI`, `deletePrivateWellness`, `deleteDisabledPrivateWellness`. Readiness is disabled by default. After testing set `WELLNESS_ENABLED=true` and redeploy. The client checks readiness before enabling purchase. Configure Firestore TTL on privateAccounts/*/requests `expiresAt` to discard AI response caches after about one day. Raw meal images are not stored in the public Storage bucket.
5. Set server max instance and billing alerts appropriate to launch volume. The per-account transaction ledger protects the AI allowance; it does not cap all Firebase infrastructure expenses, fraudulent signups, acquisition cost or taxes. Fresh Apple status is checked before AI calls. A purchased original transaction can bind to only one Firebase UID. Account deletion removes private notebook data; an ownership/spend ledger binding is retained to prevent recycling a receipt.
6. Real payment and API verification require your configured accounts. Building the app alone does not activate a subscription. Apple-localized currencies and prices are accepted for verified product 299. USD margin examples do not guarantee the same margin in every storefront after local taxes and exchange rates.

## Usage economics (estimates, not a profit guarantee)

Model price used: input **$0.20/million tokens**, output **$1.20/million tokens**. Text input byte limits plus max 600 output tokens keep normal calls inside a reserved **$0.004 per credit**. Low-detail photo requests reserve two credits ($0.008). No tools, search or extra paid model calls are enabled. Prices and model availability must be checked again before activation.

- Trial: **10 credits total**, maximum planned AI reserve **$0.04/person**, whether used on text or photos. No credits for merely installing/skipping the paywall. 10,000 full trials reserve **$400** of AI cost, plus Firebase infrastructure. This is acquisition expense with zero trial revenue; it cannot have a 50% margin.
- Paid: **100 credits/week**, maximum planned AI reserve **$0.40/week**. Text chat, insights and typed meal estimates cost one credit; photo meal estimates cost two. A verified new billing transaction resets credits; restoring the same transaction does not. Concurrent requests reserve atomically before calling the provider. Failed/timeout requests may be billable and keep the reservation.
- At $2.99 gross and a conservative 30% Apple commission, proceeds are $2.093 before taxes/refunds. Preserving half of gross ($1.495) leaves $0.598 for variable costs. $0.40 AI reserve plus an illustrative $0.10 infrastructure allowance leaves $0.098 cushion. A 15% Apple fee improves this, but enrollment/eligibility is not assumed. Total business margin can be lower.

### 10,000 trials, 80% fail to convert after week one

Assuming 20% convert to the first charged week: 2,000 × $2.99 = **$5,980 gross**; after 30% Apple fee **$4,186**. Subtract trial AI $400, paid-week AI $800 and illustrative paid-user infrastructure $200: **$2,786 remains** before trial infrastructure, marketing, development, taxes, refunds and fixed overhead. This covers those modeled AI costs; it does not prove business break-even. 80% churn after an already-paid week is a different cohort calculation.

Ignoring all overhead, AI-only break-even requires 10,000 × $0.04 ÷ ($2.093 − $0.40) = about **237 paying users (2.37% conversion)**. Including $0.10 per paying user makes that about **252 (2.52%)**. Nonconverting-user hosting and acquisition costs increase it.

## Official references

- [Apple subscriptions and disclosures](https://developer.apple.com/app-store/subscriptions/)
- [Apple purchase interface guidance](https://developer.apple.com/design/human-interface-guidelines/apple-in-app-purchase)
- [Apple server verification library](https://github.com/apple/app-store-server-library-node)
- [OpenAI model and pricing](https://developers.openai.com/api/docs/models/gpt-5.6-luna)
- [Apple standard EULA](https://www.apple.com/legal/internet-services/itunes/dev/stdeula/)

## Validation completed locally

The iPhone simulator build passes. Eleven backend policy tests pass, and ESLint passes. A simulator UI test passed checking private Start Here visibility, daily checklist toggling, persistence across app termination/relaunch, and saving a reviewed manual meal into the daily diary. Preview fixtures contain local sample content, not production user data.

Live Apple purchase/restore/refund verification, OpenAI responses, cross-device private sync and actual food-photo estimates remain unverified until the accounts, product and secrets above are configured. The paywall is disabled until readiness is enabled. Do not treat these local checks as a production payment test. Confirm the Support/report email (currently info@whirlpost.co) before publishing.

## Notebook AI and mockup features

Ask my notebooks reads both the signed-in user’s existing regular notebooks and health notebooks. The regular-notebook index is read-only; existing Firebase note data is not migrated. Inline chat is present on the notebook home, notebook detail, and note editor. Saved chats, their source links, and charts are stored privately per account; cloud history requires deploying wellnessChatSync. Users can resume, start new, or delete conversations.

Charts use recorded checklist, milestone, confirmed meal, or explicitly numeric note values. The model selects a supplied metric; it cannot invent chart values. Daily, weekly, and monthly insights filter different calendar periods. Health templates include goal deadlines and milestones, weekly reflections, recurring routines, workout weekdays, sets/reps, session notes, and rich text/photos. Creative-project templates are excluded.

New notebooks default to Public with an explicit privacy choice. Start Here stays private. Explicitly public health notes publish only a sanitized current snapshot into a managed Realtime Database category; meal logs, dated reflections, and AI conversations remain private. Sharing uses separate revisions so stale edits cannot undo a privacy change. Deployment and live Firebase validation are required before relying on this publication path.

Local simulator checks passed checklist progress, goal milestones, daily/weekly/monthly controls, the regular editor’s inline composer with keyboard, saved conversation/chart persistence across relaunch, health-template creation with Private selection and note deletion menus, and Newsfeed Read more / private-copy actions. Test fixtures use isolated sample records while Firebase is offline. Live AI responses and cross-device sync are still activation checks, not locally verified results.

Final visual verification also caught and fixed a Guest notice overlay and duplicated safe-area inset on the standalone notebook tab bar. The additional simulator check passed scrollable guest registration, inline AI availability, and bottom-menu icon height.

## Mockup coverage update — build 1.0.14 (5)

New notebook offers Blank notebook, Health & fitness goals, Daily wellness, Daily workout, Food diary, and Fitness training. Both creators preserve the selected template; the UIKit template chooser preserves an explicit Private selection. Creative-project templates are excluded. Existing notebook titles/content are preserved.

Food diary notebooks now expose the confirmed daily tally and meal-entry action directly. The public-note viewer provides the same private-copy and note-scoped AI actions as Newsfeed. A copy always goes into a private Saved notes notebook, including when a public notebook has the same name. Compact chat uses aligned message bubbles and contextual input prompts. Standalone health screens carry a bottom menu with reserved layout space; screens inside the existing social tabs keep their native menu. Insights retains the selected period when returning from saved charts.

Targeted simulator checks passed for template definitions/choices, private-copy collision handling, meal-entry access, public-note copy/AI actions, template privacy retention, bottom-menu navigation/content clearance, and saved-chart navigation with Monthly selection retained. Preview charts use local sample records and labeled preview AI replies; these checks do not validate live OpenAI, Apple billing, or real-account Firebase operations.

The public wellnessStatus endpoint at the URL configured in the app returned HTTP 404 during the November 25 readiness check. The new backend is not available to the app at that address. This check does not test the existing Firebase authentication, photo storage, or social database. Subscriber policy tests pass locally; live enforcement requires backend deployment and verified Apple/OpenAI setup.

## Final insights design verification — build 1.0.14 (6)

The notebook overview now combines consistency, the recorded-values trend, Find my patterns and the inline AI composer in one card. Charts use a lilac line, outlined points, soft area shading and short date labels. Exact values remain available in Recorded values. Saved chats, New chat and AI privacy preferences remain in the AI options menu. The notebook list no longer reserves empty section spacing above the overview.

The final simulator build succeeded. Both targeted UI checks passed: the notebook overview composer fits above the bottom menu and remains usable with the keyboard; Monthly insights and saved-chart navigation retain their selected period and recorded-value disclosure. This design pass changes presentation, not Firebase configuration, billing limits or stored user data.

Refreshed App Store artwork is in AppStoreAssets/Health-Refresh. It uses native iPhone and iPad layouts with fictional offline sample records. The backend activation requirements above still apply; screenshot creation does not activate purchases, OpenAI or cloud sync.

## Reference layout corrections — build 1.0.14 (7)

The new-notebook form uses labeled Name, Template, Layout and Visibility rows, one full-width Create action, and the existing-notebook dropdown. Template choices use a compact anchored list with a selected checkmark. Both creation entry points share the same UIKit form, so template and privacy behavior remain consistent. Descriptions are available as template accessibility hints rather than taking space above the fields.

Checklist editors retain their notebook, editable title and Text/Checklist selector, with a contextual template badge. Inline AI charts are shorter on phones and source names can be expanded. These are presentation changes; existing notebook data, AI scope, purchase gating and server credit policy are preserved. Offline preview conversations are labeled sample data and do not demonstrate live OpenAI activation.


## Template dropdown refinement — build 1.0.14 (8)

The template dropdown now follows the reference's flat rows, subtle separators, lilac selection band and trailing checkmark. Rows are 48 points high with 17-point text and separate reserved space for the checkmark. The field's down-chevron is pinned to its trailing edge. Short display labels (Goals, Routine checklist, Workout checklist) do not rename stored notebook titles or change template identifiers. Public remains the default; explicit privacy choices and existing creation handlers are retained.

Manifestation screens shown in the chat are concept mockups only. No manifestation tools or generated concept images are included in the app.

The build and focused simulator UI check passed. Verification covered opening after keyboard entry, row spacing, selected-state indication, outside dismissal, privacy retention across template changes, and notebook creation. Fresh native previews are in DesignPreviews/dropdown-refinement.


## Translucent large actions — build 1.0.14 (9)

Create Notebook and the large authentication, subscription and meal-confirmation actions now use pale translucent surfaces, dark labels and a subtle outline in place of solid navy fills. Existing action handlers, purchase gating and disabled states remain in place. Navy remains the accent for small icons, selection and checklist state. The simulator build passed. Store artwork includes a seventh matching New Notebook screenshot for iPhone and iPad.

## Storage and subscription fixes — build 1.0.14 (12)

Product 299 is matched in client and server; app ID is 6478957951. The backend is enabled and accepts Apple-localized prices. Test-account allowlisting is removed. Live purchase/restore has not been completed; sandbox lifetime AI budget remains ten credits.

Health text and checklist syncing no longer has a 500/700 KB account allowance. Cloud snapshots are split into private Firestore documents rather than a single size-capped account field. The former 500 KB allowance now applies only to decoded photo bytes. Existing photos are retained; rejected new photos do not reject text changes. Removing photos makes room for later uploads. The eight-photo-per-note cap is removed. Chat's existing per-conversation cloud-record/message limits remain.

The photo warning uses the app's translucent design and exactly: “Your storage is full. Delete photos to upload more.” Successful device writes are required before showing the saved status. Native screenshot: DesignPreviews/photo-storage/popup.png (simulated photo capacity error, offline sample records). Build, fourteen backend policy checks, ESLint and the popup display/dismissal check passed. Real-account multi-device sync and purchases remain separate live verification.


## Collaboration and purchase entry points — build 1.0.16 (14)

Notebooks now have an Invite friends icon. The creation sheet also offers Friends, with username search and a list of people the signed-in user follows. Invitations appear privately in Alerts with Accept and Decline. Acceptance grants editing and notifies the inviter. Notebook deletion is checked on the server and available only to the owner. Shared edits preserve other notes; conflicting older edits are rejected and device drafts are retained. Collaboration does not require Plus.

The collaboration functions are deployed to the existing applaz-32772 project. Invitations and membership are protected by authenticated server endpoints and private Firestore collections. Existing Realtime Database access rules were not rewritten. Local emulator checks cover invite privacy, acceptance, decline, editing, owner-only deletion, legacy likes preservation and concurrent owner sync with large text snapshots. Real two-device use and operating-system push delivery have not been verified.

The subscription screen now has an illustrated notebook, compact feature rows and a visible retryable purchase action. Both the current and legacy membership entry points use this screen. Product 299 loads at its localized weekly price. In the tested Apple storefront it returned no introductory offer. To offer the requested trial, configure a one-week Free Trial introductory offer for product 299 in App Store Connect, including active dates and supported countries. Eligible accounts then receive the Apple-confirmed trial through the normal purchase flow. No trial entitlement is fabricated in the client. Live purchase and restore remain unverified.

Own saved private notes now expose Ask about this note with the same conversation key as the editor. The loading icon morphs between a translucent reflective star and orb and breathes while AI is loading, with a static Reduce Motion alternative. The starter guide is renamed How Applaz works; the untouched original Keep your work safe guide is removed without deleting user-edited content.

The current photo warning supersedes the earlier build-12 wording: “Your notes are still syncing. Your photo storage is full. Delete a few photos to make room for more.”

Native sample previews are in DesignPreviews/collaboration-refresh. Simulator build, eighteen backend policy checks, ESLint, local Firebase emulator integration and seven native UI checks passed, including the legacy subscription entry point.

To repeat collaboration integration checks, install functions dependencies, use Node 22 and Java 21, then run from the repository root:

```sh
firebase emulators:exec --project demo-applaz-collab --config functions/test/emulators/firebase.json --only auth,firestore,database "node functions/test/integration/collaboration.cjs"
```

The harness refuses non-local emulator hosts and uses fictional accounts only.

Shared legacy photo mirroring also preserves checklist fields and separate attachment records; the local emulator regression check passed. Shared notebook navigation retains Back and the notebook bottom menu. Fresh invitations can reappear after an earlier decline.


## Editing list and purchase button — build 1.0.16 (15)

Notebook collaboration uses the same outlined person.2 symbol family as the social controls, with an 18-point row icon and proper spacing in New Notebook. Once a notebook is shared, this button opens Friends in this notebook. The list shows the owner and accepted editors and includes Invite friends. Notebook rows show the accepted friend count. The private collaborationMembers endpoint checks membership before returning the list; pending and uninvited users cannot read it. Owner-only notebook deletion is unchanged.

The subscription hero is an open notebook spread with a daily checklist, a weekly progress illustration, soft background light and small AI stars, replacing the stacked-card artwork. The trial label is 1 week free, then the Apple-localized price per week for eligible introductory offers; the default US plan is $2.99 weekly. Returning or ineligible customers receive the price Apple actually offers. The purchase button no longer waits for wellnessStatus or requires serviceReady before calling StoreKit purchase. Apple transaction verification and account entitlement syncing still run after purchase. This fixes the app-side blocking condition without fabricating Apple trial eligibility or changing App Store Connect.

The simulator build, eighteen policy checks, ESLint and local Firebase invitation/member-list integration passed. The editing-list endpoint and accepted friend counts are deployed to applaz-32772. Preview helpers are restricted to Debug, an explicit local preview environment and a signed-out account; they cannot grant production access.

The accepted editing-list navigation and the subscription trial/purchase checks passed in the native simulator. Apple local StoreKit testing used product 299, a one-week free introductory offer and a $2.99 weekly price; tapping the real app button created the expected local StoreKit transaction with no charge. This is local purchase verification, not a claim that a production Apple Account was charged or that an App Store Connect offer was changed.


## Separate Newsfeed visibility and collaboration — build 1.0.16 (16)

Owned notebook rows restore a tappable outlined globe for Public and lock for Private. This controls Newsfeed visibility, separately from editing access. The existing More menu visibility action remains. The starter notebook retains its required private state.

An outlined envelope invitation icon is shown until at least one editor accepts; the people icon appears only for accepted collaborators. Pending invitations and a public notebook alone do not mark it as collaboratively shared. The new-notebook invite control uses the same envelope symbol.

Visibility confirmation respects Cancel, preserves notebook order and changes only the privacy flag for legacy guest rows, reports legacy cloud update failures, and preserves accepted editor membership. The legacy source-to-collaboration mirror now applies privacy-only changes without replacing note content or membership. Local Firebase integration, eighteen policy tests, lint and simulator compilation passed.

The build-16 native preview was visually checked. Its automated tap test stalled while establishing the simulator automation session and is not reported as passing. Backend visibility/member preservation checks passed.


## Notebook icon refinement — build 1.0.16 (17)

The grid globe is replaced by the outlined continental globe. Invitations use a custom thin-line person with a plain plus, with no badge ring or envelope. Accepted collaborators still use person.2; private notebooks retain the lock. Icon changes apply to the main notebook list, the notebook library, creation and notebook-selection menus. Existing visibility and invitation handlers are unchanged. Simulator compilation passed.


## Checkout presentation and saved-note ownership — build 1.0.16 (18)

The subscription action is no longer disabled or silently ignored while product metadata or introductory-offer eligibility is loading. Concurrent product loads share one request, product metadata has a retryable twenty-second network deadline, and trial eligibility resolves separately. The network deadline does not cancel an Apple payment confirmation or limit customer usage. On iOS 17 and later, checkout explicitly uses the window scene containing the button; iOS 15 and 16 retain the standard StoreKit purchase API. The complete visible capsule is included in the tap region. Apple verification and backend entitlement syncing remain after confirmation.

Opening an own saved regular note now prioritizes the authenticated Firebase account rather than overriding it with a cached social-profile identifier. The saved-note viewer already includes Ask about this note for own public/private notes with the same regular-note conversation key as the editor. Collaboration endpoints, invitations, roles and owner-only deletion are unchanged.

The final simulator compilation passed. Visible Apple confirmation-dialog checks on the existing and clean simulator did not reach the button tap because simulator automation stalled; they are not reported as passing. Earlier tests with disabled Apple dialogs do not prove that the payment sheet appeared. No real TestFlight purchase or App Store Connect offer change has been claimed.

Standalone subscription entry points now present their screen when no UIKit navigation controller is available. Manage Subscription also selects a foreground key-window scene and reports a missing presentation context instead of returning silently. The final build including these entry-point changes passed. Actual Apple checkout remains unverified on a physical iPhone/TestFlight; the installed phone app must receive build 18 to include these changes.


## Subscription catalog and first-use AI permission — build 1.0.17 (19)

The subscription footer now occupies its own layout space below the scrolling content rather than overlaying the feature card. Empty StoreKit catalog responses retry twice before reporting unavailability; payment authorization is never retried automatically. The unavailable action reads Try again. The client still requests product 299 for bundle com.applaz. An empty catalog cannot be converted into a real product or trial in client code: live subscription availability, storefront coverage, agreements and exact product association must be checked in App Store Connect.

The long AI permission toggle is replaced by a short first-use Allow/Not now prompt naming OpenAI and the data sent. Existing recorded consent is respected, and subsequent requests proceed without a repeated prompt. No AI request is sent on refusal or before the server saves permission. AI privacy retains a short explanation and Turn off AI sharing action. Start Here no longer includes consent instructions; only the unchanged generated guide is updated, preserving user edits. This retains Apple App Review Guideline 5.1.2(i) explicit third-party AI permission.

The final simulator compilation for build 19 passed. Live StoreKit catalog availability and purchase remain unresolved without authenticated App Store Connect access; automatic retries are not reported as proof that the live subscription is purchasable.


## Voice notes and combined media — build 1.0.18 (20)

Regular Add Note has a thin microphone action beside Save, opening a compact voice-note panel. Health and shared note editors include the same recording/playback component beside photo attachments. Recording is separate from AI and works locally for guests. Recordings save on stop, interruption, backgrounding or leaving the screen; pending authenticated uploads retry when the note is reopened. Saved regular notes retain a stable hidden voice-scope marker and the note viewer offers playback. Public/private and accepted-editor checks apply to cloud playback and edits.

Photos and voice notes share 1,000,000 decoded bytes per account, adding 500 KB to the previous photo allowance. Health-photo snapshots, regular/profile photo uploads and voice uploads use one transaction-protected account ledger. Existing referenced legacy photos are indexed without deleting them; existing media is preserved even if it exceeds the new allowance. Text and checklist sync continue when media is full. Deleting media releases capacity. Account deletion removes managed recordings/photos, with retryable cleanup. Existing notes, Firebase project, subscription price and AI weekly allowance are unchanged.

Voice audio uses AAC/M4A at 16 kHz mono, with its own encrypted object in the existing Firebase Storage bucket. Random per-file AES-GCM keys stay in the private server-only Firestore account; playback is authorized through callable endpoints rather than exposing audio download tokens. This does not require replacing existing Storage or Realtime Database rules. Local recordings are separated by signed-in account; guests remain on this device. Public metadata responses omit account-wide usage and encryption material.

Transcribe is a separate user action using gpt-transcribe, with 2 existing AI credits per started minute. Backend cost is derived from AAC sample tables rather than a client duration, preserving the existing credit budget. Audio is not sent to OpenAI before explicit permission that includes voice; a previously granted text/photo permission does not silently authorize audio. The result is editable and added to the note only after confirmation, preserving existing note text. The existing breathing AI orb appears during transcription.

Validation: simulator compilation passed; 23 policy tests and ESLint passed; local Firebase integration covered encrypted upload/download, private/public/editor access, shared quota races, legacy photo accounting, deletion, consent and idempotent transcription credit reservation. The collaboration regression suite passed, including large text syncing. An Apple-generated synthetic AAC file parsed and played locally. A one-second synthetic-audio request to the real OpenAI transcription endpoint returned HTTP 200 using the existing secret without printing it. No real user recording or physical microphone was used in these tests. The Firebase endpoints are deployed to applaz-32772; the iPhone app needs build 20 to expose the new UI.

## Text, checklist or voice note — build 1.0.18 (21)

All note editors now use a three-choice Text / Checklist / Voice note selector. Choosing Voice note replaces the writing area with inline recording and playback; Transcribe remains a separate action. The extra top-bar microphone is removed from the regular editor. The selector spans the available width, with Add item on its own row for checklists.

Health/shared notes persist an optional noteKind while retaining compatibility with older isChecklist records. Regular notes persist a hidden HTML type marker alongside the stable audio scope. Switching modes preserves text, checklist items and recordings, and stops/saves an active recording before leaving Voice note. No storage, AI-credit or subscription rules change in this UI refinement. Simulator compilation passed.

The native preview verified the complete three-choice selector with inline playback and Transcribe, and checked saved-type restoration plus preservation of text/items/audio scope across type changes. Add note uses the same three choices. Native sample image: DesignPreviews/voice-notes/note-types.png.

## No visible credit pricing — build 1.0.18 (22)

User-facing UI no longer displays credit costs, credit counts or credit terminology. Transcription is labeled Transcribe and meal estimation is labeled Estimate meal. Settings removes the credit balance and per-action cost explanation; subscription and sign-in copy use AI features without credit language. Limit notices refer to the AI limit and renewal period. Internal accounting, weekly allowances, storage, Apple prices and purchase behavior are unchanged. Do not add credit-cost labels to future app screens.

Simulator compilation, 23 policy checks and ESLint passed. Live AI/subscription error text is updated through the existing Firebase endpoints.
