# Glossary

- **Owner**: the app's user. Exactly one person has this role.
- **Person**: anyone who holds or spends money: owner, family, manager, employee, other.
- **Project**: what money is spent on: land, construction, plantation, livestock, business, savings, other.
- **Transfer**: money moving from one person to another. It is not yet an investment.
- **Fee**: the cost of a transfer, paid by the sender on top of the amount. Neither invested nor held by anyone.
- **Expense**: money spent on a project, paid by one person.
- **Entry**: a transfer or an expense. The journal lists all entries.
- **Backup**: a dated folder with a full copy of the data, written once a day into the folder the owner chose.
- **Export**: the same folder, written on demand anywhere.
- **Restore**: loading a backup into an app that holds nothing but the owner.
- **Receipt** (`Attachment` in code): a photo or PDF that proves a transfer or an expense.
- **Flow**: the route of the money, from the owner through the people who hold it to the projects. For each person: opening balance + received + owed at the end = spent + passed on + still held + already owed at the start. A transfer has no project, so with a project filter only the payers are shown.
- **Filter**: period, project and person, applied to the overview and the journal. A balance is the one on the last day of the period, and ignores the project. The page of a project or a person always shows everything.
- **Invested**: the sum of expenses on investment projects. Transfers never count.
- **Balance held**: money a person received and has not yet spent or passed on, in XOF. Negative means the owner owes that person. The owner has no balance.
- **Family support**: a project with `isInvestment = false`. Listed, but left out of invested totals.
