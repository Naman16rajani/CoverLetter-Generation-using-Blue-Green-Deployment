# AI Cover Letter Generator

A full-stack application for generating professional cover letters using AI agents. Built with FastAPI, LangGraph, Next.js, and Supabase.

## Architecture

### Backend (FastAPI + LangGraph)
- **LangGraph Agent**: Conversational AI agent that asks clarifying questions and generates personalized cover letters
- **Multi-LLM Support**: Works with Google Gemini, Claude, and OpenAI
- **Document Processing**: Extracts text from PDF and DOCX resumes
- **API**: RESTful API for resume upload, chat management, and user preferences

### Frontend (Next.js)
- **Premium UI**: Modern, animated interface with Gemini-like design
- **Resume Management**: Upload and select from multiple resumes
- **Chat Interface**: Conversational experience with the AI agent
- **Document Generation**: Client-side PDF and DOCX generation
- **History Sidebar**: View past chat sessions grouped by resume

### Database (Supabase)
- **Authentication**: Secure user authentication
- **Storage**: Resume file storage with RLS policies
- **Tables**: User profiles, resumes, and chat history

## Setup Instructions

### Prerequisites
- Node.js 18+ and npm/yarn
- Python 3.10+
- Supabase account

### 1. Supabase Setup

1. Create a new project at [supabase.com](https://supabase.com)
2. Run the SQL scripts in order:
   ```bash
   # In Supabase SQL Editor
   # Run: supabase/schema.sql
   # Run: supabase/storage.sql
   ```
3. Note your project URL and keys from Settings > API

### 2. Backend Setup

```bash
cd backend

# Create virtual environment
python -m venv venv
source venv/bin/activate  # On Windows: venv\Scripts\activate

# Install dependencies
pip install -r requirements.txt

# Configure environment
cp .env.example .env
# Edit .env and add your Supabase credentials

# Run the server
python main.py
```

The backend will run on `http://localhost:8000`

### 3. Frontend Setup

```bash
cd frontend

# Install dependencies
npm install

# Configure environment
cp .env.local.example .env.local
# Edit .env.local and add:
# - NEXT_PUBLIC_SUPABASE_URL
# - NEXT_PUBLIC_SUPABASE_ANON_KEY
# - NEXT_PUBLIC_BACKEND_URL (default: http://localhost:8000)

# Run the development server
npm run dev
```

The frontend will run on `http://localhost:3000`

## Usage

### 1. Create an Account
- Navigate to `http://localhost:3000`
- Click "Sign up" and create an account
- Verify your email (check Supabase inbox if using test account)

### 2. Configure AI Provider
- After logging in, click "API Keys" button
- Select your preferred provider (Gemini, Claude, or OpenAI)
- Enter your API key
- The key is securely stored in Supabase

### 3. Upload Resume
- Click "Upload New Resume"
- Drag & drop or select a PDF/DOCX file
- The system will extract text automatically

### 4. Generate Cover Letter
- Select a resume from the home page
- Start chatting with the AI agent
- Provide the job description when asked
- Answer any clarifying questions
- The AI will generate a cover letter between `/coverletter-begins` and `/coverletter-ends` markers

### 5. Download Cover Letter
- Once generated, view the formatted cover letter
- Click "Download PDF" or "Download DOCX"
- The document will be generated in your browser

### 6. View History
- Click the menu icon in the chat page
- Browse past conversations grouped by resume
- Load any previous session to continue or review

## Features

### AI Agent Capabilities
- ✅ Asks intelligent questions to gather context
- ✅ Analyzes resume and job description
- ✅ Generates personalized cover letters
- ✅ Supports iterative refinement with additional instructions
- ✅ Works with multiple LLM providers

### Resume Management
- ✅ Upload PDF and DOCX files
- ✅ Automatic text extraction
- ✅ Secure storage in Supabase
- ✅ Multiple resume support per user

### Cover Letter Features
- ✅ Conversational generation process
- ✅ Preview with formatting
- ✅ Download as PDF or DOCX
- ✅ Edit and regenerate

### User Experience
- ✅ Beautiful, modern UI with animations
- ✅ Responsive design
- ✅ Dark mode support
- ✅ Fast, optimized performance

## API Documentation

Once the backend is running, visit:
- API Docs: `http://localhost:8000/docs`
- OpenAPI JSON: `http://localhost:8000/openapi.json`

### Key Endpoints

**Resume Management**
- `POST /api/resume/upload` - Upload and process resume
- `GET /api/resume/list/{user_name}` - List user's resumes
- `GET /api/resume/{resume_id}` - Get resume details

**Chat**
- `POST /api/chat/message` - Send message to AI agent
- `GET /api/chat/history/{user_name}/{resume_id}` - Get chat sessions
- `GET /api/chat/session/{chat_session}` - Get session messages

**User**
- `POST /api/user/api-keys` - Update API keys
- `GET /api/user/{user_name}` - Get user info
- `POST /api/user/create` - Create new user

## Database Schema

### user table
- `user_name` - Username (primary key)
- `user_email` - Email (unique)
- `name` - Full name
- `api_key_google` - Google Gemini API key
- `api_key_claude` - Claude API key
- `api_key_openai` - OpenAI API key

### resume table
- `resume_id` - UUID (primary key)
- `user_name` - Foreign key to user
- `resume_text` - Extracted text
- `resume_file_paths` - Storage path
- `resume_metadata` - JSON metadata

### chat table
- `chat_id` - UUID (primary key)
- `user_name` - Foreign key to user
- `resume_id` - Foreign key to resume
- `user_message` - User's message
- `ai_output` - AI's response
- `chat_session` - Session UUID
- `created_at` - Timestamp

## Environment Variables

### Backend (.env)
```
SUPABASE_URL=your_supabase_project_url
SUPABASE_SERVICE_KEY=your_service_role_key
FRONTEND_URL=http://localhost:3000
```

### Frontend (.env.local)
```
NEXT_PUBLIC_SUPABASE_URL=your_supabase_project_url
NEXT_PUBLIC_SUPABASE_ANON_KEY=your_anon_public_key
NEXT_PUBLIC_BACKEND_URL=http://localhost:8000
```

## Deployment

### Backend Deployment
- Deploy to any Python hosting (Heroku, Railway, Render, etc.)
- Set environment variables
- Ensure FRONTEND_URL is set to production domain

### Frontend Deployment
- Deploy to Vercel, Netlify, or similar
- Set environment variables
- Update NEXT_PUBLIC_BACKEND_URL to production API URL

### Supabase
- Already managed/hosted
- No additional deployment needed

## Troubleshooting

### Resume Upload Fails
- Check file size (should be < 10MB)
- Ensure file is PDF or DOCX format
- Verify Supabase storage bucket exists

### API Key Errors
- Verify API key is valid for selected provider
- Check API key has sufficient quota/credits
- Ensure API key is saved in settings

### Cover Letter Not Generated
- Ensure you've answered all agent questions
- Check that job description was provided
- Verify AI provider API key is working

### Database Errors
- Verify Supabase credentials are correct
- Check that SQL scripts were run successfully
- Ensure RLS policies are configured

## License

MIT

## Support

For issues and questions, please open an issue on GitHub.
