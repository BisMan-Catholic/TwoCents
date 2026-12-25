# Changelog

All notable changes to Two Cents are documented here.

## [1.2.0] - 2026-12-25

### Added
- **PDF statements**: import a bank's PDF statement or transaction history when it has no CSV export. Two Cents reads the PDF on your device, handles amounts marked with a minus sign, in parentheses, as CR/DR, or in separate Debit and Credit columns, and shows the usual import preview. Scanned (image-only) PDFs can't be read.
- **Smarter bank imports**:
  - transfers between your own accounts are left out on both sides;
  - more card payments are recognized (Citi, Target, Synchrony, Elan, Comenity and others, plus "CC PAYMENT" transfers);
  - insurance claims and FSA/HSA reimbursements come in as refunds;
  - Zelle, Venmo and Cash App money in, and tax refunds, as income;
  - pending transactions are marked and left unchecked;
  - bank descriptions like "DBT CRD 1234 5678 GROCERY MART … C#0000" become "Grocery Mart".
- Bank CSVs with a "Processed Date" column and a "Credit or Debit" column now import.
- **Money in from imports**: imports no longer drop credits. Paychecks and deposits can come in as income (for Left to Assign), returns as refunds that give money back to their category, card payments are labeled Card Payment and not added (they pay for purchases already in the budget), and transfers are skipped. You choose for each one in the import preview. Expenses can also be marked as a refund by hand.
- **Which card**: every expense can say what it was paid with. Imports fill it in: Apple Card files and Apple Card/Apple Cash purchases are labeled automatically, bank files with a card or account column show the last four digits, and you can name a card ("Chase Freedom") in the import preview and Two Cents remembers it. Add or change it on any expense, filter Activity by card, and see totals by card in Reports and the CSV export.
- **Apple Pay purchases logged by the Wallet automation record their card** (from Card or Pass) as Paid With, and use the transaction's Name when there's no merchant. Add Name to the automation's Log Wallet Transaction action to use it. Settings → Siri, Shortcuts & Apple Wallet now links to a ready-made Log Wallet Transaction shortcut.
- **Savings goals**: save up for Christmas, a vacation or car repairs. Set a goal amount, how much to set aside each month and an optional date; add or take out money and see the history. Goals show on the Budget tab, and on the Mac in the sidebar.
- **Income and "left to assign"**: log paychecks and see how much income hasn't been given a job yet, after category limits and goals.
- **Giving and tithing**: mark a category as giving, and set any category's limit as a percentage of income (10% for a tithe). Reports shows the year's giving total. On the Mac, set both in the Categories editor.
- **Reports**: spending for a day, week, month, quarter, half year or year (pick D, W, M, Q, 6M or Y at the top). The chart shows each day, week or month (with income on the month views, if you log it), the average beside the total, totals by category with the change from the period before (only the days so far while a period is still going), and export to CSV or PDF. A new tab on iPhone, and in the Mac sidebar.
- **Receipts, splits, notes and tags**: attach a photo of the receipt, split one purchase across several categories, and tag expenses (#vacation, #christmas).
- **Search and filters** on Activity: search merchant, note, person or #tag, and filter by category, person, tag or receipts.
- **Leave an expense out of the budget**: keep it in Activity for your records without counting it toward any totals (a reimbursed work expense, say). Switch it in the expense, or swipe right in Activity (right-click on the Mac).
- **Text an expense from a shortcut**: Log Expense and Log Wallet Transaction now give the expense as message text, so Shortcuts' Send Message can text it to someone from your contacts, the way the expense bubble shares it in Messages. A new **Get Expense Message** action gives the same text for an expense you already logged (the last one, if you don't pick one). In a Wallet automation, every Apple Pay tap can be logged and texted. Steps are in Settings → Siri, Shortcuts & Apple Wallet.
- **Choose what the expense text says**: Settings → Expense Message lets you pick which parts it includes: the emoji, amount, category, merchant, a note, who logged it, the date for an expense from another day, what's left in the category and what's left overall. A preview shows how it reads. Notes are off until you turn them on; everything else is on, so the text reads as before. It's saved on each device, so you and your spouse pick your own. If a shortcut sends the text twice, Settings → Siri, Shortcuts & Apple Wallet now says how to fix the shortcut.
- **Optional features** (Settings → Features). All are off until you turn them on, and they're on for the whole budget, so you both see them:
  - **Purchase Check**: ask each other "Can we buy this?" in Messages before a purchase. Set the amount that suggests asking first, or leave it empty to offer it for every purchase. The bubble shows the amount, what it is, the category and what's left in it; your spouse taps it and answers **Yes** or **Not Now**, and the bubble updates in the conversation. Questions and answers show on the Budget screen and in Settings → Purchase Checks on both phones (and in the Mac sidebar), and a yes can be logged as an expense with one tap. Purchase checks sync through iCloud, which adds a record type and a budget field to the iCloud schema.
  - **Month-End Review**: at 9 AM on the 1st, Two Cents sums up last month: what's left of the budget, each category that went over and each one with money left, and where the leftover went (moved into a goal, rolled over in a rollover category, or not moved yet). A card on the Budget tab opens it until you look or tap Not Now, and with Leftover to Savings on you can move the leftover from the review. Share it into your iMessage thread as a bubble (tapping the bubble opens the review in the Two Cents iMessage app) or as text. Pick an earlier month on the Budget tab to see its review. On the Mac, it's a sidebar section. Nothing new is stored or synced, so the iCloud schema doesn't change.
  - **Subscription Finder**: finds charges that repeat every month, 3 months or year at the same store for about the same amount, in what you import or log, and lists them in Settings → Subscriptions (and the Mac sidebar) with what each costs a year. Mark one as a subscription or not, or add it to Recurring Bills with one tap; a bill made this way isn't added again in a month the charge already came in. A price increase is marked on the list, and Settings → Notifications can tell you when a subscription you track goes up. Your choices sync through iCloud with no change to the iCloud schema.
  - **Monthly Plan**: budgeted vs. actual for the month: each expected paycheck and what came in, each bill and whether it's paid, spending limits, goals and set-asides, and the planned and actual leftover.
  - **Paycheck Schedule**: each of your pay schedules (weekly, every 2 weeks, twice a month or monthly), so the plan expects every paycheck and flags third-paycheck months.
  - **Emergency Fund Goal**: a goal sized as 3 to 12 months of your expenses that follows your budget as it changes.
  - **Leftover to Savings**: at the start of a month, move last month's leftover into a goal with one tap.
  - **Averages and Suggested Limits**: 3- and 6-month spending averages next to each limit, with a one-tap suggested limit when one is well off.
  - **Giving by Recipient**: totals for each church or charity and a year-end giving statement (CSV) for taxes.
  - **Reimbursements**: mark an expense you'll be paid back for (FSA, HSA, insurance, work) and match the money when it comes back.
  - **Yearly Bills and Insurance**: bills due every 3, 6 or 12 months, added only in the months they're due, with what to set aside each month; insurance policies with a renewal date and notes.
  - **Debt Payoff**: loans and card balances with a payoff date and interest, and how much sooner an extra payment gets you there.
