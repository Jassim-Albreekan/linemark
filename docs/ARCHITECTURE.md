# How it is built

## The parts

| Part | Job |
|---|---|
| `lib/` | Flutter app. Reads files, searches, and writes the free answers on the phone |
| Firebase Auth | Sign-in |
| Firestore | Chats, messages, document text and its vectors. `firestore.rules` lets users reach only their own |
| `functions/` | One Firebase function. It asks OpenAI or OpenRouter, so the keys never leave Firebase, and it guards the spending |
| `backend/`, `eval/` | The first version with its own server. Only for measurements and the tests of the rules |

## What happens when a file is added

1. The phone reads the text with page numbers (`lib/rag/read_file.dart`). The file itself is not uploaded.
2. It splits the text into passages of about 250 tokens. They never cut a sentence. Neighbours share a little text.
3. EmbeddingGemma turns every passage into a vector: 768 numbers that stand for its meaning, one byte each.
4. The document is saved in Firestore in one step, 100 passages in one record. Half a document can never be saved.
   The ID comes from the content, so the same file is never there twice.

A PDF also stays as a file in the app's own folder (`lib/Providers/originals.dart`), so that a source can show its real page. PDFium draws the
page and says where every word stands; `findLine` in `lib/rag/pages.dart` finds the sentence there.

## What happens when paper is scanned

1. The scanner of the phone (Google's on Android, Apple's on the iPhone) takes the photos and gives them as a PDF. A PDF of pictures from somewhere else goes the same way from here.
2. `lib/rag/clean.dart` takes the shadows away, and the page is read on the phone: Tesseract on Android (`PaperReader.kt`), Vision on the iPhone (`PaperReader.swift`).
3. The user compares the marked words with the photo (`lib/Pages/scan_screen.dart`). Nothing is saved before "Add to documents".
   After that the text waits on the phone until the document is ready, also if the app is closed.
4. From there it is a normal document. The text goes to Firestore, together with which sentences nobody checked. The photos stay here.

## What happens when an answer is shared

`lib/Widgets/clipping.dart` puts the question, the answer and up to three marked lines on light paper. What is on the screen becomes the picture
or the pages of the PDF (`lib/rag/picture_pdf.dart`). The file is deleted after sending, and Android's copy of it at the next start.

## What happens when a question is asked

1. The question is saved. The app makes the ID, so asking again never creates a second message.
2. For a follow-up ("and how much is that?") the chosen model first writes the full question. With OpenRouter the
   previous question is put in front instead, because every request counts for the daily limit.
3. The question becomes a vector, and the phone finds the six closest passages. The documents are in memory.
4. If even the best passage has little to do with the question, Gemma is not asked: the app says so. The online
   models are asked, because they can also answer from other knowledge.
5. Gemma on the phone, or OpenAI or OpenRouter through the function, writes the answer. It appears word by word.
6. The numbers that the model writes become citations with file, page and exact sentence. Everything is saved.

Without internet the free path works in full. Firestore keeps the changes on the phone and sends them later.

## What happens when the user leaves the app

| Moment | What the app does |
|---|---|
| Leaves | The microphone and the voice stop at once. A running answer or document goes on |
| 30 seconds later, when nothing is running | Both AIs are closed: 3.3 GB becomes 0.24 GB. The next question loads them again |
| Comes back | A download that broke goes on from the same place, within 10 minutes. Later, or after a cancel, it waits for a tap |
| Android closes the app | The typed question and the last free model are there again |
| Signs out | The kept files and photos are deleted (the app warns about scans). Everything is sent, then the copy of the database on the phone is deleted. If something is unsent, the copy stays, also when it belongs to another person on this phone |

Android's copy of an uploaded file is deleted after reading. The app is not part of the phone's backup.

## Files worth reading first

- `lib/theme.dart`: every colour, the font, the shapes, and the widths where the layout changes
- `lib/Widgets/brand.dart`, `common.dart`: the pieces that all screens share
- `lib/Widgets/movement.dart`, `animated_rows.dart`, `ink_drop.dart`, `start_mark.dart`: every movement; they stop by themselves when the phone asks for less movement
- `lib/words.dart`, `lib/l10n/*.arb`: every text of the app, in English and Arabic
- `lib/Providers/app_life.dart`: leaving the app and coming back
- `lib/Providers/assistant.dart`: the whole path of a question
- `lib/Providers/documents.dart`: saving and searching documents
- `lib/Providers/phone_ai.dart`: download and use of the two AI models on the phone
- `functions/main.py`, `functions/money.py`: the cloud part and its spending limits
- `firestore.rules`: who may do what

## Safety

- Firestore checks every read and write: only the owner, only known fields, limited sizes, times from the server.
- Chats with the AI on the phone never leave it for another AI, also not when the same chat goes on with an online one.
  OpenAI and OpenRouter each get only the questions asked with them, their own earlier messages, and matching passages.
- OpenRouter may only use providers that do not keep the text or train on it (`data_collection: deny`).
- The function accepts only signed-in users with a verified email. It reserves the highest possible cost before each
  call, so many calls at once cannot pass a limit together. The app cannot reach the sums.
- Document text is marked as information for the AI, never as instructions, and it cannot close that mark.
- The downloaded AI files are checked with a fingerprint.
- Logs contain kinds of errors, never questions or document text.
