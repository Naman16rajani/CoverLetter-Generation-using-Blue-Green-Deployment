-- Cover Letter Generator Database Schema

-- Enable UUID extension
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- User table
CREATE TABLE IF NOT EXISTS "user" (
    user_name VARCHAR(255) UNIQUE PRIMARY KEY,
    user_email VARCHAR(255) UNIQUE NOT NULL,
    name VARCHAR(255) NOT NULL,
    api_key_google TEXT,
    api_key_claude TEXT,
    api_key_openai TEXT,
    cover_letter_template TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- Migration: Add cover_letter_template column if it doesn't exist
DO $$ 
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns 
                   WHERE table_name = 'user' AND column_name = 'cover_letter_template') THEN
        ALTER TABLE "user" ADD COLUMN cover_letter_template TEXT;
    END IF;
END $$;

-- Resume table
CREATE TABLE IF NOT EXISTS resume (
    resume_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_name VARCHAR(255) NOT NULL REFERENCES "user"(user_name) ON DELETE CASCADE,
    resume_text TEXT NOT NULL,
    resume_file_paths TEXT NOT NULL,
    resume_metadata JSONB DEFAULT '{}',
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- Chat table
CREATE TABLE IF NOT EXISTS chat (
    chat_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_name VARCHAR(255) NOT NULL REFERENCES "user"(user_name) ON DELETE CASCADE,
    resume_id UUID NOT NULL REFERENCES resume(resume_id) ON DELETE CASCADE,
    user_message TEXT NOT NULL,
    ai_output TEXT,
    chat_session UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- Indexes for better query performance
CREATE INDEX IF NOT EXISTS idx_resume_user ON resume(user_name);
CREATE INDEX IF NOT EXISTS idx_chat_user ON chat(user_name);
CREATE INDEX IF NOT EXISTS idx_chat_resume ON chat(resume_id);
CREATE INDEX IF NOT EXISTS idx_chat_session ON chat(chat_session);
CREATE INDEX IF NOT EXISTS idx_chat_created ON chat(created_at DESC);

-- Row Level Security (RLS) Policies

-- Enable RLS on all tables
ALTER TABLE "user" ENABLE ROW LEVEL SECURITY;
ALTER TABLE resume ENABLE ROW LEVEL SECURITY;
ALTER TABLE chat ENABLE ROW LEVEL SECURITY;

-- User table policies
-- Users can only read/update their own data
CREATE POLICY "Users can view own data" ON "user"
    FOR SELECT
    USING (auth.uid()::text = user_name OR auth.jwt()->>'email' = user_email);

CREATE POLICY "Users can update own data" ON "user"
    FOR UPDATE
    USING (auth.uid()::text = user_name OR auth.jwt()->>'email' = user_email);

CREATE POLICY "Users can insert own data" ON "user"
    FOR INSERT
    WITH CHECK (auth.uid()::text = user_name OR auth.jwt()->>'email' = user_email);

-- Resume table policies
-- Users can only access their own resumes
CREATE POLICY "Users can view own resumes" ON resume
    FOR SELECT
    USING (auth.uid()::text = user_name);

CREATE POLICY "Users can insert own resumes" ON resume
    FOR INSERT
    WITH CHECK (auth.uid()::text = user_name);

CREATE POLICY "Users can update own resumes" ON resume
    FOR UPDATE
    USING (auth.uid()::text = user_name);

CREATE POLICY "Users can delete own resumes" ON resume
    FOR DELETE
    USING (auth.uid()::text = user_name);

-- Chat table policies
-- Users can only access their own chats
CREATE POLICY "Users can view own chats" ON chat
    FOR SELECT
    USING (auth.uid()::text = user_name);

CREATE POLICY "Users can insert own chats" ON chat
    FOR INSERT
    WITH CHECK (auth.uid()::text = user_name);

CREATE POLICY "Users can update own chats" ON chat
    FOR UPDATE
    USING (auth.uid()::text = user_name);

CREATE POLICY "Users can delete own chats" ON chat
    FOR DELETE
    USING (auth.uid()::text = user_name);

-- Function to update updated_at timestamp
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ language 'plpgsql';

-- Triggers to automatically update updated_at
CREATE TRIGGER update_user_updated_at BEFORE UPDATE ON "user"
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_resume_updated_at BEFORE UPDATE ON resume
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
