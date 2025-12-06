# AI Cover Letter Generator

A full-stack application for generating professional cover letters using AI agents. Built with FastAPI, LangGraph, Next.js, and Supabase.

## Demo Video

🎬 **Watch the demo**: [YouTube Demo](https://youtu.be/ZmzWU-T35d0)

<div align="center">
  <a href="https://youtu.be/ZmzWU-T35d0" target="_blank">
    <img src="https://img.youtube.com/vi/ZmzWU-T35d0/0.jpg" alt="AI Cover Letter Generator Demo" width="560" height="315">
  </a>
</div>

**Click the image above to watch the full demo on YouTube**

## Architecture

### System Architecture Diagram

![Architecture Diagram](./architecture.png)

_The diagram above shows the full deployment architecture including ECS Blue-Green deployment, load balancing, and monitoring._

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

#### Step 1: Create Supabase Project

1. Go to [supabase.com](https://supabase.com) and sign up/login
2. Click "New project" and fill in:
   - Project name: `ai-cover-letter` (or your preferred name)
   - Database password: Create a strong password
   - Region: Choose closest to your location
3. Wait for project initialization (2-3 minutes)

#### Step 2: Get Environment Variables

Once your project is created, navigate to **Settings > API** in the Supabase dashboard:

1. **Copy `Project URL`** (under "Project API URL"):

   - Looks like: `https://xxxxxxxxxxxxx.supabase.co`
   - Use for: `SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_URL`

2. **Copy `anon` public key** (under "Project API keys > anon (public)"):

   - Looks like: `eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...`
   - Use for: `NEXT_PUBLIC_SUPABASE_ANON_KEY`

3. **Copy `service_role` key** (under "Project API keys > service_role (secret)"):
   - This is a secret key - **keep it safe!**
   - Use for: `SUPABASE_SERVICE_KEY` (backend only)

#### Step 3: Create Database Tables and Storage

1. Go to **SQL Editor** in Supabase dashboard
2. Click **"New Query"** and copy-paste contents of `supabase/schema.sql`:
   ```bash
   cat supabase/schema.sql
   ```
3. Click **"Run"** to execute
4. Create another query with contents of `supabase/storage.sql`:
   ```bash
   cat supabase/storage.sql
   ```
5. Click **"Run"** to execute

#### Step 4: Enable Authentication

1. Go to **Authentication > Providers** in Supabase dashboard
2. Ensure **Email** provider is enabled (default)
3. Go to **Authentication > URL Configuration**
4. Under "Redirect URLs", add:
   - `http://localhost:3000/auth/callback` (development)
   - `https://your-domain.com/auth/callback` (production)

#### Supabase Dashboard Locations Reference

| Item             | Location                           | Used By               |
| ---------------- | ---------------------------------- | --------------------- |
| Project URL      | Settings > API                     | Frontend & Backend    |
| Anon Key         | Settings > API > anon (public)     | Frontend (.env.local) |
| Service Role Key | Settings > API > service_role      | Backend (.env)        |
| SQL Editor       | Top navigation                     | Database setup        |
| Auth Settings    | Authentication > URL Configuration | Email callbacks       |
| Storage Buckets  | Storage > Buckets                  | Resume uploads        |

**⚠️ Security Note**: Never commit `.env` or `.env.local` files to git. The `.gitignore` should exclude them. The `service_role` key is sensitive - only use on backend.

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
- The AI will generate a cover letter between `/coverletter-begins` markers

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

### Using deploy-all.sh Script

The `deploy-all.sh` script automates the complete deployment process including backend (EC2), frontend (ECS Blue-Green), and Supabase integration.

#### Prerequisites for Cloud Deployment

- AWS CLI configured with credentials
- Docker installed locally
- SSH key for EC2 access
- AWS IAM permissions for ECS, EC2, and ALB
- `.env` files configured with AWS resources

#### Deployment Modes

##### Full Deployment (First Time)

```bash
./deploy-all.sh --all
```

- Deploys backend to EC2
- Deploys frontend to ECS (Blue-Green)
- Handles circular URL dependencies automatically

##### Backend Only

```bash
./deploy-all.sh --backend-only
```

- Deploys only backend container to EC2
- Useful for backend-only updates

##### Frontend Only

```bash
./deploy-all.sh --frontend-only --backend-url http://backend-url:8000
```

- Deploys frontend to ECS Blue-Green deployment
- Requires existing backend URL
- Useful for frontend-only updates

##### Update Frontend (Recommended for Changes)

```bash
./deploy-all.sh --update-frontend
```

- Uses blue-green deployment
- Zero-downtime updates
- Automatically increments version

```bash
./deploy-all.sh --update-frontend --frontend-version 2.0.0
```

- Specify custom version number

##### Update Backend

```bash
./deploy-all.sh --update-backend
```

- Updates backend container on EC2
- Useful for quick backend changes

```bash
./deploy-all.sh --update-backend --frontend-url http://my-alb.com
```

- Updates backend and sets CORS frontend URL

#### Advanced Options

```bash
# Resume deployment from a specific step
./deploy-all.sh --backend-only --step 3

# Dry-run preview (shows what would happen)
./deploy-all.sh --dry-run

# Skip Docker builds (use existing images)
./deploy-all.sh --update-frontend --skip-build

# Specify AWS region
./deploy-all.sh --all --region us-west-2

# Specify SSH key for EC2 access
./deploy-all.sh --backend-only --key-file ~/.ssh/deploy-key.pem
```

#### Demo Commands

```bash
# Full deployment to AWS
./deploy-all.sh --all

# After code changes - update frontend
./deploy-all.sh --update-frontend --frontend-version 1.1.0

# After backend code changes - update backend
./deploy-all.sh --update-backend --frontend-url https://app.example.com

# Preview what will be deployed
./deploy-all.sh --all --dry-run

# Check specific deployment step
./deploy-all.sh --backend-only --step 2

# Resume after failed deployment
./deploy-all.sh --all --step 4
```

### Deployment Workflow

```
1. Local Testing
   └─> npm run dev / python main.py

2. First Deployment
   └─> ./deploy-all.sh --all
       ├─> Backend → EC2
       ├─> Get Backend URL
       ├─> Frontend → ECS (Blue-Green)
       └─> Get Frontend URL

3. Frontend Updates
   └─> ./deploy-all.sh --update-frontend
       └─> Blue-Green Deployment (zero downtime)

4. Backend Updates
   └─> ./deploy-all.sh --update-backend
       └─> Update EC2 container

5. Both Updates
   └─> ./deploy-all.sh --update-backend
   └─> ./deploy-all.sh --update-frontend
```

### Manual Backend Deployment

If not using `deploy-all.sh`:

```bash
cd backend
./deploy.sh
```

The script will:

1. Build Docker image
2. Push to ECR
3. Update EC2 container
4. Verify health checks

### Manual Frontend Deployment

If not using `deploy-all.sh`:

```bash
cd frontend
./deploy.sh
```

Or for blue-green updates:

```bash
./deploy-new-version.sh --version 1.1.0
```

## Troubleshooting & Error Solutions

### Deployment Errors

#### Error: "AWS credentials not configured"

```bash
# Configure AWS CLI
aws configure

# Or use environment variables
export AWS_ACCESS_KEY_ID=your_key
export AWS_SECRET_ACCESS_KEY=your_secret
export AWS_REGION=us-east-1
```

#### Error: "Docker build failed"

```bash
# Clean up Docker
docker system prune -a

# Rebuild without cache
./deploy-all.sh --all

# Check Docker logs
docker logs <container_id>
```

#### Error: "ECR Repository not found"

```bash
# Create ECR repository
aws ecr create-repository --repository-name coverletter-backend --region us-east-1
aws ecr create-repository --repository-name coverletter-frontend --region us-east-1

# Then run deployment
./deploy-all.sh --all
```

#### Error: "ECS service not responding"

```bash
# Check ECS task status
aws ecs list-tasks --cluster coverletter-cluster

# Check task logs
aws logs tail /ecs/coverletter-frontend --follow

# Restart ECS service
aws ecs update-service --cluster coverletter-cluster --service coverletter-frontend --force-new-deployment
```

### Connection Errors

#### Backend not reachable from Frontend

```bash
# Verify backend is running
curl http://backend-url:8000/docs

# Check CORS is configured correctly
# Ensure FRONTEND_URL in backend .env matches frontend URL

# Verify ALB security group allows traffic
aws ec2 describe-security-groups --group-ids <sg-id>
```

#### Supabase connection fails

```bash
# Verify credentials
echo $SUPABASE_URL
echo $SUPABASE_SERVICE_KEY

# Test connection
curl -H "Authorization: Bearer $SUPABASE_SERVICE_KEY" \
     "$SUPABASE_URL/rest/v1/user?limit=1"
```

### Performance Issues

#### Slow deployment

```bash
# Use skip-build if images haven't changed
./deploy-all.sh --update-frontend --skip-build

# Check CloudWatch logs
aws logs tail /ecs/coverletter-frontend --follow
```

#### High latency

```bash
# Check CloudWatch metrics
aws cloudwatch get-metric-statistics --namespace AWS/ApplicationELB \
  --metric-name TargetResponseTime --start-time 2025-01-01T00:00:00Z \
  --end-time 2025-01-02T00:00:00Z --period 300 --statistics Average
```

### Rollback

#### Rollback frontend to previous version

```bash
# ECS Blue-Green automatically keeps previous version
aws ecs update-service --cluster coverletter-cluster \
  --service coverletter-frontend --task-definition <previous-task-def>
```

#### Rollback backend

```bash
cd backend
./destroy.sh  # Stop current container

# Redeploy previous version
git checkout <previous-commit>
./deploy.sh
```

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
