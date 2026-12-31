# Security

Reviewed on 31 December 2026: the app, the Firestore rules, the cloud function and the build settings. Two reviewers read
the code separately, one for the server side and one for the app. Each finding was checked against the code, and each fix
that can be tested has a test that failed with the old code.

## Result

| Severity | Found | Fixed | Open |
| --- | --- | --- | --- |
| Critical | 0 | | |
| High | 1 | 1 | The bill still needs a budget limit in Google Cloud, see below |
| Medium | 10 | all, except what is listed under "Accepted" | |
| Low | 15 | part of them | The rest is listed below |

275 packages (137 Dart, 138 Python) were compared with the OSV database. None has a known hole.

The fixed rules and the fixed function went live on 31 December 2026.

## What protects the data

- Each user reads and writes only their own data. The Firestore rules check it for every record. Without a verified email
  a user can only have a profile.
- The app holds no AI key. The keys are secrets of the cloud function, and only the function reads them.
- The function checks the sign-in and the email, then counts the money before it calls an AI. Two questions at the same
  moment cannot both use the last cent.
- The logs of the function hold no questions, no document text and no keys.
- The AI for the phone is downloaded over HTTPS, and its SHA-256 must match before it is used.
- Original files and scans stay in the private storage of the app, with one folder for each user. Android makes no backup
  of them, and signing out removes the temporary copies.
- The app allows no unencrypted connections, except in the debug build that talks to a local Firebase.
- For the AI on the phone, the signs that steer a language model are removed from questions and documents, so a document
  cannot pretend to be the system.

## What was fixed

**High: the database could be filled at the owner's cost.** An account without a verified email could write as much as it
wanted. The rules now ask for a verified email. Messages need an existing chat, and parts of a document need an existing
document and a number that belongs to it.

**Medium**

- An account can be deleted in the app, with all its chats and documents. (Added after the review.)
- Each user can make at most 120 calls an hour to the function, and 15 free online questions a day.
- Requests that are too large are refused before they are read.
- When many calls end at once, the unused part of a reservation is now given back. It is never given back twice.
- A small Word file could unpack to a very large one and fill the memory. The app reads at most 8 MB of it.
- Hidden and deleted text in Word files was read, so a document could carry instructions that nobody sees. Text that is
  marked as hidden or deleted is skipped now. Text that is only white, tiny or hidden by a style is still read.
- File names and source names could contain invisible characters that change the reading direction.
- The Facebook SDK collected app events and the advertising ID. Both are off, and the permissions are removed.
- Signing out while a document was being saved could lose the scan. The app now asks first. The photos
  of a scan are also kept when the server refuses to save the document.

## Open

For the owner of the Firebase project:

1. Set a budget limit in Google Cloud. The rules cannot limit how many records a verified user writes.
2. Turn on App Check, so that only the real app can call the function.
3. Limit the Firebase API key to the app, and keep anonymous sign-in off.

Accepted, with the reason:

- The rules set no size for a record. Firestore itself stops at 1 MB for each one.
- Each user may use the paid model for 1 dollar a day, out of 8 in total. Three accounts could use it up in three days. A
  lower limit would stop honest long questions.
- Web sources with `http` can be opened, because real pages still use it. The app shows the host under the title.
- A document can try to give the AI instructions. The app marks the text as a source and tells the model to ignore
  instructions in it. No model follows that every time, so the app shows the sentence behind each answer.

Known and not fixed yet:

- All users share 50 free online questions a day. A question that fails counts too, so somebody can use up their 15
  without an answer.
- Spoken questions may go to the speech service of the phone.
- The list of recent apps shows a picture of the open chat.
- Hidden text in a PDF is read, and text boxes in Word files are not.
- A PDF made to be slow can block the reading of other PDFs until the app starts again.
- A refund from before midnight counts for the new day. The total stays right.
- If the account ends without the sign-out button, its files stay in the private storage of the phone.

## Not checked

- No attack was tried on the live project.
- The new rules look up the document for each of its parts. A document with 30 parts was saved on the live service.
  Documents with 200 parts pass in the Firestore emulator, but that size was not tried live.
- Nobody from outside has reviewed the app.
- Whether OpenAI bills the whole question again after each internet search. That needs paid calls.
