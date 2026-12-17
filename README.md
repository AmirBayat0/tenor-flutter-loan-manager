# Tenor — Flutter Loan Manager & Repayment Tracker

Tenor is an **offline personal loan manager for Android and iOS**. Track money you lend to friends, family, or other borrowers. See who still owes you money, how much they’ve repaid, and which loans are overdue. No account, server, or cloud setup required.

[![Tenor showing the portfolio overview, loan list, repayment form and activity history in light and dark themes](screenshots/tenor.png)](screenshots/README.md)

[Run locally](#run-locally) · [Browse all 118 screenshots](screenshots/README.md) · [Explore the source](lib/main.dart) · [Read the calculation rules](#how-balances-work)

## What you can do

- **Manage loans by borrower.** Record the principal, purpose, interest rate, issue date, due date, and notes. Search by name, loan ID, or purpose.
- **Track repayments.** Record partial or full payments with a date, method, reference, and notes. Correct a payment without re-entering the loan.
- **Find overdue balances.** Review deadlines in order of urgency, filter by status, or sort loans by principal, outstanding amount, issue date, or due date.
- **Review the ledger.** Compare money lent with money received, then open a dated activity entry to see what changed.
- **Take your records with you.** Export loans and repayments to two CSV files for spreadsheets, or create a JSON backup for restoration.
- **Customize the app.** Choose light, dark, or system appearance; compact or comfortable lists; date formats; and confirmation preferences.

## Screenshots

Select any image to open the full-resolution PNG. These screens use fictional records.

| Loan details | Repayment history | Settlement options |
|:---:|:---:|:---:|
| [![Overdue loan with remaining balance and progress](screenshots/light/loan-details.png)](screenshots/light/loan-details.png) | [![Repayment dates and balances after each transaction](screenshots/light/repayment-history.png)](screenshots/light/repayment-history.png) | [![Options for recording a final payment or writing off a balance](screenshots/light/settlement.png)](screenshots/light/settlement.png) |

| Deadlines | Activity | Settings |
|:---:|:---:|:---:|
| [![Overdue and upcoming loans in dark mode](screenshots/dark/deadlines.png)](screenshots/dark/deadlines.png) | [![Date-grouped lending and repayment history in dark mode](screenshots/dark/activity.png)](screenshots/dark/activity.png) | [![Theme, currency and reminder preferences in dark mode](screenshots/dark/settings.png)](screenshots/dark/settings.png) |

[View all 59 screens and interaction states in both themes →](screenshots/README.md)

## Run locally

Use **Flutter 3.50.3 with Dart 3.14.3** to match the development environment. Install the [Flutter SDK and platform tools](https://docs.flutter.dev/get-started/install) for Android or iOS. Building for iOS requires macOS and Xcode.

1. Clone this repository using **Code → Local**, then open a terminal in the project root, next to `pubspec.yaml`.
2. Start an Android emulator or iOS Simulator, or connect a mobile device.
3. Run:

```sh
flutter doctor
flutter pub get
flutter devices
flutter run
```

If multiple devices are connected, use `flutter run -d DEVICE_ID` with an ID from `flutter devices`. The mobile storage and file-sharing workflows target Android and iOS, not a browser.

### Try the app without entering personal data

On the empty Overview screen, select **Explore with sample records**. This adds seven example loans. Alternatively, open **Settings → Data → Load sample records**.

1. Open **Loans → Overdue** and select Daniel Reyes.
2. Record a repayment of **$275**. The balance falls from **$800** to **$525**.
3. Open **Activity** to find the payment. Return to the loan and select the payment to amend or remove it.

**Settings → Data → Reset sample records** restores the examples. **Remove sample records** removes the examples and their history without removing loans you created yourself.

## How balances work

Tenor records personal lending. It does not transfer money, collect payments, or calculate an annual percentage rate.

```text
Interest          = principal × flat rate, rounded once
Total repayable   = principal + interest
Remaining balance = total repayable − repayments − write-offs
```

For example, a **$1,000** loan at **5%** flat interest is **$1,050** repayable. After a **$250** payment, the remaining balance is **$800**. Interest does not compound or accrue daily.

Amounts are stored as integer hundredths and rates as integer basis points. Interest rounds half up to the nearest hundredth. A repayment cannot exceed the remaining balance.

| Status | Meaning |
|---|---|
| Pending | Agreed but not disbursed. Excluded from portfolio totals. |
| Active | Disbursed, with a balance remaining and a due date of today or later. |
| Overdue | An unpaid balance remains after the due date. |
| Settled | The balance reached zero through repayments, a write-off, or both. |

A **write-off** closes a loan without counting the forgiven balance as cash received. You can reopen a written-off loan. Removing or reducing a repayment also reopens a settled loan if the correction leaves money outstanding.

**Currency:** USD, EUR, GBP, and IRR are display choices for the entire ledger. Changing currency does not convert amounts or fetch exchange rates. Use one denomination consistently.

**Reminders:** The bell, Overview notice, and Deadlines screen show in-app reminders. Choose a lead time of 1, 3, 7, 14, or 30 days. Tenor does not send operating-system notifications while closed.

## Storage, backups, and privacy

Loans, repayments, and activity records live in a local SQLite database. Preferences are stored separately. Tenor does not require a sign-in or sync data to a backend.

| Task | Where to go |
|---|---|
| Analyze records in a spreadsheet | **Settings → Data → Export to CSV** |
| Save a restorable copy | **Settings → Data → Back up**, then **Share file** to keep a copy outside the app |
| Restore records | **Settings → Data → Restore from backup**, then select a local backup or paste its JSON text |

Restoring **replaces** the current ledger rather than merging it. Make a fresh backup first. CSV is for reporting, not restoration.

> **Keep financial information private.** Exports and backups are unencrypted. Never commit real borrower records, database files, or personal backups to this repository. Deleting a loan removes its repayments from totals but retains marked entries in Activity. Clearing the ledger does not erase previously exported files.

## Developer guide

Tenor uses Flutter, Dart, and Material 3. All application code lives in [lib/main.dart](lib/main.dart), organized into 19 numbered sections. Search for these classes to navigate the file:

| Starting point | Responsibility |
|---|---|
| `Money`, `Dates` | Integer financial arithmetic, formatting, and calendar rules |
| `Loan`, `Repayment`, `LoanSnapshot`, `Portfolio` | Records and derived balances |
| `SqliteLedgerStore`, `LedgerChange` | Transactional writes to the local ledger |
| `AppController`, `AppScope` | State management, queries, and status changes |
| `CsvCodec`, `BackupCodec`, `FileService` | CSV export, JSON restore, and file sharing |
| `AppTheme`, `Palette`, `Typo`, `OnboardingPainter` | Themes, typography, and custom illustrations |

The [package manifest](pubspec.yaml) includes `material_ui`, `sqflite`, `shared_preferences`, `path_provider`, and `share_plus`. No Firebase project, API key, or external image assets are needed to run the app.

### Checks

```sh
flutter analyze
flutter test
```

The [included tests](test/ledger_test.dart) cover interest rounding, portfolio reconciliation, overpayment rejection, settlement reversal, and backup restoration. They use an in-memory ledger. Test native SQLite persistence and file sharing on your target devices before releasing a build.

## Feedback and contributions

Use the repository’s **Issues** tab to report a bug or suggest a feature. For bugs, include the platform, Flutter version, steps to reproduce, and expected versus actual behavior. Use fictional amounts and names in screenshots or examples.

For changes to repayment or balance logic, include a regression test and run both checks above before submitting a pull request.