- **Merchant names** (Settings → Merchants): when a store shows up under more than one name (a new card processor, or a statement that cuts the name short), combine them into one merchant with the name you choose. Combined merchants are one line in Activity search, Reports, Giving by Recipient and the year-end giving statement, and share one category. Touch and hold a recipient in Giving to rename or combine it. Imports suggest a match when a new name looks like a merchant you already have. Names also come in cleaner: card processor codes like "GIV*", "SQ *" and "TST*" are dropped. The original names stay on each expense, so duplicates are still caught. Merchant names sync between you through iCloud, which adds a field to the iCloud schema.
- **Set up from a spreadsheet**: export your budget from Numbers, Excel or Google Sheets as CSV and turn its lines into categories, bills and paychecks after a review.
- **Reset** (Settings → Reset): start rollover over for every category, or for one in its editor, so nothing carries over from earlier months; undo the last import; forget learned store categories; forget merchant names; forget import card and cardholder names. Each asks first.
- **iPad**: Two Cents runs on iPad, with a sidebar, every orientation, Split View and Stage Manager, an extra-large Home Screen widget, and the Messages app on iPad. One purchase covers iPhone, iPad, Mac and Apple Watch.
- **iPhone Duo**: fills the inner display when unfolded and moves back to the outer display when folded. Lists keep a comfortable reading width on wide screens.
- **Mac category editor**: in the Mac app's Categories section, click a category to rename it or change its emoji, limit or rollover. Drag to reorder, add one from the toolbar, or Control-click to move or delete it.
- **Widgets**:
  - **Mac widgets**: Budget Left on the Mac desktop and in Notification Center, from the Mac app itself instead of mirrored from your iPhone, in sizes up to extra large, which shows every category and who spent what. Its "+" opens New Expense.
  - **More widgets**: a Category widget (Home Screen and Lock Screen), a Quick Log widget that opens Add Expense with a category already picked, an inline Lock Screen size, and a bigger number in StandBy. Category and Quick Log are on the Mac desktop too, and open New Expense with the category picked. On the Mac, Quick Log also comes in extra large, with 18 categories and what's left in each.
  - **Tall extra-large widget** (iOS 27 and macOS 27): Budget Left and Quick Log come in the new tall size that fills a page of the iPhone Home Screen, and as Extra Large Portrait on the Mac desktop. Budget Left shows what's left, what each of you spent, Left to Assign and up to 9 categories; Quick Log shows up to 20 category buttons with what's left in each.
