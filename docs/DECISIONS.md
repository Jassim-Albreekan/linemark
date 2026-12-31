# Decisions

Why the app is built this way, with the numbers behind it. The oldest parts are about the first RAG version, which ran on a
server with larger models. The app now does this work on the phone, and the search rules stayed the same.

## Settings that come from measurements

33 of the 40 tuning questions have an answer. Embeddings: BGE-M3. "Cross" means that question and document are in
different languages. Repeat it with `cd backend; uv run python ../eval/run_eval.py search`.

| Search | Passage size | Recall@5 | Cross | MRR | Median |
|---|---|---|---|---|---|
| meaning only (**used**) | 250 | 1.000 | 1.00 | 0.965 | 28 ms |
| words only | 250 | 0.788 | 0.00 | 0.773 | 24 ms |
| both | 250 | 0.879 | 0.43 | 0.817 | 30 ms |
| both + reranker | 250 | 1.000 | 1.00 | 0.985 | 76 ms |
| meaning + reranker | 250 | 1.000 | 1.00 | 0.985 | 75 ms |
| meaning only | 400 | 1.000 | 1.00 | 0.929 | 27 ms |
| both | 400 | 0.848 | 0.29 | 0.803 | 29 ms |

- **Search by meaning only, not both.** Meaning and words together were expected to win. Here that was worse: an Arabic
  question shares no words with an English document, so word search returns wrong passages and pushes the right one
  down. Other mixes were tried (9 per passage size). The best reached the same recall as meaning only, but a lower MRR.
- **No reranker.** It moved the right passage up a little (0.965 to 0.985). But the final answers were equally good
  with and without it (33 of 33, and 7 of 7 refused), and it costs about 0.1 seconds and more graphics memory.
- **250 tokens per passage.** Same recall as 400, better MRR.
- **Threshold 0.45.** Questions with an answer scored 0.51 or more, those without 0.41 to 0.55. The two groups overlap,
  so the limit only stops the clear cases. The AI refuses the rest. For OpenAI vectors it is 0 until it is measured.
- With more documents, or many exact codes, word search and the reranker can become useful. Both are still in the code
  (`SEARCH_MODE=hybrid`, `RERANK=true`). Measure again before changing them.

Goals: recall@5 of at least 0.85 (reached: 1.00), 9 of 10 unanswerable questions refused (reached: 7 of 7
and 3 of 3), first word within 3 seconds (reached: 0.15 s, with the local model only).

**One wrong answer in the final test.** "What rate is paid for extra hours?" meant overtime pay. The AI answered with
the price for extra machine hours. The question is unclear, but it stays counted as wrong.

**Changed after the final test:** a follow-up question is now shown to the AI together with its full form. The 60
questions have no follow-ups, so the results stay valid.

**Not measured:** OpenAI search, OpenAI answers and their real cost (no key), and an automatic judge.
Whether answers are true was read by Claude Code, not by a person.

## Other decisions

| Decision | Why |
|---|---|
| The user picks free or paid for each question, free is the default | Nobody pays by accident. Only a free choice is remembered after a restart, never the paid one |
| The AI's memory is given back 30 seconds after leaving the app | Android closes large apps first. Loading again takes about 4 seconds on the emulator, so a short look at another app costs nothing |
| No language button at the microphone | One button less. The microphone uses the language of the phone. Reading aloud follows the language of the answer |
| One choice covers both jobs, search and answers | Simple to understand. OpenAI does both when "paid" is chosen |
| Vectors have their own table, one row for each model | Switching needs no new upload |
| `gpt-6.1-terra` for paid answers, `gpt-6-luna` for titles and follow-ups | OpenAI labels Terra as fast, and it costs half of `gpt-6.2-sol`. Estimate: $0.0012 per question, from the local model's token counts |
| Only the paid model searches the internet | OpenAI does the search on its servers ($10 for 1,000 searches). The local model has no such tool, and "free" stays private |
| Documents first, internet second | The app is for company documents. The model gets this order as an instruction, and it chooses |
| Web answers must have a source, and the source opens in the browser | OpenAI requires visible links. The server accepts only `http` and `https` addresses |
| Only an instruction keeps document text out of internet searches | The model writes the search words itself, so this cannot be guaranteed. For secret documents, use the free model or set `PAID_WEB_SEARCH=false` |
| The Claude code stays, behind the server setting `PAID_LLM=anthropic` | It is written and tested with a sample reply. Users do not see it |
| Local model numbers its sources itself | It has no citation feature. Every sentence gets a number, and the server turns numbers into citations |
| Local model does not "think" first | Thinking delays the first word by seconds |
| Spending stops at $8 in total if no other limit is set | A mistake cannot become expensive |
| $3 per day for everyone, $1 per day for one user | One user cannot spend everything, for example with many large files |
| Costs are kept in a file (`ai_ledger.jsonl`), not in the database | A reset of the database must not reset the budget |
| Stopped answers are counted with an estimate | The AI service does not send the final numbers. The estimate is high on purpose |
| `ai_usage` table next to `query_logs` | Deleting a chat must not reset a user's hourly limit |
| `line_pages` for each passage | A passage can cross a page. A citation needs the page of its own sentence |
| Arabic PDFs are read by the position of the letters | The PDF library returns many Arabic words reversed. Limit: text in two columns can mix |
| A page with almost no text and a large image counts as a scan | The user gets a clear message instead of an empty document. Reading scans (OCR) is not included |
| Arabic stop words are removed in Python | PostgreSQL has no list for Arabic |
| A chat is deleted messages first | If it fails, the chat is still in the list and the user can try again |
| Own route to stop an answer | Closing the connection must not stop it, because phones lose connections all the time |
| One server process | Running answers are kept in memory. More processes would need a shared store such as Redis |
| Every file is read in its own process, for 3 minutes at most | A harmful or damaged file cannot stop the server. It costs about 1.3 seconds per file |
| Claude refusals are shown as an error, without asking a second model | Simple, and rare for company documents |
| Made-up Firebase config for debug builds | A debug app cannot reach the live project |
| Profile builds use the live project | Test data and real data never mix, and the build type shows which one it is |
| Live `google-services.json` is not in git | Put your own file into `android/app/` for a profile or release build |

