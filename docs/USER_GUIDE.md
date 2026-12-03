# Daily Finance — Complete User Guide

Welcome to **Daily Finance**, an offline-first personal finance, split-expense, jar-budgeting, and Google Sheets–synced ledger app.

> **Walkthrough Video**: Watch [`daily_finance_user_guide.mp4`](./daily_finance_user_guide.mp4) (subtitles in [`daily_finance_user_guide.srt`](./daily_finance_user_guide.srt)).

---

## Quick-Start Checklist (For New Users)

1. **Connect Google Sheets Sync**: Open **Command Hub** (top-right grid icon) → **Google Sheets Sync** → Sign in with Google. The app links your existing `account ledger` spreadsheet or creates one once.
2. **Set Up Accounts in Parameters**: Open **Command Hub** → **Parameters** to add your Bank Accounts, Credit Cards, Wallets, Rewards, and Spending Purposes.
3. **Enter Opening Balances**: Open **Command Hub** → **Balances & Limits** → tap **Edit** and enter starting balances, credit card limits, and physical cash denominations.

---

## Workspaces & Features

### 1. Command Hub
- Access every workspace in a clean 2-column grid:
  - **Financial Health**, **Balances & Limits**
  - **History**, **Borrowers History**
  - **Invoice Studio**, **EMIs & Recurring**
  - **Parameters**, **Saved Templates**
  - **Jars & Funds**, **Vault**
- Manage **Google Sheets Sync** at the bottom under **Cloud & AI Engine**.

### 2. Financial Health Dashboard
- View **Net Liquidity**, monthly inflow vs. outflow gauges, and upcoming due alerts.
- Tap the **`+` Speed-Dial FAB** to jump straight to **Direct Form**, **Invoice**, **Split Mode**, **Self Transfer**, or **Recurring**.

### 3. Balances & Limits
- Switch between **Bank Accounts**, **Credit Cards**, **Cash In Hand**, **Wallets**, and **Rewards**.
- Use the **Search accounts...** bar (available on all tabs except Cash In Hand) to filter accounts quickly.
- **Credit Cards**:
  - Group cards sharing a limit under the same **Shared Group Name** so total credit limit is not double-counted.
  - Configure **Bill Day**, **Due Day**, and **Annual/Monthly Spend Milestones** (month `1–12`, day restricted by month length).
- **Cash In Hand**: Track physical notes in the 3×3 denomination grid (`₹500` down to `₹1`) and record cash audits.

### 4. Recording Transactions (Entry Form)
- **Flows**: Choose **Withdraw**, **Deposit**, or **Transfer** (Self Transfer between your own accounts / paying credit card bills).
- **Tap to Auto-Fill**: Paste a bank SMS or alert into Narration and tap Auto-Fill to extract amount, account, and charges automatically.
- **Calculator Keypad**: Tap amount fields for quick inline math.
- **Jar Allocation**: Toggle **Jar Allocation** on non-split entries to link part or all of the amount to one or more **Jars**.
- **Split / Loan Mode**: Select **Split** under **Spent For** to divide a bill between **My Share** and friends (by **Value** or **Equal**), using the **Contact Picker** icon to pick names from your phone contacts.

### 5. Jars & Funds
- Create earmarked jars (e.g., *Vacation Fund*, *Emergency Buffer*) with optional target amounts.
- Track deposits, withdrawals, and multi-jar allocations across transactions (synced to **Column K: `Jars JSON`** in `Full Statement`).

### 6. Transaction History & Bulk Actions
- Search by narration, account, or Reference ID, or open filters for date, flow, purpose, and account.
- **Gestures**:
  - **Tap** a log to inspect details (and link/unlink Jars).
  - **Swipe right** to load a log into the Entry Form for editing.
  - **Swipe left** to delete a log (syncs deletion to Google Sheets).
  - **Long-press** to enter **Multi-Select** mode: bulk-export **PDF**, bulk-tag **Jars**, **Multi-Edit**, **Select All**, or **Delete**.

### 7. Borrowers & Settlements
- View net **Receivable** or **Payable** per person in **Borrowers History**.
- Open a borrower to inspect every entry:
  - Tap **Settle** to settle with an actual payment or **Self-Settled** (without affecting bank/cash balances).
  - Tap the **`Settled · REF-...`** pill to inspect the linked settlement log.
  - Tap **Revoke** to unlink a settlement and restore the pending balance.
- Settlement links are synced to **Column L (`Settlement Link`)** in `Full Statement` so they restore cleanly even after clearing app data or switching devices.

### 8. EMIs & Recurring
- **EMIs**: Track active credit card EMIs, principal/interest breakdown, and paid vs. remaining installments.
- **Recurring Rules**:
  - **Tap** a rule to load it into the Entry Form.
  - **Swipe right** to edit the rule.
  - **Swipe left** to delete the rule.
  - Tap the **Pause / Resume** button directly on any rule card.

### 9. Invoice Studio, Saved Templates & Vault
- **Invoice Studio**: Scan receipts using OCR + AI, review extracted items/totals, and attach invoices to transactions.
- **Saved Templates**: Save frequent expenses for 1-tap filling (**Tap** to load, **Swipe right** to edit, **Swipe left** to delete).
- **Vault**: Design custom forms (`Text`, `Number`, `Date`, `Secret`, `Notes`) to store sensitive account details, customer IDs, or personal records.
