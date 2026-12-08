# 🧾 Smart Ledger & Daily Finance App

[![Download APK](https://img.shields.io/badge/Download-Latest%20Release%20APK-FF5C38?style=for-the-badge&logo=android)](https://github.com/oprasannakumar/daily_finance_app/releases/latest/download/SmartLedger-Release.apk)
[![Latest Release](https://img.shields.io/github/v/release/oprasannakumar/daily_finance_app?style=for-the-badge&color=00D2B4)](https://github.com/oprasannakumar/daily_finance_app/releases/latest)
[![Flutter](https://img.shields.io/badge/Flutter-3.29%2B-02569B?style=for-the-badge&logo=flutter)](https://flutter.dev)
[![Google Sheets API](https://img.shields.io/badge/Google%20Sheets-API%20v4-34A853?style=for-the-badge&logo=googlesheets)](https://developers.google.com/sheets/api)
[![Gemini & Groq AI](https://img.shields.io/badge/AI-Gemini%20%26%20Groq-4285F4?style=for-the-badge&logo=google)](https://ai.google.dev/)
[![License](https://img.shields.io/badge/License-MIT-blue.svg?style=for-the-badge)](LICENSE)

An intelligent, offline-first personal finance tracker, debt ledger, encrypted vault, EMI manager, and itemized invoice studio built with Flutter. Synchronizes directly with **Google Sheets** (dual-spreadsheet architecture), supports **AI Voice / SMS / UPI Auto-Fill** (Gemini & Groq), and features **AES-256 Encrypted Vault** storage and a **4-Edge Quick-Switch Floating Pill**.

---

## 📥 Direct Download & Installation

Download and install the pre-compiled Android release APK directly:

👉 **[Download SmartLedger-Release.apk (Latest)](https://github.com/oprasannakumar/daily_finance_app/releases/latest/download/SmartLedger-Release.apk)**

*(All versions are also available under [GitHub Releases](https://github.com/oprasannakumar/daily_finance_app/releases)).*

---

## 🌟 Comprehensive Feature Set

### 1. ⚡ Smart Entry Form
- **Natural Language Voice Input**: Dictate transactions hands-free using `speech_to_text`.
- **Dual AI Narration & SMS/UPI Parsing**: Powered by **Gemini** and **Groq** APIs with a zero-latency local rule & mapping fallback (`AccountNumberMapping` & `PurposeMapping`) to auto-fill Amount, Flow, Purpose, Spent For, and Account.
- **Tap-to-Auto-Fill & Share-to-Auto-Fill**: Automatically parse copied banking SMS / UPI notifications or text shared from other apps.
- **Dual-Flow & Self Transfer Accounting**: Log **Withdraw** (Expense), **Deposit** (Income), or **Self Transfer** (account-to-account transfers such as Bank → Cash ATM withdrawal or Bank → Wallet) as balanced double-entry rows.
- **Multi-Account Split Payments & Charges**: Split a single payment across multiple modes (`UPI`, `Credit`, `Debit Card`, `Net`, `Cash` with 3×3 denomination grid, `Wallets`, `Rewards`, `Charges`), with payment-type-filtered Account selectors and inline `Other` custom account entry.
- **Jars Tagging, Templates & Recurring Logs**: Allocate transactions to pooled Jars, save reusable Templates, or schedule Recurring logs (with due-bell notifications).
- **Multi-Edit & Bulk Edit**: Edit multiple queued/selected transactions sequentially in the form or bulk-update `Flow`, `Purpose`, `Spent For`, `Payment Type`, and `Account` at once.

---

### 2. 📊 Financial Health & Liquidity Dashboard
- **Pinned Net Liquidity & Allocation Hero Card**: Always computed from **Full Statement** and active **Bank Accounts**, **Cash In Hand**, **Wallets**, and **Credit Card Liabilities**.
- **Full Statement vs Monthly Sheet Switcher**: Toggle all dashboard analytics between `Full Statement` and `Monthly Sheet` while keeping `NET LIQUIDITY & ALLOCATION` anchored to Full Statement.
- **Telemetry Pulse & Cash Flow Grid**: Dual radial gauges for **Savings Rate** and **Credit Usage**, plus Month Inflow, Outflow, Net Savings, Daily Burn Rate, and Month-over-Month (MoM) deltas.
- **Interactive Trend Charts & Breakdowns**: Swipeable 6-Month / 5-Year Cash Flow line chart, Top Spending Purposes, Monthly Budgets progress, Payment Modes breakdown, 30-Day Upcoming Obligations, and Credit Cards & Dues Matrix.
- **Statement Export**: Export formatted **PDF** or **CSV/Excel** reports for any date range.

---

### 3. 💰 Balances & Limits
- **Complete Asset Coverage**: Tracks **Bank Accounts**, **Credit Cards**, **Cash In Hand**, **Wallets**, and **Rewards**.
- **Shared Credit Limit Groups**: Group multiple credit cards under a shared limit; displays total group limit, individual card vs group usage (`Used: ₹card / ₹group`), interest-free days, billing/due dates, `Mark Paid` / `Mark Unpaid`, and spend milestones.
- **Cash Denomination Audit**: Physical vs expected denomination grid (`₹500`, `₹200`, `₹100`, `₹50`, `₹20`, `₹10`, `₹5`, `₹2`, `₹1`) with audit status.
- **View / Edit Mode & Live Search**: Search across accounts and toggle edit mode to update opening balances, card limits, or billing cycles.

---

### 4. 📜 Transaction History
- **Faceted Search & Filters**: Filter by date range, account, payment type, flow, purpose, or narration.
- **Multi-Select Bulk Edit & Form Edit**: Long-press any log to select multiple transactions and either **Bulk Edit** fields in one dialog (automatically protecting multi-payment-mode logs with an alert) or open them in **Multi-Edit Form** mode.

---

### 5. 🤝 Borrowers Ledger & Debt Settlement
- **3-Tab Workspace**: Switch between **Dashboard** (Pending / Settled borrower summaries & recovery progress), **Entries** (itemized loan logs with faceted filters & multi-select Bulk/Form Edit), and **Events** (grouped event tags).
- **Settle Up & Revoke**: Record a repayment transaction OR mark **"I'm Settling It (No Payment)"** (updates the `Loans` ledger without logging a `₹0` row to `Full Statement`), with 1-tap **Revoke** support.
- **Borrower PDF Statements**: Generate and share date-filtered PDF statements for any borrower.

---

### 6. 🏺 Jars (Pooled & Goal Funds)
- **Track Earmarked & Pooled Money**: Create Jars (e.g. *Apartment Maintenance*, *Emergency Fund*) with optional opening balances and target amounts.
- **Automatic In/Out Tracking**: Allocate Deposits or Withdrawals to any Jar directly from the Entry Form and inspect Jar-wise logs and progress bars.

---

### 7. 🔐 Encrypted Custom Vault
- **AES-256-CTR + HMAC-SHA256 Encryption**: Optional user-controlled security that encrypts sensitive form records on **both the device (`SharedPreferences`) and Google Sheets (`Config` sheet)**.
- **Biometric + Master PIN / Passphrase**: Unlock with Fingerprint/Face (`local_auth`) or Master PIN/Passphrase, with **Auto-Lock** on inactivity (`30s` / `1m` / `5m`) and app backgrounding, plus seamless re-encryption when toggling security.
- **Per-Form or Vault-Wide Locking**: Lock only specific sensitive forms (e.g. *Bank Logins*) while keeping non-sensitive forms immediately accessible without authentication.
- **Collapsible Overlay Forms Drawer**: Slide-out **VAULT FORMS** menu to switch forms without compressing entry cards.
- **Rich Reorderable Form Fields**: Build forms with drag-to-reorder fields of type `Text`, `Number`, `Date`, `Expiry Date`, `Secret`, `Dropdown` (themed `PopupSelectField`), `URL`, `Phone`, and `Notes`.
- **Smart Entry Actions**:
  - **Per-Record Date Repeat**: Set `Monthly`, `Quarterly`, `Half-Yearly`, `Yearly`, or `Custom` (days/months) repeat per entry while filling the form, with a 1-tap **Next** button and automatic alert colors when reaching `Expiry Date`.
  - **Tap-to-Copy**: Tap any field row to copy its value (with 30s automatic clipboard clear for `Secret` fields).
  - **One-Tap Call & Open Link**: Dial `Phone` numbers or launch `URL`s directly from the entry card.
  - **Pin to Top, Compact View & Per-Entry Collapse/Expand**.

---

### 8. 🧾 Invoice Studio & `Grocery_DB`
- **Itemized Invoice Creator**: Record store/dealer name, bill number, date, line items, quantities, and unit prices.
- **Multi-Recipient Item Splits**: Assign items on a single receipt to `Self` and borrowers; linking an invoice in the Entry Form auto-fills Narration, Amount, `Loan Given`, and Split shares.
- **Dealer Price Catalog**: Syncs historical unit prices by store to `"Dealer_Prices"` in `"Grocery_DB"`.

---

### 9. 💳 Credit Card EMI Manager
- **Full or Partial EMI Conversion**: Convert an entire card swipe or only a partial amount into an EMI plan.
- **Amortization & 18% GST**: Reducing-balance EMI schedule across 3–36 months with editable installment rows, processing fees, 1-tap installment payment toggles, and Google Sheets `"Active_EMIs"` sync.

---

### 10. 🧩 Command Hub & 4-Edge Quick-Switch Pill
- **Floating 4-Edge Quick-Switch Pill**: Drag anywhere on screen to snap to **Left**, **Right**, **Top**, or **Bottom** edges; tap or hold-and-slide through an adaptive vertical/horizontal dock (`Entry`, `History`, `Balances`, `Dashboard`, `EMIs`, `Jars`, `Vault`, `Borrowers`, `Invoices`, `Masters`, `API Keys`), with reorderable items, transparency slider, auto-hide, and 5s screenshot hide.
- **10-Workspace Command Hub**: Unified 2-column Bento launcher with quick statement export.

---

## 📖 Quick Usage Walkthroughs

### 1. Logging a Quick Expense (SMS / Voice / Manual)
1. Open the **Entry** form (today's date is pre-selected).
2. Tap **✨ Auto-Fill** (or paste/dictate text in **Narration**).
3. Review auto-filled **Flow**, **Purpose**, **Spent For**, and **Payment Breakdown**, then tap **Save**.

### 2. Using the Encrypted Vault
1. Open **Vault** from the Command Hub or Quick-Switch Side Pill.
2. Tap **Create Form Template** (`+`), name your form, add/reorder fields, and toggle **Lock & Encrypt This Form** if it holds sensitive data.
3. Tap the shield icon in the top bar anytime to enable/disable **Vault Security**, set your Master PIN/Passphrase, toggle **Biometric Unlock**, or configure **Auto-Lock**.
4. Tap **Add `<Form>`** to fill entries (including per-entry `Repeat` schedules on `Date` fields). Tap any field row to copy, or tap the phone icon to call.

### 3. Settling a Borrower Balance
1. Open **Borrowers** → select a borrower → tap **Settle Up** (or settle an individual entry).
2. Choose **Record Repayment** to log an actual cash/bank inflow, or **"I'm Settling It (No Payment)"** to clear the borrower balance cleanly without affecting `Full Statement` or account balances.

---

## 🗄️ Google Sheets Dual-Database Architecture

### 1. Primary Finance Spreadsheet
| Sheet Name | Purpose |
| :--- | :--- |
| **`Full Statement`** | Master transaction journal (all flows, split breakdowns, self-transfers, references, jar & settlement metadata) |
| **`Monthly Transaction`** | Personal P&L statement (personal shares & standard transactions) |
| **`Self Transfer`** | Dedicated account-to-account transfer log |
| **`Loans`** | Borrower-wise given/received debt ledger |
| **`Cash Matrix`** | Cash denomination inflow/outflow ledger |
| **`Credit Cards`** | Credit card spend & repayment log |
| **`Billing`** | Credit card statement billing & paid status |
| **`Account Balances`** | Live & opening balances across Banks, Cards, Cash, Wallets, and Rewards |
| **`Active_EMIs`** | Active EMI plans and full amortization schedules |
| **`Config`** | Purposes, Spent For, Accounts, Templates, Recurring rules, Jars, Account/Purpose Mappings, Vault Templates/Records (encrypted when enabled), and Vault Security metadata |

> Every appended log row across sheets automatically receives clean solid cell borders via Google Sheets `batchUpdate` (`updateBorders`).

### 2. `Grocery_DB` Spreadsheet
| Sheet Name | Purpose |
| :--- | :--- |
| **`Invoice`** | Itemized receipt lines with borrower attribution |
| **`Dealer_Prices`** | Historical item pricing catalog per dealer |

---

## 🏗️ Technical Stack

- **Framework**: Flutter / Dart (`>=3.7.0 <4.0.0`)
- **Local Persistence**: `shared_preferences` with `ValueNotifier` reactive state & offline sync queues
- **Security & Auth**: `local_auth` (Biometric) + pure-Dart FIPS-197 **AES-256-CTR** & **HMAC-SHA256** (`crypto`) with PBKDF2-HMAC-SHA256 key derivation
- **AI & Cloud**: Gemini & Groq REST APIs, Google Sign-In (`google_sign_in`), Google Sheets API v4 (`http`)
- **Utilities & Hardware**: `speech_to_text`, `google_mlkit_text_recognition`, `image_picker`, `file_picker`, `flutter_contacts`, `url_launcher`, `pdf`, `printing`, `share_plus`, `quick_actions`

---

## 💻 Building from Source

```bash
# 1. Clone the repository
git clone https://github.com/oprasannakumar/daily_finance_app.git
cd daily_finance_app

# 2. Install dependencies
flutter pub get

# 3. Run static analysis
flutter analyze --no-fatal-infos

# 4. Run tests
flutter test

# 5. Build Release APK (ARM64)
flutter build apk --release --target-platform android-arm64
```

Output APK: `build/app/outputs/flutter-apk/app-release.apk`

---

## 📄 License
This project is open source under the [MIT License](LICENSE).