- **Sync Now** in Settings → iCloud Sync (on the Mac, the iCloud Sync tab): saves any unsaved changes and asks iCloud to check right away, then shows when Two Cents last synced, or the error iCloud reported. iCloud still decides exactly when a sync runs.
- **About** page in Settings: the version and build, help, what's new, report a problem (with the version filled in), rate the app, tell a friend, and the privacy policy. On the Mac it's the About tab in Settings, and Two Cents → About Two Cents opens the same page.
- **Tab Order**: put the tabs in the order you want in Settings → Tab Order on iPhone and iPad. On the Mac, drag the sections in the sidebar (right-click one, or Settings → General, to reset the order). Each device keeps its own order.
- Links like `twocents://tab/reports` open a specific tab (used by the App Store's custom product pages).
- **Apple Card import with FinanceKit** (when Apple enables it for Two Cents): read Apple Card, Apple Cash and Savings purchases straight from Wallet, with no CSV to export, and review them before they're added.

### Changed
- On the Mac, features you turn on appear in the sidebar, and Settings adds Merchants, Features and Reset tabs.
- Expense messages also show what's left of the whole month's budget, not just the category, and the progress bars in message bubbles draw correctly.

### Security
- In a group chat, expense and "Can we buy this?" bubbles show the purchase but leave out what's left in the category and the whole budget, since everyone in the chat sees them. The iMessage app says so when you log in a group chat. Chats with just your spouse are unchanged, and a summary you share still shows the totals.
- Lock Screen widgets hide their amounts while the iPhone is locked and show them once it's unlocked.
- Importing a file larger than 25 MB stops with a message instead of reading it all into memory.
- The Android test build that each Build run keeps no longer contains the iCloud API tokens, since anyone can download it from the public repository.

## [1.1.0] - 2026-12-25

### Added
- **Import transactions** from Apple Card (Wallet → Apple Card → Card Balance → Export Transactions → CSV) or most bank CSV exports. Share the file to Two Cents, drop it on the Mac app, or use Settings → Import Transactions. A preview skips payments and credits, flags likely duplicates, maps card categories to yours, and matches each card holder to a person in the app.
- **Rollover**: unspent money in a category (or overspending) carries into next month.
- **Recurring bills**: the mortgage, utilities and subscriptions are added automatically on their due day, with a "Coming Up" list on the Budget tab.
- **Notifications** when your spouse logs an expense, when a category reaches 80% or goes over, and at the end of the month. Each can be turned off in Settings.
- **Quick logging**: a Control Center / Lock Screen / Action button control, and a "+" on the Home Screen widget, open Add Expense directly.
- **Mac app**: the full budget in a window, with a sortable activity table, drag-and-drop CSV import and keyboard shortcuts, and a Settings window (Two Cents → Settings…) with General, Sharing, Notifications and iCloud Sync. Universal purchase with the iPhone app.
- **Apple Watch app**: see what's left this month and log an expense from your wrist.

### Changed
- The Budget and People tabs always show which month you're looking at.
- Tap the month to jump straight to any month and year instead of stepping back one month at a time.
- Settings → Sharing invites one spouse. Once you've invited them, they're listed as Joined or Invited with a Remove button.

## [1.0.0] - 2026-12-05

First release.

### Added
- Monthly budgets with a limit for each category, progress bars and over-budget warnings
- Optional overall monthly budget above the category total, with the unassigned amount shown on the Budget tab
- Settings → Budgets: switch between budgets, delete one you own, or leave one shared with you
- iCloud sharing: invite your spouse from Settings and work in the same budget on both phones, with a "Joining…" banner while an invite is accepted
- Settings → iCloud Sync shows sync status and explains any sharing errors
- iMessage app: log an expense from your conversation and post a bubble showing what's left, or share the month's summary
- Who-spent-what breakdown by person and category
- Siri and Shortcuts: Log Expense, Budget Remaining, and Log Wallet Transaction
- Automatic Apple Pay logging through a Shortcuts Transaction automation, with per-store category memory and duplicate protection
- Home Screen widgets (small, medium, large) and Lock Screen widgets (circular, rectangular)
- Activity feed with editing and deletion, and an editor for categories and limits
- App icon and iMessage icon: linked wedding rings beneath a crucifix, in Marian blue and gold

[1.2.0]: https://github.com/BisMan-Catholic/TwoCents/releases/tag/v1.2.0
[1.1.0]: https://github.com/BisMan-Catholic/TwoCents/releases/tag/v1.1.0
[1.0.0]: https://github.com/BisMan-Catholic/TwoCents/releases/tag/v1.0.0
