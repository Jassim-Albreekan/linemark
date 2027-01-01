<div align="center">

<img src="docs/icon.png" width="96" alt="">

# Linemark

**A RAG app for the phone. Ask your documents by text or voice, and see the exact line the answer comes from.**

[**Install on Android**](https://github.com/Jassim-Albreekan/linemark/releases/latest) &nbsp;|&nbsp; [All features](#all-features) &nbsp;|&nbsp; [How the RAG works](#how-the-rag-works) &nbsp;|&nbsp; [Results](#results) &nbsp;|&nbsp; [Run it yourself](docs/SETUP.md)

[![tests](https://github.com/Jassim-Albreekan/linemark/actions/workflows/tests.yml/badge.svg)](https://github.com/Jassim-Albreekan/linemark/actions/workflows/tests.yml)

<img src="docs/media/answer.gif" width="300" alt="A question is typed, the answer appears with numbers, and a tap on a number opens the marked line in the document">

</div>

RAG means retrieval-augmented generation: the app first **finds** the right passages in your documents, then an AI **answers only from them**. Here both steps can
run on the phone itself, free and without internet.

**Languages:** the app's interface is in Arabic and English. The AI is not limited to these two: Gemma 4 supports
[35+ languages](https://huggingface.co/google/gemma-4-E2B-it), and the search model was trained on
[100+](https://huggingface.co/google/embeddinggemma-300m).

## The problem

Companies keep their answers in PDFs, Word files and paper, often half in Arabic and half in English. Finding one rule takes minutes. A chatbot is faster,
but it can sound sure and be wrong, and nobody can check it.

Linemark answers in seconds and shows its proof. Tap the number after a sentence, and the real page opens with the line marked. If the documents do not have
the answer, the app says so.

## What it can do

<table>
<tr>
<td width="33%" align="center"><img src="docs/media/page.gif" width="240" alt="The real page of a PDF with the line marked"><br><b>Proof on the real page</b><br>The number of a source flies to its line. You see the page as it was printed.</td>
<td width="33%" align="center"><img src="docs/media/arabic.gif" width="240" alt="The app turns to Arabic and an Arabic question is answered"><br><b>Interface in Arabic and English</b><br>The whole app turns to right-to-left. Ask in one language about a document in another.</td>
<td width="33%" align="center"><img src="docs/media/scan.gif" width="240" alt="A scan of paper is read, and a word to check is marked"><br><b>Paper becomes text</b><br>The phone reads scans by itself, and marks words that a person should check.</td>
</tr>
<tr>
<td align="center"><img src="docs/media/documents.gif" width="240" alt="A document is added and read"><br><b>PDF, Word, text, Markdown</b><br>A PDF of three pages is ready for questions in about 3 seconds.</td>
<td align="center"><img src="docs/media/share.gif" width="240" alt="An answer is shared as a picture"><br><b>Share an answer with its proof</b><br>As a picture, a PDF or text. The marked line goes along.</td>
<td align="center"><img src="docs/media/refuse.gif" width="240" alt="The app says that the documents do not cover a question"><br><b>It says when it does not know</b><br>No passage that fits, no made-up answer.</td>
</tr>
<tr>
<td align="center"><img src="docs/media/models.gif" width="240" alt="The list of three AI models"><br><b>Three AIs to choose from</b><br>Each one shows its price and if it works right now.</td>
<td align="center"><img src="docs/media/start.gif" width="240" alt="The app starts and the login appears"><br><b>Its own look</b><br>Paper, ink and one yellow marker. Every icon and movement is drawn in code.</td>
<td align="center"><img src="docs/media/chats.gif" width="240" alt="The menu with the chats"><br><b>Chats that stay</b><br>They get a title by themselves, and are saved for the next time.</td>
</tr>
</table>

The recordings show the real app in an Android emulator, with the AI running on it. The waiting time is cut shorter; the real times are
[below](#results). The amounts in the list of AIs are test values.

### All features

| | |
| --- | --- |
| **Voice** | **Speech-to-text (STT):** speak your question, and it is sent after a pause.<br>**Text-to-speech (TTS):** hear any answer, and stop it with a tap.<br>**Voice chat:** ask by voice, and the answer is read aloud by itself. It goes through the same search, so it shows its sources too. |
| **Answers** | Numbered sources, the exact line marked on the real page, and a clear "not covered" when the documents have no answer. Stop an answer halfway, copy it, or share it as a picture, PDF or text. |
| **Documents** | PDF, Word, text and Markdown, up to 20 MB each. Choose which documents a chat may use. |
| **Paper scan (OCR)** | Scan pages with the camera. The app marks words to check, and you compare them with the photo. |
| **AI models** | Gemma 4 on the phone, OpenRouter or OpenAI. Each shows its price and if it works now. OpenAI can also search the internet. |
| **Offline** | After one download, the search and the free AI work without internet. |
| **Chats** | Saved, with automatic titles. Rename or delete them. |
| **Languages** | Interface in Arabic (right-to-left) and English. Ask in many more languages. |
| **Account** | Sign-up with email confirmation. Delete your account and all its data from inside the app. |

### The three AIs

| AI | Price | Where it runs | Your own key |
| --- | --- | --- | --- |
| Gemma 4 | free | **on the phone**, also without internet | not needed |
| OpenRouter | free, with a daily limit | in the cloud | needed |
| OpenAI | paid | in the cloud, can also search the internet | needed |

## How the RAG works

<img src="docs/rag.svg" width="980" alt="Add a document: read, split and embed it. Ask: embed the question, retrieve the 6 closest passages, generate the answer from them. Prove: check each number, find the sentence, mark the line on the page.">

| Step | How | Code |
| --- | --- | --- |
| Read | PDFium with own code for the order of Arabic text and tables. Tesseract (Android) or Vision (iPhone) for photos | [`lib/rag/read_pdf.dart`](lib/rag/read_pdf.dart), [`lib/Providers/paper_reader.dart`](lib/Providers/paper_reader.dart) |
| Split | About 250 tokens, whole sentences, neighbours share a little text | [`lib/rag/split.dart`](lib/rag/split.dart) |
| Search | EmbeddingGemma 300M, 768 numbers for each passage, one byte each | [`lib/Providers/documents.dart`](lib/Providers/documents.dart) |
| Answer | Gemma 4 E2B with llama.cpp on the phone, or OpenRouter or OpenAI through one cloud function | [`lib/Providers/assistant.dart`](lib/Providers/assistant.dart), [`functions/`](functions) |
| Cite | The numbers the model writes become the file, the page and the exact sentence | [`lib/rag/answers.dart`](lib/rag/answers.dart), [`lib/rag/pages.dart`](lib/rag/pages.dart) |
| Voice | The phone's own speech-to-text before the search, and its text-to-speech after the answer | [`lib/Providers/voice.dart`](lib/Providers/voice.dart) |

Sign-in, chats and the text of documents are in Firebase. The keys for the online models stay in the cloud function, which also counts the money. More in
[ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Results

Measured on 13 documents of a made-up company and 60 questions in Arabic, English and across both. 40 questions were used to choose the settings. 20 were kept
aside until the end.

| The AI on the phone | 40 questions for tuning | 20 questions kept aside |
| --- | --- | --- |
| Search finds the right passage | 33 of 33 | **16 of 17** |
| The answer cites the right passage | 32 of 33 | **16 of 17** |
| Questions without an answer are refused | 7 of 7 | **3 of 3** |

In the one miss, the app said that the documents do not cover the question. You can read
[all 20 questions and answers](eval/results/phone-final.md). When the same question was asked again on a computer, the AI gave a wrong answer.

**Other languages:** 23 more questions in 14 languages, from French to Korean, about the same documents. All 23 answers came in the language of the
question, 18 of 19 were found, and 4 of 4 without an answer were refused. [All questions and answers](eval/results/languages.md).

How sure is this? It is a small test. Claude Code wrote the documents and the questions, and no person has reviewed them yet. Real collections are larger and
harder. [`eval/`](eval) has everything to repeat it with other documents.

**Reading paper**, on 12 simulated photos (turned, blurred, badly lit). Real paper was not measured.

| | Words found | Numbers found |
| --- | --- | --- |
| English text | 100 % | 32 of 32 |
| Arabic text | 94.0 % | 23 of 23 |
| Arabic price table | 93.0 % | 33 of 35 |

**Speed**, on a real phone (OnePlus 12R, all without internet)

| | |
| --- | --- |
| Find the passages in one document | 23 ms |
| First word of the answer | 5.2 s |
| Whole answer | 7.7 s |
| Read a PDF of 3 pages, ready for questions | 2.6 s |
| Scrolling a chat, pictures in time for 120 Hz | 99.6 % |
| Start of the app | 0.96 s |

All numbers and how they were taken: [PERFORMANCE.md](docs/PERFORMANCE.md).

## Security

Reviewed on 31 December 2026: the app, the database rules, the cloud function and the build. One high and ten medium findings are fixed, except for a few that are
accepted with a reason. The review was done with Claude Code. Nobody from outside has tested it.

- Each user can only reach their own data. 47 tests try to break the database rules.
- The app holds no AI key. The function checks who asks, and reserves the money before each paid call.
- Text in a document is treated as information, never as an order to the AI.
- 275 packages were checked against a list of known holes: none found.

The full list, also with what is still open: [SECURITY.md](docs/SECURITY.md). What happens with your data: [PRIVACY.md](PRIVACY.md).

## Problems that took the longest

**Arabic PDFs come out scrambled.** Many PDFs store Arabic letters backwards or out of order, and standard readers pass that on. Linemark ignores the
stored order and rebuilds each line from the place of every letter on the page, also for numbers and English words inside an Arabic line.

**More search was worse search.** The usual advice is word search and vector search together. Here that found less: an Arabic question shares no words with an
English document, so word search pushed the right passage down. Vector search alone found 33 of 33. The [numbers](docs/DECISIONS.md) decided.

**Photos of paper lose numbers.** The text reader dropped digits between Arabic words, so 7,900 became 0. The app now reads each number a second time with the English
model. It still marks every number on such a page, because a wrong price is worse than one more look.

**A language model on a phone is large.** 3 GB to download and up to 4.8 GB of memory. The download goes on after a break and is checked, and the memory is given back 30
seconds after you leave the app.

**An AI bill can explode.** Two requests at once could both spend the last cent. So the function reserves the highest possible price first and gives back the rest.

## Install

1. Download `linemark.apk` from the [latest release](https://github.com/Jassim-Albreekan/linemark/releases/latest) and open it on your phone. Android asks if it may install apps from
   your browser.
2. Create an account and open the link in the email.
3. Download the free AI (3 GB, use Wi-Fi) and add a document.

You need Android 7 or newer on a 64-bit phone. The AI on the phone needs 6 GB of memory or more. With less, choose OpenRouter. All users of this demo share 50 free
OpenRouter questions a day, and OpenAI is turned off in it. Do not add secret documents: [why](PRIVACY.md).

## Use your own API keys

This repository has no keys. For OpenRouter and OpenAI you need your own. They go into the secrets of your own Firebase function, never into the app:

```bash
firebase functions:secrets:set OPENROUTER_API_KEY
firebase functions:secrets:set OPENAI_API_KEY
firebase deploy --only functions
```

[SETUP.md](docs/SETUP.md) shows each step, also a way to run everything on your computer without any key or account.

## The story

**2025, without AI.** I wrote the first version by hand: a Flutter chat app with login, voice and OpenAI. That code is the
[first commit](https://github.com/Jassim-Albreekan/linemark/tree/944961d6d6425d2a63ea61c02910a17c2afa0950) of this repository.

**2026, with AI.** I rebuilt it as a RAG app together with [Claude Code](https://claude.com/claude-code). It wrote the new code, the tests and the documents. I decided what to
build, chose the name, the design and the models, set the limits for money and data, and tested it on my phone.

## Limits

- The iPhone version is built and tested on a simulator, never on a real iPhone. There is no iPhone download.
- One phone was measured. A phone with 6 GB of memory was not tried.
- Languages other than Arabic and English were tested with 42 questions, and with 5 short texts in French, German, Spanish, Turkish and
  Chinese. No long documents. The fixed sentences of the
  app, such as "Your documents do not cover this", and the voice that reads aloud are only in Arabic and English.
- Voice uses the speech services of the phone, in Arabic and English. On some phones they need the internet. You tap the microphone for each question.
- Paper can be read in Arabic and English only.
- Arabic-Indic digits (٣٠) on paper cannot be read yet. The app marks them for checking.
- The marks on a scan are a help, not a promise. In one test, a smudged name was read wrong and not marked.
- "Delete my account" was tested with a local Firebase, not yet with an account on the demo server.
- Two Arabic columns side by side in a PDF can get mixed.
- The paid OpenAI path was tested with a stand-in, not with a real answer.

## License

[MIT](LICENSE). The AI models are downloaded from Hugging Face and have their own terms, such as the [Gemma terms](https://ai.google.dev/gemma/terms). The font is Readex Pro (Open Font License).
"Najd Falcon Equipment Rental" and all its documents are made up.
