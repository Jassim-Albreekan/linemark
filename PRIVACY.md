# Privacy

Linemark is a demo app. This page says what it does with your data. Last change: 31 December 2026.

**Please do not add secret documents.** The text of your documents is stored online, and the person who runs the project
could technically read it.

## What is stored online

The app uses Google Firebase. These things are stored there under your account:

- your email, your name and how you sign in
- the text of your documents, cut into passages, with the numbers the search needs
- your chats, with the questions, the answers and their sources

Google encrypts this data on its servers and on the way. It is not end-to-end encrypted. Access rules let each signed-in
user read only their own data.

## What stays on your phone

- the original files, so that a source can show its real page
- the photos of paper you scan. The phone reads the text itself, and only the text is stored online
- questions to Gemma, the free AI on the phone, are answered on the phone. The chat itself is saved online, as above

## What goes to other companies

- **OpenRouter**, only if you choose it for a question: that question, your earlier messages to it in the same chat, and up
  to six passages from your documents. The request allows only providers that say they do not keep the text.
- **OpenAI**, only if you choose it: the same things. It may also search the internet.
- **Speech:** the phone turns your voice into text. Depending on the phone, Google or Apple does this online.
- **Google sign-in**, if you use it.
- **Hugging Face** delivers the AI for the phone. It sees your internet address, as every website does.

The app has no ads and no tracking.

## How to delete it

- One chat or one document: use its delete button.
- Everything: open the menu, tap the three dots next to "Sign out", then "Delete my account". This deletes your account, your
  chats and your documents. Backups at Google can take longer to disappear.
  In version 1.0.0 this still waits for an update of the demo server. Until then it shows an error and deletes nothing.

## Questions

Open an [issue](https://github.com/Jassim-Albreekan/linemark/issues). Do not write private things there, because everybody can read it.