## AI on the phone (30 December 2026)

Measured with `eval/phone_search.py` on this computer, and in the x86 Android emulator, and on one real phone (table below).

| Search model | Size | One passage, emulator | Right passage in the first 6 / 4 / 1: 33 tuning questions | The same: 17 questions kept aside |
|---|---|---|---|---|
| EmbeddingGemma 300M Q8 | 334 MB | 0.5 s | 33 / 33 / 29 | 16 / 15 / 12 |
| BGE-M3 Q8 | 635 MB | 1.8 s | 33 in the first 5, first 4 not measured | 17 / 17 / 14 |

- **EmbeddingGemma** was chosen on the tuning questions: equal there, half the size, three times faster. On the questions kept aside BGE-M3 was better, by one question in the first 6. EmbeddingGemma missed `ar-09`. The difference is small, but it is on Arabic and mixed-language questions, so compare again with more questions.
- Both models were tried on the questions kept aside, so for search these questions are no longer unseen.
- **Six passages** go to the phone's model. Four would be faster and looked safe on the tuning questions, but lost one more of the questions kept aside.
- **Gemma 4 E2B** writes the answers. In the emulator it loaded in 1.2 s. The first word came after 14 s for a new text, and after 0.4 s for a second question about the same text.
- **Real phone** (OnePlus 12R, Snapdragon 8 Gen 2, 16 GB, 30 December 2026). One try each, test version of the app with the local Firebase over a cable, from tapping Send until the answer was saved:

  | Task | Time |
  |---|---|
  | First question, the AI also has to start | 10.9 s |
  | Follow-up question | 8.6 s |
  | Arabic question | 9.1 s |
  | Question that is not in the documents | 1.8 s |
  | Reading a 3-page Arabic PDF | about 6 s |

  The app used 2.9 GB of memory. A phone with 6 GB was not tested.
