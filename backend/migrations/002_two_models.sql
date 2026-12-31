-- A passage can have a vector from each search model, so a user can switch models without uploading again.
CREATE TABLE chunk_vectors (
  chunk_id  uuid NOT NULL REFERENCES chunks(id) ON DELETE CASCADE,
  model     text NOT NULL,
  embedding vector(1024) NOT NULL,
  PRIMARY KEY (chunk_id, model)
);
INSERT INTO chunk_vectors SELECT id, embedding_model, embedding FROM chunks;
ALTER TABLE chunks DROP COLUMN embedding, DROP COLUMN embedding_model;
CREATE INDEX chunk_vectors_vec ON chunk_vectors USING hnsw (embedding vector_cosine_ops);
