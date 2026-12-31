# Answer results, 20 questions kept aside (draft)

Answers: `local/gemma-4-e4b-it`. Embeddings: `local/bge-m3`. Chunk size 250, search vector, top 6, threshold 0.45.
No person has reviewed the questions yet.

| Measure | Result |
|---|---|
| Right passage was found | 17 of 17 |
| A citation points to the right passage | 16 of 17 |
| A citation quotes the exact sentence | 16 of 17 |
| Answerable, but no cited answer (wrong refusal) | 0 of 17 |
| Unanswerable, and no cited answer (correct refusal) | 3 of 3 |
| Answered in the language of the question | 20 of 20 |
| First word, median / p95 | 154 ms / 187 ms |
| Whole answer, median / p95 | 329 ms / 444 ms |
| Cost per question | $0.00000 |

## Search on the same questions

| Search | Chunk | Recall@5 | Arabic | English | Cross | MRR | Median | p95 |
|---|---|---|---|---|---|---|---|---|
| vector only | 250 | 1.000 | 1.00 | 1.00 | 1.00 | 0.825 | 27 ms | 28 ms |