- A passage full of numbers has up to 1,000 tokens, because each digit counts. The search model now takes 2,048 in one step (the library's default is 512, and such files failed). Reading many numbers is slow: such a question took more than 80 s in the emulator.
- The function's tests cannot check an expired sign-in: the local Firebase accepts it. The live check is done by Google's library.

## Free models online (OpenRouter, 30 December 2026)

- **`openrouter/free`**: OpenRouter [picks a free model by chance](https://openrouter.ai/docs/guides/routing/routers/free-router). Its page does not say what happens when that model fails, so the function asks up to 3 times, but never after the first word.
- **One request for each question.** 50 free requests a day are for all users together. Titles are the first words of the question, and follow-ups are not rewritten.
- **`data_collection: deny`** is sent with every question, and free models are left with it.
- **First real try** (30 December 2026, four questions from this computer): all answered, one of them after a second try because a provider was busy. English, Arabic, right sources, and "not in the documents" were correct. The first word came after 3, 11, 19 and 20 seconds. At least one answer came from `recursive/flint-v1.1:free`.
- **No internet search**, because OpenRouter charges for it. Web links that a model writes are shown as plain words: it can only invent them.
- The same limit of 20 questions an hour for each user protects the daily limit only a little.

## State of the models in the list

- **OpenRouter** reports the free questions left today ([key information](https://openrouter.ai/docs/api/api-reference/api-keys/get-current-key)). It counts with a short delay.
- **OpenAI** has no official way to read the credit left. A tiny real request shows if it answers, at most every 10 minutes and after every error. It costs less than a hundredth of a cent. The dollars are our own count, on purpose a little too low.
- Checked with the real keys: 46 free questions left, and "Recharge needed" for OpenAI (`credit_balance_exhausted`).

## Small talk (30 December 2026)

- "Say hello" and "how is it going?" were refused, because only a short list of greetings skipped the search. Now, when the documents have nothing, the AI on the phone gets separate rules (`chatRules`): it replies to small talk, and writes NOT_COVERED for everything that needs facts. The app then shows the fixed refusal.
- **Measured with the real Gemma on the emulator:** 26 of 27 small-talk messages got a reply (one Arabic request for a joke did not), and 25 of 25 questions about facts were refused, also "What is the capital of France?". This adds about 0.5 s to a refusal there.
- The rules for answers from documents did not change, so their measured results still hold.
- The most common phrases, such as "how are you", need no search at all. They must be whole phrases, because "how much?" can be a real follow-up.

## New name and design: Linemark (30 December 2026)

- **Name:** Linemark, chosen from Sutoor, Marjea, Linemark, Pageline and Askline. Only a quick search was done, no trademark check.
- **Idea:** the app shows the exact line in a document. So the look is paper and one yellow marker, and yellow was used only for proof: source numbers, quoted lines, and the marker that moves while the app reads (changed on 31 December, see "Own icons"). Everything else is dark green ink on paper. The background is a folded page with one marked line, made with Codex, in light and dark, upright and wide (7 to 9 KB each).
- **Icon:** an L cut from the edge of a page, with a marker line as its foot. Also made with Codex. Original: `docs/icon.png`.
- **Font:** Readex Pro (Open Font License, `assets/fonts/OFL.txt`), because it has matching Arabic and Latin letters.
- **Dark is the default**, whatever the phone is set to. The light theme is still in the code (`themeMode` in `lib/main.dart`), but the app has no switch for it. All colours are in `lib/theme.dart`; a test fails if another file has its own colour, or if text has a contrast below 4.5.
- **Sizes:** from 840 wide and 480 high the chats stand at the side all the time; below that they are in a panel that opens. Text is never wider than 720. The picture is only in an empty chat, and not on small screens. On a phone on its side the title bar goes away while the keyboard is open. The app measures its window, not the device.
- **Answers have no bubble**, so long text and Arabic get the full width. Questions keep one.
- **First message of an empty chat:** "What do you want to find?", with "Add a document", or the newest documents to choose from.
- **Only one engine for the phone's AI** is built into the app (`hooks` in `pubspec.yaml`). Without that setting the file is about 40 MB larger; a test checks it.

## Movement (30 December 2026)

- **Idea:** ink and marker. New text arrives like wet ink, proof is marked in yellow in front of the reader, and a deleted thing is crossed out with a pen before it leaves. Every movement answers something the user did, or shows that the app is working. Nothing moves on its own when the app is idle.
- **The picks:** a drop of ink flies from the send button and spreads into the question (chosen from three ideas), the newest words of an answer are pale, sources come one after the other, the marker runs over the quoted line word by word, send turns into stop, bars show how loud the voice is, the bin opens its lid while it asks, the pen line, reading light and check on a document, the check on Copy, and a short shake when a log in is refused.
- **Left out on purpose:** rows that fly in each time the side panel opens, moving backgrounds, bouncing icons, confetti, our own page transition.
- **No new package.** All pieces are in `lib/Widgets/movement.dart`, `animated_rows.dart`,
  `ink_drop.dart` and `start_mark.dart`.
- **Three more moments (31 December 2026):** the tapped number of a source flies to the quoted line
  and becomes the marker; the yellow line of the logo becomes the line on the first page; a page fills with ink while the AI
  is downloaded.
- **Less movement:** when the phone asks for it, everything jumps to its end at once. The voice bars are then not shown.
- **Copy** answers with a check on the button. The bar at the bottom covered the question box.

## Own icons, more yellow (31 December 2026)

- **Idea:** every icon is cut paper in green with one marker stroke in yellow, like the logo. When it is on, the marker runs over
  it and it changes to its second shape. All are drawn in code (`lib/Widgets/glyphs.dart`), so there is no icon font and no package.
- **Yellow means marked:** proof, what is chosen, what works now, and what was just touched. Only proof is a yellow block with
  words in it. Big buttons stay green.
- **On light ground** thin yellow cannot be seen. There the edges of a marked icon, the cursor and loading circles stay green.
- The microphone's stop button was red. It is yellow now, because yellow means "works now" everywhere.

## Reading paper (31 December 2026)

- **Tesseract on the phone** (Tesseract4Android 4.9.0 from JitPack, only for this one group; Arabic and English "fast" models, 5.5 MB).
  Google's own reader has no Arabic. PP-OCRv5 lost nearly every number inside Arabic text.
- **Before reading**, `lib/rag/clean.dart` takes the shadows away: paper is the brightest point around, letters are thin.
- **Measured** with `eval/paper_reading.py`: six example documents, 12 pages, turned a little, blurred, badly lit, 200 dpi:

  | | Words found | Numbers found |
  |---|---|---|
  | English text | 100 % | 32 of 32 |
  | Arabic text | 94.0 % | 23 of 23 |
  | Arabic price table | 93.0 % | 33 of 35 |

- **Numbers are read twice.** With both languages together, digits between Arabic words get lost (7,900 became 0): 21 of 23 and 15 of 35. The
  English model alone, on the place of each number, finds 23 and 33. It goes on to both sides until a gap, because the first box often holds
  only some of the digits. This was tuned on the same 8 pages, so expect less on others.
- **Digits such as ٣٠ cannot be read** by Tesseract, not even with its largest model: 0 of 14 in a small test. They are all marked for
  checking, also when one looks like a letter (٥ becomes ه).
- **Wrong Arabic numbers look sure:** at first 9 of 16 in the price table came with 96 to 97 of 100. So every number of a page with Arabic text is
  marked for checking, and every word below 80. A page that looks like an Arabic table gets a warning.
- **Reading mode "one column"**, not "automatic": automatic reads a table column by column, so a price loses its row (and found only 11 of 35
  numbers, before they were read twice). But two texts side by side, such as a contract in Arabic and
  English, were mixed. So the app looks at the places of the words, and reads such a page a second time in automatic mode.
- **Each row of a table** is saved as a sentence of its own. Before, the source of one price was the whole table.
- **Latin words inside an Arabic row** are marked for checking too: "sai" was read for an Arabic name with a high score.
- **On the emulator** the same reader works through the real channel: two photo pages in a PDF, then Google's scanner with the camera of the
  emulator. The first start of the scanner failed while its parts were still being downloaded, and worked a minute later.
- These are simulated photos. Real paper, handwriting and other cameras were not measured.

## Real page, Arabic, sharing (31 December 2026)

- **Files stay on this phone.** Firestore still gets only text. On another phone the source shows its text and offers "Choose the file"; only
  the same file is accepted. At sign-out all kept files are deleted, and the app warns when scans would be lost.
- **The line on the page** is found by letters and digits only, because rows end with hyphens and spaces differ. If a sentence stands twice, the
  one before it decides. If that does not help, the page has no marker, rather than a wrong one.
- **A line that stands twice in the same passage** gets no marker. The source saves only the words, and the live rules allow no new field.
- **Closing the app while a scanned document is prepared** loses nothing: its text waits beside its photos on the phone, and the next start
  goes on. An ordinary file must be chosen again, as before.
- **PDFium** breaks when two threads use it, so all its work runs in one queue away from the screen.
- **A shared PDF holds pictures**, so its text cannot be selected: Arabic letters are hard to join in a PDF written by hand, and a package for
  that would be large. "Text" is there for copying.
- **A picture** is at most 8192 pixels high, because many phones cannot draw more. Longer answers can be shared as PDF or text.
- **The language of a clipping** is that of the answer, not of the app.
- **Messages from code and from the cloud function** stay English sentences. The app knows them and shows them in its language.

## The language of an answer (31 December 2026)

- **A small model needs the name of the language.** Gemma 4 E2B answers in the language of the documents, even when the rules ask for
  that of the question. Version 1.0.0 named only Arabic and English, so French got an English answer. On 19 questions in 8 other
  languages, 2 answers were in the right one.
- **General sentences were not enough.** Three were tried, such as "Answer in the language of the question". About 13 of 19 were right.
- **Now the app asks first.** Arabic and most English questions are known from their letters and small words. For all others the AI says the name of the
  language in one short call, 0.14 s on a computer, not measured on a phone. Then the prompt says "Answer in French." 18 of 19 were
  right, and 23 of 23 on questions kept aside: [results](../eval/results/languages.md).
