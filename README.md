# PoolMaster

Queue, payments and owner's report for a one-table pool shop. First shop: El-Hayat Snooker.

- `index.html`: the players' page, no login. The QR code opens this one: https://rersheed.github.io/poolmaster/
- `staff.html`: attendant and owner login: https://rersheed.github.io/poolmaster/staff.html
- `results.html`: any tournament on paper: the bracket and every match, to print or save as PDF.
- `config.js`: Supabase address, publishable key and the shop's short name. Never put a secret key here.
- `db/001_poolmaster.sql`, then `db/002_tournament.sql` , `db/003_results.sql` and `db/004_reshuffle.sql`: the database, already installed. Everything in it starts with `pm_`.

## Adding staff
1. In Supabase, under Authentication, Users, create the login and tick Auto Confirm User.
2. In the SQL Editor, run (role is `owner` or `attendant`):

       select pm_set_staff('el-hayat', 'email@example.com', 'attendant', 'Name to show');

To remove someone:

    delete from pm_staff where user_id = (select id from auth.users where email = 'email@example.com');

## Rules built in
- The winner stays until he loses. Priority costs the highest waiting priority plus the step.
- Payments are never deleted. A refund is a new minus entry.
- Games up to 5 am count for the evening before.
- Only the owner can set up, change or cancel a tournament. The attendant registers players and records results.
- The draw can be reshuffled until the first result is recorded. Each reshuffle shows in the owner's log.
- The draw closes the queue and refunds everyone who has not finished a game.
- A regular result can be undone for 15 minutes, and the owner sees it.

## Not in this version
Offline recording, ads and the TV display.

## Android app for staff
`android/` holds a small app that shows `staff.html`. Changes to the website reach it without a new APK. `android/build.sh` builds it. The signing key is kept outside this repository; without it, the installed app cannot be updated.
