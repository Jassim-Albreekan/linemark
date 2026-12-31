CREATE EXTENSION IF NOT EXISTS vector;

CREATE TABLE documents (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       text NOT NULL,              -- Firebase uid
  file_name     text NOT NULL,
  mime_type     text NOT NULL,
  storage_key   text NOT NULL,
  sha256        text NOT NULL,
  page_count    int,
  status        text NOT NULL DEFAULT 'queued'
                CHECK (status IN ('queued','processing','ready','failed')),
  error_code    text,
  attempts      int NOT NULL DEFAULT 0,
  locked_at     timestamptz,
  created_at    timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, sha256)
);

CREATE TABLE chunks (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  document_id     uuid NOT NULL REFERENCES documents(id) ON DELETE CASCADE,
  user_id         text NOT NULL,
  chunk_index     int  NOT NULL,
  page_start      int,
  page_end        int,
  line_pages      int[],                    -- page of each line of content, for exact citations
  heading         text,
  lang            text NOT NULL CHECK (lang IN ('ar','en','other')),
  content         text NOT NULL,            -- original text, one sentence per line, shown to the user
  search_text     text NOT NULL,            -- normalized text, for keyword search
  embedding       vector(1024) NOT NULL,
  embedding_model text NOT NULL,
  tsv tsvector GENERATED ALWAYS AS (
    CASE lang
      WHEN 'ar' THEN to_tsvector('arabic'::regconfig,  search_text)
      WHEN 'en' THEN to_tsvector('english'::regconfig, search_text)
      ELSE           to_tsvector('simple'::regconfig,  search_text)
    END) STORED,
  UNIQUE (document_id, chunk_index)
);

CREATE INDEX chunks_user_doc ON chunks (user_id, document_id);
CREATE INDEX chunks_tsv      ON chunks USING gin (tsv);
CREATE INDEX chunks_vec      ON chunks USING hnsw (embedding vector_cosine_ops);

CREATE TABLE query_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id text NOT NULL, chat_id text NOT NULL, message_id text NOT NULL,
  chunk_ids uuid[], answered boolean,
  retrieval_ms int, first_token_ms int, total_ms int,
  input_tokens int, output_tokens int, model text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX query_logs_chat ON query_logs (user_id, chat_id);

-- Kept apart from query_logs: deleting a chat must not reset a user's hourly limit.
CREATE TABLE ai_usage (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id text NOT NULL,
  kind text NOT NULL,                       -- question, answer, title, condense, embedding
  model text, input_tokens int, output_tokens int,
  cost_usd double precision NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ai_usage_user ON ai_usage (user_id, kind, created_at);
CREATE INDEX ai_usage_time ON ai_usage (created_at);
