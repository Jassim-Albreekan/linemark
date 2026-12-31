# Search results (draft)

33 tuning questions with an answer. Embeddings: local/bge-m3. No person has reviewed the questions yet.

| Search | Chunk | Recall@5 | Arabic | English | Cross | MRR | Median | p95 |
|---|---|---|---|---|---|---|---|---|
| vector only | 250 | 1.000 | 1.00 | 1.00 | 1.00 | 0.965 | 28 ms | 29 ms |
| keyword only | 250 | 0.788 | 1.00 | 1.00 | 0.00 | 0.773 | 23 ms | 24 ms |
| both | 250 | 0.879 | 1.00 | 1.00 | 0.43 | 0.817 | 29 ms | 30 ms |
| both + reranker | 250 | 1.000 | 1.00 | 1.00 | 1.00 | 0.985 | 77 ms | 82 ms |
| vector only + reranker | 250 | 1.000 | 1.00 | 1.00 | 1.00 | 0.985 | 75 ms | 80 ms |
| vector only | 400 | 1.000 | 1.00 | 1.00 | 1.00 | 0.929 | 27 ms | 28 ms |
| keyword only | 400 | 0.788 | 1.00 | 1.00 | 0.00 | 0.788 | 24 ms | 25 ms |
| both | 400 | 0.848 | 1.00 | 1.00 | 0.29 | 0.803 | 28 ms | 30 ms |
| both + reranker | 400 | 1.000 | 1.00 | 1.00 | 1.00 | 0.980 | 76 ms | 79 ms |
| vector only + reranker | 400 | 1.000 | 1.00 | 1.00 | 1.00 | 0.980 | 75 ms | 78 ms |
